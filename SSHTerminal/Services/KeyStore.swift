import Foundation

@MainActor
final class KeyStore: ObservableObject {
    @Published private(set) var keys: [SSHKey] = []
    private let fileURL: URL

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
    /// Keychain保存に失敗した場合は一覧へ追加しない。
    func add(_ key: SSHKey, privateKeyPEM: Data) throws {
        try KeychainStore.save(privateKeyPEM, account: KeychainStore.keyAccount(for: key.id))
        keys.append(key)
        save()
    }

    /// 名称などのメタ情報を更新する (秘密鍵は変更しない)。
    func update(_ key: SSHKey) {
        guard let index = keys.firstIndex(where: { $0.id == key.id }) else { return }
        keys[index] = key
        save()
    }

    /// 鍵を一覧とKeychainから削除する。
    func delete(id: UUID) throws {
        try KeychainStore.delete(account: KeychainStore.keyAccount(for: id))
        keys.removeAll { $0.id == id }
        save()
    }

    func key(id: UUID) -> SSHKey? {
        keys.first { $0.id == id }
    }

    private func load() {
        guard
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([SSHKey].self, from: data)
        else { return }
        keys = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(keys) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
