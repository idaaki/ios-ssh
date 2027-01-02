import SwiftTerm
import SwiftUI
import XCTest
@testable import SSHTerminal

/// タブ画面をウィンドウに表示して、切替時の引き継ぎを確かめる。偽の接続はTerminalTabTestsと共用。
@MainActor
final class TerminalTabsViewTests: XCTestCase {
    private var factory: FakeConnectionFactory!
    private var store: TerminalTabStore!
    private var hostStore: HostStore!
    private var groupStore: HostGroupStore!
    private var hostsURL: URL!
    private var window: UIWindow!

    override func setUp() async throws {
        try await super.setUp()
        factory = FakeConnectionFactory()
        store = factory.makeStore()
        hostsURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        hostStore = HostStore(fileURL: hostsURL)
        groupStore = HostGroupStore(fileURL: hostsURL.appendingPathExtension("groups"))
    }

    override func tearDown() async throws {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        UserDefaults.standard.removeObject(forKey: "terminalFontSize")
        try? FileManager.default.removeItem(at: hostsURL)
        store = nil
        hostStore = nil
        groupStore = nil
        factory = nil
        try await super.tearDown()
    }

    // MARK: - 準備

    private func showTabs(size: CGSize = CGSize(width: 390, height: 600)) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(
            rootView: NavigationStack { TerminalTabsView(tabStore: store, hostStore: hostStore, groupStore: groupStore) }
        )
        window.makeKeyAndVisible()
    }

    /// 名前ごとにタブを開き、画面に表示して接続を完了させる
    private func openShown(_ names: String...) async throws -> [(tab: TerminalTab, connection: FakeTerminalConnection)] {
        if window == nil { try showTabs() }
        var result: [(tab: TerminalTab, connection: FakeTerminalConnection)] = []
        for name in names {
            let count = factory.connections.count
            let tab = store.open(makeHost(name: name))
            await waitUntil("\(name)の接続の開始") { self.factory.connections.count > count }
            let connection = try XCTUnwrap(factory.connections.last)
            connection.emit(.connected)
            await waitUntil("\(name)の接続完了") { tab.status == .connected }
            result.append((tab, connection))
        }
        return result
    }

    private func select(_ tab: TerminalTab) async {
        store.select(tab.id)
        await waitUntil("\(tab.title)の表示") { tab.terminalView.window != nil }
    }

    private func lastSize(_ connection: FakeTerminalConnection) -> TerminalSize? {
        connection.resizes.last ?? connection.starts.last
    }

    /// 遅れて起きる更新がないことを確かめるために待つ
    private func settle() async {
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    // MARK: - 切替

    func test_showsOnlySelectedTerminalAndKeepsOutputWhileHidden() async throws {
        let tabs = try await openShown("a", "b")
        XCTAssertNil(tabs[0].tab.terminalView.window)
        XCTAssertNotNil(tabs[1].tab.terminalView.window)

        tabs[0].connection.emit(output: (1...200).map { "line\($0)\r\n" }.joined())
        await waitUntil("非表示中の出力") { self.screenText(tabs[0].tab).contains("line200") }
        await select(tabs[0].tab)
        XCTAssertNil(tabs[1].tab.terminalView.window)

        let view = tabs[0].tab.terminalView
        await waitUntil("最新行の表示") {
            view.contentOffset.y > 0 && abs(view.contentSize.height - view.bounds.maxY) < view.caretFrame.height
        }
        let shown = view.terminalContentSnapshot(region: .viewport)?.rows.map(\.text) ?? []
        XCTAssertTrue(shown.contains { $0.contains("line200") }, "\(shown)")
        XCTAssertEqual(factory.callCount, 2)
    }

    func test_switch_keepsTerminalModes() async throws {
        let tabs = try await openShown("a", "b")
        tabs[0].connection.emit(output: "\u{1b}[?1h")
        let mode = { tabs[0].tab.terminalView.terminalContentSnapshot(region: .viewport)?.inputState.applicationCursor }
        await waitUntil("カーソルキーのモード") { mode() == true }
        await select(tabs[0].tab)
        await select(tabs[1].tab)
        await select(tabs[0].tab)
        await settle()
        XCTAssertEqual(mode(), true, "切替だけで端末の状態を初期化しない")
    }

    // MARK: - キーボード

    func test_switch_movesKeyboardOnlyWhenShown() async throws {
        let tabs = try await openShown("a", "b")
        let a = tabs[0].tab.terminalView
        let b = tabs[1].tab.terminalView
        await select(tabs[0].tab)
        await settle()
        XCTAssertFalse(a.isFirstResponder)

        XCTAssertTrue(a.becomeFirstResponder())
        await select(tabs[1].tab)
        await settle()
        XCTAssertTrue(b.isFirstResponder)
        XCTAssertFalse(a.isFirstResponder)

        XCTAssertTrue(b.resignFirstResponder())
        await select(tabs[0].tab)
        await settle()
        XCTAssertFalse(a.isFirstResponder)
    }

    func test_closeSelectedTab_movesKeyboardToNextTab() async throws {
        let tabs = try await openShown("a", "b")
        XCTAssertTrue(tabs[1].tab.terminalView.becomeFirstResponder())
        store.close(tabs[1].tab.id)
        await waitUntil("キーボードの引き継ぎ") { tabs[0].tab.terminalView.isFirstResponder }
    }

    func test_openNewTabWhileKeyboardIsShown_movesKeyboardAndConnectsOnce() async throws {
        let a = try await openShown("a")[0]
        XCTAssertTrue(a.tab.terminalView.becomeFirstResponder())
        await settle()
        let b = try await openShown("b")[0]
        await waitUntil("キーボードの引き継ぎ") { b.tab.terminalView.isFirstResponder }
        await settle()
        XCTAssertNil(a.tab.terminalView.window)
        XCTAssertEqual(b.connection.starts.count, 1)
        XCTAssertEqual(b.connection.starts.first, lastSize(a.connection))
        XCTAssertEqual(b.connection.resizes, [], "途中のサイズで接続しない")
    }

    func test_switchWhileComposing_doesNotSendTextToOtherTab() async throws {
        let tabs = try await openShown("a", "b")
        let a = tabs[0].tab.terminalView
        let b = tabs[1].tab.terminalView
        await select(tabs[0].tab)
        XCTAssertTrue(a.becomeFirstResponder())
        (a as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))

        await select(tabs[1].tab)
        await settle()
        XCTAssertTrue(b.isFirstResponder)
        XCTAssertNil(a.markedTextRange)
        XCTAssertNil(b.markedTextRange)
        XCTAssertEqual(tabs[0].connection.written, Array("にほん".utf8))
        XCTAssertEqual(tabs[1].connection.written, [])

        b.insertText("x")
        await waitUntil("切替後の入力") { !tabs[1].connection.written.isEmpty }
        XCTAssertEqual(tabs[1].connection.written, Array("x".utf8))
        XCTAssertEqual(tabs[0].connection.written, Array("にほん".utf8))
    }

    // MARK: - サイズと設定

    /// 横向きでキーボードを表示すると、端末の領域がほぼ残らないことがある
    func test_openInTooSmallArea_connectsAndFollowsLater() async throws {
        try showTabs(size: CGSize(width: 480, height: 80))
        let tab = store.open(makeHost())
        await waitUntil("狭いままの接続の開始") { tab.status == .connecting }
        XCTAssertLessThan(tab.terminalView.superview?.bounds.height ?? .infinity, tab.terminalView.font.lineHeight, "前提")
        let connection = try XCTUnwrap(factory.connections.first)
        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }

        window.frame.size = CGSize(width: 390, height: 600)
        await waitUntil("広がった後のリサイズ") { !connection.resizes.isEmpty }
        XCTAssertEqual(factory.callCount, 1)
    }

    func test_switchAfterAreaChanged_followsSize() async throws {
        let tabs = try await openShown("a", "b")
        let before = try XCTUnwrap(lastSize(tabs[0].connection))
        window.frame.size = CGSize(width: 700, height: 350)
        await waitUntil("表示中のタブのリサイズ") { self.lastSize(tabs[1].connection) != before }
        await settle()
        XCTAssertEqual(lastSize(tabs[0].connection), before)

        await select(tabs[0].tab)
        await waitUntil("切替後のリサイズ") {
            self.lastSize(tabs[0].connection) == self.lastSize(tabs[1].connection)
        }
        XCTAssertEqual(tabs[0].connection.resizes.count, 1, "途中のサイズを送らない: \(tabs[0].connection.resizes)")
    }

    func test_fontSizeChange_isAppliedToHiddenTabOnSwitch() async throws {
        let tabs = try await openShown("a", "b")
        window.frame.size = CGSize(width: 700, height: 350)
        UserDefaults.standard.set(20.0, forKey: "terminalFontSize")
        await waitUntil("表示中のタブ") { tabs[1].tab.terminalView.font.pointSize == 20 }
        await settle()   // 比較対象の、表示中のタブのサイズが決まるまで待つ
        let expected = lastSize(tabs[1].connection)
        await select(tabs[0].tab)
        XCTAssertEqual(tabs[0].tab.terminalView.font.pointSize, 20)
        await waitUntil("切替後のリサイズ") {
            self.lastSize(tabs[0].connection) == expected
        }
        XCTAssertEqual(tabs[0].connection.resizes.count, 1, "途中のサイズを送らない: \(tabs[0].connection.resizes)")
    }

    // MARK: - 再接続

    func test_reconnect_resetsModesLeftByPreviousProgramAndKeepsContent() async throws {
        let (tab, connection) = try await openShown("a")[0]
        connection.emit(output: "shell$ vim")
        connection.emit(output: "\u{1b}[?1049h\u{1b}[?1h\u{1b}[?1003h\u{1b}[?1006h\u{1b}[?2004h\u{1b}[>1uEDITOR\u{1b}[3")
        connection.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }

        tab.reconnect()
        let state = try XCTUnwrap(tab.terminalView.terminalContentSnapshot(region: .viewport)?.inputState)
        XCTAssertFalse(state.isAlternateBuffer)
        XCTAssertFalse(state.applicationCursor)
        XCTAssertFalse(state.bracketedPasteMode)
        XCTAssertFalse(state.focusReportingEnabled)
        XCTAssertEqual(state.mouseMode, .off)
        XCTAssertTrue(state.keyboardEnhancementFlags.isEmpty)

        factory.connections[1].emit(output: "new$")
        await waitUntil("再接続後の出力") { self.screenText(tab).contains("new$") }
        XCTAssertTrue(screenText(tab).contains("shell$vim"))
        XCTAssertEqual(factory.connections[1].written, [], "状態を戻すだけで何も送らない")
    }

    /// ホストを削除すると、管理鍵以外の認証情報は残らない
    func test_reconnectHost_isNilWhenCredentialsWereDeletedWithHost() {
        let view = TerminalTabsView(tabStore: store, hostStore: hostStore, groupStore: groupStore)
        var password = makeHost(name: "password")
        var ownKey = makeHost(name: "ownKey")
        ownKey.authMethod = .privateKey
        var managedKey = ownKey
        managedKey.id = UUID()
        managedKey.keyID = UUID()
        let hosts = [password, ownKey, managedKey]
        hosts.forEach { hostStore.add($0) }
        let tabs = hosts.map { store.open($0) }

        password.hostname = "198.51.100.9"
        hostStore.update(password)
        XCTAssertEqual(tabs.map { view.reconnectHost(for: $0) }, [password, ownKey, managedKey], "編集後の設定を使う")

        hosts.forEach { hostStore.delete(id: $0.id) }
        XCTAssertEqual(tabs.map { view.reconnectHost(for: $0) }, [nil, nil, managedKey])
    }

    // MARK: - ショートカット

    /// 開いたままのタブでも編集後のものを使い、ホストの削除後は開いたときのものを使う
    func test_shortcuts_followEditsAndFallBackAfterDelete() {
        let view = TerminalTabsView(tabStore: store, hostStore: hostStore, groupStore: groupStore)
        var host = makeHost(name: "a")
        host.shortcuts = ["ls", "pwd"]
        var other = makeHost(name: "b")
        other.shortcuts = ["top"]
        [host, other].forEach { hostStore.add($0) }
        let tab = store.open(host)
        let otherTab = store.open(other)
        XCTAssertEqual(view.shortcuts(for: tab), ["ls", "pwd"])
        XCTAssertEqual(view.shortcuts(for: otherTab), ["top"])

        host.shortcuts = ["cd /home/sites/xxx", "ls"]
        hostStore.update(host)
        XCTAssertEqual(view.shortcuts(for: tab), ["cd /home/sites/xxx", "ls"])

        host.shortcuts = []
        hostStore.update(host)
        XCTAssertEqual(view.shortcuts(for: tab), [], "すべて消した場合は、開いたときのものに戻さない")

        hostStore.delete(id: host.id)
        XCTAssertEqual(view.shortcuts(for: tab), ["ls", "pwd"])
        XCTAssertEqual(view.shortcuts(for: otherTab), ["top"])
    }

    // MARK: - 解放

    func test_closedTabs_areReleasedAfterShown() async throws {
        weak var weakTab: TerminalTab?
        weak var weakView: TerminalView?
        func openAndClose() async throws {
            let tabs = try await openShown("a", "b")
            weakTab = tabs[1].tab
            weakView = tabs[1].tab.terminalView
            XCTAssertTrue(tabs[1].tab.terminalView.becomeFirstResponder())
            store.close(tabs[1].tab.id)
            factory.forgetConnections()
        }
        try await openAndClose()
        await waitUntil("タブと端末の解放") { weakTab == nil && weakView == nil }
    }
}
