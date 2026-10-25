import XCTest
@testable import SSHTerminal

final class UIColorHexTests: XCTestCase {
    func test_init_parsesValidHex() {
        let color = UIColor(hex: "#FF8000")
        XCTAssertNotNil(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(color!.getRed(&r, green: &g, blue: &b, alpha: &a))
        XCTAssertEqual(r, 1.0, accuracy: 0.01)
        XCTAssertEqual(g, 0x80 / 255.0, accuracy: 0.01)
        XCTAssertEqual(b, 0.0, accuracy: 0.01)
    }

    func test_init_acceptsNoHashAndLowercase() {
        XCTAssertNotNil(UIColor(hex: "ff8000"))
    }

    func test_init_rejectsInvalid() {
        XCTAssertNil(UIColor(hex: "xyz"))
        XCTAssertNil(UIColor(hex: "#12345"))   // 5桁
        XCTAssertNil(UIColor(hex: ""))
    }

    func test_hexString_roundTrip() {
        XCTAssertEqual(UIColor(hex: "#1A2B3C")?.hexString, "#1A2B3C")
        XCTAssertEqual(UIColor.red.hexString, "#FF0000")
    }
}
