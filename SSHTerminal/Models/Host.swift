import Foundation

enum AuthMethod: String, Codable, Equatable {
    case password
    case privateKey
}

struct Host: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var hostname: String
    var port: Int
    var username: String
    var authMethod: AuthMethod
    /// 管理鍵を使用する場合のSSHKey.id (nil = インポート鍵/パスワード)
    var keyID: UUID?
    /// 踏み台にするHost.id (nil = 直接接続)
    var jumpHostID: UUID?
    /// 所属するHostGroup.id (nil = 未分類)
    var groupID: UUID?
    /// ターミナル画面のメニューから実行するテキスト
    @EmptyIfMissing var shortcuts: [String]

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 22,
        username: String,
        authMethod: AuthMethod,
        keyID: UUID? = nil,
        jumpHostID: UUID? = nil,
        groupID: UUID? = nil,
        shortcuts: [String] = []
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.authMethod = authMethod
        self.keyID = keyID
        self.jumpHostID = jumpHostID
        self.groupID = groupID
        self.shortcuts = shortcuts
    }

    /// 空白だけの項目を除く。先頭の空白はシェルで意味を持つため、残りは入力どおりにする。
    static func nonBlankShortcuts(_ shortcuts: [String]) -> [String] {
        shortcuts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// キーがないJSONも空として読む配列。項目の追加前に保存されたhosts.jsonを読めるようにする。
@propertyWrapper
struct EmptyIfMissing: Codable, Equatable {
    var wrappedValue: [String]

    init(wrappedValue: [String]) {
        self.wrappedValue = wrappedValue
    }

    init(from decoder: Decoder) throws {
        wrappedValue = try decoder.singleValueContainer().decode([String].self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension KeyedDecodingContainer {
    /// Hostの自動生成された復号処理から、標準のdecodeの代わりに呼ばれる。
    func decode(_ type: EmptyIfMissing.Type, forKey key: Key) throws -> EmptyIfMissing {
        try decodeIfPresent(type, forKey: key) ?? EmptyIfMissing(wrappedValue: [])
    }
}
