import SwiftUI

@main
struct SSHTerminalApp: App {
    @StateObject private var tabStore = TerminalTabStore()

    var body: some Scene {
        WindowGroup {
            HostListView(tabStore: tabStore)
                // アプリが前面に表示されている間は自動ロックしない
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }
}
