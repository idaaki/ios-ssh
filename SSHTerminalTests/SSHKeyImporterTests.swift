import XCTest
@testable import SSHTerminal

final class SSHKeyImporterTests: XCTestCase {
    // MARK: - 準備

    private func assertFails(
        _ text: String,
        _ expected: SSHKeyImportError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try SSHKeyImporter.inspect(text, comment: "c"), file: file, line: line) {
            XCTAssertEqual($0 as? SSHKeyImportError, expected, file: file, line: line)
        }
    }

    private func payload(_ pem: String) throws -> Data {
        let body = pem.split(separator: "\n").filter { !$0.hasPrefix("-----") }.joined()
        return try XCTUnwrap(Data(base64Encoded: body))
    }

    private func pem(_ payload: Data) -> String {
        "-----BEGIN OPENSSH PRIVATE KEY-----\n\(payload.base64EncodedString())\n-----END OPENSSH PRIVATE KEY-----\n"
    }

    private func sshString(_ data: Data) -> Data {
        withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
    }

    /// 暗号化されていない鍵を、指定した公開鍵ブロブと秘密鍵部で組み立てる
    private func pem(publicBlob: Data, privateSection: Data) -> String {
        let none = sshString(Data("none".utf8))
        let header = Data("openssh-key-v1\0".utf8) + none + none + sshString(Data()) + Data([0, 0, 0, 1])
        return pem(header + sshString(publicBlob) + sshString(privateSection))
    }

    // MARK: - 登録できる鍵

    func test_inspect_ed25519_returnsPublicKeyAndType() throws {
        let key = try SSHKeyImporter.inspect(TestKeys.ed25519, comment: "自宅 用")
        XCTAssertEqual(key.keyType, "ssh-ed25519")
        XCTAssertEqual(key.publicKey, TestKeys.ed25519Public + " 自宅 用")
        XCTAssertEqual(key.privateKeyPEM, TestKeys.ed25519 + "\n")
    }

    func test_inspect_rsa_returnsPublicKeyAndType() throws {
        let key = try SSHKeyImporter.inspect(TestKeys.rsa, comment: "")
        XCTAssertEqual(key.keyType, "ssh-rsa")
        XCTAssertEqual(key.publicKey, TestKeys.rsaPublic)
        XCTAssertEqual(key.privateKeyPEM, TestKeys.rsa + "\n")
        XCTAssertNoThrow(try SSHKeyParser.authenticationMethod(username: "user", keyPEM: key.privateKeyPEM))
    }

    func test_inspect_normalizesPastedWhitespace() throws {
        let original = TestKeys.ed25519
        let variants = [
            "CRLF": original.replacingOccurrences(of: "\n", with: "\r\n"),
            "CR": original.replacingOccurrences(of: "\n", with: "\r"),
            "前後の空白と空行": " \n\n\(original)  \n\n",
            "行頭の空白": original.split(separator: "\n").map { "  \t" + $0 }.joined(separator: "\n"),
            "行間の空行": original.replacingOccurrences(of: "\n", with: "\n\n"),
            "改行が空白": original.replacingOccurrences(of: "\n", with: " "),
            "BOM": "\u{FEFF}" + original,
        ]
        for (name, text) in variants {
            XCTAssertEqual(try SSHKeyImporter.inspect(text, comment: "").privateKeyPEM, original + "\n", name)
        }
    }

    // MARK: - 登録できない鍵

    func test_inspect_passphraseProtected() {
        assertFails(TestKeys.encrypted, .passphraseProtected)
    }

    func test_inspect_unsupportedTypes() throws {
        assertFails(TestKeys.ecdsa, .unsupportedType("ecdsa-sha2-nistp256"))
        assertFails("-----BEGIN EC PRIVATE KEY-----\nAAAA\n-----END EC PRIVATE KEY-----", .unsupportedType("ecdsa"))
        // ブロブに"ssh-ed25519"を含むが、種類は異なる
        let type = "sk-ssh-ed25519@openssh.com"
        let sk = pem(publicBlob: sshString(Data(type.utf8)) + sshString(Data(count: 32)), privateSection: Data())
        assertFails(sk, .unsupportedType(type))
    }

    func test_inspect_notOpenSSHFormat() {
        assertFails(TestKeys.rsaPEM, .notOpenSSHFormat)
        assertFails("PuTTY-User-Key-File-3: ssh-ed25519\r\nEncryption: none\r\nPublic-Lines: 2\r\nAAAAC3Nz\r\n", .notOpenSSHFormat)
        assertFails("hello", .notOpenSSHFormat)
        assertFails("", .notOpenSSHFormat)
    }

    func test_inspect_publicKey() {
        assertFails(TestKeys.ed25519Public + " test", .publicKeyGiven)
        assertFails("\n" + TestKeys.rsaPublic, .publicKeyGiven)
        assertFails("---- BEGIN SSH2 PUBLIC KEY ----\nAAAA\n---- END SSH2 PUBLIC KEY ----", .publicKeyGiven)
    }

    func test_inspect_brokenText() {
        assertFails(String(TestKeys.ed25519.dropLast(40)), .corrupted)
        assertFails(TestKeys.ed25519.replacingOccurrences(of: "-----", with: "—–"), .corrupted)
        assertFails(TestKeys.ed25519.replacingOccurrences(of: "b3Bl", with: "b3!l"), .corrupted)
        assertFails("-----END OPENSSH PRIVATE KEY----------BEGIN OPENSSH PRIVATE KEY-----", .corrupted)
        assertFails(pem(Data()), .corrupted)
    }

    func test_inspect_truncatedPayload_neverCrashes() throws {
        for source in [TestKeys.ed25519, TestKeys.rsa] {
            let payload = try payload(source)
            for length in 0..<payload.count {
                assertFails(pem(payload.prefix(length)), .corrupted)
            }
        }
        let encrypted = try payload(TestKeys.encrypted)
        for length in 0..<encrypted.count {
            XCTAssertThrowsError(try SSHKeyImporter.inspect(pem(encrypted.prefix(length)), comment: ""))
        }
    }

    func test_inspect_invalidLengths_neverCrash() throws {
        let payload = try payload(TestKeys.ed25519)
        for offset in 0..<(payload.count - 4) {
            var broken = payload
            broken.replaceSubrange(offset..<(offset + 4), with: [0xFF, 0xFF, 0xFF, 0xFF])
            // 結果は位置によって異なるため、クラッシュしないことだけを確かめる
            _ = try? SSHKeyImporter.inspect(pem(broken), comment: "")
        }
        var broken = payload
        broken.replaceSubrange(15..<19, with: [0xFF, 0xFF, 0xFF, 0xFF])
        assertFails(pem(broken), .corrupted)
    }

    func test_inspect_headerPublicKeyMismatch_isCorrupted() throws {
        for (source, line) in [(TestKeys.ed25519, TestKeys.ed25519Public), (TestKeys.rsa, TestKeys.rsaPublic)] {
            let blob = try XCTUnwrap(Data(base64Encoded: String(line.split(separator: " ")[1])))
            // 先に現れるヘッダの公開鍵だけを変える
            var broken = try payload(source)
            broken[try XCTUnwrap(broken.range(of: blob.suffix(20))).lowerBound] ^= 1
            assertFails(pem(broken), .corrupted)
        }
    }

    func test_inspect_privateKeyNotMatchingPublicKey_isCorrupted() throws {
        // Ed25519: 秘密鍵部は 種類, 公開鍵, (秘密鍵32バイト + 公開鍵) の順
        let edPublic = try XCTUnwrap(Data(base64Encoded: String(TestKeys.ed25519Public.split(separator: " ")[1]))).suffix(32)
        var edPayload = try payload(TestKeys.ed25519)
        let last = try XCTUnwrap(edPayload.range(of: edPublic, options: .backwards))
        edPayload[last.lowerBound - 1] ^= 1
        assertFails(pem(edPayload), .corrupted)

        // RSA: 秘密鍵部は n, e (010001), d の順
        var rsaPayload = try payload(TestKeys.rsa)
        let exponent = try XCTUnwrap(rsaPayload.range(of: Data([0, 0, 0, 3, 1, 0, 1]), options: .backwards))
        rsaPayload[exponent.upperBound + 50] ^= 1
        assertFails(pem(rsaPayload), .corrupted)
    }

    /// 接続時の種類の判定はバイト列の部分一致のため、このコメントの鍵はEd25519と取り違えられる
    func test_inspect_rsaWithEd25519InComment_isRejectedWithReason() {
        assertFails(TestKeys.rsaWithEd25519Comment, .misleadingComment)
    }

    // MARK: - ファイル

    func test_readFile_rejectsTooLargeFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }

        try Data(repeating: 0x41, count: SSHKeyImporter.maxFileSize).write(to: url)
        XCTAssertEqual(try SSHKeyImporter.readFile(at: url).count, SSHKeyImporter.maxFileSize)

        try Data(repeating: 0x41, count: SSHKeyImporter.maxFileSize + 1).write(to: url)
        XCTAssertThrowsError(try SSHKeyImporter.readFile(at: url)) {
            XCTAssertEqual($0 as? SSHKeyImportError, .fileTooLarge)
        }
    }
}
