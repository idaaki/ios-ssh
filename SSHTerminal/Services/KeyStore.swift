import Foundation

enum KeyStoreError: LocalizedError, Equatable {
    /// keys.jsonが存在するのに復号できない状態での操作 (保存による上書きを防ぐ)
    case storeUnavailable

    var errorDescription: String? {
        switch self {
        case .storeUnavailable:
            return "鍵一覧の読み込みに失敗したため、鍵の保存・変更はできません。"
        }
    }
}

@MainActor
final class KeyStore: ObservableObject {
    @Published private(set) var keys: [SSHKey] = []
    private let fileURL: URL
    /// keys.jsonが存在するのに復号できない場合true (保存による破壊を防ぐ)
    private var loadFailed = false

    init(fileURL: URL = KeyStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    nonisolated static func defaultFileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("keys.json")
    }

    /// 鍵を追加し、秘密鍵PEMをKeychainへ保存する。
    /// JSON保存→Keychain保存の順で行い、失敗時は一覧をロールバックする。
    func add(_ key: SSHKey, privateKeyPEM: Data) throws {
        try preflight()
        keys.append(key)
        do {
            try save()
        } catch {
            keys.removeAll { $0.id == key.id }
            throw error
        }
        do {
            try KeychainStore.save(privateKeyPEM, account: KeychainStore.keyAccount(for: key.id))
        } catch {
            keys.removeAll { $0.id == key.id }
            try? save()
            throw error
        }
    }

    /// 既存の秘密鍵を検査して登録する。登録できない理由はSSHKeyImportErrorで返す。
    func importKey(name: String, privateKeyText: String) throws {
        let imported = try SSHKeyImporter.inspect(privateKeyText, comment: name)
        // コメントは名前によって変わるため、公開鍵の本体 (2番目の項目) だけを比べる
        func body(_ publicKey: String) -> Substring? { publicKey.split(separator: " ").dropFirst().first }
        if let registered = keys.first(where: { body($0.publicKey) == body(imported.publicKey) }) {
            throw SSHKeyImportError.alreadyRegistered(name: registered.name)
        }
        try add(
            SSHKey(name: name, keyType: imported.keyType, publicKey: imported.publicKey),
            privateKeyPEM: Data(imported.privateKeyPEM.utf8)
        )
    }

    /// 名称などのメタ情報を更新する (秘密鍵は変更しない)。
    func update(_ key: SSHKey) throws {
        try preflight()
        guard let index = keys.firstIndex(where: { $0.id == key.id }) else { return }
        let previous = keys[index]
        keys[index] = key
        do {
            try save()
        } catch {
            keys[index] = previous
            throw error
        }
    }

    /// 鍵を一覧から削除してから、Keychainの秘密鍵を削除する。
    /// Keychain削除に失敗した場合は一覧からは消えた状態になるが、
    /// 使用できない参照が残るより孤立した秘密鍵が残る方が安全なためこの順序とする。
    func delete(id: UUID) throws {
        try preflight()
        keys.removeAll { $0.id == id }
        do {
            try save()
        } catch {
            load()
            throw error
        }
        try KeychainStore.delete(account: KeychainStore.keyAccount(for: id))
    }

    func key(id: UUID) -> SSHKey? {
        keys.first { $0.id == id }
    }

    private func load() {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            // ファイルなし等は空一覧として扱う
            keys = []
            loadFailed = false
            return
        }
        do {
            keys = try JSONDecoder().decode([SSHKey].self, from: data)
            loadFailed = false
        } catch {
            // ファイルは存在するが復号できない → 保存による上書きを禁止
            keys = []
            loadFailed = true
        }
    }

    private func save() throws {
        let data = try JSONEncoder().encode(keys)
        try data.write(to: fileURL, options: .atomic)
    }

    private func preflight() throws {
        if loadFailed { throw KeyStoreError.storeUnavailable }
    }
}
