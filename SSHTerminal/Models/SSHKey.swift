import Foundation

struct SSHKey: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var keyType: String
    var publicKey: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        keyType: String = "ssh-ed25519",
        publicKey: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.keyType = keyType
        self.publicKey = publicKey
        self.createdAt = createdAt
    }
}
