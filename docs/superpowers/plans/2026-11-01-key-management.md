# 鍵管理機能 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** アプリ内でEd25519鍵ペアを生成・管理し、生成した鍵をホストの認証に使えるようにする。

**Architecture:** `SSHKeyGenerator` で鍵ペア生成 (Citadelの `makeSSHRepresentation` でPEM化、公開鍵行は自前構築)。`SSHKey` モデル + `KeyStore` (keys.json永続化、秘密鍵PEMはKeychain `key.<UUID>` アカウント) で管理。`Host.keyID` 追加で管理鍵を参照し、既存のファイルインポート鍵と併存。

**Tech Stack:** Swift / SwiftUI (iOS 17+), Citadel 0.12.x, swift-crypto, XCTest

**Spec:** `docs/superpowers/specs/2026-11-01-key-management-design.md` (本計画はspecとともに読むこと)

## Global Constraints

- iOS 17.0, SWIFT_VERSION 5.0, UIテキストは日本語
- **新規ファイル追加後は必ず `xcodegen generate` を実行** (`sources: [SSHTerminal]` 自動取り込み)
- xcodebuildには `-skipPackagePluginValidation -skipMacroValidation` 必須
- シミュレータ destination: `-destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C'` (iPhone 16 Pro)
- DerivedData: `-derivedDataPath ./DerivedData` (パッケージチェックアウト済み)
- テスト・ビルドコマンド (全体):
  - テスト: `xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation`
  - ビルド: `xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation build`
  - 個別テスト: 上記テストコマンドに `-only-testing:SSHTerminalTests/<テストクラス名>` を付与
- コミットメッセージは日本語 + 種別prefix (feat:/test:/fix:)。既存履歴スタイルに従う

---

### Task 1: SSHKeyGenerator (鍵ペア生成)

**Files:**
- Create: `SSHTerminal/Services/SSHKeyGenerator.swift`
- Test: `SSHTerminalTests/SSHKeyGeneratorTests.swift`

**Interfaces:**
- Consumes: 既存 `SSHKeyParser.detectType(pem:)` / `SSHKeyParser.authenticationMethod(username:keyPEM:)` (検証用)。Citadelの `Curve25519.Signing.PrivateKey.makeSSHRepresentation(comment:)` (public API)
- Produces:
  - `enum SSHKeyGenerator`
  - `struct SSHKeyGenerator.GeneratedKey { let privateKeyPEM: String; let publicKey: String }`
  - `static func generate(comment: String) -> SSHKeyGenerator.GeneratedKey` (非throw)

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/SSHKeyGeneratorTests.swift` を作成:

```swift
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
}
```

- [ ] **Step 2: xcodegen + 失敗を確認**

```bash
xcodegen generate
xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation -only-testing:SSHTerminalTests/SSHKeyGeneratorTests
```

Expected: FAIL (コンパイルエラー `Cannot find 'SSHKeyGenerator' in scope`)

- [ ] **Step 3: 実装**

`SSHTerminal/Services/SSHKeyGenerator.swift` を作成:

```swift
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
        let pem = privateKey.makeSSHRepresentation(comment: comment)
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
```

- [ ] **Step 4: パスを確認**

Step 2と同じコマンド。Expected: PASS (全6テスト)

- [ ] **Step 5: コミット**

```bash
git add SSHTerminal/Services/SSHKeyGenerator.swift SSHTerminalTests/SSHKeyGeneratorTests.swift SSHTerminal.xcodeproj/project.pbxproj
git commit -m "feat: Ed25519鍵ペア生成 (SSHKeyGenerator)"
```

---

### Task 2: SSHKeyモデル + KeyStore

**Files:**
- Create: `SSHTerminal/Models/SSHKey.swift`
- Create: `SSHTerminal/Services/KeyStore.swift`
- Modify: `SSHTerminal/Services/KeychainStore.swift` (keyAccountヘルパー追加)
- Test: `SSHTerminalTests/KeyStoreTests.swift` (新規)
- Test: `SSHTerminalTests/KeychainStoreTests.swift` (1テスト追加)

**Interfaces:**
- Consumes: 既存 `KeychainStore.save(_:account:)` / `load(account:)` / `delete(account:)`
- Produces:
  - `struct SSHKey: Codable, Identifiable, Equatable` — `var id: UUID; var name: String; var keyType: String; var publicKey: String; var createdAt: Date`、init既定値: `id: UUID()`, `keyType: "ssh-ed25519"`, `createdAt: Date()`
  - `@MainActor final class KeyStore: ObservableObject` — `@Published private(set) var keys: [SSHKey]`、`init(fileURL: URL = KeyStore.defaultFileURL())`、`nonisolated static func defaultFileURL() -> URL` (keys.json)、`func add(_ key: SSHKey, privateKeyPEM: Data) throws`、`func update(_ key: SSHKey)`、`func delete(id: UUID) throws`、`func key(id: UUID) -> SSHKey?`
  - `KeychainStore.keyAccount(for keyID: UUID) -> String` — `"key.<uuid>"` (Task 6, 7で使用)

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/KeyStoreTests.swift` を作成:

```swift
import XCTest
@testable import SSHTerminal

@MainActor
final class KeyStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL!
    private var keyID: UUID!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("keys.json")
        keyID = UUID()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        try? KeychainStore.delete(account: KeychainStore.keyAccount(for: keyID))
    }

    private func makeKey() -> SSHKey {
        SSHKey(id: keyID, name: "server-key", publicKey: "ssh-ed25519 AAAA test")
    }

    func test_add_persistsAcrossInstances() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))

        let reloaded = KeyStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.keys.count, 1)
        XCTAssertEqual(reloaded.keys.first?.name, "server-key")
    }

    func test_add_savesPrivateKeyToKeychain() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem-data".utf8))

        let loaded = try KeychainStore.load(account: KeychainStore.keyAccount(for: keyID))
        XCTAssertEqual(loaded, Data("pem-data".utf8))
    }

    func test_update_persistsNameChange() throws {
        var key = makeKey()
        let store = KeyStore(fileURL: fileURL)
        try store.add(key, privateKeyPEM: Data("pem".utf8))

        key.name = "renamed"
        store.update(key)

        let reloaded = KeyStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.keys.first?.name, "renamed")
    }

    func test_delete_removesKeyAndKeychainEntry() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))
        try store.delete(id: keyID)

        let reloaded = KeyStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.keys.isEmpty)
        XCTAssertNil(try KeychainStore.load(account: KeychainStore.keyAccount(for: keyID)))
    }

    func test_key_findsByID() throws {
        let store = KeyStore(fileURL: fileURL)
        try store.add(makeKey(), privateKeyPEM: Data("pem".utf8))

        XCTAssertEqual(store.key(id: keyID)?.name, "server-key")
        XCTAssertNil(store.key(id: UUID()))
    }

    func test_load_missingFile_givesEmptyList() {
        XCTAssertTrue(KeyStore(fileURL: fileURL).keys.isEmpty)
    }
}
```

`SSHTerminalTests/KeychainStoreTests.swift` のクラス末尾 (`test_passwordHelpers_roundTrip` の後) に追加:

```swift
    func test_keyAccount_usesKeyPrefix() {
        let id = UUID()
        XCTAssertEqual(KeychainStore.keyAccount(for: id), "key.\(id.uuidString)")
    }
```

- [ ] **Step 2: xcodegen + 失敗を確認**

```bash
xcodegen generate
xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation -only-testing:SSHTerminalTests/KeyStoreTests -only-testing:SSHTerminalTests/KeychainStoreTests
```

Expected: FAIL (コンパイルエラー `Cannot find 'SSHKey' / 'KeyStore' / 'keyAccount'`)

- [ ] **Step 3: 実装**

`SSHTerminal/Models/SSHKey.swift` を作成:

```swift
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
```

`SSHTerminal/Services/KeychainStore.swift` の `loadPassword(for:)` の後に追加:

```swift
    /// 管理鍵の秘密鍵を保存するKeychainアカウント。
    /// ホスト直保存 (account = host UUID) と名前空間を分離する。
    static func keyAccount(for keyID: UUID) -> String {
        "key.\(keyID.uuidString)"
    }
```

`SSHTerminal/Services/KeyStore.swift` を作成:

```swift
import Foundation

@MainActor
final class KeyStore: ObservableObject {
    @Published private(set) var keys: [SSHKey] = []
    private let fileURL: URL

    init(fileURL: URL = KeyStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    nonisolated static func defaultFileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("keys.json")
    }

    /// 鍵を追加し、秘密鍵PEMをKeychainへ保存する。
    /// Keychain保存に失敗した場合は一覧へ追加しない。
    func add(_ key: SSHKey, privateKeyPEM: Data) throws {
        try KeychainStore.save(privateKeyPEM, account: KeychainStore.keyAccount(for: key.id))
        keys.append(key)
        save()
    }

    /// 名称などのメタ情報を更新する (秘密鍵は変更しない)。
    func update(_ key: SSHKey) {
        guard let index = keys.firstIndex(where: { $0.id == key.id }) else { return }
        keys[index] = key
        save()
    }

    /// 鍵を一覧とKeychainから削除する。
    func delete(id: UUID) throws {
        try KeychainStore.delete(account: KeychainStore.keyAccount(for: id))
        keys.removeAll { $0.id == id }
        save()
    }

    func key(id: UUID) -> SSHKey? {
        keys.first { $0.id == id }
    }

    private func load() {
        guard
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([SSHKey].self, from: data)
        else { return }
        keys = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(keys) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
```

- [ ] **Step 4: パスを確認**

Step 2と同じコマンド。Expected: PASS (KeyStoreTests 6テスト + KeychainStoreTests 6テスト)

- [ ] **Step 5: コミット**

```bash
git add SSHTerminal/Models/SSHKey.swift SSHTerminal/Services/KeyStore.swift SSHTerminal/Services/KeychainStore.swift SSHTerminalTests/KeyStoreTests.swift SSHTerminalTests/KeychainStoreTests.swift SSHTerminal.xcodeproj/project.pbxproj
git commit -m "feat: SSHKeyモデルとKeyStore (鍵の永続化)"
```

---

### Task 3: Host.keyID (管理鍵参照)

**Files:**
- Modify: `SSHTerminal/Models/Host.swift`
- Test: `SSHTerminalTests/HostTests.swift` (3テスト追加)

**Interfaces:**
- Consumes: なし (既存Hostのみ)
- Produces: `Host.var keyID: UUID?` — `authMethod == .privateKey` 時、非nilなら管理鍵 (SSHKey.id)、nilなら従来のインポート鍵。init引数 `keyID: UUID? = nil` 追加。既存hosts.json (keyIDキーなし) はそのまま復号可能 (Task 6, 7で使用)

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/HostTests.swift` のクラス末尾に追加:

```swift
    func test_keyID_defaultsToNil() {
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .privateKey)
        XCTAssertNil(host.keyID)
    }

    func test_codable_keyID_roundTrip() throws {
        let keyID = UUID()
        var host = Host(name: "t", hostname: "h", username: "u", authMethod: .privateKey)
        host.keyID = keyID

        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)
        XCTAssertEqual(decoded.keyID, keyID)
    }

    /// keyID導入前の既存hosts.json (keyIDキーなし) がそのまま復号できること
    func test_codable_decodesLegacyJSONWithoutKeyID() throws {
        let legacy = #"{"id":"11111111-2222-3333-4444-555555555555","name":"t","hostname":"h","port":22,"username":"u","authMethod":"privateKey"}"#
        let host = try JSONDecoder().decode(Host.self, from: Data(legacy.utf8))
        XCTAssertEqual(host.authMethod, .privateKey)
        XCTAssertNil(host.keyID)
    }
```

- [ ] **Step 2: 失敗を確認**

```bash
xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation -only-testing:SSHTerminalTests/HostTests
```

Expected: FAIL (コンパイルエラー `value of type 'Host' has no member 'keyID'`)

- [ ] **Step 3: 実装**

`SSHTerminal/Models/Host.swift` を変更。プロパティとinitにkeyIDを追加:

```swift
struct Host: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var hostname: String
    var port: Int
    var username: String
    var authMethod: AuthMethod
    /// 管理鍵を使用する場合のSSHKey.id (nil = インポート鍵/パスワード)
    var keyID: UUID?

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 22,
        username: String,
        authMethod: AuthMethod,
        keyID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.authMethod = authMethod
        self.keyID = keyID
    }
}
```

- [ ] **Step 4: パスを確認**

Step 2と同じコマンド。Expected: PASS (既存2 + 追加3 = 5テスト)

- [ ] **Step 5: コミット**

```bash
git add SSHTerminal/Models/Host.swift SSHTerminalTests/HostTests.swift
git commit -m "feat: Hostに管理鍵参照keyIDを追加"
```

---

### Task 4: KeyGenerateView (鍵生成画面)

**Files:**
- Create: `SSHTerminal/Views/KeyGenerateView.swift`
- Modify: `SSHTerminal/Views/HostListView.swift` (KeyStore生成のみ。導線はTask 5)

**Interfaces:**
- Consumes: Task 1の `SSHKeyGenerator.generate(comment:)`、Task 2の `KeyStore.add(_:privateKeyPEM:)` と `SSHKey` init
- Produces: `struct KeyGenerateView: View` — `let keyStore: KeyStore`、呼び出し側: `KeyGenerateView(keyStore: keyStore)` (Task 5で使用)

- [ ] **Step 1: 実装**

`SSHTerminal/Views/KeyGenerateView.swift` を作成:

```swift
import SwiftUI

struct KeyGenerateView: View {
    let keyStore: KeyStore

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var resultKey: SSHKey?
    @State private var resultPublicKey: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if resultKey == nil {
                    Section("新しい鍵") {
                        TextField("名前 (例: 自宅サーバー用)", text: $name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Section {
                        Text("Ed25519鍵ペアを生成します。パスフレーズは付きません。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("公開鍵") {
                        Text(resultPublicKey ?? "")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = resultPublicKey
                        } label: {
                            Label("公開鍵をコピー", systemImage: "doc.on.doc")
                        }
                    }
                    Section {
                        Text("この公開鍵を、接続先サーバーの ~/.ssh/authorized_keys に追加してください。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("鍵を生成")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if resultKey == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("生成") { generate() }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完了") { dismiss() }
                    }
                }
            }
            .alert(
                "エラー",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK") { errorMessage = nil }
            } message: {
                if let errorMessage { Text(errorMessage) }
            }
        }
    }

    private func generate() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let generated = SSHKeyGenerator.generate(comment: trimmed)
        let key = SSHKey(name: trimmed, publicKey: generated.publicKey)
        do {
            try keyStore.add(key, privateKeyPEM: Data(generated.privateKeyPEM.utf8))
            resultKey = key
            resultPublicKey = generated.publicKey
        } catch {
            errorMessage = "鍵の保存に失敗しました。"
        }
    }
}
```

- [ ] **Step 2: HostListView にKeyStoreを追加**

`SSHTerminal/Views/HostListView.swift` — `@StateObject private var store = HostStore()` の次の行に追加:

```swift
    @StateObject private var keyStore = KeyStore()
```

(導線ボタン・画面遷移はTask 5で追加。この時点では未使用でもビルド可能なように、Task 4では宣言のみ)

- [ ] **Step 3: xcodegen + ビルド確認**

```bash
xcodegen generate
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation build
```

Expected: BUILD SUCCEEDED

- [ ] **Step 4: コミット**

```bash
git add SSHTerminal/Views/KeyGenerateView.swift SSHTerminal/Views/HostListView.swift SSHTerminal.xcodeproj/project.pbxproj
git commit -m "feat: 鍵生成画面"
```

---

### Task 5: KeyListView + KeyDetailView + 一覧への導線

**Files:**
- Create: `SSHTerminal/Views/KeyListView.swift`
- Create: `SSHTerminal/Views/KeyDetailView.swift`
- Modify: `SSHTerminal/Views/HostListView.swift` (鍵アイコンボタン + navigationDestination)

**Interfaces:**
- Consumes: Task 2の `KeyStore` (`keys` / `delete(id:)` / `update(_:)` / `key(id:)`)、`HostStore` (`hosts`)、Task 3の `Host.keyID`、Task 4の `KeyGenerateView(keyStore:)`
- Produces:
  - `struct KeyListView: View` — `let hostStore: HostStore`、`@ObservedObject var keyStore: KeyStore`、呼び出し側: `KeyListView(hostStore: keyStore:)` …`keyStore:` 引数付き (メンバーinit)
  - `struct KeyDetailView: View` — `init(keyStore: KeyStore, hostStore: HostStore, key: SSHKey)` (KeyListView内部でのみ使用)

- [ ] **Step 1: KeyListView を実装**

`SSHTerminal/Views/KeyListView.swift` を作成:

```swift
import SwiftUI

struct KeyListView: View {
    let hostStore: HostStore
    @ObservedObject var keyStore: KeyStore

    @State private var showingGenerate = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if keyStore.keys.isEmpty {
                ContentUnavailableView(
                    "鍵がありません",
                    systemImage: "key",
                    description: Text("右上の + から鍵を生成できます")
                )
            } else {
                List {
                    ForEach(keyStore.keys) { key in
                        NavigationLink(destination: KeyDetailView(keyStore: keyStore, hostStore: hostStore, key: key)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(key.name)
                                Text("\(key.keyType) ・ \(key.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                delete(key)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("鍵")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingGenerate = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingGenerate) {
            KeyGenerateView(keyStore: keyStore)
        }
        .alert(
            "エラー",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let errorMessage { Text(errorMessage) }
        }
    }

    private func delete(_ key: SSHKey) {
        let users = hostStore.hosts.filter { $0.keyID == key.id }
        guard users.isEmpty else {
            errorMessage = "使用中のホストがあるため削除できません: " + users.map(\.name).joined(separator: ", ")
            return
        }
        do {
            try keyStore.delete(id: key.id)
        } catch {
            errorMessage = "鍵の削除に失敗しました。"
        }
    }
}
```

- [ ] **Step 2: KeyDetailView を実装**

`SSHTerminal/Views/KeyDetailView.swift` を作成:

```swift
import SwiftUI

struct KeyDetailView: View {
    @ObservedObject var keyStore: KeyStore
    let hostStore: HostStore
    let key: SSHKey

    @State private var name: String

    init(keyStore: KeyStore, hostStore: HostStore, key: SSHKey) {
        self.keyStore = keyStore
        self.hostStore = hostStore
        self.key = key
        _name = State(initialValue: key.name)
    }

    private var users: [Host] {
        hostStore.hosts.filter { $0.keyID == key.id }
    }

    var body: some View {
        Form {
            Section("名前") {
                TextField("名前", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("情報") {
                LabeledContent("種類", value: key.keyType)
                LabeledContent("作成日", value: key.createdAt.formatted(date: .abbreviated, time: .shortened))
            }

            Section("公開鍵") {
                Text(key.publicKey)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = key.publicKey
                } label: {
                    Label("公開鍵をコピー", systemImage: "doc.on.doc")
                }
            }

            if !users.isEmpty {
                Section("使用中のホスト") {
                    ForEach(users) { host in
                        Text(host.name)
                    }
                }
            }
        }
        .navigationTitle("鍵の詳細")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { saveName() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func saveName() {
        var updated = key
        updated.name = name.trimmingCharacters(in: .whitespaces)
        keyStore.update(updated)
    }
}
```

- [ ] **Step 3: HostListView に導線を追加**

`SSHTerminal/Views/HostListView.swift` を変更:

`@State private var showingSettings = false` の次に追加:

```swift
    @State private var showingKeys = false
```

`.toolbar` 内、既存のgearshapeボタンの `ToolbarItem` の**前に**追加:

```swift
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingKeys = true } label: {
                        Image(systemName: "key")
                    }
                }
```

既存の `.sheet(isPresented: $showingSettings)` の後に追加:

```swift
            .navigationDestination(isPresented: $showingKeys) {
                KeyListView(hostStore: store, keyStore: keyStore)
            }
```

- [ ] **Step 4: xcodegen + ビルド確認**

```bash
xcodegen generate
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation build
```

Expected: BUILD SUCCEEDED

- [ ] **Step 5: コミット**

```bash
git add SSHTerminal/Views/KeyListView.swift SSHTerminal/Views/KeyDetailView.swift SSHTerminal/Views/HostListView.swift SSHTerminal.xcodeproj/project.pbxproj
git commit -m "feat: 鍵管理画面 (一覧・詳細) と導線"
```

---

### Task 6: HostEditView 管理鍵選択

**Files:**
- Modify: `SSHTerminal/Views/HostEditView.swift`
- Modify: `SSHTerminal/Views/HostListView.swift` (HostEditView呼び出しにkeyStore渡し)

**Interfaces:**
- Consumes: Task 2の `KeyStore` (`keys` / `key(id:)`)、Task 3の `Host.keyID`
- Produces: `HostEditView` のinitシグネチャ変更 — `init(store: HostStore, keyStore: KeyStore, existing: Host?)`

- [ ] **Step 1: HostEditView を変更**

`SSHTerminal/Views/HostEditView.swift` を以下のように変更 (変更点のみ記載、それ以外は既存コード維持):

**a) プロパティとinit** — `let store: HostStore` の次に `let keyStore: KeyStore` を追加。`@State private var keyImported` の次に `@State private var selectedKeyID: UUID?` を追加。initを変更:

```swift
    init(store: HostStore, keyStore: KeyStore, existing: Host?) {
        self.store = store
        self.keyStore = keyStore
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _hostname = State(initialValue: existing?.hostname ?? "")
        _portText = State(initialValue: String(existing?.port ?? 22))
        _username = State(initialValue: existing?.username ?? "")
        _authMethod = State(initialValue: existing?.authMethod ?? .password)
        _keyImported = State(initialValue: existing != nil && existing!.authMethod == .privateKey && existing!.keyID == nil)
        _selectedKeyID = State(initialValue: existing?.keyID)
    }
```

**b) 秘密鍵UI** — `case .privateKey:` の内容を置換:

```swift
                case .privateKey:
                    if !keyStore.keys.isEmpty {
                        Menu {
                            ForEach(keyStore.keys) { key in
                                Button(key.name) {
                                    selectedKeyID = key.id
                                    keyData = nil
                                    keyImported = false
                                }
                            }
                        } label: {
                            HStack {
                                Text(selectedKey?.name ?? "管理鍵を選択")
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    HStack {
                        Button(keyImported ? (keyFileName ?? "インポート済み") : "鍵ファイルを選択") {
                            importingKey = true
                        }
                        if keyImported {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
```

**c) ヘルパー** — `isValid` の前に追加:

```swift
    private var selectedKey: SSHKey? {
        selectedKeyID.flatMap { keyStore.key(id: $0) }
    }
```

**d) isValid** — `case .privateKey: return keyImported` を変更:

```swift
        case .privateKey:
            return keyImported || selectedKeyID != nil
```

**e) handleKeyImport** — `case .success` 内の `keyFileName = url.lastPathComponent` の後に追加:

```swift
            selectedKeyID = nil
```

**f) save()** — Host生成にkeyIDを渡し、Keychain保存のswitchを変更:

```swift
        let host = Host(
            id: existing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespaces),
            hostname: hostname.trimmingCharacters(in: .whitespaces),
            port: Int(portText) ?? 22,
            username: username,
            authMethod: authMethod,
            keyID: selectedKeyID
        )

        do {
            switch authMethod {
            case .password where !password.isEmpty:
                try KeychainStore.savePassword(password, for: host.id)
            case .privateKey where selectedKeyID != nil:
                // 管理鍵を使用 (秘密鍵は鍵管理側で保存済み)。旧インポート鍵が残っていれば掃除
                try? KeychainStore.delete(account: host.id.uuidString)
            case .privateKey where keyData != nil:
                try KeychainStore.save(keyData!, account: host.id.uuidString)
            default:
                break
            }
```

(switch以降の `store.update/add` 〜 `dismiss()` は既存コードのまま)

- [ ] **Step 2: HostListView のHostEditView呼び出しを更新**

`SSHTerminal/Views/HostListView.swift` の2箇所のsheetを変更:

```swift
            .sheet(isPresented: $showingAdd) {
                NavigationStack { HostEditView(store: store, keyStore: keyStore, existing: nil) }
            }
            .sheet(item: $editingHost) { host in
                NavigationStack { HostEditView(store: store, keyStore: keyStore, existing: host) }
            }
```

- [ ] **Step 3: ビルド確認**

```bash
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation build
```

Expected: BUILD SUCCEEDED (新規ファイルなしのためxcodegen不要)

- [ ] **Step 4: コミット**

```bash
git add SSHTerminal/Views/HostEditView.swift SSHTerminal/Views/HostListView.swift
git commit -m "feat: ホスト編集で管理鍵を選択可能に"
```

---

### Task 7: 接続フロー + 最終確認

**Files:**
- Modify: `SSHTerminal/Views/TerminalSessionView.swift:50-56` (認証情報読み込み)

**Interfaces:**
- Consumes: Task 2の `KeychainStore.keyAccount(for:)`、Task 3の `Host.keyID`
- Produces: なし (既存SSHSessionへの入力のみ変更)

- [ ] **Step 1: TerminalSessionController の鍵読み込みを変更**

`SSHTerminal/Views/TerminalSessionView.swift` — `connect(cols:rows:)` 内のswitchを変更:

```swift
        var password: String?
        var keyPEM: String?
        do {
            switch host.authMethod {
            case .password:
                password = try KeychainStore.loadPassword(for: host.id)
            case .privateKey:
                let account = host.keyID.map { KeychainStore.keyAccount(for: $0) } ?? host.id.uuidString
                keyPEM = try KeychainStore.load(account: account)
                    .flatMap { String(data: $0, encoding: .utf8) }
            }
        } catch {
```

(周辺のstatus更新・SSHSession生成は既存コードのまま)

- [ ] **Step 2: 全テスト実行**

```bash
xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation
```

Expected: 全テストPASS (既存全テストクラス + Task 1〜3追加テスト)

- [ ] **Step 3: ビルド + シミュレータ起動で手動確認**

```bash
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C' -derivedDataPath ./DerivedData -skipPackagePluginValidation -skipMacroValidation build
xcrun simctl boot 60BDD207-1337-454C-A085-54CBF461975C || true
xcrun simctl install booted ./DerivedData/Build/Products/Debug-iphonesimulator/SSHTerminal.app
xcrun simctl launch booted local.sshterm.SSHTerminal
```

手動確認項目 (シミュレータ上で):
1. ホスト一覧ツールバーの鍵アイコン → 鍵管理画面 (空状態表示)
2. + → 名前入力 → 生成 → 公開鍵表示・コピー → 完了 → 一覧に反映
3. 鍵詳細 → 名前編集・保存、公開鍵コピー、情報表示
4. ホスト追加 → 認証=秘密鍵 → 管理鍵を選択 → 保存
5. 使用中ホストがある状態で鍵をswipe削除 → 削除不可アラート
6. 使用中でない鍵 → 削除成功

- [ ] **Step 4: コミット**

```bash
git add SSHTerminal/Views/TerminalSessionView.swift
git commit -m "feat: 管理鍵でのSSH接続"
```

---

## 手動確認 (実機・実サーバー。計画外の最終受領試験)

- 生成した鍵の公開鍵をauthorized_keysに追加した実サーバーへ、管理鍵選択済みホストでSSH接続できること
- 既存のインポート鍵ホスト・パスワードホストが従来どおり接続できること (後方互換)
