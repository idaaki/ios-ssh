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

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 22,
        username: String,
        authMethod: AuthMethod,
        keyID: UUID? = nil,
        jumpHostID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.authMethod = authMethod
        self.keyID = keyID
        self.jumpHostID = jumpHostID
    }
}
