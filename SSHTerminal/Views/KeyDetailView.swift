import SwiftUI

struct KeyDetailView: View {
    @ObservedObject var keyStore: KeyStore
    let hostStore: HostStore
    let key: SSHKey

    @State private var name: String
    @State private var errorMessage: String?

    init(keyStore: KeyStore, hostStore: HostStore, key: SSHKey) {
        self.keyStore = keyStore
        self.hostStore = hostStore
        self.key = key
        _name = State(initialValue: key.name)
    }

    private var users: [Host] {
        hostStore.hosts.filter { $0.keyID == key.id }
    }

    var body: some View {
        Form {
            Section("名前") {
                TextField("名前", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("情報") {
                LabeledContent("種類", value: key.keyType)
                LabeledContent("作成日", value: key.createdAt.formatted(date: .abbreviated, time: .shortened))
            }

            Section("公開鍵") {
                Text(key.publicKey)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = key.publicKey
                } label: {
                    Label("公開鍵をコピー", systemImage: "doc.on.doc")
                }
            }

            if !users.isEmpty {
                Section("使用中のホスト") {
                    ForEach(users) { host in
                        Text(host.name)
                    }
                }
            }
        }
        .navigationTitle("鍵の詳細")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { saveName() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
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

    private func saveName() {
        var updated = key
        updated.name = name.trimmingCharacters(in: .whitespaces)
        do {
            try keyStore.update(updated)
        } catch {
            errorMessage = "保存に失敗しました。"
        }
    }
}
