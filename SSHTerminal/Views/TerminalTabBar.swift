import SwiftUI

/// 開いているタブの一覧と、新しいタブを開く「＋」。
struct TerminalTabBar: View {
    /// キーボード表示中も端末の行数を確保できるよう、低めにする。
    static let height: CGFloat = 36

    @ObservedObject var tabStore: TerminalTabStore
    let hosts: [Host]
    let groups: [HostGroup]
    let onClose: (TerminalTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(tabStore.tabs) { tab in
                            TerminalTabItem(
                                tab: tab,
                                isSelected: tab.id == tabStore.selectedID,
                                onSelect: { tabStore.select(tab.id) },
                                onClose: { onClose(tab) }
                            )
                            .id(tab.id)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .onAppear { scrollToSelection(proxy) }
                .onChange(of: tabStore.selectedID) {
                    withAnimation { scrollToSelection(proxy) }
                }
                // 回転で幅が変わったときも見える位置に保つ
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                    scrollToSelection(proxy)
                }
            }
            addMenu
        }
        .frame(height: TerminalTabBar.height)
        .background(.bar)
    }

    /// シートと違い、選んでいる間もキーボードの表示が保たれる。
    private var addMenu: some View {
        Menu {
            if hosts.isEmpty {
                Text("ホストがありません")
            }
            if groups.isEmpty {
                hostButtons(hosts)
            } else {
                ForEach(HostSection.sections(hosts: hosts, groups: groups).filter { !$0.hosts.isEmpty }) { section in
                    Section(section.title) { hostButtons(section.hosts) }
                }
            }
        } label: {
            Image(systemName: "plus")
                .frame(width: 44, height: Self.height)
        }
        .accessibilityLabel(Text("新しいタブ"))
    }

    private func hostButtons(_ hosts: [Host]) -> some View {
        ForEach(hosts) { host in
            Button {
                tabStore.open(host)
            } label: {
                Text(host.name)
                Text("\(host.username)@\(host.hostname):\(String(host.port))")
            }
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard let id = tabStore.selectedID else { return }
        proxy.scrollTo(id, anchor: .center)
    }
}

private struct TerminalTabItem: View {
    @ObservedObject var tab: TerminalTab
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    TerminalTabStatusIcon(status: tab.status)
                    Text(tab.title)
                        .font(.subheadline)
                        .lineLimit(1)
                        // 末尾の番号を残す
                        .truncationMode(.middle)
                        .frame(maxWidth: 160)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.leading, 10)
                .frame(height: TerminalTabBar.height)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(tab.title))
            .accessibilityValue(Text(tab.status.label))
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: TerminalTabBar.height)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("\(tab.title)を閉じる"))
        }
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color(.systemFill) : .clear)
                .padding(.vertical, 2)
        }
    }
}

/// 色だけに頼らず、形でも状態を区別する。
struct TerminalTabStatusIcon: View {
    let status: TerminalTab.Status

    var body: some View {
        Image(systemName: symbol)
            .font(.caption2)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch status {
        case .idle, .connecting: return "circle.dotted"
        case .connected: return "circle.fill"
        case .closed: return "circle"
        case .failed: return "exclamationmark.circle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .idle, .connecting: return .orange
        case .connected: return .green
        case .closed: return .secondary
        case .failed: return .red
        }
    }
}

extension TerminalTab.Status {
    var label: String {
        switch self {
        case .idle, .connecting: return "接続中"
        case .connected: return "接続済み"
        case .closed: return "切断"
        case .failed: return "エラー"
        }
    }
}
