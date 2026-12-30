import SwiftUI

@main
struct SSHTerminalApp: App {
    var body: some Scene {
        WindowGroup {
            HostListView()
                // アプリが前面に表示されている間は自動ロックしない
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }
}
