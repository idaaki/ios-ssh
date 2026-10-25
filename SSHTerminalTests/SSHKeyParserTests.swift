import XCTest
import Crypto
import Citadel
@testable import SSHTerminal

final class SSHKeyParserTests: XCTestCase {
    func test_detectType_ed25519_generatedKey() {
        let pem = Curve25519.Signing.PrivateKey().makeSSHRepresentation()
        XCTAssertEqual(SSHKeyParser.detectType(pem: pem), .ed25519)
    }

    func test_detectType_rsa_syntheticPayload() {
        var payload = Data("openssh-key-v1".utf8)
        payload.append(0)
        payload.append(Data("....ssh-rsa....".utf8))
        let pem = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        \(payload.base64EncodedString())
        -----END OPENSSH PRIVATE KEY-----
        """
        XCTAssertEqual(SSHKeyParser.detectType(pem: pem), .rsa)
    }

    func test_detectType_garbage_returnsNil() {
        XCTAssertNil(SSHKeyParser.detectType(pem: "not a key"))
    }

    func test_authenticationMethod_ed25519_buildsWithoutThrow() throws {
        let pem = Curve25519.Signing.PrivateKey().makeSSHRepresentation()
        XCTAssertNoThrow(try SSHKeyParser.authenticationMethod(username: "user", keyPEM: pem))
    }

    func test_authenticationMethod_garbage_throws() {
        XCTAssertThrowsError(try SSHKeyParser.authenticationMethod(username: "user", keyPEM: "junk")) { error in
            XCTAssertEqual(error as? SSHKeyParserError, .unrecognizedKeyType)
        }
    }
}
