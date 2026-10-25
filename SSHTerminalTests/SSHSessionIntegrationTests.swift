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
