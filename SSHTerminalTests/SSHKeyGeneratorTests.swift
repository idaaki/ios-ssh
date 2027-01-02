import XCTest
import Crypto
import Citadel
@testable import SSHTerminal

final class SSHKeyGeneratorTests: XCTestCase {
    func test_generate_privateKeyPEM_detectsAsEd25519() {
        let generated = SSHKeyGenerator.generate(comment: "test-key")
        XCTAssertEqual(SSHKeyParser.detectType(pem: generated.privateKeyPEM), .ed25519)
    }

    func test_generate_privateKeyPEM_buildsAuthenticationMethod() {
        let generated = SSHKeyGenerator.generate(comment: "test-key")
        XCTAssertNoThrow(try SSHKeyParser.authenticationMethod(username: "user", keyPEM: generated.privateKeyPEM))
    }

    func test_generate_publicKey_authorizedKeysFormat() {
        let generated = SSHKeyGenerator.generate(comment: "my-comment")
        let parts = generated.publicKey.split(separator: " ").map(String.init)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[0], "ssh-ed25519")
        XCTAssertEqual(parts[2], "my-comment")
    }

    func test_generate_publicKey_wireFormatEmbedsMatchingPublicKey() throws {
        let generated = SSHKeyGenerator.generate(comment: "c")
        let privateKey = try Curve25519.Signing.PrivateKey(sshEd25519: generated.privateKeyPEM)

        let parts = generated.publicKey.split(separator: " ").map(String.init)
        let blob = try XCTUnwrap(Data(base64Encoded: parts[1]))

        // wire format: len("ssh-ed25519") + "ssh-ed25519" + len(32byte公開鍵) + 公開鍵
        let typeString = Data("ssh-ed25519".utf8)
        let typePrefixLength = 4 + typeString.count  // 15
        XCTAssertEqual(blob.count, typePrefixLength + 4 + 32)

        let typeLength = Int(blob[0]) << 24 | Int(blob[1]) << 16 | Int(blob[2]) << 8 | Int(blob[3])
        XCTAssertEqual(typeLength, typeString.count)
        XCTAssertEqual(Data(blob[4..<typePrefixLength]), typeString)

        let publicKeyLength = Int(blob[typePrefixLength]) << 24
            | Int(blob[typePrefixLength + 1]) << 16
            | Int(blob[typePrefixLength + 2]) << 8
            | Int(blob[typePrefixLength + 3])
        XCTAssertEqual(publicKeyLength, 32)

        XCTAssertEqual(Data(blob[(typePrefixLength + 4)...]), Data(privateKey.publicKey.rawRepresentation))
    }

    func test_generate_twoKeys_differ() {
        let a = SSHKeyGenerator.generate(comment: "a")
        let b = SSHKeyGenerator.generate(comment: "b")
        XCTAssertNotEqual(a.privateKeyPEM, b.privateKeyPEM)
        XCTAssertNotEqual(a.publicKey, b.publicKey)
    }

    func test_generate_emptyComment_omitsTrailingPart() {
        let generated = SSHKeyGenerator.generate(comment: "")
        XCTAssertEqual(generated.publicKey.split(separator: " ").count, 2)
        XCTAssertFalse(generated.publicKey.hasSuffix(" "))
    }

    func test_generate_anyCommentLength_buildsAuthenticationMethodAndKeepsPublicComment() {
        // 日本語の名前はUTF-8で21バイト (8で割った余りが5)
        let comments = (0...15).map { String(repeating: "a", count: $0) } + ["自宅サーバー用"]
        for comment in comments {
            let generated = SSHKeyGenerator.generate(comment: comment)
            let message = "comment: \(comment) (\(comment.utf8.count) bytes)"
            XCTAssertNoThrow(
                try SSHKeyParser.authenticationMethod(username: "user", keyPEM: generated.privateKeyPEM), message
            )
            let publicComment = generated.publicKey.split(separator: " ").dropFirst(2).joined(separator: " ")
            XCTAssertEqual(publicComment, comment, message)
        }
    }
}
