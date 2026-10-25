import Foundation
import Crypto
import Citadel
import NIOSSH

enum SSHKeyType: Equatable {
    case ed25519
    case rsa
}

enum SSHKeyParserError: Error, Equatable {
    case unrecognizedKeyType
}

enum SSHKeyParser {
    /// OpenSSH形式秘密鍵のタイプを、base64デコード後のバイト列に含まれる
    /// タイプ文字列 ("ssh-ed25519" / "ssh-rsa") で判定する。
    static func detectType(pem: String) -> SSHKeyType? {
        guard
            let begin = pem.range(of: "-----BEGIN OPENSSH PRIVATE KEY-----"),
            let end = pem.range(of: "-----END OPENSSH PRIVATE KEY-----"),
            begin.upperBound <= end.lowerBound
        else { return nil }

        let body = pem[begin.upperBound..<end.lowerBound]
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let data = Data(base64Encoded: body) else { return nil }

        if data.range(of: Data("ssh-ed25519".utf8)) != nil { return .ed25519 }
        if data.range(of: Data("ssh-rsa".utf8)) != nil { return .rsa }
        return nil
    }

    /// パスフレーズ付き鍵は非対応 (Citadelのパースがthrowする → 接続時エラーになる)
    static func authenticationMethod(username: String, keyPEM: String) throws -> SSHAuthenticationMethod {
        switch detectType(pem: keyPEM) {
        case .ed25519:
            return .ed25519(username: username, privateKey: try Curve25519.Signing.PrivateKey(sshEd25519: keyPEM))
        case .rsa:
            return .rsa(username: username, privateKey: try Insecure.RSA.PrivateKey(sshRsa: keyPEM))
        case nil:
            throw SSHKeyParserError.unrecognizedKeyType
        }
    }
}
