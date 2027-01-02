import Network
import XCTest
@testable import SSHTerminal

/// DockerのローカルSSHサーバ (127.0.0.1:2222) 起動時のみ実行される統合テスト。
/// サーバ定義: .superpowers/sdd/2026-10-25-ios-ssh-client/testserver/ (git管理外)
final class SSHSessionIntegrationTests: XCTestCase {
    private static let testHost = "127.0.0.1"
    private static let testPort = 2222
    private static let testUser = "testuser"
    private static let testPassword = "testpass"

    private func serverReachable() -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var ok = false }
        let box = Box()
        let conn = NWConnection(host: NWEndpoint.Host(Self.testHost), port: NWEndpoint.Port(integerLiteral: UInt16(Self.testPort)), using: .tcp)
        conn.stateUpdateHandler = { state in
            if case .ready = state { box.ok = true; semaphore.signal() }
            if case .failed = state { semaphore.signal() }
        }
        conn.start(queue: .global())
        _ = semaphore.wait(timeout: .now() + 2)
        conn.cancel()
        return box.ok
    }

    func test_passwordAuth_receivesShellOutput() async throws {
        try XCTSkipUnless(serverReachable(), "Docker SSHサーバ未起動のためスキップ")

        let host = Host(name: "test", hostname: Self.testHost, port: Self.testPort,
                        username: Self.testUser, authMethod: .password)

        final class Events: @unchecked Sendable {
            private let lock = NSLock()
            private var _events: [SSHSession.Event] = []
            var events: [SSHSession.Event] { lock.lock(); defer { lock.unlock() }; return _events }
            func add(_ e: SSHSession.Event) { lock.lock(); _events.append(e); lock.unlock() }
        }
        let collected = Events()
        let session = SSHSession(host: host, password: Self.testPassword, keyPEM: nil) { event in
            collected.add(event)
        }
        session.start(cols: 80, rows: 24)

        // 接続と出力を最大15秒待つ
        var connected = false
        var outputText = ""
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            for event in collected.events {
                switch event {
                case .connected: connected = true
                case .output(let bytes): outputText += String(decoding: bytes, as: UTF8.self)
                case .closed, .failed: break
                }
            }
            if connected && !outputText.isEmpty { break }
            try await Task.sleep(nanoseconds: 200_000_000)
        }

        XCTAssertTrue(connected, "SSH接続が確立されなかった。イベント: \(collected.events)")
        session.write(Array("echo INTEGRATION_OK\n".utf8))

        let writeDeadline = Date().addingTimeInterval(10)
        while Date() < writeDeadline && !outputText.contains("INTEGRATION_OK") {
            for event in collected.events {
                if case .output(let bytes) = event { outputText += String(decoding: bytes, as: UTF8.self) }
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        session.disconnect()
        XCTAssertTrue(outputText.contains("INTEGRATION_OK"), "シェル出力が受信できなかった: \(outputText.suffix(500))")
    }

    func test_keyAuth_connects() async throws {
        try XCTSkipUnless(serverReachable(), "Docker SSHサーバ未起動のためスキップ")
        let keyPath = "/Users/kamo/works/ai/ios-ssh/.superpowers/sdd/2026-10-25-ios-ssh-client/testserver/testkey"
        guard let keyPEM = try? String(contentsOfFile: keyPath) else {
            throw XCTSkip("テスト鍵なしのためスキップ")
        }

        let host = Host(name: "test", hostname: Self.testHost, port: Self.testPort,
                        username: Self.testUser, authMethod: .privateKey)

        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            private var _connected = false
            private var _failure: String?
            var connected: Bool { lock.lock(); defer { lock.unlock() }; return _connected }
            var failure: String? { lock.lock(); defer { lock.unlock() }; return _failure }
            func setConnected() { lock.lock(); _connected = true; lock.unlock() }
            func setFailure(_ s: String) { lock.lock(); _failure = s; lock.unlock() }
        }
        let box = Box()
        let session = SSHSession(host: host, password: nil, keyPEM: keyPEM) { event in
            switch event {
            case .connected: box.setConnected()
            case .failed(let message): box.setFailure(message)
            default: break
            }
        }
        session.start(cols: 80, rows: 24)

        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline && !box.connected && box.failure == nil {
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        session.disconnect()
        XCTAssertTrue(box.connected, "鍵認証で接続できなかった。failure: \(box.failure ?? "なし")")
    }

    func test_rsaKeyAuth_connects() async throws {
        try XCTSkipUnless(serverReachable(), "Docker SSHサーバ未起動のためスキップ")
        let keyPath = "/Users/kamo/works/ai/ios-ssh/.superpowers/sdd/2026-10-25-ios-ssh-client/testserver/testkey_rsa"
        guard let keyPEM = try? String(contentsOfFile: keyPath) else {
            throw XCTSkip("テストRSA鍵なしのためスキップ")
        }

        let host = Host(name: "test", hostname: Self.testHost, port: Self.testPort,
                        username: Self.testUser, authMethod: .privateKey)

        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            private var _connected = false
            private var _failure: String?
            var connected: Bool { lock.lock(); defer { lock.unlock() }; return _connected }
            var failure: String? { lock.lock(); defer { lock.unlock() }; return _failure }
            func setConnected() { lock.lock(); _connected = true; lock.unlock() }
            func setFailure(_ s: String) { lock.lock(); _failure = s; lock.unlock() }
        }
        let box = Box()
        let session = SSHSession(host: host, password: nil, keyPEM: keyPEM) { event in
            switch event {
            case .connected: box.setConnected()
            case .failed(let message): box.setFailure(message)
            default: break
            }
        }
        session.start(cols: 80, rows: 24)

        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline && !box.connected && box.failure == nil {
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        session.disconnect()
        XCTAssertTrue(box.connected, "RSA鍵認証で接続できなかった。failure: \(box.failure ?? "なし")")
    }
}

/// 踏み台経由の統合テスト。TCP転送を許可したSSHサーバ (127.0.0.1:2223) の起動時のみ実行される。
/// 踏み台から見た127.0.0.1:22は、このサーバ自身を指す。
@MainActor
final class SSHSessionJumpIntegrationTests: XCTestCase {
    private static let serverPort = 2223
    private static let user = "testuser"
    private nonisolated static let password = "testpass"

    override func setUp() async throws {
        try await super.setUp()
        let conn = NWConnection(
            host: "127.0.0.1", port: NWEndpoint.Port(integerLiteral: UInt16(Self.serverPort)), using: .tcp
        )
        conn.start(queue: .global())
        defer { conn.cancel() }
        let deadline = Date(timeIntervalSinceNow: 2)
        while conn.state != .ready && Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        try XCTSkipUnless(conn.state == .ready, "踏み台用のDocker SSHサーバ未起動のためスキップ")
    }

    // MARK: - 補助

    /// 踏み台への接続を中継し、全ホップの土台になるTCP接続が閉じられたかを調べる
    private func startRelay() async throws -> (LocalTCPServer, port: Int) {
        let relay = try LocalTCPServer(.relay(to: UInt16(Self.serverPort)))
        addTeardownBlock { relay.stop() }
        return (relay, try await relay.start())
    }

    private func host(_ name: String, hostname: String = "127.0.0.1", port: Int) -> Host {
        Host(name: name, hostname: hostname, port: port, username: Self.user, authMethod: .password)
    }

    private func hop(_ name: String, port: Int, password: String = password) -> SSHHop {
        SSHHop(host: host(name, port: port), password: password, keyPEM: nil)
    }

    private func start(
        jumps: [SSHHop], host: Host, password: String? = password
    ) -> (SSHSession, SessionEvents) {
        let events = SessionEvents()
        let session = SSHSession(jumps: jumps, host: host, password: password, keyPEM: nil) { events.add($0) }
        addTeardownBlock { session.disconnect() }
        session.start(cols: 80, rows: 24)
        return (session, events)
    }

    private func waitForShell(
        _ events: SessionEvents, file: StaticString = #filePath, line: UInt = #line
    ) async {
        await waitUntil("シェルの出力", timeout: 30, file: file, line: line) {
            (events.connected && !events.output.isEmpty) || events.failure != nil
        }
        XCTAssertNil(events.failure, file: file, line: line)
        XCTAssertTrue(events.connected, file: file, line: line)
    }

    /// 接続元がサーバ自身であること (= 踏み台を通ったこと) を確かめる
    private func assertConnectedThroughServer(
        _ session: SSHSession, _ events: SessionEvents, file: StaticString = #filePath, line: UInt = #line
    ) async {
        session.write(Array("echo \"FROM=${SSH_CONNECTION%% *}\"\n".utf8))
        await waitUntil("接続元の出力", timeout: 10, file: file, line: line) {
            events.output.contains("FROM=127.0.0.1") || events.output.contains("FROM=::1")
        }
    }

    private func waitForFailure(
        _ events: SessionEvents, prefix: String, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        await waitUntil("失敗", timeout: 30, file: file, line: line) { events.failure != nil }
        let message = try XCTUnwrap(events.failure, file: file, line: line)
        XCTAssertTrue(message.hasPrefix(prefix), message, file: file, line: line)
        XCTAssertGreaterThan(message.count, prefix.count, "理由がない: \(message)", file: file, line: line)
        XCTAssertFalse(events.connected, file: file, line: line)
    }

    // MARK: - 正常系

    func test_singleJump_runsShellAndDisconnectClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(jumps: [hop("踏み台", port: port)], host: host("web", port: 22))
        await waitForShell(events)
        await assertConnectedThroughServer(session, events)
        XCTAssertEqual(relay.closedByClientCount, 0)

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(relay.acceptedCount, 1)
    }

    /// 2段目の127.0.0.1:22は1段目からしか届かないため、順序が逆ならつながらない
    func test_twoJumps_runsShellAndDisconnectClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(
            jumps: [hop("1段目", port: port), hop("2段目", port: 22)], host: host("web", port: 22)
        )
        await waitForShell(events)
        await assertConnectedThroughServer(session, events)

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(relay.acceptedCount, 1)
    }

    /// 各ホップで、そのホストに登録済みの認証情報を使う
    func test_sshSessionFactory_usesCredentialsOfEachHost() async throws {
        let bastion = host("bastion", port: Self.serverPort)
        var web = host("web", port: 22)
        web.jumpHostID = bastion.id
        let ids = [bastion.id, web.id]
        addTeardownBlock { ids.forEach { try? KeychainStore.delete(account: $0.uuidString) } }
        let hosts = [bastion, web]
        let makeConnection = TerminalTabStore.sshSessionFactory(hosts: { hosts })

        try KeychainStore.savePassword(Self.password, for: bastion.id)
        try KeychainStore.savePassword("wrong", for: web.id)
        let rejected = SessionEvents()
        let first = try makeConnection(web) { rejected.add($0) }
        first.start(cols: 80, rows: 24)
        try await waitForFailure(rejected, prefix: "接続先「web」への接続に失敗しました: ")
        first.disconnect()

        try KeychainStore.savePassword(Self.password, for: web.id)
        let accepted = SessionEvents()
        let second = try makeConnection(web) { accepted.add($0) }
        second.start(cols: 80, rows: 24)
        await waitForShell(accepted)
        second.disconnect()
    }

    func test_shellExit_closesOnceAndClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(jumps: [hop("踏み台", port: port)], host: host("web", port: 22))
        await waitForShell(events)
        session.write(Array("exit\n".utf8))
        await waitUntil("シェルの終了", timeout: 10) { events.endCount > 0 }

        // タブは終了を受け取るとdisconnectを呼ぶ
        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(events.closedCount, 1)
        XCTAssertEqual(events.endCount, 1)
    }

    /// 接続先のsshdが、SSHの切断を知らせずに落ちた場合
    func test_targetConnectionLost_endsOnceAndClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(jumps: [hop("踏み台", port: port)], host: host("web", port: 22))
        await waitForShell(events)
        session.write(Array("kill -9 $PPID\n".utf8))
        await waitUntil("切断の通知", timeout: 10) { events.endCount > 0 }

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(events.endCount, 1)
    }

    /// 多段で、途中の踏み台のsshdが、SSHの切断を知らせずに落ちた場合
    func test_secondJumpConnectionLost_endsOnceAndClosesFirst() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(
            jumps: [hop("1段目", port: port), hop("2段目", port: 22)], host: host("web", port: 22)
        )
        await waitForShell(events)
        // 全ホップが同じサーバのため、接続先のsshd ($PPID) の直前に起動したものが2段目
        let secondJump = "ps -o pid,user,args | awk -v me=$PPID "
            + "'$2 == \"\(Self.user)\" && $3 ~ /^sshd/ && $1 != me { pid = $1 } END { print pid }'"
        session.write(Array("kill -9 $(\(secondJump))\n".utf8))
        await waitUntil("切断の通知", timeout: 10) { events.endCount > 0 }

        session.disconnect()
        await waitUntil("1段目の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(events.endCount, 1)
    }

    // MARK: - 失敗

    func test_targetAuthFailure_failsWithTargetNameAndClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(
            jumps: [hop("踏み台", port: port)], host: host("web", port: 22), password: "wrong"
        )
        try await waitForFailure(events, prefix: "接続先「web」への接続に失敗しました: ")

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(events.endCount, 1)
    }

    func test_targetWithoutCredentials_failsWithTargetName() async throws {
        let (_, events) = start(
            jumps: [hop("踏み台", port: Self.serverPort)], host: host("web", port: 22), password: nil
        )
        await waitUntil("失敗", timeout: 30) { events.failure != nil }
        let message = try XCTUnwrap(events.failure)
        XCTAssertTrue(message.contains("web"), message)
        XCTAssertFalse(message.contains("「踏み台」"), message)
    }

    func test_jumpAuthFailure_failsWithJumpHostName() async throws {
        let (_, events) = start(
            jumps: [hop("踏み台A", port: Self.serverPort, password: "wrong")], host: host("web", port: 22)
        )
        try await waitForFailure(events, prefix: "踏み台「踏み台A」への接続に失敗しました: ")
    }

    func test_secondJumpAuthFailure_failsWithSecondJumpHostNameAndClosesFirst() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(
            jumps: [hop("1段目", port: port), hop("2段目", port: 22, password: "wrong")],
            host: host("web", port: 22)
        )
        try await waitForFailure(events, prefix: "踏み台「2段目」への接続に失敗しました: ")

        session.disconnect()
        await waitUntil("1段目の切断") { relay.closedByClientCount == 1 }
    }

    /// 踏み台が接続先へのTCP転送を開けない場合。待ち受けのないポートを使う
    func test_forwardingRejected_failsWithTargetNameAndClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(jumps: [hop("踏み台", port: port)], host: host("web", port: 1))
        try await waitForFailure(events, prefix: "接続先「web」への接続に失敗しました: ")

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
    }

    // MARK: - 接続先の無応答と取り消し

    /// 応答のない文書用アドレス (RFC 5737)
    private static let unresponsiveAddress = "192.0.2.1"

    func test_unresponsiveTarget_failsInTenSecondsAndClosesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let startedAt = Date()
        let (session, events) = start(
            jumps: [hop("踏み台", port: port)], host: host("web", hostname: Self.unresponsiveAddress, port: 22)
        )
        try await waitForFailure(events, prefix: "接続先「web」への接続に失敗しました: ")
        let elapsed = Date().timeIntervalSince(startedAt)
        XCTAssertGreaterThan(elapsed, 8)
        XCTAssertLessThan(elapsed, 18)

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertEqual(events.endCount, 1)
    }

    /// 制限時間 (10秒) を待たずに、確立済みの踏み台を閉じる
    func test_disconnectWhileConnectingToTarget_closesJumpHost() async throws {
        let (relay, port) = try await startRelay()
        let (session, events) = start(
            jumps: [hop("踏み台", port: port)], host: host("web", hostname: Self.unresponsiveAddress, port: 22)
        )
        await waitUntil("踏み台への接続") { relay.acceptedCount == 1 }
        // 踏み台の認証が終わり、接続先を待つ状態になるまで
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertNil(events.failure)
        XCTAssertEqual(relay.closedByClientCount, 0)

        session.disconnect()
        await waitUntil("踏み台の切断") { relay.closedByClientCount == 1 }
        XCTAssertFalse(events.connected)
    }
}
