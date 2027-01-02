import Foundation
import Crypto
import Citadel

enum SSHKeyGenerator {
    struct GeneratedKey {
        let privateKeyPEM: String
        let publicKey: String
    }

    /// Ed25519鍵ペアを生成する。秘密鍵はOpenSSH形式、公開鍵はauthorized_keys形式。
    static func generate(comment: String) -> GeneratedKey {
        let privateKey = Curve25519.Signing.PrivateKey()
        // Citadelは秘密鍵部が8の倍数長になるコメントだと余分なパディングを付け、自身で読めない鍵を作る。
        // 秘密鍵内のコメントは使わないため、常に正しい長さになる空にする。
        let pem = privateKey.makeSSHRepresentation(comment: "")
        return GeneratedKey(privateKeyPEM: pem, publicKey: publicKeyLine(for: privateKey, comment: comment))
    }

    /// authorized_keys形式の公開鍵行 ("ssh-ed25519 <base64> <comment>") を構築する。
    /// base64部分は SSH wire format: len前置き文字列 "ssh-ed25519" + len前置き32バイト公開鍵。
    private static func publicKeyLine(for privateKey: Curve25519.Signing.PrivateKey, comment: String) -> String {
        var blob = Data()
        func appendSSHString(_ data: Data) {
            withUnsafeBytes(of: UInt32(data.count).bigEndian) { blob.append(contentsOf: $0) }
            blob.append(data)
        }
        appendSSHString(Data("ssh-ed25519".utf8))
        appendSSHString(Data(privateKey.publicKey.rawRepresentation))

        var line = "ssh-ed25519 \(blob.base64EncodedString())"
        if !comment.isEmpty {
            line += " \(comment)"
        }
        return line
    }
}
