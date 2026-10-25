import XCTest
@testable import SSHTerminal

@MainActor
final class HostStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("hosts.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeHost(name: String = "test") -> Host {
        Host(name: name, hostname: "192.168.1.1", username: "user", authMethod: .password)
    }

    func test_add_persistsAcrossInstances() {
        let store = HostStore(fileURL: fileURL)
        store.add(makeHost())

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts.count, 1)
        XCTAssertEqual(reloaded.hosts.first?.name, "test")
    }

    func test_update_persistsChange() {
        var host = makeHost()
        let store = HostStore(fileURL: fileURL)
        store.add(host)

        host.name = "renamed"
        store.update(host)

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts.first?.name, "renamed")
    }

    func test_delete_removesHost() {
        let host = makeHost()
        let store = HostStore(fileURL: fileURL)
        store.add(host)
        store.delete(id: host.id)

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.hosts.isEmpty)
    }

    func test_load_missingFile_givesEmptyList() {
        let store = HostStore(fileURL: fileURL)
        XCTAssertTrue(store.hosts.isEmpty)
    }
}
