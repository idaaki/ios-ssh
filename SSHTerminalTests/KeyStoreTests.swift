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
        store.update(key)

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
}
