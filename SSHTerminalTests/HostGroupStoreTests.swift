import XCTest
@testable import SSHTerminal

@MainActor
final class HostGroupStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("hostGroups.json")
        suiteName = UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeStore() -> HostGroupStore {
        HostGroupStore(fileURL: fileURL, defaults: defaults)
    }

    private func makeStore(names: String...) throws -> HostGroupStore {
        let store = makeStore()
        for name in names { try store.add(name: name) }
        return store
    }

    private func makeHost(_ name: String, groupID: UUID? = nil) -> Host {
        Host(name: name, hostname: "h", username: "u", authMethod: .password, groupID: groupID)
    }

    // MARK: - 追加・変更

    func test_missingFile_givesEmptyList() {
        let store = makeStore()
        XCTAssertEqual(store.groups, [])
        XCTAssertFalse(store.loadFailed)
    }

    func test_add_trimsNameAndPersistsInOrder() throws {
        let store = try makeStore(names: " 本番 ", "検証")
        XCTAssertEqual(store.groups.map(\.name), ["本番", "検証"])
        XCTAssertEqual(makeStore().groups, store.groups)
    }

    func test_rename_keepsIDAndPosition() throws {
        let store = try makeStore(names: "a", "b")
        let ids = store.groups.map(\.id)
        try store.rename(id: ids[0], to: " c ")
        XCTAssertEqual(store.groups.map(\.name), ["c", "b"])
        XCTAssertEqual(store.groups.map(\.id), ids)
        XCTAssertEqual(makeStore().groups, store.groups)
    }

    func test_blankName_isRejected() throws {
        let store = try makeStore(names: "a")
        for name in ["", "  ", "\u{3000}", "\n"] {
            XCTAssertThrowsError(try store.add(name: name)) {
                XCTAssertEqual($0 as? HostGroupStoreError, .blankName)
            }
            XCTAssertThrowsError(try store.rename(id: store.groups[0].id, to: name)) {
                XCTAssertEqual($0 as? HostGroupStoreError, .blankName)
            }
        }
        XCTAssertEqual(store.groups.map(\.name), ["a"])
    }

    func test_duplicateName_isRejectedIgnoringSurroundingSpaces() throws {
        let store = try makeStore(names: "a", "b")
        XCTAssertThrowsError(try store.add(name: " a\u{3000}")) {
            XCTAssertEqual($0 as? HostGroupStoreError, .duplicateName("a"))
        }
        XCTAssertThrowsError(try store.rename(id: store.groups[1].id, to: " a ")) {
            XCTAssertEqual($0 as? HostGroupStoreError, .duplicateName("a"))
        }
        XCTAssertEqual(makeStore().groups.map(\.name), ["a", "b"])
    }

    func test_rename_toOwnName_isAllowed() throws {
        let store = try makeStore(names: "a")
        XCTAssertNoThrow(try store.rename(id: store.groups[0].id, to: "a "))
        XCTAssertEqual(store.groups.map(\.name), ["a"])
    }

    func test_move_persistsOrder() throws {
        let store = try makeStore(names: "a", "b", "c")
        try store.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(store.groups.map(\.name), ["c", "a", "b"])
        XCTAssertEqual(makeStore().groups, store.groups)
    }

    // MARK: - 削除

    func test_delete_returnsHostsToUngrouped() throws {
        let store = try makeStore(names: "a", "b")
        let ids = store.groups.map(\.id)
        let hostsURL = dir.appendingPathComponent("hosts.json")
        let hostStore = HostStore(fileURL: hostsURL)
        let hosts = [makeHost("1", groupID: ids[0]), makeHost("2", groupID: ids[1]), makeHost("3")]
        hosts.forEach(hostStore.add)

        try store.delete(id: ids[0], hostStore: hostStore)
        XCTAssertEqual(makeStore().groups.map(\.name), ["b"])
        let reloaded = HostStore(fileURL: hostsURL).hosts
        XCTAssertEqual(reloaded.map(\.id), hosts.map(\.id))
        XCTAssertEqual(reloaded.map(\.groupID), [nil, ids[1], nil])
    }

    /// 保存できないときは、グループもホストの所属も元のままにする
    func test_writeFailure_throwsAndChangesNothing() throws {
        let store = try makeStore(names: "a", "b")
        let groups = store.groups
        let hostStore = HostStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json"))
        let host = makeHost("1", groupID: groups[0].id)
        hostStore.add(host)
        defer { hostStore.delete(id: host.id) }
        try FileManager.default.removeItem(at: dir)

        XCTAssertThrowsError(try store.add(name: "c"))
        XCTAssertThrowsError(try store.rename(id: groups[0].id, to: "c"))
        XCTAssertThrowsError(try store.move(fromOffsets: IndexSet(integer: 0), toOffset: 2))
        XCTAssertThrowsError(try store.delete(id: groups[0].id, hostStore: hostStore))
        XCTAssertEqual(store.groups, groups)
        XCTAssertEqual(hostStore.hosts, [host])
    }

    // MARK: - 壊れたファイル

    func test_corruptFile_rejectsAllChangesAndIsNotOverwritten() throws {
        try Data("not json".utf8).write(to: fileURL)
        let store = makeStore()
        XCTAssertTrue(store.loadFailed)
        let groupID = UUID()
        let hostStore = HostStore(fileURL: dir.appendingPathComponent("hosts.json"))
        let hosts = [makeHost("1", groupID: groupID), makeHost("2")]
        hosts.forEach(hostStore.add)

        let changes: [() throws -> Void] = [
            { try store.add(name: "a") },
            { try store.rename(id: groupID, to: "a") },
            { try store.move(fromOffsets: IndexSet(), toOffset: 0) },
            { try store.delete(id: groupID, hostStore: hostStore) },
        ]
        for change in changes {
            XCTAssertThrowsError(try change()) {
                XCTAssertEqual($0 as? HostGroupStoreError, .storeUnavailable)
            }
        }
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "not json")
        XCTAssertEqual(hostStore.hosts, hosts)
        XCTAssertEqual(HostSection.sections(hosts: hosts, groups: store.groups), [HostSection(group: nil, hosts: hosts)])
    }

    // MARK: - 折りたたみ

    func test_collapsed_persistsPerGroupIncludingUngrouped() throws {
        let store = try makeStore(names: "a", "b")
        let ids = store.groups.map(\.id)
        XCTAssertFalse(store.isCollapsed(ids[0]))
        store.toggleCollapsed(ids[0])
        store.toggleCollapsed(nil)

        let reloaded = makeStore()
        XCTAssertTrue(reloaded.isCollapsed(ids[0]))
        XCTAssertFalse(reloaded.isCollapsed(ids[1]))
        XCTAssertTrue(reloaded.isCollapsed(nil))
        reloaded.toggleCollapsed(ids[0])
        XCTAssertFalse(makeStore().isCollapsed(ids[0]))
    }

    func test_delete_forgetsCollapsedState() throws {
        let store = try makeStore(names: "a")
        let id = store.groups[0].id
        store.toggleCollapsed(id)
        try store.delete(id: id, hostStore: HostStore(fileURL: dir.appendingPathComponent("hosts.json")))
        XCTAssertFalse(makeStore().isCollapsed(id))
    }

    // MARK: - 一覧の区分け

    func test_sections_followGroupOrderAndKeepHostOrder() {
        let a = HostGroup(name: "a")
        let b = HostGroup(name: "b")
        let empty = HostGroup(name: "empty")
        let hosts = [
            makeHost("1"), makeHost("2", groupID: b.id), makeHost("3", groupID: a.id),
            makeHost("4", groupID: UUID()), makeHost("5", groupID: b.id),
        ]
        XCTAssertEqual(HostSection.sections(hosts: hosts, groups: [b, empty, a]), [
            HostSection(group: b, hosts: [hosts[1], hosts[4]]),
            HostSection(group: empty, hosts: []),
            HostSection(group: a, hosts: [hosts[2]]),
            HostSection(group: nil, hosts: [hosts[0], hosts[3]]),
        ])
    }

    func test_sections_withoutUngroupedHosts_omitsUngrouped() {
        let a = HostGroup(name: "a")
        let hosts = [makeHost("1", groupID: a.id)]
        XCTAssertEqual(HostSection.sections(hosts: hosts, groups: [a]), [HostSection(group: a, hosts: hosts)])
    }
}
