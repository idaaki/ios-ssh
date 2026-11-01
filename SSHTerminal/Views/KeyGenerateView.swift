import SwiftUI

struct KeyGenerateView: View {
    let keyStore: KeyStore

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var resultKey: SSHKey?
    @State private var resultPublicKey: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if resultKey == nil {
                    Section("新しい鍵") {
                        TextField("名前 (例: 自宅サーバー用)", text: $name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Section {
                        Text("Ed25519鍵ペアを生成します。パスフレーズは付きません。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("公開鍵") {
                        Text(resultPublicKey ?? "")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = resultPublicKey
                        } label: {
                            Label("公開鍵をコピー", systemImage: "doc.on.doc")
                        }
                    }
                    Section {
                        Text("この公開鍵を、接続先サーバーの ~/.ssh/authorized_keys に追加してください。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("鍵を生成")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if resultKey == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("生成") { generate() }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完了") { dismiss() }
                    }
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
    }

    private func generate() {
        guard resultKey == nil else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let generated = SSHKeyGenerator.generate(comment: trimmed)
        let key = SSHKey(name: trimmed, publicKey: generated.publicKey)
        do {
            try keyStore.add(key, privateKeyPEM: Data(generated.privateKeyPEM.utf8))
            resultKey = key
            resultPublicKey = generated.publicKey
        } catch {
            errorMessage = "鍵の保存に失敗しました。"
        }
    }
}
