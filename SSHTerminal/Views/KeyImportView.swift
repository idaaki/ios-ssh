import SwiftUI
import UniformTypeIdentifiers

struct KeyImportView: View {
    let keyStore: KeyStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var name = ""
    @State private var pastedText = ""
    @State private var file: SelectedFile?
    @State private var selectingFile = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("名前") {
                    TextField("名前 (例: 自宅サーバー用)", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    HStack {
                        Button(file?.name ?? "鍵ファイルを選択") { selectingFile = true }
                        if file != nil {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                Section {
                    PrivateKeyTextView(text: $pastedText)
                        .frame(height: 160)
                        // アプリの切り替え画面用にiOSが保存する画像へ、秘密鍵を写さない
                        .opacity(scenePhase == .background || scenePhase == .inactive ? 0 : 1)
                } header: {
                    Text("または秘密鍵を貼り付け")
                } footer: {
                    Text("OpenSSH形式のEd25519かRSAの秘密鍵を登録できます。パスフレーズ付きの鍵には対応していません。公開鍵の入力は不要です。")
                }
            }
            .navigationTitle("既存の鍵を登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("登録") { register() }
                        .disabled(!isValid)
                }
            }
            .onChange(of: pastedText) {
                // 貼り付けた鍵と選択したファイルのうち、後から指定した方を使う
                if !pastedText.isEmpty { file = nil }
            }
            .fileImporter(isPresented: $selectingFile, allowedContentTypes: [.item]) { result in
                handleFileSelection(result)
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

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    private var isValid: Bool {
        !trimmedName.isEmpty
            && (file != nil || !pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func handleFileSelection(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            do {
                let text = try SSHKeyImporter.readFile(at: url)
                _ = try SSHKeyImporter.inspect(text, comment: "")
                file = SelectedFile(name: url.lastPathComponent, text: text)
                pastedText = ""
            } catch let error as SSHKeyImportError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = "鍵ファイルを読み込めませんでした。"
            }
        case .failure:
            errorMessage = "鍵ファイルを読み込めませんでした。"
        }
    }

    private func register() {
        do {
            try keyStore.importKey(name: trimmedName, privateKeyText: file?.text ?? pastedText)
            dismiss()
        } catch let error as SSHKeyImportError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "鍵の保存に失敗しました。"
        }
    }
}

private struct SelectedFile {
    let name: String
    let text: String
}
