import Foundation

enum JumpHostError: LocalizedError, Equatable {
    /// hostName: 不明な踏み台を参照しているホスト名
    case notFound(hostName: String)
    /// hostName: 接続先のホスト名
    case cycle(hostName: String)

    var errorDescription: String? {
        switch self {
        case .notFound(let hostName):
            return "「\(hostName)」の踏み台が見つかりません。ホストを編集して設定し直してください。"
        case .cycle(let hostName):
            return "「\(hostName)」の踏み台の設定が循環しています。ホストを編集して設定し直してください。"
        }
    }
}

enum JumpHostRoute {
    /// 接続する順に並べた踏み台。接続先は含めない。
    static func jumps(for host: Host, in hosts: [Host]) throws -> [Host] {
        var jumps: [Host] = []
        var visited: Set<UUID> = [host.id]
        var current = host
        while let jumpHostID = current.jumpHostID {
            guard visited.insert(jumpHostID).inserted else {
                throw JumpHostError.cycle(hostName: host.name)
            }
            guard let jumpHost = hosts.first(where: { $0.id == jumpHostID }) else {
                throw JumpHostError.notFound(hostName: current.name)
            }
            jumps.insert(jumpHost, at: 0)
            current = jumpHost
        }
        return jumps
    }

    /// 踏み台に選べるホスト。hostIDは編集中のホスト (nil = 新規)
    static func candidates(for hostID: UUID?, in hosts: [Host]) -> [Host] {
        hosts.filter { candidate in
            // 経路を解決できないホストは、選んでも接続できない
            guard candidate.id != hostID, let jumps = try? jumps(for: candidate, in: hosts) else { return false }
            return !jumps.contains { $0.id == hostID }
        }
    }
}
