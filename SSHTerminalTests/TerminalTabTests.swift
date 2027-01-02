import SwiftTerm
import XCTest
@testable import SSHTerminal

// MARK: - 偽の接続 (TerminalTabStoreTestsと共用)

struct TerminalSize: Equatable {
    let cols: Int
    let rows: Int
}

/// 呼び出しを記録し、任意のタイミングでイベントを発生させられる接続
final class FakeTerminalConnection: TerminalConnection, @unchecked Sendable {
    let host: Host
    private let onEvent: @Sendable (SSHSession.Event) -> Void
    private let lock = NSLock()
    private var _starts: [TerminalSize] = []
    private var _resizes: [TerminalSize] = []
    private var _written: [UInt8] = []
    private var _disconnectCount = 0

    init(host: Host, onEvent: @escaping @Sendable (SSHSession.Event) -> Void) {
        self.host = host
        self.onEvent = onEvent
    }

    var starts: [TerminalSize] { lock.withLock { _starts } }
    var resizes: [TerminalSize] { lock.withLock { _resizes } }
    var written: [UInt8] { lock.withLock { _written } }
    var isDisconnected: Bool { lock.withLock { _disconnectCount > 0 } }

    func start(cols: Int, rows: Int) { lock.withLock { _starts.append(TerminalSize(cols: cols, rows: rows)) } }
    func write(_ bytes: [UInt8]) { lock.withLock { _written.append(contentsOf: bytes) } }
    func resize(cols: Int, rows: Int) { lock.withLock { _resizes.append(TerminalSize(cols: cols, rows: rows)) } }
    func disconnect() { lock.withLock { _disconnectCount += 1 } }

    func emit(_ event: SSHSession.Event) { onEvent(event) }
    func emit(output text: String) { onEvent(.output(Array(text.utf8))) }
}

@MainActor
final class FakeConnectionFactory {
    struct CredentialError: LocalizedError {
        var errorDescription: String? { "内部エラーの詳細" }
    }

    private(set) var connections: [FakeTerminalConnection] = []
    private(set) var callCount = 0
    var shouldThrow = false

    func make(
        host: Host, onEvent: @escaping @Sendable (SSHSession.Event) -> Void
    ) throws -> TerminalConnection {
        callCount += 1
        if shouldThrow { throw CredentialError() }
        let connection = FakeTerminalConnection(host: host, onEvent: onEvent)
        connections.append(connection)
        return connection
    }

    func makeStore() -> TerminalTabStore {
        TerminalTabStore(makeConnection: { try self.make(host: $0, onEvent: $1) })
    }

    /// 偽の接続側からの参照を手放す (解放の確認用)
    func forgetConnections() { connections = [] }
}

@MainActor
extension XCTestCase {
    func makeHost(name: String = "web1", hostname: String = "192.0.2.1") -> Host {
        Host(name: name, hostname: hostname, username: "user", authMethod: .password)
    }

    /// イベントは非同期に反映されうるため、条件が成立するまで待つ
    func waitUntil(
        _ message: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("時間切れ: \(message)", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// 端末の内容 (スクロールバックを含む)。折り返しと空白は取り除く
    func screenText(_ tab: TerminalTab) -> String {
        String(decoding: tab.terminalView.getBufferAsData(), as: UTF8.self)
            .filter { !$0.isWhitespace && $0 != "\0" }
    }

    /// タブをサイズ確定から接続完了まで進め、その接続を返す
    func connect(
        _ tab: TerminalTab, _ factory: FakeConnectionFactory, cols: Int = 80, rows: Int = 24,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws -> FakeTerminalConnection {
        let count = factory.connections.count
        tab.handleSize(cols: cols, rows: rows)
        await waitUntil("接続の開始", file: file, line: line) {
            factory.connections.count > count && factory.connections.last?.starts.isEmpty == false
        }
        let connection = try XCTUnwrap(factory.connections.last, file: file, line: line)
        connection.emit(.connected)
        await waitUntil("接続完了", file: file, line: line) { tab.status == .connected }
        return connection
    }

    /// 先に発生したイベントが処理されるまで待つ。別の接続の出力を2往復させ、その間に処理が進むことを利用する
    func drainEvents(
        using connection: FakeTerminalConnection, shownIn tab: TerminalTab,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        for _ in 0..<2 {
            let marker = "<" + UUID().uuidString + ">"
            connection.emit(output: marker)
            await waitUntil("目印の出力", file: file, line: line) { screenText(tab).contains(marker) }
        }
    }
}

// MARK: - テスト

@MainActor
final class TerminalTabTests: XCTestCase {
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

    /// 切断済みのタブと、その古い接続を用意する
    private func makeClosedTab(
        cols: Int = 80, rows: Int = 24
    ) async throws -> (TerminalTab, FakeTerminalConnection) {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory, cols: cols, rows: rows)
        connection.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }
        return (tab, connection)
    }

    // MARK: 接続の開始とサイズ

    func test_open_isIdleAndDoesNotConnectUntilSizeIsKnown() {
        let host = makeHost()
        let tab = store.open(host)

        XCTAssertEqual(tab.status, .idle)
        XCTAssertEqual(tab.host, host)
        XCTAssertEqual(factory.callCount, 0)
    }

    func test_terminalView_isIMETerminalView() {
        XCTAssertTrue(store.open(makeHost()).terminalView is IMETerminalView)
    }

    func test_firstSize_startsConnectionWithHostAndSize() async throws {
        let host = makeHost()
        let tab = store.open(host)
        tab.handleSize(cols: 80, rows: 24)

        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        let connection = try XCTUnwrap(factory.connections.first)
        XCTAssertEqual(connection.host, host)
        XCTAssertEqual(connection.starts, [TerminalSize(cols: 80, rows: 24)])
        XCTAssertEqual(tab.status, .connecting)
    }

    func test_laterSize_resizesWithoutNewConnection() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.handleSize(cols: 100, rows: 30)

        await waitUntil("リサイズ") { connection.resizes.last == TerminalSize(cols: 100, rows: 30) }
        XCTAssertEqual(factory.callCount, 1)
        XCTAssertEqual(connection.starts.count, 1)
    }

    func test_sizeChangedWhileConnecting_reachesConnection() async throws {
        let tab = store.open(makeHost())
        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        let connection = try XCTUnwrap(factory.connections.first)
        tab.handleSize(cols: 100, rows: 30)
        connection.emit(.connected)

        await waitUntil("リサイズ") { connection.resizes.last == TerminalSize(cols: 100, rows: 30) }
        XCTAssertEqual(factory.callCount, 1)
    }

    func test_nonPositiveSize_doesNotStartConnection() async throws {
        let tab = store.open(makeHost())
        for (cols, rows) in [(0, 24), (80, 0), (0, 0), (-1, 24), (80, -1)] {
            tab.handleSize(cols: cols, rows: rows)
        }
        XCTAssertEqual(tab.status, .idle)
        XCTAssertEqual(factory.callCount, 0)

        // 無視した後でも、正しいサイズが来れば接続できる
        let connection = try await connect(tab, factory)
        XCTAssertEqual(connection.starts, [TerminalSize(cols: 80, rows: 24)])
    }

    func test_nonPositiveSize_isNotSentAsResize() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        for (cols, rows) in [(0, 24), (80, 0), (0, 0), (-1, 24), (80, -1)] {
            tab.handleSize(cols: cols, rows: rows)
        }
        tab.handleSize(cols: 100, rows: 30)

        await waitUntil("リサイズ") { connection.resizes.last == TerminalSize(cols: 100, rows: 30) }
        XCTAssertTrue(connection.resizes.allSatisfy { $0.cols > 0 && $0.rows > 0 }, "\(connection.resizes)")
    }

    // MARK: イベントの反映

    func test_failedEvent_setsStatusWithMessage() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        connection.emit(.failed("接続が拒否されました"))
        await waitUntil("失敗") { tab.status == .failed("接続が拒否されました") }
    }

    func test_failedWhileConnecting_setsStatusWithMessage() async throws {
        let tab = store.open(makeHost())
        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        factory.connections.first?.emit(.failed("タイムアウト"))
        await waitUntil("失敗") { tab.status == .failed("タイムアウト") }
    }

    func test_closedAfterFailed_keepsFailureReason() async throws {
        let tab = store.open(makeHost())
        let other = store.open(makeHost(name: "db"))
        let connection = try await connect(tab, factory)
        let otherConnection = try await connect(other, factory)
        connection.emit(.failed("理由"))
        connection.emit(.closed)

        await waitUntil("失敗") { tab.status == .failed("理由") }
        await drainEvents(using: otherConnection, shownIn: other)
        XCTAssertEqual(tab.status, .failed("理由"))
    }

    func test_output_isShownInOrder() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        let chunks = (0..<300).map { String(format: "%04d,", $0) }
        chunks.forEach { connection.emit(output: $0) }

        await waitUntil("最後の出力") { self.screenText(tab).contains(chunks[299]) }
        XCTAssertTrue(screenText(tab).contains(chunks.joined()))
    }

    /// 実際の接続はメインスレッド以外からイベントを送る
    func test_outputFromBackgroundThread_isShownInOrder() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        let chunks = (0..<300).map { String(format: "%04d,", $0) }
        DispatchQueue.global().async {
            chunks.forEach { connection.emit(output: $0) }
        }

        await waitUntil("最後の出力") { self.screenText(tab).contains(chunks[299]) }
        XCTAssertTrue(screenText(tab).contains(chunks.joined()))
    }

    func test_outputImmediatelyBeforeClosed_isNotLost() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        connection.emit(output: "logout")
        connection.emit(.closed)

        await waitUntil("切断") { tab.status == .closed }
        await waitUntil("最後の出力") { self.screenText(tab).contains("logout") }
    }

    func test_multibyteCharacterSplitAcrossOutputs_isShown() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        for byte in Array("日本語".utf8) { connection.emit(.output([byte])) }
        await waitUntil("日本語の出力") { self.screenText(tab).contains("日本語") }
    }

    // MARK: 入力

    func test_input_isWrittenInOrder() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.handleInput(Array("ls ".utf8))
        tab.handleInput(Array("日本語".utf8))
        tab.handleInput([0x0D])

        let expected = Array("ls 日本語\r".utf8)
        await waitUntil("書き込み") { connection.written.count >= expected.count }
        XCTAssertEqual(connection.written, expected)
    }

    // MARK: herdrの起動

    func test_launchHerdr_sendsCommandAndEnter() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.launchHerdr()
        XCTAssertEqual(connection.written, Array("herdr\r".utf8))
    }

    func test_launchHerdrWhileConnecting_sendsNothing() async throws {
        let tab = store.open(makeHost())
        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        let connection = try XCTUnwrap(factory.connections.first)
        XCTAssertEqual(tab.status, .connecting)
        tab.launchHerdr()

        // 接続完了後に遅れて送られることもない
        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        XCTAssertTrue(connection.written.isEmpty)
    }

    func test_launchHerdrAfterClosed_sendsNothing() async throws {
        let (tab, connection) = try await makeClosedTab()
        tab.launchHerdr()
        XCTAssertTrue(connection.written.isEmpty)
    }

    /// 特殊キーバーのCtrlがオンでも、制御文字に変わらない
    func test_launchHerdrWithControlModifier_sendsCommandUnchanged() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.terminalView.controlModifier = true
        tab.launchHerdr()
        XCTAssertEqual(connection.written, Array("herdr\r".utf8))
    }

    // MARK: ショートカットの実行

    /// 前後の空白も含め、登録したとおりに送る
    func test_runShortcut_sendsTextAndEnter() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.runShortcut("cd /home/sites/xxx")
        XCTAssertEqual(connection.written, Array("cd /home/sites/xxx\r".utf8))

        tab.runShortcut(" echo \"日本語\" --all ")
        XCTAssertEqual(connection.written, Array("cd /home/sites/xxx\r echo \"日本語\" --all \r".utf8))
    }

    func test_runShortcutBeforeConnected_sendsNothing() async throws {
        let tab = store.open(makeHost())
        XCTAssertEqual(tab.status, .idle)
        tab.runShortcut("ls")
        XCTAssertEqual(factory.callCount, 0)

        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        let connection = try XCTUnwrap(factory.connections.first)
        XCTAssertEqual(tab.status, .connecting)
        tab.runShortcut("ls")

        // 接続完了後に遅れて送られることもない
        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        await drainEvents(using: connection, shownIn: tab)
        XCTAssertTrue(connection.written.isEmpty)
    }

    func test_runShortcutAfterClosed_sendsNothingEvenAfterReconnect() async throws {
        let (tab, old) = try await makeClosedTab()
        tab.runShortcut("ls")

        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 }
        let new = factory.connections[1]
        new.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        await drainEvents(using: new, shownIn: tab)
        XCTAssertTrue(old.written.isEmpty)
        XCTAssertTrue(new.written.isEmpty)
    }

    /// 特殊キーバーのCtrl/Altがオンでも、制御文字やESC付きに変わらない
    func test_runShortcutWithModifiers_sendsTextUnchanged() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.terminalView.controlModifier = true
        tab.runShortcut("c")
        XCTAssertEqual(connection.written, Array("c\r".utf8))

        tab.terminalView.controlModifier = false
        tab.terminalView.metaModifier = true
        tab.runShortcut("b")
        XCTAssertEqual(connection.written, Array("c\rb\r".utf8))
    }

    // MARK: 認証情報の読み込み失敗

    func test_factoryThrows_setsFixedFailureMessage() async {
        factory.shouldThrow = true
        let tab = store.open(makeHost())
        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("失敗") { tab.status == .failed("認証情報の読み込みに失敗しました") }
    }

    func test_reconnectAfterFactoryThrows_connects() async throws {
        factory.shouldThrow = true
        let tab = store.open(makeHost())
        tab.handleSize(cols: 90, rows: 20)
        await waitUntil("失敗") { tab.status == .failed("認証情報の読み込みに失敗しました") }

        factory.shouldThrow = false
        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.first?.starts.isEmpty == false }
        XCTAssertEqual(factory.connections.first?.starts, [TerminalSize(cols: 90, rows: 20)])
        XCTAssertEqual(tab.status, .connecting)
    }

    func test_reconnect_factoryThrows_setsFixedFailureMessage() async throws {
        let (tab, _) = try await makeClosedTab()
        factory.shouldThrow = true
        tab.reconnect()
        await waitUntil("失敗") { tab.status == .failed("認証情報の読み込みに失敗しました") }
    }

    // MARK: 踏み台の経路の失敗

    func test_factoryThrowsJumpHostError_showsItsDescription() async throws {
        for error in [JumpHostError.notFound(hostName: "本番web"), .cycle(hostName: "本番web")] {
            let store = TerminalTabStore(makeConnection: { _, _ in throw error })
            let tab = store.open(makeHost())
            tab.handleSize(cols: 80, rows: 24)
            let message = try XCTUnwrap(error.errorDescription)
            await waitUntil("失敗") { tab.status == .failed(message) }
        }
    }

    // MARK: 再接続

    func test_reconnectAfterClosed_startsNewConnectionWithLastSize() async throws {
        let tab = store.open(makeHost())
        let old = try await connect(tab, factory)
        tab.handleSize(cols: 100, rows: 30)
        tab.handleSize(cols: 0, rows: 0)
        old.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }

        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 && !self.factory.connections[1].starts.isEmpty }
        let new = factory.connections[1]
        XCTAssertEqual(new.starts, [TerminalSize(cols: 100, rows: 30)])
        XCTAssertEqual(old.starts.count, 1)
        XCTAssertEqual(tab.status, .connecting)

        new.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
    }

    func test_reconnectAfterFailed_startsNewConnection() async throws {
        let tab = store.open(makeHost())
        let old = try await connect(tab, factory)
        old.emit(.failed("理由"))
        await waitUntil("失敗") { tab.status == .failed("理由") }

        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 && !self.factory.connections[1].starts.isEmpty }
        XCTAssertEqual(tab.status, .connecting)
    }

    func test_sizeChangedWhileClosed_isUsedOnReconnectWithoutConnectingByItself() async throws {
        let (tab, _) = try await makeClosedTab()
        tab.handleSize(cols: 120, rows: 40)
        XCTAssertEqual(tab.status, .closed)
        XCTAssertEqual(factory.callCount, 1)

        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 && !self.factory.connections[1].starts.isEmpty }
        XCTAssertEqual(factory.connections[1].starts, [TerminalSize(cols: 120, rows: 40)])
    }

    func test_reconnectWithEditedHost_usesNewHostAndKeepsTitleAndID() async throws {
        let (tab, _) = try await makeClosedTab()
        let id = tab.id
        var edited = tab.host
        edited.name = "renamed"
        edited.hostname = "198.51.100.9"
        edited.port = 2222

        tab.reconnect(host: edited)
        await waitUntil("再接続") { self.factory.connections.count == 2 }
        XCTAssertEqual(factory.connections[1].host, edited)
        XCTAssertEqual(tab.host, edited)
        XCTAssertEqual(tab.title, "web1")
        XCTAssertEqual(tab.id, id)
    }

    func test_reconnectWithoutHost_usesCurrentHost() async throws {
        let (tab, _) = try await makeClosedTab()
        var edited = tab.host
        edited.hostname = "198.51.100.9"
        tab.reconnect(host: edited)
        await waitUntil("再接続") { self.factory.connections.count == 2 }
        factory.connections[1].emit(.closed)
        await waitUntil("切断") { tab.status == .closed }

        tab.reconnect()
        await waitUntil("2回目の再接続") { self.factory.connections.count == 3 }
        XCTAssertEqual(factory.connections[2].host, edited)
    }

    func test_reconnect_isIgnoredUnlessClosedOrFailed() async throws {
        let tab = store.open(makeHost())
        tab.reconnect()
        XCTAssertEqual(tab.status, .idle)
        XCTAssertEqual(factory.callCount, 0)

        tab.handleSize(cols: 80, rows: 24)
        await waitUntil("接続の開始") { self.factory.connections.first?.starts.isEmpty == false }
        tab.reconnect()
        XCTAssertEqual(tab.status, .connecting)
        XCTAssertEqual(factory.callCount, 1)

        let connection = try XCTUnwrap(factory.connections.first)
        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        tab.reconnect()
        XCTAssertEqual(tab.status, .connected)
        XCTAssertEqual(factory.callCount, 1)
        XCTAssertFalse(connection.isDisconnected)
    }

    func test_reconnectTwiceInARow_startsOnlyOneConnection() async throws {
        let (tab, _) = try await makeClosedTab()
        tab.reconnect()
        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count >= 2 }
        XCTAssertEqual(factory.callCount, 2)
    }

    func test_reconnect_keepsTerminalViewAndContent() async throws {
        let tab = store.open(makeHost())
        let view = tab.terminalView
        let old = try await connect(tab, factory)
        old.emit(output: "before")
        old.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }

        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 }
        factory.connections[1].emit(.connected)
        factory.connections[1].emit(output: "after")
        await waitUntil("再接続後の出力") { self.screenText(tab).contains("after") }

        XCTAssertTrue(screenText(tab).contains("before"))
        XCTAssertTrue(tab.terminalView === view)
    }

    func test_inputAndSizeAfterReconnect_goToNewConnectionOnly() async throws {
        let (tab, old) = try await makeClosedTab()
        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 }
        let new = factory.connections[1]
        new.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        let oldResizes = old.resizes

        tab.handleInput([0x61])
        tab.handleSize(cols: 100, rows: 30)
        await waitUntil("新しい接続への送信") {
            new.written == [0x61] && new.resizes.last == TerminalSize(cols: 100, rows: 30)
        }
        XCTAssertTrue(old.written.isEmpty)
        XCTAssertEqual(old.resizes, oldResizes)
    }

    func test_lateEventsFromOldConnection_areIgnoredAfterReconnect() async throws {
        let (tab, old) = try await makeClosedTab()
        tab.reconnect()
        await waitUntil("再接続") { self.factory.connections.count == 2 }
        let new = factory.connections[1]

        // 新しい接続が接続中の間に届く場合
        old.emit(.connected)
        await drainEvents(using: new, shownIn: tab)
        XCTAssertEqual(tab.status, .connecting)

        // 新しい接続が完了した後に届く場合
        new.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        old.emit(output: "STALE")
        old.emit(.failed("古い失敗"))
        old.emit(.closed)
        await drainEvents(using: new, shownIn: tab)
        XCTAssertEqual(tab.status, .connected)
        XCTAssertFalse(screenText(tab).contains("STALE"))
    }

    // MARK: 切断

    func test_disconnect_disconnectsConnection() async throws {
        let tab = store.open(makeHost())
        let connection = try await connect(tab, factory)
        tab.disconnect()
        await waitUntil("切断") { connection.isDisconnected }
    }

    func test_disconnectWhileIdle_doesNotCreateConnection() {
        let tab = store.open(makeHost())
        tab.disconnect()
        XCTAssertEqual(factory.callCount, 0)
    }

    // MARK: SSHSession

    func test_sshSession_conformsToTerminalConnection() {
        let session: Any = SSHSession(host: makeHost(), password: nil, keyPEM: nil) { _ in }
        XCTAssertTrue(session is TerminalConnection)
    }
}
