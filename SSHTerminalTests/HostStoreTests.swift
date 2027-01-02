import XCTest
@testable import SSHTerminal

@MainActor
final class HostStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("hosts.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeHost(name: String = "test") -> Host {
        Host(name: name, hostname: "192.168.1.1", username: "user", authMethod: .password)
    }

    func test_add_persistsAcrossInstances() {
        let store = HostStore(fileURL: fileURL)
        store.add(makeHost())

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts.count, 1)
        XCTAssertEqual(reloaded.hosts.first?.name, "test")
    }

    func test_update_persistsChange() {
        var host = makeHost()
        let store = HostStore(fileURL: fileURL)
        store.add(host)

        host.name = "renamed"
        store.update(host)

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts.first?.name, "renamed")
    }

    func test_delete_removesHost() {
        let host = makeHost()
        let store = HostStore(fileURL: fileURL)
        store.add(host)
        store.delete(id: host.id)

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.hosts.isEmpty)
    }

    func test_load_missingFile_givesEmptyList() {
        let store = HostStore(fileURL: fileURL)
        XCTAssertTrue(store.hosts.isEmpty)
    }

    // MARK: - 踏み台

    func test_jumpHostID_persistsAndCanBeCleared() {
        let bastion = makeHost(name: "bastion")
        var web = makeHost(name: "web")
        web.jumpHostID = bastion.id
        let store = HostStore(fileURL: fileURL)
        store.add(bastion)
        store.add(web)
        XCTAssertEqual(HostStore(fileURL: fileURL).hosts, [bastion, web])

        web.jumpHostID = nil
        store.update(web)
        XCTAssertEqual(HostStore(fileURL: fileURL).hosts, [bastion, web])
    }

    /// 復号に失敗すると全ホストが失われるため、キーのない既存ファイルを読めること
    func test_load_legacyFileWithoutJumpHostID_keepsAllHosts() throws {
        let legacy = #"""
        [{"id":"11111111-2222-3333-4444-555555555555","name":"a","hostname":"h","port":22,"username":"u","authMethod":"password"},
         {"id":"22222222-2222-3333-4444-555555555555","name":"b","hostname":"h","port":22,"username":"u","authMethod":"privateKey","keyID":"AAAAAAAA-2222-3333-4444-555555555555"}]
        """#
        try Data(legacy.utf8).write(to: fileURL)
        let store = HostStore(fileURL: fileURL)
        XCTAssertEqual(store.hosts.map(\.name), ["a", "b"])
        XCTAssertTrue(store.hosts.allSatisfy { $0.jumpHostID == nil })
    }

    func test_hostsUsingJumpHost_returnsAllUsersInRegisteredOrder() {
        let bastion = makeHost(name: "bastion")
        var web = makeHost(name: "web")
        web.jumpHostID = bastion.id
        var db = makeHost(name: "db")
        db.jumpHostID = bastion.id
        let store = HostStore(fileURL: fileURL)
        [web, makeHost(name: "other"), bastion, db].forEach(store.add)
        XCTAssertEqual(store.hosts(usingJumpHost: bastion.id), [web, db])
    }

    func test_hostsUsingJumpHost_unusedOrUnknownID_isEmpty() {
        let bastion = makeHost(name: "bastion")
        var web = makeHost(name: "web")
        web.jumpHostID = bastion.id
        let store = HostStore(fileURL: fileURL)
        XCTAssertEqual(store.hosts(usingJumpHost: bastion.id), [])
        store.add(bastion)
        store.add(web)
        XCTAssertEqual(store.hosts(usingJumpHost: web.id), [])
        XCTAssertEqual(store.hosts(usingJumpHost: UUID()), [])
    }

    func test_hostsUsingJumpHost_reflectsUpdateAndDelete() {
        let bastion = makeHost(name: "bastion")
        var web = makeHost(name: "web")
        web.jumpHostID = bastion.id
        var db = makeHost(name: "db")
        db.jumpHostID = bastion.id
        let store = HostStore(fileURL: fileURL)
        [bastion, web, db].forEach(store.add)

        web.jumpHostID = nil
        store.update(web)
        XCTAssertEqual(store.hosts(usingJumpHost: bastion.id), [db])
        store.delete(id: db.id)
        XCTAssertEqual(store.hosts(usingJumpHost: bastion.id), [])
    }

    // MARK: ショートカット

    func test_shortcuts_persistInOrderAcrossInstances() {
        let shortcuts = ["cd /home/sites/xxx", "ls", " echo \"日本語\" --all ", "ls", "git log"]
        var host = makeHost()
        host.shortcuts = shortcuts
        let other = makeHost(name: "other")
        let store = HostStore(fileURL: fileURL)
        store.add(host)
        store.add(other)
        XCTAssertEqual(HostStore(fileURL: fileURL).hosts.map(\.shortcuts), [shortcuts, []])

        host.shortcuts = shortcuts.reversed()
        store.update(host)
        XCTAssertEqual(HostStore(fileURL: fileURL).hosts, [host, other])
    }

    /// shortcuts導入前の既存hosts.json。1件でも復号に失敗すると全ホストが空になる
    func test_load_legacyFileWithoutShortcuts_keepsAllHosts() throws {
        let legacy = #"""
        [
          {"id":"11111111-2222-3333-4444-555555555555","name":"web","hostname":"192.0.2.1","port":22,"username":"u1","authMethod":"password"},
          {"id":"22222222-3333-4444-5555-666666666666","name":"db","hostname":"192.0.2.2","port":2222,"username":"u2","authMethod":"privateKey","keyID":"33333333-4444-5555-6666-777777777777"}
        ]
        """#
        try Data(legacy.utf8).write(to: fileURL)

        let store = HostStore(fileURL: fileURL)
        XCTAssertEqual(store.hosts.map(\.name), ["web", "db"])
        XCTAssertEqual(store.hosts.map(\.port), [22, 2222])
        XCTAssertEqual(store.hosts.map(\.keyID?.uuidString), [nil, "33333333-4444-5555-6666-777777777777"])
        XCTAssertEqual(store.hosts.map(\.shortcuts), [[], []])

        // 保存し直しても、全件がそのまま読める
        var web = try XCTUnwrap(store.hosts.first)
        web.shortcuts = ["pwd"]
        store.update(web)
        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts, store.hosts)
        XCTAssertEqual(reloaded.hosts.map(\.shortcuts), [["pwd"], []])
    }

    // MARK: グループ

    /// groupID導入前の既存hosts.json。1件でも復号に失敗すると全ホストが空になる
    func test_load_legacyFileWithoutGroupID_keepsAllHostsAndSettings() throws {
        let legacy = #"""
        [
          {"id":"11111111-2222-3333-4444-555555555555","name":"bastion","hostname":"192.0.2.1","port":22,"username":"u1","authMethod":"password","shortcuts":[]},
          {"id":"22222222-3333-4444-5555-666666666666","name":"db","hostname":"192.0.2.2","port":2222,"username":"u2","authMethod":"privateKey","keyID":"33333333-4444-5555-6666-777777777777","jumpHostID":"11111111-2222-3333-4444-555555555555","shortcuts":["ls"," pwd "]},
          {"id":"44444444-3333-4444-5555-666666666666","name":"oldest","hostname":"192.0.2.3","port":22,"username":"u3","authMethod":"password"}
        ]
        """#
        try Data(legacy.utf8).write(to: fileURL)

        let store = HostStore(fileURL: fileURL)
        XCTAssertEqual(store.hosts.map(\.name), ["bastion", "db", "oldest"])
        XCTAssertEqual(store.hosts.map(\.groupID), [nil, nil, nil])
        XCTAssertEqual(store.hosts.map(\.keyID?.uuidString), [nil, "33333333-4444-5555-6666-777777777777", nil])
        XCTAssertEqual(store.hosts.map(\.jumpHostID?.uuidString), [nil, "11111111-2222-3333-4444-555555555555", nil])
        XCTAssertEqual(store.hosts.map(\.shortcuts), [[], ["ls", " pwd "], []])

        // グループに入れて保存し直しても、全件がそのまま読める
        var db = store.hosts[1]
        db.groupID = UUID()
        store.update(db)
        XCTAssertEqual(HostStore(fileURL: fileURL).hosts, store.hosts)
    }

    func test_removeAllFromGroup_clearsOnlyGroupIDOfMembers() {
        let groupID = UUID()
        let bastion = makeHost(name: "bastion")
        let member = Host(
            name: "db", hostname: "h", port: 2222, username: "u", authMethod: .privateKey,
            keyID: UUID(), jumpHostID: bastion.id, groupID: groupID, shortcuts: ["ls"]
        )
        var other = makeHost(name: "other")
        other.groupID = UUID()
        let store = HostStore(fileURL: fileURL)
        [member, bastion, other].forEach(store.add)

        store.removeAllFromGroup(id: groupID)
        var expected = member
        expected.groupID = nil
        XCTAssertEqual(store.hosts, [expected, bastion, other])
        XCTAssertEqual(HostStore(fileURL: fileURL).hosts, [expected, bastion, other])
    }

    /// 読み込めなかったhosts.jsonを、空の一覧で上書きしない
    func test_removeAllFromGroup_withoutMembers_doesNotWriteFile() throws {
        try Data("not json".utf8).write(to: fileURL)
        HostStore(fileURL: fileURL).removeAllFromGroup(id: UUID())
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "not json")
    }
}
