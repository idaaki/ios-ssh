import SwiftUI

struct HostListView: View {
    @StateObject private var store = HostStore()
    @StateObject private var keyStore = KeyStore()
    @State private var showingAdd = false
    @State private var editingHost: Host?
    @State private var showingSettings = false
    @State private var showingKeys = false

    var body: some View {
        NavigationStack {
            Group {
                if store.hosts.isEmpty {
                    ContentUnavailableView(
                        "ホストがありません",
                        systemImage: "server.rack",
                        description: Text("右上の + から接続先を追加してください")
                    )
                } else {
                    List {
                        ForEach(store.hosts) { host in
                            NavigationLink(destination: TerminalSessionView(host: host)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(host.name)
                                    Text("\(host.username)@\(host.hostname):\(host.port)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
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
        }
    }

    private func delete(_ host: Host) {
        store.delete(id: host.id)
        try? KeychainStore.delete(account: host.id.uuidString)
    }
}
