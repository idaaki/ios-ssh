import XCTest
@testable import SSHTerminal

@MainActor
final class KeyStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL!
    private var keyID: UUID!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("keys.json")
        keyID = UUID()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        try? KeychainStore.delete(account: KeychainStore.keyAccount(for: keyID))
    }

    private func makeKey() -> SSHKey {
        SSHKey(id: keyID, name: "server-key", publicKey: "ssh-ed25519 AAAA test")
    }

    func test_add_persistsAcrossInstances() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))

        let reloaded = KeyStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.keys.count, 1)
        XCTAssertEqual(reloaded.keys.first?.name, "server-key")
    }

    func test_add_savesPrivateKeyToKeychain() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem-data".utf8))

        let loaded = try KeychainStore.load(account: KeychainStore.keyAccount(for: keyID))
        XCTAssertEqual(loaded, Data("pem-data".utf8))
    }

    func test_update_persistsNameChange() throws {
        var key = makeKey()
        let store = KeyStore(fileURL: fileURL)
        try store.add(key, privateKeyPEM: Data("pem".utf8))

        key.name = "renamed"
        try store.update(key)

        let reloaded = KeyStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.keys.first?.name, "renamed")
    }

    func test_delete_removesKeyAndKeychainEntry() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))
        try store.delete(id: keyID)

        let reloaded = KeyStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.keys.isEmpty)
        XCTAssertNil(try KeychainStore.load(account: KeychainStore.keyAccount(for: keyID)))
    }

    func test_key_findsByID() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))

        XCTAssertEqual(store.key(id: keyID)?.name, "server-key")
        XCTAssertNil(store.key(id: UUID()))
    }

    func test_load_missingFile_givesEmptyList() {
        XCTAssertTrue(KeyStore(fileURL: fileURL).keys.isEmpty)
    }

    func test_add_corruptKeysFile_throwsAndDoesNotOverwrite() throws {
        try Data("not json".utf8).write(to: fileURL)
        let store = KeyStore(fileURL: fileURL)

        XCTAssertThrowsError(try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))) { error in
            XCTAssertEqual(error as? KeyStoreError, .storeUnavailable)
        }
        // 破損ファイルは上書きされず内容が保持される
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "not json")
    }

    func test_update_corruptKeysFile_throws() throws {
        try Data("not json".utf8).write(to: fileURL)
        let store = KeyStore(fileURL: fileURL)
        XCTAssertThrowsError(try store.update(makeKey()))
    }

    func test_delete_corruptKeysFile_throws() throws {
        try Data("not json".utf8).write(to: fileURL)
        let store = KeyStore(fileURL: fileURL)
        XCTAssertThrowsError(try store.delete(id: keyID))
    }

    func test_add_unwritableFile_throwsAndRollsBack() throws {
        // fileURLにディレクトリを指定すると保存に失敗する
        let dirURL = dir.appendingPathComponent("unwritable.json")
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let store = KeyStore(fileURL: dirURL)

        XCTAssertThrowsError(try store.add(makeKey(), privateKeyPEM: Data("pem".utf8)))
        XCTAssertTrue(store.keys.isEmpty)
        // Keychainへの保存も行われていない
        XCTAssertNil(try KeychainStore.load(account: KeychainStore.keyAccount(for: keyID)))
    }

    // MARK: - 既存の鍵の登録

    func test_importKey_savesMetadataAndNormalizedPrivateKey() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.importKey(name: "office", privateKeyText: TestKeys.rsa.replacingOccurrences(of: "\n", with: "\r\n"))

        let key = try XCTUnwrap(KeyStore(fileURL: fileURL).keys.first)
        keyID = key.id
        XCTAssertEqual(key.name, "office")
        XCTAssertEqual(key.keyType, "ssh-rsa")
        XCTAssertEqual(key.publicKey, TestKeys.rsaPublic + " office")
        let saved = try KeychainStore.load(account: KeychainStore.keyAccount(for: key.id))
        XCTAssertEqual(saved, Data((TestKeys.rsa + "\n").utf8))
        XCTAssertFalse(try String(contentsOf: fileURL, encoding: .utf8).contains("PRIVATE KEY"))
    }

    func test_importKey_sameKeyWithDifferentName_throwsWithRegisteredName() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.importKey(name: "my home key", privateKeyText: TestKeys.ed25519)
        keyID = try XCTUnwrap(store.keys.first).id

        XCTAssertThrowsError(try store.importKey(name: "other", privateKeyText: TestKeys.ed25519)) { error in
            XCTAssertEqual(error as? SSHKeyImportError, .alreadyRegistered(name: "my home key"))
        }
        XCTAssertEqual(store.keys.count, 1)
    }

    func test_importKey_unusableKey_addsNothing() {
        let store = KeyStore(fileURL: fileURL)
        XCTAssertThrowsError(try store.importKey(name: "k", privateKeyText: TestKeys.encrypted))
        XCTAssertTrue(store.keys.isEmpty)
    }
}
