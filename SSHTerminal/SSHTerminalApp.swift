import SwiftUI

@main
struct SSHTerminalApp: App {
    @StateObject private var hostStore: HostStore
    @StateObject private var groupStore = HostGroupStore()
    @StateObject private var tabStore: TerminalTabStore

    init() {
        let hostStore = HostStore()
        _hostStore = StateObject(wrappedValue: hostStore)
        _tabStore = StateObject(wrappedValue: TerminalTabStore(
            makeConnection: TerminalTabStore.sshSessionFactory(hosts: { hostStore.hosts })
        ))
    }

    var body: some Scene {
        WindowGroup {
            HostListView(tabStore: tabStore, store: hostStore, groupStore: groupStore)
                // アプリが前面に表示されている間は自動ロックしない
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }
}
