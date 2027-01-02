import XCTest
@testable import SSHTerminal

final class HostTests: XCTestCase {
    func test_codable_roundTrip() throws {
        let host = Host(name: "test", hostname: "192.168.1.1", port: 2222, username: "user", authMethod: .privateKey)
        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)
        XCTAssertEqual(host, decoded)
    }

    func test_defaultValues() {
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .password)
        XCTAssertEqual(host.port, 22)
        XCTAssertNotNil(host.id)
    }

    func test_keyID_defaultsToNil() {
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .privateKey)
        XCTAssertNil(host.keyID)
    }

    func test_codable_keyID_roundTrip() throws {
        let keyID = UUID()
        var host = Host(name: "t", hostname: "h", username: "u", authMethod: .privateKey)
        host.keyID = keyID

        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)
        XCTAssertEqual(decoded.keyID, keyID)
    }

    /// keyID導入前の既存hosts.json (keyIDキーなし) がそのまま復号できること
    func test_codable_decodesLegacyJSONWithoutKeyID() throws {
        let legacy = #"{"id":"11111111-2222-3333-4444-555555555555","name":"t","hostname":"h","port":22,"username":"u","authMethod":"privateKey"}"#
        let host = try JSONDecoder().decode(Host.self, from: Data(legacy.utf8))
        XCTAssertEqual(host.authMethod, .privateKey)
        XCTAssertNil(host.keyID)
    }

    func test_jumpHostID_defaultsToNil() {
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .password)
        XCTAssertNil(host.jumpHostID)
    }

    func test_codable_jumpHostID_roundTrip() throws {
        let jumpHostID = UUID()
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .password, jumpHostID: jumpHostID)
        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)
        XCTAssertEqual(decoded.jumpHostID, jumpHostID)
        XCTAssertEqual(decoded, host)
    }

    /// jumpHostID導入前の既存hosts.json (jumpHostIDキーなし) がそのまま復号できること
    func test_codable_decodesLegacyJSONWithoutJumpHostID() throws {
        let legacy = #"{"id":"11111111-2222-3333-4444-555555555555","name":"t","hostname":"h","port":22,"username":"u","authMethod":"privateKey","keyID":"AAAAAAAA-2222-3333-4444-555555555555"}"#
        let host = try JSONDecoder().decode(Host.self, from: Data(legacy.utf8))
        XCTAssertNil(host.jumpHostID)
        XCTAssertEqual(host.keyID, UUID(uuidString: "AAAAAAAA-2222-3333-4444-555555555555"))
    }

    func test_codable_groupID_roundTrip() throws {
        let groupID = UUID()
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .password, groupID: groupID)
        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)
        XCTAssertEqual(decoded.groupID, groupID)
        XCTAssertEqual(decoded, host)
        XCTAssertNil(Host(name: "t", hostname: "h", username: "u", authMethod: .password).groupID)
    }

    // MARK: ショートカット

    func test_shortcuts_defaultsToEmpty() {
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .password)
        XCTAssertEqual(host.shortcuts, [])
    }

    /// 空白だけの項目を除き、残りは前後の空白・重複・順序をそのまま保つ
    func test_nonBlankShortcuts_removesOnlyBlankItems() {
        let shortcuts = ["ls", "", " cd /tmp ", "  ", "\t", "\n", " \r\n ", "ls", "echo \"日本語\" --all"]
        XCTAssertEqual(Host.nonBlankShortcuts(shortcuts), ["ls", " cd /tmp ", "ls", "echo \"日本語\" --all"])
        XCTAssertEqual(Host.nonBlankShortcuts(["", " "]), [])
        XCTAssertEqual(Host.nonBlankShortcuts([]), [])
    }
}
