import XCTest
@testable import SSHTerminal

/// 踏み台経由の接続のうち、SSHサーバなしで確かめられるもの
@MainActor
final class SSHSessionJumpTests: XCTestCase {
    private func startServer(_ behavior: LocalTCPServer.Behavior) async throws -> (LocalTCPServer, port: Int) {
        let server = try LocalTCPServer(behavior)
        addTeardownBlock { server.stop() }
        return (server, try await server.start())
    }

    /// 待ち受けのないポート
    private func closedPort() async throws -> Int {
        let server = try LocalTCPServer(.silent)
        let port = try await server.start()
        server.stop()
        return port
    }

    private func localHost(_ name: String, port: Int, authMethod: AuthMethod = .password) -> Host {
        Host(name: name, hostname: "127.0.0.1", port: port, username: "user", authMethod: authMethod)
    }

    private func start(
        jumps: [SSHHop] = [], host: Host, password: String? = "pass", keyPEM: String? = nil
    ) -> (SSHSession, SessionEvents) {
        let events = SessionEvents()
        let session = SSHSession(jumps: jumps, host: host, password: password, keyPEM: keyPEM) { events.add($0) }
        addTeardownBlock { session.disconnect() }
        session.start(cols: 80, rows: 24)
        return (session, events)
    }

    private func assertHasReason(
        _ message: String, prefix: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(message.hasPrefix(prefix), message, file: file, line: line)
        XCTAssertGreaterThan(message.count, prefix.count, "理由がない: \(message)", file: file, line: line)
    }

    // MARK: - 失敗メッセージ

    func test_jumpRefused_failsWithJumpHostName() async throws {
        let bastion = localHost("本番 踏み台🚀", port: try await closedPort())
        let (_, events) = start(
            jumps: [SSHHop(host: bastion, password: "pass", keyPEM: nil)], host: makeHost(name: "web1")
        )
        await waitUntil("失敗", timeout: 15) { events.failure != nil }
        assertHasReason(try XCTUnwrap(events.failure), prefix: "踏み台「本番 踏み台🚀」への接続に失敗しました: ")
        XCTAssertFalse(events.connected)
    }

    /// 多段では、失敗した段の名前を出す
    func test_firstOfTwoJumpsRefused_failsWithFirstJumpHostName() async throws {
        let port = try await closedPort()
        let jumps = ["first", "second"].map {
            SSHHop(host: localHost($0, port: port), password: "pass", keyPEM: nil)
        }
        let (_, events) = start(jumps: jumps, host: makeHost(name: "web1"))
        await waitUntil("失敗", timeout: 15) { events.failure != nil }
        assertHasReason(try XCTUnwrap(events.failure), prefix: "踏み台「first」への接続に失敗しました: ")
    }

    func test_jumpWithoutCredentials_failsWithJumpHostName() async throws {
        let (server, port) = try await startServer(.silent)
        let hops = [
            SSHHop(host: localHost("bastion", port: port), password: nil, keyPEM: nil),
            SSHHop(host: localHost("bastion", port: port), password: "", keyPEM: nil),
            SSHHop(host: localHost("bastion", port: port, authMethod: .privateKey), password: "pass", keyPEM: nil),
        ]
        for hop in hops {
            let (_, events) = start(jumps: [hop], host: makeHost(name: "web1"))
            await waitUntil("失敗") { events.failure != nil }
            let message = try XCTUnwrap(events.failure)
            XCTAssertTrue(message.contains("bastion"), message)
            XCTAssertFalse(message.contains("web1"), message)
        }
        XCTAssertEqual(server.acceptedCount, 0)
    }

    // MARK: - 踏み台なし (従来どおり)

    func test_noJumpWithoutCredentials_keepsOriginalMessage() async throws {
        let (_, events) = start(host: makeHost(name: "web1"), password: nil)
        await waitUntil("失敗") { events.failure != nil }
        XCTAssertEqual(events.failure, "認証情報が保存されていません。ホストを編集して設定してください。")
    }

    func test_noJumpRefused_messageHasNoHopPrefix() async throws {
        let (_, events) = start(host: localHost("web1", port: try await closedPort()))
        await waitUntil("失敗", timeout: 15) { events.failure != nil }
        let message = try XCTUnwrap(events.failure)
        XCTAssertFalse(message.contains("踏み台"), message)
        XCTAssertFalse(message.contains("接続先「"), message)
    }

    // MARK: - 無応答と取り消し

    /// TCPはつながるが、ハンドシェイクの途中で応答しなくなる踏み台
    func test_jumpStopsRespondingInHandshake_failsInTenSecondsAndCloses() async throws {
        let (server, port) = try await startServer(.greeting("SSH-2.0-Silent\r\n"))
        let startedAt = Date()
        let (session, events) = start(
            jumps: [SSHHop(host: localHost("bastion", port: port), password: "pass", keyPEM: nil)],
            host: makeHost(name: "web1")
        )
        await waitUntil("失敗", timeout: 15) { events.failure != nil }
        XCTAssertGreaterThan(Date().timeIntervalSince(startedAt), 8)
        assertHasReason(try XCTUnwrap(events.failure), prefix: "踏み台「bastion」への接続に失敗しました: ")
        XCTAssertEqual(server.acceptedCount, 1)

        // タブは失敗を受け取るとdisconnectを呼ぶ
        session.disconnect()
        await waitUntil("TCP接続の切断") { server.closedByClientCount == 1 }
        XCTAssertEqual(events.endCount, 1)
    }

    /// 取り消しから閉じるまでの時間は決めていないため、1ホップの制限時間より長く待つ
    func test_disconnectDuringJumpHandshake_closesConnection() async throws {
        let (server, port) = try await startServer(.silent)
        let (session, events) = start(
            jumps: [SSHHop(host: localHost("bastion", port: port), password: "pass", keyPEM: nil)],
            host: makeHost(name: "web1")
        )
        await waitUntil("踏み台への接続") { server.acceptedCount == 1 }
        XCTAssertEqual(server.closedByClientCount, 0)
        session.disconnect()
        await waitUntil("TCP接続の切断", timeout: 15) { server.closedByClientCount == 1 }
        XCTAssertFalse(events.connected)
        XCTAssertEqual(server.acceptedCount, 1)
    }
}
