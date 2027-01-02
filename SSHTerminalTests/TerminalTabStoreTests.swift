import SwiftTerm
import XCTest
@testable import SSHTerminal

@MainActor
final class TerminalTabStoreTests: XCTestCase {
    private var factory: FakeConnectionFactory!
    private var store: TerminalTabStore!

    override func setUp() async throws {
        try await super.setUp()
        factory = FakeConnectionFactory()
        store = factory.makeStore()
    }

    override func tearDown() async throws {
        store = nil
        factory = nil
        try await super.tearDown()
    }

    private var tabIDs: [TerminalTab.ID] { store.tabs.map(\.id) }

    private func open(_ names: String...) -> [TerminalTab] {
        names.map { store.open(makeHost(name: $0)) }
    }

    // MARK: - 開く

    func test_initialState_isEmpty() {
        XCTAssertTrue(store.tabs.isEmpty)
        XCTAssertNil(store.selectedID)
        XCTAssertNil(store.selectedTab)
    }

    func test_defaultInit_isEmpty() {
        let store = TerminalTabStore()
        XCTAssertTrue(store.tabs.isEmpty)
        XCTAssertNil(store.selectedID)
    }

    func test_open_appendsAndSelects() {
        let a = store.open(makeHost(name: "a"))
        XCTAssertEqual(tabIDs, [a.id])
        XCTAssertEqual(store.selectedID, a.id)
        XCTAssertTrue(store.selectedTab === a)

        let b = store.open(makeHost(name: "b"))
        XCTAssertEqual(tabIDs, [a.id, b.id])
        XCTAssertTrue(store.selectedTab === b)
    }

    func test_open_appendsAtEndEvenWhenFirstTabIsSelected() {
        let tabs = open("a", "b")
        store.select(tabs[0].id)
        let c = store.open(makeHost(name: "c"))
        XCTAssertEqual(tabIDs, [tabs[0].id, tabs[1].id, c.id])
        XCTAssertEqual(store.selectedID, c.id)
    }

    func test_open_sameHostTwice_createsIndependentTabs() async throws {
        let host = makeHost()
        let first = store.open(host)
        let second = store.open(host)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertFalse(first.terminalView === second.terminalView)

        let firstConnection = try await connect(first, factory)
        let secondConnection = try await connect(second, factory)
        XCTAssertFalse(firstConnection === secondConnection)
        XCTAssertEqual(firstConnection.host, host)
        XCTAssertEqual(secondConnection.host, host)
    }

    func test_open_manyTabs_keepsOrderAndUniqueTitles() {
        let host = makeHost()
        let opened = (0..<50).map { _ in store.open(host) }
        XCTAssertEqual(tabIDs, opened.map(\.id))
        XCTAssertEqual(store.tabs.map(\.title), ["web1"] + (2...50).map { "web1 (\($0))" })
        XCTAssertEqual(store.selectedID, opened.last?.id)
    }

    // MARK: - タブ名

    func test_title_numbersSameHost() {
        let host = makeHost(name: "本番サーバー🚀")
        let titles = (0..<3).map { _ in store.open(host).title }
        XCTAssertEqual(titles, ["本番サーバー🚀", "本番サーバー🚀 (2)", "本番サーバー🚀 (3)"])
    }

    func test_title_numbersEachHostSeparately() {
        let web = makeHost(name: "web1")
        let db = makeHost(name: "db", hostname: "192.0.2.2")
        let titles = [web, db, web, db].map { store.open($0).title }
        XCTAssertEqual(titles, ["web1", "db", "web1 (2)", "db (2)"])
    }

    func test_title_reusesSmallestUnusedNumber() {
        let host = makeHost()
        let tabs = (0..<4).map { _ in store.open(host) }
        store.close(tabs[2].id)
        store.close(tabs[1].id)
        XCTAssertEqual(store.open(host).title, "web1 (2)")
        XCTAssertEqual(store.open(host).title, "web1 (3)")
        XCTAssertEqual(store.open(host).title, "web1 (5)")
    }

    func test_title_reusesPlainNameWhenFirstTabIsClosed() {
        let host = makeHost()
        let tabs = (0..<2).map { _ in store.open(host) }
        store.close(tabs[0].id)
        XCTAssertEqual(tabs[1].title, "web1 (2)", "開いた後は変えない")
        XCTAssertEqual(store.open(host).title, "web1")
    }

    // MARK: - 選択

    func test_select_changesSelectionOnly() {
        let tabs = open("a", "b", "c")
        store.select(tabs[0].id)
        XCTAssertTrue(store.selectedTab === tabs[0])
        XCTAssertEqual(tabIDs, tabs.map(\.id))
    }

    func test_select_unknownOrClosedID_isIgnored() {
        let tabs = open("a", "b", "c")
        store.close(tabs[0].id)
        store.select(tabs[1].id)

        store.select(UUID())
        XCTAssertEqual(store.selectedID, tabs[1].id)
        store.select(tabs[0].id)
        XCTAssertEqual(store.selectedID, tabs[1].id)
    }

    func test_select_keepsConnectionsAndTerminalViews() async throws {
        let tabs = open("a", "b")
        let views = tabs.map(\.terminalView)
        let a = try await connect(tabs[0], factory)
        let b = try await connect(tabs[1], factory)

        store.select(tabs[0].id)
        store.select(tabs[1].id)
        store.select(tabs[0].id)

        XCTAssertEqual(tabs.map(\.status), [.connected, .connected])
        XCTAssertFalse(a.isDisconnected)
        XCTAssertFalse(b.isDisconnected)
        XCTAssertEqual(factory.callCount, 2)
        XCTAssertTrue(zip(tabs, views).allSatisfy { $0.terminalView === $1 })
    }

    // MARK: - 閉じる: 選択の移動

    func test_close_selectedMiddleTab_selectsRightNeighbor() {
        let tabs = open("a", "b", "c")
        store.select(tabs[1].id)
        store.close(tabs[1].id)
        XCTAssertEqual(tabIDs, [tabs[0].id, tabs[2].id])
        XCTAssertTrue(store.selectedTab === tabs[2])
    }

    func test_close_selectedFirstTab_selectsRightNeighbor() {
        let tabs = open("a", "b", "c")
        store.select(tabs[0].id)
        store.close(tabs[0].id)
        XCTAssertEqual(store.selectedID, tabs[1].id)
    }

    func test_close_selectedLastPositionTab_selectsLeftNeighbor() {
        let tabs = open("a", "b", "c")
        store.close(tabs[2].id)
        XCTAssertEqual(store.selectedID, tabs[1].id)
    }

    func test_close_unselectedTab_keepsSelection() {
        let tabs = open("a", "b", "c")
        store.select(tabs[1].id)
        store.close(tabs[0].id)
        XCTAssertEqual(store.selectedID, tabs[1].id)
        store.close(tabs[2].id)
        XCTAssertEqual(store.selectedID, tabs[1].id)
        XCTAssertEqual(tabIDs, [tabs[1].id])
    }

    func test_close_onlyTab_clearsSelectionAndCanOpenAgain() {
        let tab = store.open(makeHost())
        store.close(tab.id)
        XCTAssertTrue(store.tabs.isEmpty)
        XCTAssertNil(store.selectedID)
        XCTAssertNil(store.selectedTab)

        let reopened = store.open(makeHost())
        XCTAssertNotEqual(reopened.id, tab.id)
        XCTAssertEqual(store.selectedID, reopened.id)
    }

    // MARK: - 閉じる: 切断

    func test_close_disconnectsOnlyThatTab() async throws {
        let tabs = open("a", "b")
        let a = try await connect(tabs[0], factory)
        let b = try await connect(tabs[1], factory)

        store.close(tabs[0].id)
        await waitUntil("切断") { a.isDisconnected }
        XCTAssertFalse(b.isDisconnected)
        XCTAssertEqual(tabs[1].status, .connected)
    }

    func test_close_whileConnecting_disconnects() async throws {
        let tab = store.open(makeHost())
        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        let connection = try XCTUnwrap(factory.connections.first)
        XCTAssertEqual(tab.status, .connecting)

        store.close(tab.id)
        XCTAssertTrue(store.tabs.isEmpty)
        await waitUntil("切断") { connection.isDisconnected }
    }

    func test_close_idleTab_removesWithoutConnecting() {
        let tab = store.open(makeHost())
        store.close(tab.id)
        XCTAssertTrue(store.tabs.isEmpty)
        XCTAssertEqual(factory.callCount, 0)
    }

    func test_close_failedTab_removes() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        connection.emit(.failed("理由"))
        await waitUntil("失敗") { tab.status == .failed("理由") }
        store.close(tab.id)
        XCTAssertTrue(store.tabs.isEmpty)
    }

    func test_close_unknownOrAlreadyClosedID_isIgnored() async throws {
        let tabs = open("a", "b", "c")
        let b = try await connect(tabs[1], factory)
        store.select(tabs[1].id)
        store.close(tabs[0].id)

        store.close(UUID())
        store.close(tabs[0].id)
        XCTAssertEqual(tabIDs, [tabs[1].id, tabs[2].id])
        XCTAssertEqual(store.selectedID, tabs[1].id)
        XCTAssertFalse(b.isDisconnected)
    }

    func test_lateEventsAfterClose_areIgnored() async throws {
        let tabs = open("a", "b", "c")
        let connected = try await connect(tabs[0], factory)
        tabs[1].handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.count == 2 }
        let connecting = factory.connections[1]
        let other = try await connect(tabs[2], factory)

        store.close(tabs[0].id)
        store.close(tabs[1].id)
        let statuses = tabs.prefix(2).map(\.status)

        connecting.emit(.connected)
        for connection in [connected, connecting] {
            connection.emit(output: "STALE")
            connection.emit(.failed("遅れた失敗"))
        }
        await drainEvents(using: other, shownIn: tabs[2])

        XCTAssertEqual(tabs.prefix(2).map(\.status), statuses)
        XCTAssertFalse(tabs.contains { screenText($0).contains("STALE") })
        XCTAssertEqual(tabIDs, [tabs[2].id])
        XCTAssertEqual(tabs[2].status, .connected)
    }

    // MARK: - タブ間の独立

    func test_output_isShownOnlyInOwnTabEvenWhenUnselected() async throws {
        let tabs = open("a", "b")
        let a = try await connect(tabs[0], factory)
        let b = try await connect(tabs[1], factory)
        XCTAssertEqual(store.selectedID, tabs[1].id)

        // 非表示のタブへの出力も失わない
        a.emit(output: "from-a")
        b.emit(output: "from-b")
        await waitUntil("出力") {
            self.screenText(tabs[0]).contains("from-a") && self.screenText(tabs[1]).contains("from-b")
        }
        store.select(tabs[0].id)
        let selected = try XCTUnwrap(store.selectedTab)
        XCTAssertTrue(screenText(selected).contains("from-a"))
        XCTAssertFalse(screenText(selected).contains("from-b"))
        XCTAssertFalse(screenText(tabs[1]).contains("from-a"))
    }

    func test_input_goesOnlyToOwnConnection() async throws {
        let tabs = open("a", "b")
        let a = try await connect(tabs[0], factory)
        let b = try await connect(tabs[1], factory)

        // 選択中かどうかに関係なく、受け取ったタブの接続へ送る
        tabs[0].handleInput([0x61])
        store.select(tabs[0].id)
        tabs[1].handleInput([0x62])
        await waitUntil("書き込み") { !a.written.isEmpty && !b.written.isEmpty }
        XCTAssertEqual(a.written, [0x61])
        XCTAssertEqual(b.written, [0x62])
    }

    func test_failureOrClose_keepsTabAndDoesNotAffectOthers() async throws {
        let tabs = open("a", "b", "c")
        let a = try await connect(tabs[0], factory)
        let b = try await connect(tabs[1], factory)
        let c = try await connect(tabs[2], factory)

        a.emit(.failed("理由"))
        b.emit(.closed)
        await waitUntil("切断と失敗") { tabs[0].status == .failed("理由") && tabs[1].status == .closed }
        await drainEvents(using: c, shownIn: tabs[2])

        XCTAssertEqual(tabIDs, tabs.map(\.id))
        XCTAssertEqual(store.selectedID, tabs[2].id)
        XCTAssertEqual(tabs[2].status, .connected)
        XCTAssertFalse(c.isDisconnected)
    }

    func test_credentialFailure_doesNotAffectOtherTabs() async throws {
        let tabs = open("a", "b")
        let a = try await connect(tabs[0], factory)
        factory.shouldThrow = true
        tabs[1].handleSize(cols: 80, rows: 24)
        await waitUntil("失敗") { tabs[1].status == .failed("認証情報の読み込みに失敗しました") }
        XCTAssertEqual(tabs[0].status, .connected)
        XCTAssertFalse(a.isDisconnected)
    }

    // MARK: - 踏み台の経路の解決

    func test_sshSessionFactory_withoutJumpHost_createsConnection() throws {
        let host = makeHost()
        let makeConnection = TerminalTabStore.sshSessionFactory(hosts: { [host] })
        XCTAssertNoThrow(try makeConnection(host) { _ in })
    }

    /// 生成時ではなく、接続のたびにその時点のホスト一覧を使う
    func test_sshSessionFactory_resolvesRouteWithLatestHosts() throws {
        var bastion = makeHost(name: "bastion")
        var web = makeHost(name: "web")
        web.jumpHostID = bastion.id
        var hosts = [web]
        let makeConnection = TerminalTabStore.sshSessionFactory(hosts: { hosts })

        XCTAssertThrowsError(try makeConnection(web) { _ in }) {
            XCTAssertEqual($0 as? JumpHostError, .notFound(hostName: "web"))
        }
        hosts = [web, bastion]
        XCTAssertNoThrow(try makeConnection(web) { _ in })

        bastion.jumpHostID = web.id
        hosts = [web, bastion]
        XCTAssertThrowsError(try makeConnection(web) { _ in }) {
            XCTAssertEqual($0 as? JumpHostError, .cycle(hostName: "web"))
        }
    }

    /// 再接続でも、踏み台の最新の設定で経路を解決し直す
    func test_reconnect_resolvesRouteWithLatestHosts() async throws {
        var bastion = makeHost(name: "bastion")
        var web = makeHost(name: "web")
        web.jumpHostID = bastion.id
        bastion.jumpHostID = web.id
        var hosts = [web, bastion]
        let store = TerminalTabStore(makeConnection: TerminalTabStore.sshSessionFactory(hosts: { hosts }))
        let tab = store.open(web)
        tab.handleSize(cols: 80, rows: 24)
        let cycle = try XCTUnwrap(JumpHostError.cycle(hostName: "web").errorDescription)
        await waitUntil("循環による失敗") { tab.status == .failed(cycle) }

        bastion.jumpHostID = UUID()
        hosts = [web, bastion]
        tab.reconnect()
        let notFound = try XCTUnwrap(JumpHostError.notFound(hostName: "bastion").errorDescription)
        await waitUntil("参照先不明による失敗") { tab.status == .failed(notFound) }
    }

    // MARK: - 解放

    @MainActor
    private final class WeakTab {
        weak var tab: TerminalTab?
        weak var view: TerminalView?
        init(_ tab: TerminalTab) {
            self.tab = tab
            view = tab.terminalView
        }
        var isReleased: Bool { tab == nil && view == nil }
    }

    func test_closedConnectedTab_isReleased() async throws {
        let released = try await openConnectAndClose()
        await waitUntil("タブと端末の解放") { released.isReleased }
    }

    func test_closedIdleTab_isReleased() async {
        let released = openAndClose()
        await waitUntil("タブと端末の解放") { released.isReleased }
    }

    /// テスト本体に強参照を残さないよう、別の関数で操作する
    private func openConnectAndClose() async throws -> WeakTab {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        connection.emit(output: "hello")
        await waitUntil("出力") { self.screenText(tab).contains("hello") }
        store.close(tab.id)
        factory.forgetConnections()
        return WeakTab(tab)
    }

    private func openAndClose() -> WeakTab {
        let tab = store.open(makeHost())
        store.close(tab.id)
        return WeakTab(tab)
    }
}
