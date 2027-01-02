import SwiftUI

struct HostListView: View {
    @ObservedObject var tabStore: TerminalTabStore
    @ObservedObject var store: HostStore
    @ObservedObject var groupStore: HostGroupStore
    @StateObject private var keyStore = KeyStore()
    @State private var showingAdd = false
    @State private var editingHost: Host?
    @State private var showingSettings = false
    @State private var showingKeys = false
    @State private var showingGroups = false
    @State private var showingTabs = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if store.hosts.isEmpty && tabStore.tabs.isEmpty {
                    ContentUnavailableView(
                        "ホストがありません",
                        systemImage: "server.rack",
                        description: Text("右上の + から接続先を追加してください")
                    )
                } else {
                    List {
                        if !tabStore.tabs.isEmpty {
                            Section("接続中のセッション") {
                                ForEach(tabStore.tabs) { tab in
                                    SessionRow(tab: tab) {
                                        tabStore.select(tab.id)
                                        showingTabs = true
                                    }
                                }
                            }
                        }
                        if groupStore.groups.isEmpty {
                            Section {
                                ForEach(store.hosts) { host in
                                    hostRow(host)
                                }
                            }
                        } else {
                            ForEach(HostSection.sections(hosts: store.hosts, groups: groupStore.groups)) { section in
                                groupSection(section)
                            }
                        }
                    }
                }
            }
            .navigationTitle("ホスト")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("鍵の管理", systemImage: "key") { showingKeys = true }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("グループの管理", systemImage: "folder") { showingGroups = true }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("設定", systemImage: "gearshape") { showingSettings = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("ホストを追加", systemImage: "plus") { showingAdd = true }
                }
            }
            .sheet(isPresented: $showingAdd) {
                NavigationStack { HostEditView(store: store, keyStore: keyStore, groupStore: groupStore, existing: nil) }
            }
            .sheet(item: $editingHost) { host in
                NavigationStack { HostEditView(store: store, keyStore: keyStore, groupStore: groupStore, existing: host) }
            }
            .sheet(isPresented: $showingSettings) {
                NavigationStack { SettingsView() }
            }
            .navigationDestination(isPresented: $showingKeys) {
                KeyListView(hostStore: store, keyStore: keyStore)
            }
            .navigationDestination(isPresented: $showingGroups) {
                HostGroupListView(hostStore: store, groupStore: groupStore)
            }
            .navigationDestination(isPresented: $showingTabs) {
                TerminalTabsView(tabStore: tabStore, hostStore: store, groupStore: groupStore)
            }
            .onChange(of: tabStore.tabs.isEmpty) { _, isEmpty in
                if isEmpty { showingTabs = false }
            }
            .alert(
                "エラー",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK") { errorMessage = nil }
            } message: {
                if let errorMessage { Text(errorMessage) }
            }
        }
    }

    /// 見出しのタップで折りたためる区分け
    private func groupSection(_ section: HostSection) -> some View {
        let isCollapsed = groupStore.isCollapsed(section.id)
        return Section {
            if !isCollapsed {
                ForEach(section.hosts) { host in
                    hostRow(host)
                }
            }
        } header: {
            Button {
                withAnimation { groupStore.toggleCollapsed(section.id) }
            } label: {
                HStack {
                    Text(section.title)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 名前の英字を大文字に変えない
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(Text(isCollapsed ? "折りたたみ" : "展開"))
        }
    }

    private func hostRow(_ host: Host) -> some View {
        Button {
            open(host)
        } label: {
            DisclosureRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.name)
                    Text("\(host.username)@\(host.hostname):\(host.port)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let jumpHost = store.hosts.first(where: { $0.id == host.jumpHostID }) {
                        Text("\(jumpHost.name) 経由")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .swipeActions {
            // destructiveは行を消す表示になるため、削除を拒否するときは使わない
            Button(role: store.hosts(usingJumpHost: host.id).isEmpty ? .destructive : nil) {
                delete(host)
            } label: {
                Label("削除", systemImage: "trash")
            }
            .tint(.red)
            Button {
                editingHost = host
            } label: {
                Label("編集", systemImage: "pencil")
            }
            .tint(.orange)
        }
    }

    private func open(_ host: Host) {
        // 画面遷移中の連打で複数のタブを開かない
        guard !showingTabs else { return }
        tabStore.open(host)
        showingTabs = true
    }

    private func delete(_ host: Host) {
        let users = store.hosts(usingJumpHost: host.id)
        guard users.isEmpty else {
            let names = users.map { "「\($0.name)」" }.joined(separator: "、")
            errorMessage = "「\(host.name)」は次のホストの踏み台として使用中のため、削除できません: \(names)"
            return
        }
        store.delete(id: host.id)
        try? KeychainStore.delete(account: host.id.uuidString)
    }
}

/// 開いているタブの行。タップでタブ画面に戻る。
private struct SessionRow: View {
    @ObservedObject var tab: TerminalTab
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            DisclosureRow {
                HStack {
                    TerminalTabStatusIcon(status: tab.status)
                    Text(tab.title)
                    Spacer()
                    Text(tab.status.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// NavigationLinkと同じ見た目の行。
private struct DisclosureRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            content
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
    }
}
