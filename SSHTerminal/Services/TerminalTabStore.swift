import Foundation

/// 開いている全タブをアプリ全体で1か所に保持する。
@MainActor
final class TerminalTabStore: ObservableObject {
    typealias ConnectionFactory = @MainActor (
        Host, @escaping @Sendable (SSHSession.Event) -> Void
    ) throws -> TerminalConnection

    @Published private(set) var tabs: [TerminalTab] = []
    @Published private(set) var selectedID: TerminalTab.ID?
    private let makeConnection: ConnectionFactory

    var selectedTab: TerminalTab? {
        tabs.first { $0.id == selectedID }
    }

    init(
        makeConnection: @escaping ConnectionFactory = { try TerminalTabStore.sshSessionFactory(hosts: { [] })($0, $1) }
    ) {
        self.makeConnection = makeConnection
    }

    @discardableResult
    func open(_ host: Host) -> TerminalTab {
        let tab = TerminalTab(host: host, title: unusedTitle(for: host), makeConnection: makeConnection)
        tabs.append(tab)
        selectedID = tab.id
        return tab
    }

    func select(_ id: TerminalTab.ID) {
        guard id != selectedID, tabs.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    /// 選択中のタブを閉じたら右隣、なければ左隣を選ぶ。
    func close(_ id: TerminalTab.ID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[index]
        if selectedID == id {
            let neighbor = index + 1 < tabs.count ? index + 1 : index - 1
            selectedID = tabs.indices.contains(neighbor) ? tabs[neighbor].id : nil
        }
        tabs.remove(at: index)
        tab.disconnect()
    }

    /// `名前`、`名前 (2)`…のうち、開いているタブで未使用の最小番号のもの。
    private func unusedTitle(for host: Host) -> String {
        let used = Set(tabs.map(\.title))
        var title = host.name
        var number = 2
        while used.contains(title) {
            title = "\(host.name) (\(number))"
            number += 1
        }
        return title
    }

    /// 踏み台の最新の設定を使うよう、接続のたびにhosts()から経路を解決する。
    static func sshSessionFactory(hosts: @escaping @MainActor () -> [Host]) -> ConnectionFactory {
        { host, onEvent in
            let jumps = try JumpHostRoute.jumps(for: host, in: hosts()).map(makeHop)
            let target = try makeHop(for: host)
            return SSHSession(
                jumps: jumps, host: host, password: target.password, keyPEM: target.keyPEM, onEvent: onEvent
            )
        }
    }

    /// 登録済みの認証情報を読み込む。
    private static func makeHop(for host: Host) throws -> SSHHop {
        var password: String?
        var keyPEM: String?
        switch host.authMethod {
        case .password:
            password = try KeychainStore.loadPassword(for: host.id)
        case .privateKey:
            let account = host.keyID.map { KeychainStore.keyAccount(for: $0) } ?? host.id.uuidString
            keyPEM = try KeychainStore.load(account: account)
                .flatMap { String(data: $0, encoding: .utf8) }
        }
        return SSHHop(host: host, password: password, keyPEM: keyPEM)
    }
}
