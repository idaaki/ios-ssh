import Foundation
import Network
@testable import SSHTerminal

/// SSHSessionのイベントを記録する
final class SessionEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var _connected = false
    private var _output: [UInt8] = []
    private var _failures: [String] = []
    private var _closedCount = 0

    var connected: Bool { lock.withLock { _connected } }
    var output: String { lock.withLock { String(decoding: _output, as: UTF8.self) } }
    var failure: String? { lock.withLock { _failures.first } }
    /// 終了イベント (closedとfailed) の合計
    var endCount: Int { lock.withLock { _closedCount + _failures.count } }
    var closedCount: Int { lock.withLock { _closedCount } }

    func add(_ event: SSHSession.Event) {
        lock.withLock {
            switch event {
            case .connected: _connected = true
            case .output(let bytes): _output += bytes
            case .closed: _closedCount += 1
            case .failed(let message): _failures.append(message)
            }
        }
    }
}

/// 127.0.0.1の空きポートで待ち受けるTCPサーバ。クライアントから閉じられた接続を数える
final class LocalTCPServer: @unchecked Sendable {
    enum Behavior {
        /// 受け付けるだけで何も返さない
        case silent
        /// 最初に文字列を送り、あとは何も返さない
        case greeting(String)
        /// 127.0.0.1の別ポートへ中継する
        case relay(to: UInt16)
    }

    private struct StartError: Error {}

    private let behavior: Behavior
    private let listener: NWListener
    private let queue = DispatchQueue(label: "LocalTCPServer")
    private let lock = NSLock()
    private var _acceptedCount = 0
    private var _closedByClientCount = 0
    /// queue上でだけ触る
    private var connections: [NWConnection] = []
    private var isStopped = false

    var acceptedCount: Int { lock.withLock { _acceptedCount } }
    var closedByClientCount: Int { lock.withLock { _closedByClientCount } }

    init(_ behavior: Behavior) throws {
        self.behavior = behavior
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    /// 待ち受けを始め、ポート番号を返す
    func start() async throws -> Int {
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
        let deadline = Date(timeIntervalSinceNow: 5)
        while Date() < deadline {
            if case .ready = listener.state, let port = listener.port { return Int(port.rawValue) }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw StartError()
    }

    /// 待ち受けと全接続を終える
    func stop() {
        queue.sync {
            isStopped = true
            listener.cancel()
            connections.forEach { $0.cancel() }
            connections = []
        }
    }

    private func accept(_ client: NWConnection) {
        guard !isStopped else { return client.cancel() }
        lock.withLock { _acceptedCount += 1 }
        connections.append(client)
        client.start(queue: queue)

        var upstream: NWConnection?
        switch behavior {
        case .silent:
            break
        case .greeting(let text):
            client.send(content: Data(text.utf8), completion: .contentProcessed { _ in })
        case .relay(let port):
            let connection = NWConnection(
                host: "127.0.0.1", port: NWEndpoint.Port(integerLiteral: port), using: .tcp
            )
            connections.append(connection)
            connection.start(queue: queue)
            upstream = connection
        }

        // どちらが先に閉じたかを見分け、クライアントから閉じた場合だけ数える
        var isEnded = false
        let end: (_ byClient: Bool) -> Void = { [weak self] byClient in
            guard let self, !isEnded, !self.isStopped else { return }
            isEnded = true
            if byClient { self.lock.withLock { self._closedByClientCount += 1 } }
            client.cancel()
            upstream?.cancel()
        }
        receive(from: client, forwardTo: upstream) { end(true) }
        if let upstream {
            receive(from: upstream, forwardTo: client) { end(false) }
        }
    }

    private func receive(
        from source: NWConnection, forwardTo destination: NWConnection?, onEnd: @escaping () -> Void
    ) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                destination?.send(content: data, completion: .contentProcessed { _ in })
            }
            if isComplete || error != nil {
                onEnd()
            } else {
                self?.receive(from: source, forwardTo: destination, onEnd: onEnd)
            }
        }
    }
}
