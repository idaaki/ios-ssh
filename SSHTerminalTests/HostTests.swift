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
}
