import SwiftUI

/// タブと、選択中のターミナルを表示する画面。
struct TerminalTabsView: View {
    @ObservedObject var tabStore: TerminalTabStore
    @ObservedObject var hostStore: HostStore
    @ObservedObject var groupStore: HostGroupStore
    @State private var closingTab: TerminalTab?

    var body: some View {
        VStack(spacing: 0) {
            TerminalTabBar(
                tabStore: tabStore, hosts: hostStore.hosts, groups: groupStore.groups, onClose: requestClose
            )
            if let tab = tabStore.selectedTab {
                TerminalTabContent(tab: tab, reconnectHost: reconnectHost(for: tab))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // アイコンとタイトルの両方がないと、iPhone Duoの縦並びのツールバーに入らない
                Button("herdr", systemImage: "terminal") {
                    tabStore.selectedTab?.launchHerdr()
                }
                .accessibilityLabel(Text("herdrを起動"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                shortcutMenu
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("キーボード切り替え", systemImage: "keyboard") {
                    tabStore.selectedTab?.toggleKeyboard()
                }
            }
        }
        .alert(
            "「\(closingTab?.title ?? "")」を閉じますか?",
            isPresented: closingBinding,
            presenting: closingTab
        ) { tab in
            Button("閉じる", role: .destructive) { tabStore.close(tab.id) }
            Button("キャンセル", role: .cancel) {}
        } message: { _ in
            Text("接続が切断されます。")
        }
    }

    private var shortcutMenu: some View {
        Menu("ショートカット", systemImage: "bolt") {
            if let tab = tabStore.selectedTab {
                let shortcuts = shortcuts(for: tab)
                if shortcuts.isEmpty {
                    Text("ホストの編集画面で追加できます")
                }
                // 同じテキストを複数登録できるため、位置で区別する
                ForEach(Array(shortcuts.enumerated()), id: \.offset) { _, shortcut in
                    Button(shortcut) { tab.runShortcut(shortcut) }
                }
            }
        }
        .menuOrder(.fixed)
    }

    private func requestClose(_ tab: TerminalTab) {
        switch tab.status {
        case .connecting, .connected:
            closingTab = tab
        case .idle, .closed, .failed:
            tabStore.close(tab.id)
        }
    }

    /// 再接続に使う、編集後の設定。再接続できなければnil。
    /// ホストを削除すると認証情報も消えるため、開いたときの設定を使えるのは管理鍵の場合だけ。
    func reconnectHost(for tab: TerminalTab) -> Host? {
        if let host = hostStore.hosts.first(where: { $0.id == tab.host.id }) { return host }
        let usesManagedKey = tab.host.authMethod == .privateKey && tab.host.keyID != nil
        return usesManagedKey ? tab.host : nil
    }

    /// 編集後のショートカット。ホストの削除後も接続は続くため、開いたときのものを使う。
    func shortcuts(for tab: TerminalTab) -> [String] {
        let host = hostStore.hosts.first { $0.id == tab.host.id } ?? tab.host
        return host.shortcuts
    }

    private var closingBinding: Binding<Bool> {
        Binding(
            get: { closingTab != nil },
            set: { if !$0 { closingTab = nil } }
        )
    }
}

private struct TerminalTabContent: View {
    @ObservedObject var tab: TerminalTab
    /// nilなら再接続できない
    let reconnectHost: Host?
    @AppStorage("terminalFontSize") private var fontSize = 13.0
    @AppStorage("terminalBackgroundColor") private var backgroundHex = "#000000"
    @AppStorage("terminalForegroundColor") private var foregroundHex = "#FFFFFF"

    var body: some View {
        VStack(spacing: 0) {
            // 最後の出力を隠さないよう、重ねずに並べる
            switch tab.status {
            case .closed:
                disconnectedBanner("切断されました")
            case .failed(let message):
                disconnectedBanner(message)
            case .idle, .connecting, .connected:
                EmptyView()
            }
            TerminalTabContainer(
                tab: tab,
                appearance: .init(fontSize: fontSize, backgroundHex: backgroundHex, foregroundHex: foregroundHex)
            )
            .overlay {
                if tab.status == .connecting {
                    ProgressView("接続中…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func disconnectedBanner(_ message: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(.subheadline)
                if reconnectHost == nil {
                    Text("ホストが削除されたため、再接続できません。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let reconnectHost {
                Button("再接続") { tab.reconnect(host: reconnectHost) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
    }
}
