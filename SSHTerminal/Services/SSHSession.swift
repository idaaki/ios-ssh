import Foundation
import Citadel
import NIOCore
import NIOSSH

enum SSHSessionError: LocalizedError {
    case missingCredentials

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "認証情報が保存されていません。ホストを編集して設定してください。"
        }
    }
}

final class SSHSession: @unchecked Sendable {
    enum Event: Sendable {
        case connected
        case output([UInt8])
        case closed
        case failed(String)
    }

    private let host: Host
    private let password: String?
    private let keyPEM: String?
    private let onEvent: @Sendable (Event) -> Void

    private var client: SSHClient?
    private let lock = NSLock()
    private var _writer: TTYStdinWriter?
    private var writer: TTYStdinWriter? {
        get { lock.lock(); defer { lock.unlock() }; return _writer }
        set { lock.lock(); defer { lock.unlock() }; _writer = newValue }
    }
    private var runTask: Task<Void, Never>?

    init(
        host: Host,
        password: String?,
        keyPEM: String?,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.host = host
        self.password = password
        self.keyPEM = keyPEM
        self.onEvent = onEvent
    }

    func start(cols: Int, rows: Int) {
        runTask = Task {
            do {
                let auth = try makeAuthenticationMethod()

                var settings = SSHClientSettings(
                    host: host.hostname,
                    port: host.port,
                    authenticationMethod: { auth },
                    hostKeyValidator: .acceptAnything()
                )
                settings.connectTimeout = .seconds(10)

                let client = try await SSHClient.connect(to: settings)
                do {
                    try Task.checkCancellation()
                } catch {
                    Task { try? await client.close() }
                    throw error
                }
                self.client = client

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
                    onEvent(.connected)
                    do {
                        for try await chunk in inbound {
                            try Task.checkCancellation()
                            switch chunk {
                            case .stdout(let buffer), .stderr(let buffer):
                                onEvent(.output(Array(buffer.readableBytesView)))
                            }
                        }
                        onEvent(.closed)
                    } catch is CancellationError {
                        // ユーザ操作による切断
                    } catch {
                        onEvent(.failed(error.localizedDescription))
                    }
                    self.writer = nil
                }
            } catch is CancellationError {
                // ユーザ操作による切断
            } catch {
                onEvent(.failed(error.localizedDescription))
            }
        }
    }

    func write(_ bytes: [UInt8]) {
        guard let writer else { return }
        var buffer = ByteBufferAllocator().buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        Task {
            do {
                try await writer.write(buffer)
            } catch {
                onEvent(.failed("書き込みに失敗しました: \(error.localizedDescription)"))
            }
        }
    }

    func resize(cols: Int, rows: Int) {
        guard let writer else { return }
        Task { try? await writer.changeSize(cols: cols, rows: rows, pixelWidth: 0, pixelHeight: 0) }
    }

    func disconnect() {
        runTask?.cancel()
        runTask = nil
        writer = nil
        let client = self.client
        self.client = nil
        Task { try? await client?.close() }
    }

    private func makeAuthenticationMethod() throws -> SSHAuthenticationMethod {
        switch host.authMethod {
        case .password:
            guard let password, !password.isEmpty else {
                throw SSHSessionError.missingCredentials
            }
            return .passwordBased(username: host.username, password: password)
        case .privateKey:
            guard let keyPEM, !keyPEM.isEmpty else {
                throw SSHSessionError.missingCredentials
            }
            return try SSHKeyParser.authenticationMethod(username: host.username, keyPEM: keyPEM)
        }
    }
}
