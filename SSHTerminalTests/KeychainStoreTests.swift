import XCTest
@testable import SSHTerminal

final class KeychainStoreTests: XCTestCase {
    private var account: String!

    override func setUp() {
        account = "test-" + UUID().uuidString
    }

    override func tearDown() {
        try? KeychainStore.delete(account: account)
    }

    func test_saveAndLoad_roundTrip() throws {
        try KeychainStore.save(Data("secret".utf8), account: account)
        let loaded = try KeychainStore.load(account: account)
        XCTAssertEqual(loaded, Data("secret".utf8))
    }

    func test_load_missingAccount_returnsNil() throws {
        XCTAssertNil(try KeychainStore.load(account: account))
    }

    func test_save_overwritesExistingValue() throws {
        try KeychainStore.save(Data("old".utf8), account: account)
        try KeychainStore.save(Data("new".utf8), account: account)
        XCTAssertEqual(try KeychainStore.load(account: account), Data("new".utf8))
    }

    func test_delete_removesValue() throws {
        try KeychainStore.save(Data("x".utf8), account: account)
        try KeychainStore.delete(account: account)
        XCTAssertNil(try KeychainStore.load(account: account))
    }

    func test_passwordHelpers_roundTrip() throws {
        let id = UUID()
        defer { try? KeychainStore.delete(account: id.uuidString) }
        try KeychainStore.savePassword("p@ss", for: id)
        XCTAssertEqual(try KeychainStore.loadPassword(for: id), "p@ss")
    }

    func test_keyAccount_usesKeyPrefix() {
        let id = UUID()
        XCTAssertEqual(KeychainStore.keyAccount(for: id), "key.\(id.uuidString)")
    }
}
