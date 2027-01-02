import Foundation
import Crypto
import Citadel
import NIOSSH

/// 秘密鍵を登録できない理由。秘密鍵の中身は含めない。
enum SSHKeyImportError: LocalizedError, Equatable {
    case passphraseProtected
    case notOpenSSHFormat
    case unsupportedType(String)
    case publicKeyGiven
    case corrupted
    /// コメントに別の種類の名前があり、接続時のSSHKeyParser.detectTypeが種類を取り違える
    case misleadingComment
    case fileTooLarge
    case alreadyRegistered(name: String)

    var errorDescription: String? {
        switch self {
        case .passphraseProtected:
            return "パスフレーズ付きの鍵には対応していません。パソコンで鍵のコピーを作り、「ssh-keygen -p -f 鍵ファイル」でパスフレーズを空にしてから登録してください。"
        case .notOpenSSHFormat:
            return "OpenSSH形式の秘密鍵ではありません。パソコンで鍵のコピーを作り、「ssh-keygen -p -f 鍵ファイル」でOpenSSH形式に変換してから登録してください。PuTTYの鍵は、PuTTYgenでOpenSSH形式に書き出してください。"
        case .unsupportedType(let type):
            return "この種類の鍵 (\(type)) には対応していません。Ed25519かRSAの鍵を登録してください。"
        case .publicKeyGiven:
            return "これは公開鍵です。対になる秘密鍵 (ファイル名に .pub が付かない方) を登録してください。"
        case .corrupted:
            return "秘密鍵が壊れているか、途中で切れています。「-----BEGIN」の行から「-----END」の行まで、全体をコピーし直してください。"
        case .misleadingComment:
            return "鍵のコメントに別の種類の鍵の名前が含まれているため、接続に使えません。パソコンで「ssh-keygen -c -f 鍵ファイル」を実行し、コメントを変えてから登録してください。"
        case .fileTooLarge:
            return "ファイルが大きすぎます。秘密鍵のファイルを選択してください。"
        case .alreadyRegistered(let name):
            return "この鍵は「\(name)」として登録済みです。"
        }
    }
}

enum SSHKeyImporter {
    struct ImportedKey {
        let privateKeyPEM: String
        let publicKey: String
        let keyType: String
    }

    /// 読み込む鍵ファイルの上限。RSA 16384bitの秘密鍵でも約13KBに収まる。
    static let maxFileSize = 64 * 1024

    private static let beginMarker = "-----BEGIN OPENSSH PRIVATE KEY-----"
    private static let endMarker = "-----END OPENSSH PRIVATE KEY-----"
    private static let magic = Data("openssh-key-v1\0".utf8)
    private static let pemLineLength = 70

    /// 鍵ファイルを読み込む。上限を超えるファイルは、全体を読み込まずに断る。
    static func readFile(at url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxFileSize + 1) ?? Data()
        guard data.count <= maxFileSize else { throw SSHKeyImportError.fileTooLarge }
        return String(decoding: data, as: UTF8.self)
    }

    /// 秘密鍵のテキストを検査し、正規化したPEMと、authorized_keys形式の公開鍵を返す。
    /// 接続に使えない鍵は、理由を示すSSHKeyImportErrorをthrowする。
    static func inspect(_ text: String, comment: String) throws -> ImportedKey {
        let payload = try decodePayload(text)
        guard payload.starts(with: magic) else { throw SSHKeyImportError.corrupted }

        var header = SSHWireReader(payload.dropFirst(magic.count))
        guard
            let cipherName = header.readString(),
            let kdfName = header.readString(),
            header.readString() != nil, // kdfoptions
            header.readUInt32() == 1, // 鍵の数は常に1
            let publicBlob = header.readString(),
            let privateSection = header.readString()
        else { throw SSHKeyImportError.corrupted }

        var publicReader = SSHWireReader(publicBlob)
        guard
            let typeData = publicReader.readString(),
            let typeName = String(data: typeData, encoding: .utf8),
            isKeyTypeName(typeName)
        else { throw SSHKeyImportError.corrupted }

        let type: SSHKeyType
        switch typeName {
        case "ssh-ed25519": type = .ed25519
        case "ssh-rsa": type = .rsa
        default: throw SSHKeyImportError.unsupportedType(typeName)
        }

        let none = Data("none".utf8)
        guard cipherName == none, kdfName == none else { throw SSHKeyImportError.passphraseProtected }

        var privateReader = SSHWireReader(privateSection)
        guard
            header.isAtEnd,
            let check = privateReader.readUInt32(),
            privateReader.readUInt32() == check,
            privateReader.readString() == typeData,
            publicKeysMatch(type, publicReader: &publicReader, privateReader: &privateReader)
        else { throw SSHKeyImportError.corrupted }

        let pem = makePEM(payload)
        guard SSHKeyParser.detectType(pem: pem) == type else { throw SSHKeyImportError.misleadingComment }
        guard isUsable(pem: pem, type: type, publicBlob: publicBlob) else { throw SSHKeyImportError.corrupted }

        var line = "\(typeName) \(publicBlob.base64EncodedString())"
        if !comment.isEmpty {
            line += " \(comment)"
        }
        return ImportedKey(privateKeyPEM: pem, publicKey: line, keyType: typeName)
    }

    /// 貼り付けで入る改行や空白の違いを吸収して、PEMの中身を取り出す。
    private static func decodePayload(_ text: String) throws -> Data {
        guard let begin = text.range(of: beginMarker, options: .literal) else {
            throw reasonForMissingMarker(text)
        }
        guard let end = text.range(of: endMarker, options: .literal, range: begin.upperBound..<text.endIndex) else {
            throw SSHKeyImportError.corrupted
        }
        let body = text[begin.upperBound..<end.lowerBound].filter { !$0.isWhitespace }
        guard let payload = Data(base64Encoded: String(body)) else { throw SSHKeyImportError.corrupted }
        return payload
    }

    private static func reasonForMissingMarker(_ text: String) -> SSHKeyImportError {
        if text.contains("OPENSSH PRIVATE KEY") { return .corrupted }
        if text.contains("BEGIN EC PRIVATE KEY") { return .unsupportedType("ecdsa") }
        if text.contains("BEGIN DSA PRIVATE KEY") { return .unsupportedType("ssh-dss") }

        // 公開鍵の行は、種類の名前の次に、base64の公開鍵 (長さの上位バイトが0のため必ずAAAAで始まる) が続く
        let words = text.split(whereSeparator: \.isWhitespace)
        let hasPublicKeyLine = zip(words, words.dropFirst()).contains { type, key in
            isKeyTypeName(String(type)) && key.hasPrefix("AAAA")
        }
        if hasPublicKeyLine || text.contains(" PUBLIC KEY") { return .publicKeyGiven }
        return .notOpenSSHFormat
    }

    private static func isKeyTypeName(_ name: String) -> Bool {
        ["ssh-", "ecdsa-", "sk-"].contains { name.hasPrefix($0) }
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-@.".contains($0)) }
    }

    /// ヘッダと秘密鍵部の公開鍵が一致するか。どちらも種類の名前の直後から読む。
    private static func publicKeysMatch(
        _ type: SSHKeyType,
        publicReader: inout SSHWireReader,
        privateReader: inout SSHWireReader
    ) -> Bool {
        switch type {
        case .ed25519:
            guard let key = publicReader.readString(), publicReader.isAtEnd else { return false }
            return privateReader.readString() == key
        case .rsa:
            // ヘッダはe, n、秘密鍵部はn, eの順に並ぶ
            guard
                let exponent = publicReader.readString(),
                let modulus = publicReader.readString(),
                publicReader.isAtEnd
            else { return false }
            return privateReader.readString() == modulus && privateReader.readString() == exponent
        }
    }

    /// 接続時と同じ処理で解析でき、秘密鍵と公開鍵が対になっているか。
    private static func isUsable(pem: String, type: SSHKeyType, publicBlob: Data) -> Bool {
        do {
            _ = try SSHKeyParser.authenticationMethod(username: "", keyPEM: pem)
            switch type {
            case .ed25519:
                let derived = try Curve25519.Signing.PrivateKey(sshEd25519: pem).publicKey.rawRepresentation
                return publicBlob.suffix(derived.count) == derived
            case .rsa:
                let privateKey = try Insecure.RSA.PrivateKey(sshRsa: pem)
                let message = Data("key-check".utf8)
                let signature: Insecure.RSA.Signature = try privateKey.signature(for: message)
                return privateKey.publicKey.isValidSignature(signature, for: message)
            }
        } catch {
            return false
        }
    }

    private static func makePEM(_ payload: Data) -> String {
        let base64 = Array(payload.base64EncodedString())
        let lines = stride(from: 0, to: base64.count, by: pemLineLength).map {
            String(base64[$0..<min($0 + pemLineLength, base64.count)])
        }
        return ([beginMarker] + lines + [endMarker]).joined(separator: "\n") + "\n"
    }
}

/// SSHのバイト列を先頭から読む。長さが足りない場合はnilを返す。
private struct SSHWireReader {
    private var rest: Data

    init(_ data: Data) {
        rest = data
    }

    var isAtEnd: Bool { rest.isEmpty }

    mutating func readUInt32() -> UInt32? {
        guard rest.count >= 4 else { return nil }
        let value = rest.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        rest = rest.dropFirst(4)
        return value
    }

    /// 長さ (4バイト) が前に付いたバイト列
    mutating func readString() -> Data? {
        guard let length = readUInt32(), rest.count >= Int(length) else { return nil }
        let value = rest.prefix(Int(length))
        rest = rest.dropFirst(Int(length))
        return value
    }
}
