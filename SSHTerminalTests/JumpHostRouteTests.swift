import XCTest
@testable import SSHTerminal

final class JumpHostRouteTests: XCTestCase {
    private func makeHost(_ name: String, id: UUID = UUID(), jump: UUID? = nil) -> Host {
        Host(id: id, name: name, hostname: "\(name).example", username: "user", authMethod: .password, jumpHostID: jump)
    }

    private func assertJumps(
        for host: Host, in hosts: [Host], throw expected: JumpHostError,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try JumpHostRoute.jumps(for: host, in: hosts), file: file, line: line) {
            XCTAssertEqual($0 as? JumpHostError, expected, file: file, line: line)
        }
    }

    // MARK: - 経路

    func test_jumps_withoutJumpHost_isEmpty() throws {
        let host = makeHost("web")
        XCTAssertEqual(try JumpHostRoute.jumps(for: host, in: [host, makeHost("other")]), [])
    }

    func test_jumps_singleJump_returnsJumpHostOnly() throws {
        let bastion = makeHost("bastion")
        let web = makeHost("web", jump: bastion.id)
        XCTAssertEqual(try JumpHostRoute.jumps(for: web, in: [web, bastion]), [bastion])
    }

    /// 最初に直接つなぐ踏み台が先頭。登録順には左右されない
    func test_jumps_multipleJumps_areInConnectionOrder() throws {
        let outer = makeHost("outer")
        let middle = makeHost("middle", jump: outer.id)
        let inner = makeHost("inner", jump: middle.id)
        let web = makeHost("web", jump: inner.id)
        for hosts in [[outer, middle, inner, web], [web, inner, middle, outer], [middle, web, outer, inner]] {
            XCTAssertEqual(try JumpHostRoute.jumps(for: web, in: hosts), [outer, middle, inner])
        }
    }

    func test_jumps_sharedJumpHost_resolvesForEachHost() throws {
        let bastion = makeHost("踏み台🚀")
        let web = makeHost("web", jump: bastion.id)
        let db = makeHost("db", jump: bastion.id)
        let hosts = [bastion, web, db]
        XCTAssertEqual(try JumpHostRoute.jumps(for: web, in: hosts), [bastion])
        XCTAssertEqual(try JumpHostRoute.jumps(for: db, in: hosts), [bastion])
    }

    func test_jumps_selfReference_throwsCycle() {
        let id = UUID()
        let host = makeHost("自分", id: id, jump: id)
        assertJumps(for: host, in: [host], throw: .cycle(hostName: "自分"))
    }

    func test_jumps_cycleOfTwoOrThree_throwsCycleWithTargetName() {
        let ids = (0..<3).map { _ in UUID() }
        let two = [makeHost("a", id: ids[0], jump: ids[1]), makeHost("b", id: ids[1], jump: ids[0])]
        assertJumps(for: two[0], in: two, throw: .cycle(hostName: "a"))
        assertJumps(for: two[1], in: two, throw: .cycle(hostName: "b"))

        let three = (0..<3).map { makeHost("h\($0)", id: ids[$0], jump: ids[($0 + 1) % 3]) }
        for host in three {
            assertJumps(for: host, in: three, throw: .cycle(hostName: host.name))
        }
    }

    /// A→B→C→B。接続先のAは循環に含まれない
    func test_jumps_cycleNotContainingTarget_throwsCycleWithTargetName() {
        let b = UUID(), c = UUID()
        let hosts = [makeHost("a", jump: b), makeHost("b", id: b, jump: c), makeHost("c", id: c, jump: b)]
        assertJumps(for: hosts[0], in: hosts, throw: .cycle(hostName: "a"))
    }

    func test_jumps_unknownJumpHost_throwsNotFoundWithReferencingHostName() {
        let direct = makeHost("web", jump: UUID())
        assertJumps(for: direct, in: [direct], throw: .notFound(hostName: "web"))

        let bastion = makeHost("踏み台", jump: UUID())
        let web = makeHost("web", jump: bastion.id)
        assertJumps(for: web, in: [web, bastion], throw: .notFound(hostName: "踏み台"))
    }

    func test_errorDescription_containsHostName() throws {
        let notFound = try XCTUnwrap(JumpHostError.notFound(hostName: "本番web").errorDescription)
        let cycle = try XCTUnwrap(JumpHostError.cycle(hostName: "本番web").errorDescription)
        XCTAssertTrue(notFound.contains("本番web"), notFound)
        XCTAssertTrue(cycle.contains("本番web"), cycle)
        XCTAssertNotEqual(notFound, cycle)
    }

    // MARK: - 候補

    func test_candidates_newHost_returnsAllInRegisteredOrder() {
        let c = makeHost("c"), a = makeHost("a"), b = makeHost("b", jump: c.id)
        XCTAssertEqual(JumpHostRoute.candidates(for: nil, in: [c, a, b]), [c, a, b])
        XCTAssertEqual(JumpHostRoute.candidates(for: nil, in: []), [])
    }

    func test_candidates_excludesSelf() {
        let a = makeHost("a"), b = makeHost("b"), c = makeHost("c")
        XCTAssertEqual(JumpHostRoute.candidates(for: b.id, in: [a, b, c]), [a, c])
        XCTAssertEqual(JumpHostRoute.candidates(for: a.id, in: [a]), [])
    }

    /// 直接・間接を問わず、自身を踏み台にしているホストを選ぶと循環する
    func test_candidates_excludesHostsWhoseRoutePassesThroughSelf() {
        let a = makeHost("a")
        let b = makeHost("b", jump: a.id)
        let c = makeHost("c", jump: b.id)
        let other = makeHost("other")
        let hosts = [a, b, c, other]
        XCTAssertEqual(JumpHostRoute.candidates(for: a.id, in: hosts), [other])
        XCTAssertEqual(JumpHostRoute.candidates(for: b.id, in: hosts), [a, other])
        XCTAssertEqual(JumpHostRoute.candidates(for: c.id, in: hosts), [a, b, other])
    }

    func test_candidates_excludesUnresolvableHosts() {
        let x = UUID(), y = UUID()
        let ok = makeHost("ok")
        let cyclic = [makeHost("x", id: x, jump: y), makeHost("y", id: y, jump: x)]
        let intoCycle = makeHost("intoCycle", jump: x)
        let missing = makeHost("missing", jump: UUID())
        let viaMissing = makeHost("viaMissing", jump: missing.id)
        let editing = makeHost("editing")
        let hosts = cyclic + [intoCycle, missing, ok, viaMissing, editing]
        XCTAssertEqual(JumpHostRoute.candidates(for: nil, in: hosts), [ok, editing])
        XCTAssertEqual(JumpHostRoute.candidates(for: editing.id, in: hosts), [ok])
    }

    /// 壊れた設定のホストを編集して直せるよう、自身の設定に関係なく候補を出す
    func test_candidates_forHostWithBrokenRoute_stillReturnsOthers() {
        let ok = makeHost("ok")
        let missing = makeHost("missing", jump: UUID())
        let selfID = UUID()
        let selfReferencing = makeHost("self", id: selfID, jump: selfID)
        let hosts = [missing, ok, selfReferencing]
        XCTAssertEqual(JumpHostRoute.candidates(for: missing.id, in: hosts), [ok])
        XCTAssertEqual(JumpHostRoute.candidates(for: selfID, in: hosts), [ok])
    }
}
