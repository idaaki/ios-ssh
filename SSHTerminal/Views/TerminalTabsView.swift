import SwiftUI

/// タブと、選択中のターミナルを表示する画面。
struct TerminalTabsView: View {
    @ObservedObject var tabStore: TerminalTabStore
    @ObservedObject var hostStore: HostStore
    @State private var closingTab: TerminalTab?

    var body: some View {
        VStack(spacing: 0) {
            TerminalTabBar(tabStore: tabStore, hosts: hostStore.hosts, onClose: requestClose)
            if let tab = tabStore.selectedTab {
                TerminalTabContent(tab: tab, reconnectHost: reconnectHost(for: tab))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    tabStore.selectedTab?.launchHerdr()
                } label: {
                    Text("herdr")
                }
                .accessibilityLabel(Text("herdrを起動"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    tabStore.selectedTab?.toggleKeyboard()
                } label: {
                    Image(systemName: "keyboard")
                }
                .accessibilityLabel(Text("キーボード切り替え"))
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
