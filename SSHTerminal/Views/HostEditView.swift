import SwiftUI
import UniformTypeIdentifiers

struct HostEditView: View {
    let store: HostStore
    let keyStore: KeyStore
    let groupStore: HostGroupStore
    let existing: Host?

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var hostname: String
    @State private var portText: String
    @State private var username: String
    @State private var authMethod: AuthMethod
    @State private var password = ""
    @State private var keyData: Data?
    @State private var keyFileName: String?
    @State private var keyImported: Bool
    @State private var selectedKeyID: UUID?
    @State private var jumpHostID: UUID?
    @State private var groupID: UUID?
    @State private var shortcuts: [EditingShortcut]
    @State private var importingKey = false
    @State private var errorMessage: String?

    init(store: HostStore, keyStore: KeyStore, groupStore: HostGroupStore, existing: Host?) {
        self.store = store
        self.keyStore = keyStore
        self.groupStore = groupStore
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _hostname = State(initialValue: existing?.hostname ?? "")
        _portText = State(initialValue: String(existing?.port ?? 22))
        _username = State(initialValue: existing?.username ?? "")
        _authMethod = State(initialValue: existing?.authMethod ?? .password)
        _keyImported = State(initialValue: existing != nil && existing!.authMethod == .privateKey && existing!.keyID == nil)
        _selectedKeyID = State(initialValue: existing?.keyID)
        _jumpHostID = State(initialValue: existing?.jumpHostID)
        _groupID = State(initialValue: existing?.groupID)
        _shortcuts = State(initialValue: (existing?.shortcuts ?? []).map { EditingShortcut(text: $0) })
    }

    var body: some View {
        Form {
            Section("接続先") {
                TextField("名前 (例: 自宅サーバ)", text: $name)
                TextField("ホスト (IPアドレス/ホスト名)", text: $hostname)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("ポート", text: $portText)
                    .keyboardType(.numberPad)
                TextField("ユーザ名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            if !groupStore.groups.isEmpty {
                Section {
                    Picker("グループ", selection: groupSelection) {
                        Text("未分類").tag(UUID?.none)
                        ForEach(groupStore.groups) { group in
                            Text(group.name).tag(Optional(group.id))
                        }
                    }
                }
            }

            Section {
                Picker("踏み台 (ProxyJump)", selection: $jumpHostID) {
                    Text("なし").tag(UUID?.none)
                    ForEach(jumpHostCandidates) { host in
                        Text(host.name).tag(Optional(host.id))
                    }
                    // 参照先不明や循環の設定を、気付かないうちに「なし」へ変えない
                    if let jumpHostID, !jumpHostCandidates.contains(where: { $0.id == jumpHostID }) {
                        Text("利用できない踏み台").tag(Optional(jumpHostID))
                    }
                }
            }

            Section("認証") {
                Picker("認証方式", selection: $authMethod) {
                    Text("パスワード").tag(AuthMethod.password)
                    Text("秘密鍵").tag(AuthMethod.privateKey)
                }

                switch authMethod {
                case .password:
                    SecureField(
                        existing == nil ? "パスワード" : "パスワード (変更する場合のみ入力)",
                        text: $password
                    )
                case .privateKey:
                    if !keyStore.keys.isEmpty {
                        Menu {
                            ForEach(keyStore.keys) { key in
                                Button(key.name) {
                                    selectedKeyID = key.id
                                    keyData = nil
                                    keyImported = false
                                }
                            }
                        } label: {
                            HStack {
                                Text(selectedKey?.name ?? "管理鍵を選択")
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    HStack {
                        Button(keyImported ? (keyFileName ?? "インポート済み") : "鍵ファイルを選択") {
                            importingKey = true
                        }
                        if keyImported {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
            }

            Section("ショートカット") {
                ForEach(shortcuts) { shortcut in
                    ShortcutTextField(text: shortcut.text) { updateShortcut(shortcut.id, text: $0) }
                }
                .onDelete { shortcuts.remove(atOffsets: $0) }
                Button("ショートカットを追加") {
                    shortcuts.append(EditingShortcut(text: ""))
                }
            }
        }
        .navigationTitle(existing == nil ? "ホストを追加" : "ホストを編集")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("キャンセル") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save() }
                    .disabled(!isValid)
            }
        }
        .fileImporter(isPresented: $importingKey, allowedContentTypes: [.item]) { result in
            handleKeyImport(result)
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

    private var selectedKey: SSHKey? {
        selectedKeyID.flatMap { keyStore.key(id: $0) }
    }

    /// 見つからないグループは未分類と表示する。選び直さない限り、元のidを保つ。
    private var groupSelection: Binding<UUID?> {
        Binding(
            get: { groupStore.groups.contains { $0.id == groupID } ? groupID : nil },
            set: { groupID = $0 }
        )
    }

    private var jumpHostCandidates: [Host] {
        JumpHostRoute.candidates(for: existing?.id, in: store.hosts)
    }

    private var isValid: Bool {
        guard
            !name.trimmingCharacters(in: .whitespaces).isEmpty,
            !hostname.trimmingCharacters(in: .whitespaces).isEmpty,
            !username.isEmpty,
            let port = Int(portText), (1...65535).contains(port)
        else { return false }

        let authChanged = existing != nil && existing!.authMethod != authMethod
        switch authMethod {
        case .password:
            // 認証方式を切り替えた場合は新しいパスワードが必須
            return !password.isEmpty || (existing != nil && !authChanged)
        case .privateKey:
            return keyImported || selectedKeyID != nil
        }
    }

    private func handleKeyImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url),
                  SSHKeyParser.detectType(pem: String(decoding: data, as: UTF8.self)) != nil
            else {
                errorMessage = "鍵ファイルを読み込めませんでした。OpenSSH形式の秘密鍵 (ed25519/RSA) を選択してください。"
                return
            }
            keyData = data
            keyImported = true
            keyFileName = url.lastPathComponent
            selectedKeyID = nil
        case .failure:
            errorMessage = "鍵ファイルを読み込めませんでした。"
        }
    }

    /// 行の削除後に、外れる入力欄から遅れて届く変更は無視する。
    private func updateShortcut(_ id: EditingShortcut.ID, text: String) {
        guard let index = shortcuts.firstIndex(where: { $0.id == id }) else { return }
        shortcuts[index].text = text
    }

    private func save() {
        let host = Host(
            id: existing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespaces),
            hostname: hostname.trimmingCharacters(in: .whitespaces),
            port: Int(portText) ?? 22,
            username: username,
            authMethod: authMethod,
            keyID: authMethod == .privateKey ? selectedKeyID : nil,
            jumpHostID: jumpHostID,
            groupID: groupID,
            shortcuts: Host.nonBlankShortcuts(shortcuts.map(\.text))
        )

        do {
            switch authMethod {
            case .password where !password.isEmpty:
                try KeychainStore.savePassword(password, for: host.id)
            case .privateKey where selectedKeyID != nil:
                // 管理鍵を使用 (秘密鍵は鍵管理側で保存済み)。旧インポート鍵が残っていれば掃除
                try? KeychainStore.delete(account: host.id.uuidString)
            case .privateKey where keyData != nil:
                try KeychainStore.save(keyData!, account: host.id.uuidString)
            default:
                break
            }

            if existing != nil {
                store.update(host)
            } else {
                store.add(host)
            }
            dismiss()
        } catch {
            errorMessage = "認証情報の保存に失敗しました。"
        }
    }
}

/// 編集中のショートカット。同じテキストの行を区別するためにidを持つ。
private struct EditingShortcut: Identifiable {
    let id = UUID()
    var text: String
}
