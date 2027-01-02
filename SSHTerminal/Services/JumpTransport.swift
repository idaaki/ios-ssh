import Citadel
import Foundation
import NIOCore
import NIOPosix
import NIOSSH

/// 踏み台経由の1接続が使うTCP接続。2段目以降はこの中を通るため、閉じると全ホップが閉じる。
///
/// SSHClient.connectは、ハンドシェイクの途中で失敗してもTCPを閉じず、外から閉じる手段もない。
/// そこで専用のイベントループで接続し、確立前に閉じるときはループごと終了する。
/// 終了したループを使うとNIOが異常終了しうるため、確立後はSSHClientを閉じ、ループは解放時に終了する。
final class JumpTransport: @unchecked Sendable {
    /// 1ホップ (TCP+ハンドシェイク+認証) の制限時間
    private static let hopTimeout: TimeInterval = 10

    private let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private let lock = NSLock()
    private var firstClient: SSHClient?
    private var hasChannel = false
    private var isClosed = false

    deinit {
        Self.shutdown(group)
    }

    /// previousを通してつなぐ。nilなら直接つなぐ。
    /// 時間切れと取り消しでは、応答しない処理を待たずに戻る。その後closeを呼ぶこと。
    func connect(to settings: SSHClientSettings, through previous: SSHClient?) async throws -> SSHClient {
        let (results, continuation) = AsyncThrowingStream<SSHClient, Error>.makeStream()
        let timer = Task {
            try await Task.sleep(nanoseconds: UInt64(Self.hopTimeout * 1_000_000_000))
            continuation.finish(throwing: SSHSessionError.timedOut)
        }
        defer { timer.cancel() }
        Task {
            do {
                if let previous {
                    let client = try await previous.jump(to: settings)
                    try await Self.closeTunnelOnEOF(of: client)
                    continuation.yield(client)
                } else {
                    continuation.yield(try await connectFirst(to: settings))
                }
                continuation.finish()
            } catch ChannelError.connectTimeout {
                // Citadelの認証の制限時間も10秒
                continuation.finish(throwing: SSHSessionError.timedOut)
            } catch {
                continuation.finish(throwing: error)
            }
            // 処理が残っている間はループを終了しない
            withExtendedLifetime(self) {}
        }
        for try await client in results { return client }
        throw CancellationError()
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return }
        isClosed = true
        if let firstClient {
            Task {
                try? await firstClient.close()
                withExtendedLifetime(self) {}
            }
        } else if hasChannel {
            Self.shutdown(group)
        }
        // どちらでもなければ名前解決中で、閉じるTCPはまだない。channelWillOpenで終了する
    }

    private struct TunnelConfigured: Error {}

    /// jumpのトンネルは、接続先のTCPが切れても (EOF) 閉じない設定で作られ、切断が伝わらない。閉じる設定に戻す。
    /// トンネルは公開されていないため、その中に作る子チャネルの親として取り出す。
    /// 子チャネルは初期化を必ず失敗させるので、接続先には何も送られない。
    private static func closeTunnelOnEOF(of client: SSHClient) async throws {
        let unused = SSHChannelType.DirectTCPIP(
            targetHost: "", targetPort: 0, originatorAddress: try SocketAddress(ipAddress: "::1", port: 0)
        )
        do {
            _ = try await client.createDirectTCPIPChannel(using: unused) { child in
                guard let tunnel = child.parent else {
                    return child.eventLoop.makeFailedFuture(ChannelError.inappropriateOperationForState)
                }
                return tunnel.setOption(ChannelOptions.allowRemoteHalfClosure, value: false)
                    .flatMapThrowing { throw TunnelConfigured() }
            }
        } catch is TunnelConfigured {
            // 設定できた
        }
    }

    private func connectFirst(to settings: SSHClientSettings) async throws -> SSHClient {
        let eventLoop = group.next()
        var settings = settings
        settings.group = group
        // 時間切れはconnect(to:through:)で扱う。ここで先に打ち切ると、名前解決が残ったままループを終了しうる
        settings.connectTimeout = .minutes(10)
        let authenticationMethod = settings.authenticationMethod
        settings.authenticationMethod = { [weak self] in
            // イベントループ上で呼ばれるのは、名前解決が終わってチャネルを作るとき
            if eventLoop.inEventLoop { self?.channelWillOpen() }
            return authenticationMethod()
        }
        let client = try await SSHClient.connect(to: settings)
        try register(client)
        return client
    }

    private func channelWillOpen() {
        lock.lock()
        defer { lock.unlock() }
        hasChannel = true
        if isClosed { Self.shutdown(group) }
    }

    private func register(_ client: SSHClient) throws {
        lock.lock()
        defer { lock.unlock() }
        // 閉じた後に間に合った接続は、ループの終了によって閉じられる
        guard !isClosed else { throw CancellationError() }
        firstClient = client
    }

    private static func shutdown(_ group: MultiThreadedEventLoopGroup) {
        group.shutdownGracefully { error in
            if let error { assertionFailure("イベントループを終了できない: \(error)") }
        }
    }
}
