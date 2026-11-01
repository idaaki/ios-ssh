import SwiftUI

struct KeyListView: View {
    let hostStore: HostStore
    @ObservedObject var keyStore: KeyStore

    @State private var showingGenerate = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if keyStore.keys.isEmpty {
                ContentUnavailableView(
                    "鍵がありません",
                    systemImage: "key",
                    description: Text("右上の + から鍵を生成できます")
                )
            } else {
                List {
                    ForEach(keyStore.keys) { key in
                        NavigationLink(destination: KeyDetailView(keyStore: keyStore, hostStore: hostStore, key: key)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(key.name)
                                Text("\(key.keyType) ・ \(key.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                delete(key)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("鍵")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingGenerate = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingGenerate) {
            KeyGenerateView(keyStore: keyStore)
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

    private func delete(_ key: SSHKey) {
        let users = hostStore.hosts.filter { $0.keyID == key.id }
        guard users.isEmpty else {
            errorMessage = "使用中のホストがあるため削除できません: " + users.map(\.name).joined(separator: ", ")
            return
        }
        do {
            try keyStore.delete(id: key.id)
        } catch {
            errorMessage = "鍵の削除に失敗しました。"
        }
    }
}
