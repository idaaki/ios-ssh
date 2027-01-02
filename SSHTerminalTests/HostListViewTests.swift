import SwiftUI
import XCTest
@testable import SSHTerminal

/// ホスト一覧をウィンドウに表示し、区分けごとの行数を確かめる。
@MainActor
final class HostListViewTests: XCTestCase {
    private var dir: URL!
    private var suiteName: String!
    private var store: HostStore!
    private var groupStore: HostGroupStore!
    private var window: UIWindow!

    override func setUp() async throws {
        try await super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        suiteName = UUID().uuidString
        store = HostStore(fileURL: dir.appendingPathComponent("hosts.json"))
        groupStore = HostGroupStore(
            fileURL: dir.appendingPathComponent("hostGroups.json"),
            defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName))
        )
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        store = nil
        groupStore = nil
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: dir)
        try await super.tearDown()
    }

    private func showList(tabStore: TerminalTabStore) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        window.rootViewController = UIHostingController(
            rootView: HostListView(tabStore: tabStore, store: store, groupStore: groupStore)
        )
        window.makeKeyAndVisible()
    }

    private func collectionView(in root: UIView) -> UICollectionView? {
        root.subviews.lazy.compactMap { ($0 as? UICollectionView) ?? self.collectionView(in: $0) }.first
    }

    private var rowCounts: [Int] {
        guard let list = collectionView(in: window) else { return [] }
        return (0..<list.numberOfSections).map { list.numberOfItems(inSection: $0) }
    }

    private func addHosts(groupIDs: UUID?...) {
        for (index, groupID) in groupIDs.enumerated() {
            var host = makeHost(name: "host\(index)")
            host.groupID = groupID
            store.add(host)
        }
    }

    func test_withoutGroups_showsSingleSection() async throws {
        addHosts(groupIDs: nil, UUID())
        groupStore.toggleCollapsed(nil)
        try showList(tabStore: FakeConnectionFactory().makeStore())
        await waitUntil("見出しのない一覧") { self.rowCounts == [2] }
    }

    func test_collapse_hidesOnlyRowsOfThatGroup() async throws {
        try groupStore.add(name: "a")
        try groupStore.add(name: "b")
        let ids = groupStore.groups.map(\.id)
        addHosts(groupIDs: nil, ids[1], ids[0], ids[1])
        let tabStore = FakeConnectionFactory().makeStore()
        tabStore.open(store.hosts[0])
        try showList(tabStore: tabStore)
        await waitUntil("セッション・グループ・未分類") { self.rowCounts.filter { $0 > 0 } == [1, 1, 2, 1] }
        let expanded = rowCounts.reduce(0, +)

        groupStore.toggleCollapsed(ids[1])
        await waitUntil("折りたたみ") { self.rowCounts.reduce(0, +) == expanded - 2 }
        groupStore.toggleCollapsed(ids[1])
        await waitUntil("展開") { self.rowCounts.reduce(0, +) == expanded }
    }
}
