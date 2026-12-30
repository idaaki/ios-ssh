import SwiftUI

struct HostListView: View {
    @ObservedObject var tabStore: TerminalTabStore
    @StateObject private var store = HostStore()
    @StateObject private var keyStore = KeyStore()
    @State private var showingAdd = false
    @State private var editingHost: Host?
    @State private var showingSettings = false
    @State private var showingKeys = false
    @State private var showingTabs = false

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
                        Section {
                            ForEach(store.hosts) { host in
                                hostRow(host)
                            }
                        }
                    }
                }
            }
            .navigationTitle("ホスト")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingKeys = true } label: {
                        Image(systemName: "key")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                NavigationStack { HostEditView(store: store, keyStore: keyStore, existing: nil) }
            }
            .sheet(item: $editingHost) { host in
                NavigationStack { HostEditView(store: store, keyStore: keyStore, existing: host) }
            }
            .sheet(isPresented: $showingSettings) {
                NavigationStack { SettingsView() }
            }
            .navigationDestination(isPresented: $showingKeys) {
                KeyListView(hostStore: store, keyStore: keyStore)
            }
            .navigationDestination(isPresented: $showingTabs) {
                TerminalTabsView(tabStore: tabStore, hostStore: store)
            }
            .onChange(of: tabStore.tabs.isEmpty) { _, isEmpty in
                if isEmpty { showingTabs = false }
            }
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
                }
            }
        }
        .swipeActions {
            Button(role: .destructive) {
                delete(host)
            } label: {
                Label("削除", systemImage: "trash")
            }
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
