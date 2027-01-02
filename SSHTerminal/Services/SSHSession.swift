import Foundation
import Citadel
import NIOCore
import NIOSSH

enum SSHSessionError: LocalizedError {
    case missingCredentials
    case timedOut
    case jumpFailed(hostName: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "認証情報が保存されていません。ホストを編集して設定してください。"
        case .timedOut:
            return "時間内に応答がありませんでした。"
        case .jumpFailed(let hostName, let reason):
            return "踏み台「\(hostName)」への接続に失敗しました: \(reason)"
        }
    }
}

/// 経路上の1台と、そのホストの認証情報
struct SSHHop: Sendable {
    let host: Host
    let password: String?
    let keyPEM: String?
}

final class SSHSession: @unchecked Sendable {
    enum Event: Sendable {
        case connected
        case output([UInt8])
        case closed
        case failed(String)
    }

    private let jumps: [SSHHop]
    private let target: SSHHop
    private let onEvent: @Sendable (Event) -> Void

    /// 通知先から呼び返されてもよいよう、再入可能にする
    private let lock = NSRecursiveLock()
    private var client: SSHClient?
    private var transport: JumpTransport?
    private var isClosed = false
    /// 終了イベントを通知したか、disconnectが呼ばれた
    private var hasEnded = false
    private var _writer: TTYStdinWriter?
    private var writer: TTYStdinWriter? {
        get { lock.lock(); defer { lock.unlock() }; return _writer }
        set { lock.lock(); defer { lock.unlock() }; _writer = newValue }
    }
    private var runTask: Task<Void, Never>?

    init(
        jumps: [SSHHop] = [],
        host: Host,
        password: String?,
        keyPEM: String?,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.jumps = jumps
        target = SSHHop(host: host, password: password, keyPEM: keyPEM)
        self.onEvent = onEvent
    }

    func start(cols: Int, rows: Int) {
        runTask = Task {
            do {
                let client = try await jumps.isEmpty ? connectDirectly() : connectThroughJumps()

                let pty = SSHChannelRequestEvent.PseudoTerminalRequest(
                    wantReply: true,
                    term: "xterm-256color",
                    terminalCharacterWidth: cols,
                    terminalRowHeight: rows,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0,
                    terminalModes: .init([.ECHO: 1])
                )

                try await client.withPTY(pty) { [self] inbound, outbound in
                    self.writer = outbound
                    notify(.connected)
                    do {
                        for try await chunk in inbound {
                            try Task.checkCancellation()
                            switch chunk {
                            case .stdout(let buffer), .stderr(let buffer):
                                notify(.output(Array(buffer.readableBytesView)))
                            }
                        }
                        notify(.closed)
                    } catch is CancellationError {
                        // ユーザ操作による切断
                    } catch {
                        notify(.failed(error.localizedDescription))
                    }
                    self.writer = nil
                }
            } catch is CancellationError {
                // ユーザ操作による切断
            } catch {
                notify(.failed(failureMessage(for: error)))
            }
            closeConnections()
        }
    }

    private func connectDirectly() async throws -> SSHClient {
        var settings = try makeSettings(for: target)
        settings.connectTimeout = .seconds(10)
        let client = try await SSHClient.connect(to: settings)
        guard keepIfOpen({ self.client = client }) else {
            Task { try? await client.close() }
            throw CancellationError()
        }
        return client
    }

    /// 踏み台を順にたどって接続先につなぐ。
    private func connectThroughJumps() async throws -> SSHClient {
        // 途中まで接続してから認証情報の欠落に気付かないよう、先に全ホップを確かめる
        let jumpSettings = try jumps.map { jump in
            do {
                return try makeSettings(for: jump)
            } catch {
                throw Self.jumpFailure(jump, error)
            }
        }
        let targetSettings = try makeSettings(for: target)

        let transport = JumpTransport()
        guard keepIfOpen({ self.transport = transport }) else { throw CancellationError() }
        var client: SSHClient?
        for (jump, settings) in zip(jumps, jumpSettings) {
            do {
                client = try await transport.connect(to: settings, through: client)
            } catch {
                throw Self.jumpFailure(jump, error)
            }
        }
        return try await transport.connect(to: targetSettings, through: client)
    }

    private static func jumpFailure(_ jump: SSHHop, _ error: Error) -> Error {
        // 取り消しは失敗として扱わない
        if error is CancellationError { return error }
        return SSHSessionError.jumpFailed(hostName: jump.host.name, reason: error.localizedDescription)
    }

    /// シェルの開始後のエラーは通知済みのため、ここに届くのは接続が完了するまでの失敗だけ。
    private func failureMessage(for error: Error) -> String {
        if jumps.isEmpty { return error.localizedDescription }
        if case SSHSessionError.jumpFailed = error { return error.localizedDescription }
        return "接続先「\(target.host.name)」への接続に失敗しました: \(error.localizedDescription)"
    }

    /// 終了イベントは1回だけ通知し、終了後とdisconnect後は何も通知しない。
    private func notify(_ event: Event) {
        lock.lock()
        defer { lock.unlock() }
        guard !hasEnded else { return }
        switch event {
        case .connected, .output: break
        case .closed, .failed: hasEnded = true
        }
        onEvent(event)
    }

    /// 閉じた後に間に合った接続を保持しないよう、閉じる処理と排他にする。
    private func keepIfOpen(_ keep: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if !isClosed { keep() }
        return !isClosed
    }

    private func closeConnections() {
        lock.lock()
        defer { lock.unlock() }
        isClosed = true
        transport?.close()
        guard let client else { return }
        self.client = nil
        Task { try? await client.close() }
    }

    func write(_ bytes: [UInt8]) {
        guard let writer else { return }
        var buffer = ByteBufferAllocator().buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        Task {
            do {
                try await writer.write(buffer)
            } catch {
                notify(.failed("書き込みに失敗しました: \(error.localizedDescription)"))
            }
        }
    }

    func resize(cols: Int, rows: Int) {
        guard let writer else { return }
        Task {
            try? await writer.changeSize(cols: cols, rows: rows, pixelWidth: 0, pixelHeight: 0)
            // 送信中にJumpTransportを解放しない
            withExtendedLifetime(self) {}
        }
    }

    func disconnect() {
        lock.lock()
        hasEnded = true
        lock.unlock()
        runTask?.cancel()
        runTask = nil
        writer = nil
        closeConnections()
    }

    private func makeSettings(for hop: SSHHop) throws -> SSHClientSettings {
        let auth = try makeAuthenticationMethod(for: hop)
        return SSHClientSettings(
            host: hop.host.hostname,
            port: hop.host.port,
            authenticationMethod: { auth },
            hostKeyValidator: .acceptAnything()
        )
    }

    private func makeAuthenticationMethod(for hop: SSHHop) throws -> SSHAuthenticationMethod {
        let host = hop.host
        switch host.authMethod {
        case .password:
            guard let password = hop.password, !password.isEmpty else {
                throw SSHSessionError.missingCredentials
            }
            return .passwordBased(username: host.username, password: password)
        case .privateKey:
            guard let keyPEM = hop.keyPEM, !keyPEM.isEmpty else {
                throw SSHSessionError.missingCredentials
            }
            return try SSHKeyParser.authenticationMethod(username: host.username, keyPEM: keyPEM)
        }
    }
}
