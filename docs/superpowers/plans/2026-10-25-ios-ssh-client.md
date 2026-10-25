# iOS SSHクライアント 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** iOSデバイスからIPアドレスで指定したホストへ、ユーザ名+パスワードまたは秘密鍵でSSH接続し、ターミナル操作できるSwiftUIアプリを構築する。

**Architecture:** SwiftUI + MV。Citadel(SSH)とSwiftTerm(ターミナルエミュレーション)を組み合わせ、接続情報はJSON+Keychainに保存。特殊キーはinputAccessoryView差し替えで実現。

**Tech Stack:** Swift 6.3 (Swift 5言語モード), SwiftUI, Citadel 0.12.x, SwiftTerm 1.99.x, XcodeGen, iOS 17+

**Spec:** `docs/superpowers/specs/2026-10-25-ios-ssh-client-design.md`

## Global Constraints

- Deployment target: **iOS 17.0** (Citadelの要件)
- SSHライブラリ: Citadel (github.com/orlandos-nl/Citadel) 0.12.1
- ターミナル: SwiftTerm (github.com/migueldeicaza/SwiftTerm) v1.99.1
- プロジェクト生成: XcodeGen (`/opt/homebrew/bin/xcodegen`)。`*.xcodeproj` はgit管理外
- ホストキー検証は `acceptAnything` (known_hosts管理はスコープ外)
- UIテキストは日本語
- SWIFT_VERSION: 5.0 (Sendable警告は許容。Swift 6言語モードの厳格チェックは使わない)
- 確認済みAPI (実装時に変えないこと):
  - Citadel: `SSHClientSettings(host:port:authenticationMethod:hostKeyValidator:)` / `SSHClient.connect(to:)` / `client.withPTY(_:perform:)` / `TTYStdinWriter.write(ByteBuffer)` / `.changeSize(cols:rows:pixelWidth:pixelHeight:)` / `SSHAuthenticationMethod.passwordBased(username:password:)` / `.ed25519(username:privateKey:)` / `.rsa(username:privateKey:)` / `Curve25519.Signing.PrivateKey(sshEd25519:)` / `Insecure.RSA.PrivateKey(sshRsa:)` / `Curve25519.Signing.PrivateKey().makeSSHRepresentation()`
  - NIOSSH: `SSHChannelRequestEvent.PseudoTerminalRequest(wantReply:term:terminalCharacterWidth:terminalRowHeight:terminalPixelWidth:terminalPixelHeight:terminalModes:)` (terminalModesは `.init([.ECHO: 1])`)
  - SwiftTerm: `TerminalView(frame:)` / `terminalDelegate` / `feed(byteArray: ArraySlice<UInt8>)` (nonisolated) / `send(_ bytes: [UInt8])` (public) / `controlModifier` / `metaModifier` (いずれも送信後自動リセット) / `inputAccessoryView` 差し替え可 / `EscapeSequences.cmdEsc/cmdTab/moveUpNormal/moveDownNormal/moveLeftNormal/moveRightNormal/moveHomeNormal/moveEndNormal/cmdPageUp/cmdPageDown` / 通知 `.terminalViewControlModifierReset`, `.terminalViewMetaModifierReset`
  - `TerminalViewDelegate` は `@MainActor` プロトコル。必須実装: `sizeChanged/setTerminalTitle/hostCurrentDirectoryUpdate/send/scrolled/requestOpenLink/bell/clipboardCopy/clipboardRead/iTermContent/rangeChanged` (kitty系とprogramStatusChangedはデフォルト実装あり)

---

### Task 1: XcodeGenプロジェクト scaffold

**Files:**
- Create: `project.yml`
- Create: `.gitignore`
- Create: `SSHTerminal/SSHTerminalApp.swift`
- Create: `SSHTerminal/PlaceholderView.swift`

**Interfaces:**
- Produces: ビルド可能なXcodeプロジェクト `SSHTerminal.xcodeproj`、スキーム `SSHTerminal` (アプリ+テストターゲット)

- [ ] **Step 1: git初期化**

```bash
cd /Users/kamo/works/ai/ios-ssh && git init
```

- [ ] **Step 2: .gitignore を作成**

```
*.xcodeproj
xcuserdata/
DerivedData/
.build/
```

- [ ] **Step 3: project.yml を作成**

```yaml
name: SSHTerminal
options:
  bundleIdPrefix: local.sshterm
  createIntermediateGroups: true
packages:
  Citadel:
    url: https://github.com/orlandos-nl/Citadel
    minorVersion: 0.12.1
  SwiftTerm:
    url: https://github.com/migueldeicaza/SwiftTerm
    minorVersion: 1.99.1
  swift-nio-ssh:
    url: https://github.com/Wellz26/swift-nio-ssh
    minorVersion: 0.3.4
  swift-nio:
    url: https://github.com/apple/swift-nio
    from: 2.81.0
  swift-crypto:
    url: https://github.com/apple/swift-crypto
    from: 3.12.3
targets:
  SSHTerminal:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources: [SSHTerminal]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: local.sshterm.SSHTerminal
        GENERATE_INFOPLIST_FILE: YES
        MARKETING_VERSION: 1.0
        CURRENT_PROJECT_VERSION: 1
        TARGETED_DEVICE_FAMILY: "1"
        SWIFT_VERSION: 5.0
    dependencies:
      - package: Citadel
        product: Citadel
      - package: SwiftTerm
        product: SwiftTerm
      - package: swift-nio-ssh
        product: NIOSSH
      - package: swift-nio
        product: NIOCore
      - package: swift-crypto
        product: Crypto
  SSHTerminalTests:
    type: bundle.unit-test
    platform: iOS
    deploymentTarget: "17.0"
    sources: [SSHTerminalTests]
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        SWIFT_VERSION: 5.0
    dependencies:
      - target: SSHTerminal
      - package: Citadel
        product: Citadel
      - package: swift-crypto
        product: Crypto
schemes:
  SSHTerminal:
    build:
      targets:
        SSHTerminal: all
    test:
      targets:
        - SSHTerminalTests
```

- [ ] **Step 4: アプリエントリとプレースホルダを作成**

`SSHTerminal/SSHTerminalApp.swift`:
```swift
import SwiftUI

@main
struct SSHTerminalApp: App {
    var body: some Scene {
        WindowGroup {
            PlaceholderView()
        }
    }
}
```

`SSHTerminal/PlaceholderView.swift`:
```swift
import SwiftUI

struct PlaceholderView: View {
    var body: some View {
        Text("SSHTerminal")
    }
}
```

`SSHTerminalTests/` にダミーファイル `.gitkeep` (空ファイル) を置く。

- [ ] **Step 5: プロジェクト生成とビルド**

```bash
cd /Users/kamo/works/ai/ios-ssh
xcodegen
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'generic/platform=iOS Simulator' build
```
Expected: `BUILD SUCCEEDED` (初回はSPM依存解決に数分かかる)

- [ ] **Step 6: コミット**

```bash
git add -A && git commit -m "chore: XcodeGenでiOSアプリプロジェクトをscaffold"
```

---

### Task 2: Hostモデル

**Files:**
- Create: `SSHTerminal/Models/Host.swift`
- Test: `SSHTerminalTests/HostTests.swift`

**Interfaces:**
- Produces: `enum AuthMethod: String, Codable, Equatable { case password, privateKey }`、`struct Host: Codable, Identifiable, Equatable` (プロパティ: `id: UUID, name: String, hostname: String, port: Int, username: String, authMethod: AuthMethod`)

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/HostTests.swift`:
```swift
import XCTest
@testable import SSHTerminal

final class HostTests: XCTestCase {
    func test_codable_roundTrip() throws {
        let host = Host(name: "test", hostname: "192.168.1.1", port: 2222, username: "user", authMethod: .privateKey)
        let data = try JSONEncoder().encode(host)
        let decoded = try JSONDecoder().decode(Host.self, from: data)
        XCTAssertEqual(host, decoded)
    }

    func test_defaultValues() {
        let host = Host(name: "t", hostname: "h", username: "u", authMethod: .password)
        XCTAssertEqual(host.port, 22)
        XCTAssertNotNil(host.id)
    }
}
```

- [ ] **Step 2: ビルドして失敗を確認**

```bash
xcrun simctl list devices available | grep iPhone | head -3
xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,name=<上で確認したシミュレータ名>' -only-testing:SSHTerminalTests/HostTests
```
Expected: FAIL (Hostが未定義でコンパイルエラー)

- [ ] **Step 3: 実装**

`SSHTerminal/Models/Host.swift`:
```swift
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

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 22,
        username: String,
        authMethod: AuthMethod
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.authMethod = authMethod
    }
}
```

- [ ] **Step 4: テスト実行してパスを確認**

Run: Task 2 Step 2と同じコマンド
Expected: PASS

- [ ] **Step 5: コミット**

```bash
git add -A && git commit -m "feat: HostモデルとAuthMethodを追加"
```

---

### Task 3: HostStore (JSON永続化)

**Files:**
- Create: `SSHTerminal/Services/HostStore.swift`
- Test: `SSHTerminalTests/HostStoreTests.swift`

**Interfaces:**
- Consumes: Task 2の `Host`
- Produces: `@MainActor final class HostStore: ObservableObject` — `@Published private(set) var hosts: [Host]`、`init(fileURL: URL = HostStore.defaultFileURL())`、`static func defaultFileURL() -> URL`、`func add(_:)`、`func update(_:)`、`func delete(id: UUID)`

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/HostStoreTests.swift`:
```swift
import XCTest
@testable import SSHTerminal

@MainActor
final class HostStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("hosts.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeHost(name: String = "test") -> Host {
        Host(name: name, hostname: "192.168.1.1", username: "user", authMethod: .password)
    }

    func test_add_persistsAcrossInstances() {
        let store = HostStore(fileURL: fileURL)
        store.add(makeHost())

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts.count, 1)
        XCTAssertEqual(reloaded.hosts.first?.name, "test")
    }

    func test_update_persistsChange() {
        var host = makeHost()
        let store = HostStore(fileURL: fileURL)
        store.add(host)

        host.name = "renamed"
        store.update(host)

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.hosts.first?.name, "renamed")
    }

    func test_delete_removesHost() {
        let host = makeHost()
        let store = HostStore(fileURL: fileURL)
        store.add(host)
        store.delete(id: host.id)

        let reloaded = HostStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.hosts.isEmpty)
    }

    func test_load_missingFile_givesEmptyList() {
        let store = HostStore(fileURL: fileURL)
        XCTAssertTrue(store.hosts.isEmpty)
    }
}
```

- [ ] **Step 2: テスト実行して失敗を確認**

Run: `xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,name=<シミュレータ名>' -only-testing:SSHTerminalTests/HostStoreTests`
Expected: FAIL (コンパイルエラー)

- [ ] **Step 3: 実装**

`SSHTerminal/Services/HostStore.swift`:
```swift
import Foundation

@MainActor
final class HostStore: ObservableObject {
    @Published private(set) var hosts: [Host] = []
    private let fileURL: URL

    init(fileURL: URL = HostStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    static func defaultFileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("hosts.json")
    }

    func add(_ host: Host) {
        hosts.append(host)
        save()
    }

    func update(_ host: Host) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        hosts[index] = host
        save()
    }

    func delete(id: UUID) {
        hosts.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([Host].self, from: data)
        else { return }
        hosts = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
```

- [ ] **Step 4: テスト実行してパスを確認**

Run: Step 2と同じコマンド
Expected: PASS (4テスト)

- [ ] **Step 5: コミット**

```bash
git add -A && git commit -m "feat: HostStoreによるホスト一覧のJSON永続化"
```

---

### Task 4: KeychainStore

**Files:**
- Create: `SSHTerminal/Services/KeychainStore.swift`
- Test: `SSHTerminalTests/KeychainStoreTests.swift`

**Interfaces:**
- Produces: `enum KeychainError: Error, Equatable { case unexpectedStatus(OSStatus) }`、`enum KeychainStore` — `static func save(_ data: Data, account: String) throws`、`static func load(account: String) throws -> Data?`、`static func delete(account: String) throws`、`static func savePassword(_ password: String, for hostID: UUID) throws`、`static func loadPassword(for hostID: UUID) throws -> String?`
- Note: 後続タスクは `KeychainStore.delete(account: host.id.uuidString)` でホストの認証情報を消す

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/KeychainStoreTests.swift`:
```swift
import XCTest
@testable import SSHTerminal

final class KeychainStoreTests: XCTestCase {
    private var account: String!

    override func setUp() {
        account = "test-" + UUID().uuidString
    }

    override func tearDown() {
        try? KeychainStore.delete(account: account)
    }

    func test_saveAndLoad_roundTrip() throws {
        try KeychainStore.save(Data("secret".utf8), account: account)
        let loaded = try KeychainStore.load(account: account)
        XCTAssertEqual(loaded, Data("secret".utf8))
    }

    func test_load_missingAccount_returnsNil() throws {
        XCTAssertNil(try KeychainStore.load(account: account))
    }

    func test_save_overwritesExistingValue() throws {
        try KeychainStore.save(Data("old".utf8), account: account)
        try KeychainStore.save(Data("new".utf8), account: account)
        XCTAssertEqual(try KeychainStore.load(account: account), Data("new".utf8))
    }

    func test_delete_removesValue() throws {
        try KeychainStore.save(Data("x".utf8), account: account)
        try KeychainStore.delete(account: account)
        XCTAssertNil(try KeychainStore.load(account: account))
    }

    func test_passwordHelpers_roundTrip() throws {
        let id = UUID()
        defer { try? KeychainStore.delete(account: id.uuidString) }
        try KeychainStore.savePassword("p@ss", for: id)
        XCTAssertEqual(try KeychainStore.loadPassword(for: id), "p@ss")
    }
}
```

- [ ] **Step 2: テスト実行して失敗を確認**

Run: `xcodebuild test ... -only-testing:SSHTerminalTests/KeychainStoreTests`
Expected: FAIL (コンパイルエラー)

- [ ] **Step 3: 実装**

`SSHTerminal/Services/KeychainStore.swift`:
```swift
import Foundation
import Security

enum KeychainError: Error, Equatable {
    case unexpectedStatus(OSStatus)
}

enum KeychainStore {
    private static let service = Bundle.main.bundleIdentifier ?? "local.sshterm.SSHTerminal"

    static func save(_ data: Data, account: String) throws {
        var query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func load(account: String) throws -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        return result as? Data
    }

    static func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func savePassword(_ password: String, for hostID: UUID) throws {
        try save(Data(password.utf8), account: hostID.uuidString)
    }

    static func loadPassword(for hostID: UUID) throws -> String? {
        try load(account: hostID.uuidString).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
```

- [ ] **Step 4: テスト実行してパスを確認**

Run: Step 2と同じコマンド
Expected: PASS (5テスト)

- [ ] **Step 5: コミット**

```bash
git add -A && git commit -m "feat: KeychainStoreによる認証情報の保存"
```

---

### Task 5: SSHKeyParser (鍵タイプ判定と認証メソッド生成)

**Files:**
- Create: `SSHTerminal/Services/SSHKeyParser.swift`
- Test: `SSHTerminalTests/SSHKeyParserTests.swift`

**Interfaces:**
- Consumes: Citadel `SSHAuthenticationMethod`
- Produces: `enum SSHKeyType: Equatable { case ed25519, rsa }`、`enum SSHKeyParserError: Error, Equatable { case unrecognizedKeyType }`、`enum SSHKeyParser` — `static func detectType(pem: String) -> SSHKeyType?`、`static func authenticationMethod(username: String, keyPEM: String) throws -> SSHAuthenticationMethod`

- [ ] **Step 1: 失敗するテストを書く**

`SSHTerminalTests/SSHKeyParserTests.swift`:
```swift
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
```

- [ ] **Step 2: テスト実行して失敗を確認**

Run: `xcodebuild test ... -only-testing:SSHTerminalTests/SSHKeyParserTests`
Expected: FAIL (コンパイルエラー)

- [ ] **Step 3: 実装**

`SSHTerminal/Services/SSHKeyParser.swift`:
```swift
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
```

- [ ] **Step 4: テスト実行してパスを確認**

Run: Step 2と同じコマンド
Expected: PASS (5テスト)

- [ ] **Step 5: コミット**

```bash
git add -A && git commit -m "feat: SSH秘密鍵のタイプ判定と認証メソッド生成"
```

---

### Task 6: SSHSession (Citadelラッパー)

**Files:**
- Create: `SSHTerminal/Services/SSHSession.swift`

**Interfaces:**
- Consumes: Task 2 `Host`、Task 5 `SSHKeyParser`
- Produces: `final class SSHSession: @unchecked Sendable` — `enum Event: Sendable { case connected, output([UInt8]), closed, failed(String) }`、`init(host:password:keyPEM:onEvent: @escaping @Sendable (Event) -> Void)`、`func start(cols: Int, rows: Int)`、`func write(_ bytes: [UInt8])`、`func resize(cols: Int, rows: Int)`、`func disconnect()`
- Note: SSH接続が必要なためユニットテストなし。ビルドで検証し、Task 10で実機確認する

- [ ] **Step 1: 実装**

`SSHTerminal/Services/SSHSession.swift`:
```swift
import Foundation
import Citadel
import NIOCore
import NIOSSH

enum SSHSessionError: LocalizedError {
    case missingCredentials

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "認証情報が保存されていません。ホストを編集して設定してください。"
        }
    }
}

final class SSHSession: @unchecked Sendable {
    enum Event: Sendable {
        case connected
        case output([UInt8])
        case closed
        case failed(String)
    }

    private let host: Host
    private let password: String?
    private let keyPEM: String?
    private let onEvent: @Sendable (Event) -> Void

    private var client: SSHClient?
    private let lock = NSLock()
    private var _writer: TTYStdinWriter?
    private var writer: TTYStdinWriter? {
        get { lock.lock(); defer { lock.unlock() }; return _writer }
        set { lock.lock(); defer { lock.unlock() }; _writer = newValue }
    }
    private var runTask: Task<Void, Never>?

    init(
        host: Host,
        password: String?,
        keyPEM: String?,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.host = host
        self.password = password
        self.keyPEM = keyPEM
        self.onEvent = onEvent
    }

    func start(cols: Int, rows: Int) {
        runTask = Task {
            do {
                let auth = try makeAuthenticationMethod()

                var settings = SSHClientSettings(
                    host: host.hostname,
                    port: host.port,
                    authenticationMethod: { auth },
                    hostKeyValidator: .acceptAnything()
                )
                settings.connectTimeout = .seconds(10)

                let client = try await SSHClient.connect(to: settings)
                try Task.checkCancellation()
                self.client = client

                let pty = SSHChannelRequestEvent.PseudoTerminalRequest(
                    wantReply: true,
                    term: "xterm-256color",
                    terminalCharacterWidth: cols,
                    terminalRowHeight: rows,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0,
                    terminalModes: .init([.ECHO: 1])
                )

                try await client.withPTY(pty) { [self] inbound, outbound in
                    self.writer = outbound
                    onEvent(.connected)
                    do {
                        for try await chunk in inbound {
                            try Task.checkCancellation()
                            switch chunk {
                            case .stdout(let buffer), .stderr(let buffer):
                                onEvent(.output(Array(buffer.readableBytesView)))
                            }
                        }
                        onEvent(.closed)
                    } catch is CancellationError {
                        // ユーザ操作による切断
                    } catch {
                        onEvent(.failed(error.localizedDescription))
                    }
                    self.writer = nil
                }
            } catch is CancellationError {
                // ユーザ操作による切断
            } catch {
                onEvent(.failed(error.localizedDescription))
            }
        }
    }

    func write(_ bytes: [UInt8]) {
        guard let writer else { return }
        var buffer = ByteBufferAllocator().buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        Task { try? await writer.write(buffer) }
    }

    func resize(cols: Int, rows: Int) {
        guard let writer else { return }
        Task { try? await writer.changeSize(cols: cols, rows: rows, pixelWidth: 0, pixelHeight: 0) }
    }

    func disconnect() {
        runTask?.cancel()
        runTask = nil
        writer = nil
        let client = self.client
        self.client = nil
        Task { try? await client?.close() }
    }

    private func makeAuthenticationMethod() throws -> SSHAuthenticationMethod {
        switch host.authMethod {
        case .password:
            guard let password, !password.isEmpty else {
                throw SSHSessionError.missingCredentials
            }
            return .passwordBased(username: host.username, password: password)
        case .privateKey:
            guard let keyPEM, !keyPEM.isEmpty else {
                throw SSHSessionError.missingCredentials
            }
            return try SSHKeyParser.authenticationMethod(username: host.username, keyPEM: keyPEM)
        }
    }
}
```

- [ ] **Step 2: ビルド確認**

```bash
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'generic/platform=iOS Simulator' build
```
Expected: `BUILD SUCCEEDED`

- [ ] **Step 3: コミット**

```bash
git add -A && git commit -m "feat: CitadelベースのSSHSession (PTY付きシェル)"
```

---

### Task 7: 特殊キーバー (SpecialKeysInputAccessory)

**Files:**
- Create: `SSHTerminal/Views/SpecialKeysInputAccessory.swift`

**Interfaces:**
- Produces: `final class SpecialKeysInputAccessory: UIView`、`init(terminalView: TerminalView)`
- Note: TerminalViewの`inputAccessoryView`に設定して使う (Task 8で配線)。Ctrl/Altは`terminalView.controlModifier/metaModifier`をトグルし、ソフトウェアキーボードの次の1文字に適用される (SwiftTermが送信後自動リセット)。矢印等は`terminalView.send(_:)`でバイト列送信。

- [ ] **Step 1: 実装**

`SSHTerminal/Views/SpecialKeysInputAccessory.swift`:
```swift
import UIKit
import SwiftTerm

/// キーボード上部に表示する特殊キーバー。
/// Esc/Tab/矢印/Home/End/PgUp/PgDn はバイト列を直接送信。
/// Ctrl/Altはトグル式モディファイアで、次に打つ1文字に作用する (Ctrl+C等)。
final class SpecialKeysInputAccessory: UIView {
    private weak var terminalView: TerminalView?
    private var ctrlButton: UIButton?
    private var altButton: UIButton?

    init(terminalView: TerminalView) {
        self.terminalView = terminalView
        super.init(frame: CGRect(x: 0, y: 0, width: 100, height: 44))
        autoresizingMask = .flexibleWidth
        backgroundColor = .secondarySystemBackground
        setupButtons()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modifierDidReset),
            name: .terminalViewControlModifierReset,
            object: terminalView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modifierDidReset),
            name: .terminalViewMetaModifierReset,
            object: terminalView
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 44)
    }

    private func setupButtons() {
        let scrollView = UIScrollView(frame: bounds)
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.showsHorizontalScrollIndicator = false
        addSubview(scrollView)

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -6),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor, constant: -12),
        ])

        ctrlButton = addKey("Ctrl", to: stack) { [weak self] in self?.toggleCtrl() }
        altButton = addKey("Alt", to: stack) { [weak self] in self?.toggleAlt() }
        addKey("Esc", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdEsc) }
        addKey("Tab", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdTab) }
        addKey("←", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveLeftNormal) }
        addKey("↑", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveUpNormal) }
        addKey("↓", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveDownNormal) }
        addKey("→", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveRightNormal) }
        addKey("Home", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveHomeNormal) }
        addKey("End", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveEndNormal) }
        addKey("PgUp", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdPageUp) }
        addKey("PgDn", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdPageDown) }
        addKey("^C", to: stack) { [weak self] in self?.sendBytes([0x03]) }
        addKey("^D", to: stack) { [weak self] in self?.sendBytes([0x04]) }
        addKey("^L", to: stack) { [weak self] in self?.sendBytes([0x0c]) }
        addKey("|", to: stack) { [weak self] in self?.terminalView?.send(txt: "|") }
        addKey("~", to: stack) { [weak self] in self?.terminalView?.send(txt: "~") }
        addKey("/", to: stack) { [weak self] in self?.terminalView?.send(txt: "/") }
        addKey("-", to: stack) { [weak self] in self?.terminalView?.send(txt: "-") }
    }

    @discardableResult
    private func addKey(_ title: String, to stack: UIStackView, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.title = title
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        stack.addArrangedSubview(button)
        return button
    }

    private func sendBytes(_ bytes: [UInt8]) {
        terminalView?.send(bytes)
    }

    private func toggleCtrl() {
        guard let terminalView else { return }
        terminalView.controlModifier.toggle()
        updateModifierButton(ctrlButton, active: terminalView.controlModifier)
    }

    private func toggleAlt() {
        guard let terminalView else { return }
        terminalView.metaModifier.toggle()
        updateModifierButton(altButton, active: terminalView.metaModifier)
    }

    @objc private func modifierDidReset(_ notification: Notification) {
        updateModifierButton(ctrlButton, active: terminalView?.controlModifier ?? false)
        updateModifierButton(altButton, active: terminalView?.metaModifier ?? false)
    }

    private func updateModifierButton(_ button: UIButton?, active: Bool) {
        guard var config = button?.configuration else { return }
        config.baseBackgroundColor = active ? .systemBlue : .systemGray5
        config.baseForegroundColor = active ? .white : .label
        button?.configuration = config
    }
}
```

- [ ] **Step 2: ビルド確認**

Run: `xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'generic/platform=iOS Simulator' build`
Expected: `BUILD SUCCEEDED`

- [ ] **Step 3: コミット**

```bash
git add -A && git commit -m "feat: 特殊キーバー (Esc/Tab/Ctrl/Alt/矢印等)"
```

---

### Task 8: TerminalViewRepresentable (SwiftUIブリッジ)

**Files:**
- Create: `SSHTerminal/Views/TerminalViewRepresentable.swift`

**Interfaces:**
- Consumes: Task 7 `SpecialKeysInputAccessory`
- Produces: `struct TerminalViewRepresentable: UIViewRepresentable` — `init(onReady: @escaping (TerminalView) -> Void, onInput: @escaping ([UInt8]) -> Void, onResize: @escaping (Int, Int) -> Void)`

- [ ] **Step 1: 実装**

`SSHTerminal/Views/TerminalViewRepresentable.swift`:
```swift
import SwiftUI
import SwiftTerm

struct TerminalViewRepresentable: UIViewRepresentable {
    let onReady: (TerminalView) -> Void
    let onInput: ([UInt8]) -> Void
    let onResize: (_ cols: Int, _ rows: Int) -> Void

    func makeUIView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero)
        view.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.terminalDelegate = context.coordinator
        view.inputAccessoryView = SpecialKeysInputAccessory(terminalView: view)
        context.coordinator.terminalView = view
        DispatchQueue.main.async { onReady(view) }
        return view
    }

    func updateUIView(_ uiView: TerminalView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onInput: onInput, onResize: onResize)
    }

    @MainActor
    final class Coordinator: NSObject, TerminalViewDelegate {
        weak var terminalView: TerminalView?
        private let onInput: ([UInt8]) -> Void
        private let onResize: (Int, Int) -> Void

        init(onInput: @escaping ([UInt8]) -> Void, onResize: @escaping (Int, Int) -> Void) {
            self.onInput = onInput
            self.onResize = onResize
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            onInput(Array(data))
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            onResize(newCols, newRows)
        }

        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            guard let url = URL(string: link) else { return }
            UIApplication.shared.open(url)
        }

        func bell(source: TerminalView) {}

        func clipboardCopy(source: TerminalView, content: Data) {
            UIPasteboard.general.string = String(data: content, encoding: .utf8)
        }

        func clipboardRead(source: TerminalView) -> Data? { nil }
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
```

- [ ] **Step 2: ビルド確認**

Run: `xcodebuild ... build`
Expected: `BUILD SUCCEEDED`

- [ ] **Step 3: コミット**

```bash
git add -A && git commit -m "feat: SwiftTermをSwiftUIにブリッジするTerminalViewRepresentable"
```

---

### Task 9: TerminalSessionView + コントローラ (接続ライフサイクル)

**Files:**
- Create: `SSHTerminal/Views/TerminalSessionView.swift`

**Interfaces:**
- Consumes: Task 3 `KeychainStore`、Task 6 `SSHSession`、Task 8 `TerminalViewRepresentable`
- Produces: `struct TerminalSessionView: View`、`@MainActor final class TerminalSessionController: ObservableObject` — `enum Status: Equatable { case idle, connecting, connected, closed, failed(String) }`、`@Published private(set) var status: Status`

- [ ] **Step 1: 実装**

`SSHTerminal/Views/TerminalSessionView.swift`:
```swift
import SwiftUI
import SwiftTerm

@MainActor
final class TerminalSessionController: ObservableObject {
    enum Status: Equatable {
        case idle
        case connecting
        case connected
        case closed
        case failed(String)
    }

    @Published private(set) var status: Status = .idle

    private let host: Host
    private var session: SSHSession?
    private weak var terminalView: TerminalView?

    init(host: Host) {
        self.host = host
    }

    func attach(view: TerminalView) {
        terminalView = view
    }

    func handleInput(_ bytes: [UInt8]) {
        session?.write(bytes)
    }

    /// TerminalViewのレイアウト確定時に呼ばれる。
    /// 初回はこのcols/rowsでPTYを開き、以降はリサイズ通知に使う。
    func handleSize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0 else { return }
        if session != nil {
            session?.resize(cols: cols, rows: rows)
            return
        }
        guard status == .idle else { return }
        connect(cols: cols, rows: rows)
    }

    private func connect(cols: Int, rows: Int) {
        status = .connecting

        var password: String?
        var keyPEM: String?
        switch host.authMethod {
        case .password:
            password = try? KeychainStore.loadPassword(for: host.id)
        case .privateKey:
            keyPEM = (try? KeychainStore.load(account: host.id.uuidString))
                .flatMap { String(data: $0, encoding: .utf8) }
        }

        let session = SSHSession(host: host, password: password, keyPEM: keyPEM) { [weak self] event in
            Task { @MainActor in
                self?.handle(event)
            }
        }
        self.session = session
        session.start(cols: cols, rows: rows)
    }

    private func handle(_ event: SSHSession.Event) {
        switch event {
        case .connected:
            status = .connected
        case .output(let bytes):
            terminalView?.feed(byteArray: bytes[...])
        case .closed:
            status = .closed
        case .failed(let message):
            status = .failed(message)
        }
    }

    func disconnect() {
        session?.disconnect()
        session = nil
    }
}

struct TerminalSessionView: View {
    let host: Host
    @StateObject private var controller: TerminalSessionController
    @Environment(\.dismiss) private var dismiss

    init(host: Host) {
        self.host = host
        _controller = StateObject(wrappedValue: TerminalSessionController(host: host))
    }

    var body: some View {
        TerminalViewRepresentable(
            onReady: { controller.attach(view: $0) },
            onInput: { controller.handleInput($0) },
            onResize: { controller.handleSize(cols: $0, rows: $1) }
        )
        .background(Color.black)
        .navigationTitle(host.name)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { controller.disconnect() }
        .overlay {
            if controller.status == .connecting {
                ProgressView("接続中…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .alert("エラー", isPresented: failedBinding) {
            Button("OK") { dismiss() }
        } message: {
            if case .failed(let message) = controller.status {
                Text(message)
            }
        }
        .alert("切断されました", isPresented: closedBinding) {
            Button("OK") { dismiss() }
        }
    }

    private var failedBinding: Binding<Bool> {
        Binding(
            get: {
                if case .failed = controller.status { return true }
                return false
            },
            set: { _ in }
        )
    }

    private var closedBinding: Binding<Bool> {
        Binding(
            get: { controller.status == .closed },
            set: { _ in }
        )
    }
}
```

- [ ] **Step 2: ビルド確認**

Run: `xcodebuild ... build`
Expected: `BUILD SUCCEEDED`

- [ ] **Step 3: コミット**

```bash
git add -A && git commit -m "feat: ターミナルセッション画面と接続ライフサイクル管理"
```

---

### Task 10: ホスト一覧・編集画面とアプリ配線

**Files:**
- Create: `SSHTerminal/Views/HostListView.swift`
- Create: `SSHTerminal/Views/HostEditView.swift`
- Modify: `SSHTerminal/SSHTerminalApp.swift`
- Delete: `SSHTerminal/PlaceholderView.swift`

**Interfaces:**
- Consumes: これまでの全コンポーネント
- Produces: `struct HostListView: View`、`struct HostEditView: View` — `init(store: HostStore, existing: Host?)`

- [ ] **Step 1: HostListView を実装**

`SSHTerminal/Views/HostListView.swift`:
```swift
import SwiftUI

struct HostListView: View {
    @StateObject private var store = HostStore()
    @State private var showingAdd = false
    @State private var editingHost: Host?

    var body: some View {
        NavigationStack {
            Group {
                if store.hosts.isEmpty {
                    ContentUnavailableView(
                        "ホストがありません",
                        systemImage: "server.rack",
                        description: Text("右上の + から接続先を追加してください")
                    )
                } else {
                    List {
                        ForEach(store.hosts) { host in
                            NavigationLink(destination: TerminalSessionView(host: host)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(host.name)
                                    Text("\(host.username)@\(host.hostname):\(host.port)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    delete(host)
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }
                                Button {
                                    editingHost = host
                                } label: {
                                    Label("編集", systemImage: "pencil")
                                }
                                .tint(.orange)
                            }
                        }
                    }
                }
            }
            .navigationTitle("ホスト")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                NavigationStack { HostEditView(store: store, existing: nil) }
            }
            .sheet(item: $editingHost) { host in
                NavigationStack { HostEditView(store: store, existing: host) }
            }
        }
    }

    private func delete(_ host: Host) {
        store.delete(id: host.id)
        try? KeychainStore.delete(account: host.id.uuidString)
    }
}
```

- [ ] **Step 2: HostEditView を実装**

`SSHTerminal/Views/HostEditView.swift`:
```swift
import SwiftUI
import UniformTypeIdentifiers

struct HostEditView: View {
    let store: HostStore
    let existing: Host?

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var hostname: String
    @State private var portText: String
    @State private var username: String
    @State private var authMethod: AuthMethod
    @State private var password = ""
    @State private var keyData: Data?
    @State private var keyFileName: String?
    @State private var keyImported: Bool
    @State private var importingKey = false
    @State private var errorMessage: String?

    init(store: HostStore, existing: Host?) {
        self.store = store
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _hostname = State(initialValue: existing?.hostname ?? "")
        _portText = State(initialValue: String(existing?.port ?? 22))
        _username = State(initialValue: existing?.username ?? "")
        _authMethod = State(initialValue: existing?.authMethod ?? .password)
        _keyImported = State(initialValue: existing?.authMethod == .privateKey)
    }

    var body: some View {
        Form {
            Section("接続先") {
                TextField("名前 (例: 自宅サーバ)", text: $name)
                TextField("ホスト (IPアドレス/ホスト名)", text: $hostname)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("ポート", text: $portText)
                    .keyboardType(.numberPad)
                TextField("ユーザ名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("認証") {
                Picker("認証方式", selection: $authMethod) {
                    Text("パスワード").tag(AuthMethod.password)
                    Text("秘密鍵").tag(AuthMethod.privateKey)
                }

                switch authMethod {
                case .password:
                    SecureField(
                        existing == nil ? "パスワード" : "パスワード (変更する場合のみ入力)",
                        text: $password
                    )
                case .privateKey:
                    HStack {
                        Button(keyImported ? (keyFileName ?? "インポート済み") : "鍵ファイルを選択") {
                            importingKey = true
                        }
                        if keyImported {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
        }
        .navigationTitle(existing == nil ? "ホストを追加" : "ホストを編集")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("キャンセル") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save() }
                    .disabled(!isValid)
            }
        }
        .fileImporter(isPresented: $importingKey, allowedContentTypes: [.item]) { result in
            handleKeyImport(result)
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

    private var isValid: Bool {
        guard
            !name.trimmingCharacters(in: .whitespaces).isEmpty,
            !hostname.trimmingCharacters(in: .whitespaces).isEmpty,
            !username.isEmpty,
            let port = Int(portText), (1...65535).contains(port)
        else { return false }

        switch authMethod {
        case .password:
            return !password.isEmpty || existing != nil
        case .privateKey:
            return keyImported
        }
    }

    private func handleKeyImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url),
                  SSHKeyParser.detectType(pem: String(decoding: data, as: UTF8.self)) != nil
            else {
                errorMessage = "鍵ファイルを読み込めませんでした。OpenSSH形式の秘密鍵 (ed25519/RSA) を選択してください。"
                return
            }
            keyData = data
            keyImported = true
            keyFileName = url.lastPathComponent
        case .failure:
            errorMessage = "鍵ファイルを読み込めませんでした。"
        }
    }

    private func save() {
        let host = Host(
            id: existing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespaces),
            hostname: hostname.trimmingCharacters(in: .whitespaces),
            port: Int(portText) ?? 22,
            username: username,
            authMethod: authMethod
        )

        do {
            switch authMethod {
            case .password where !password.isEmpty:
                try KeychainStore.savePassword(password, for: host.id)
            case .privateKey where keyData != nil:
                try KeychainStore.save(keyData!, account: host.id.uuidString)
            default:
                break
            }

            if existing != nil {
                store.update(host)
            } else {
                store.add(host)
            }
            dismiss()
        } catch {
            errorMessage = "認証情報の保存に失敗しました。"
        }
    }
}
```

- [ ] **Step 3: アプリエントリを差し替え、Placeholderを削除**

`SSHTerminal/SSHTerminalApp.swift`:
```swift
import SwiftUI

@main
struct SSHTerminalApp: App {
    var body: some Scene {
        WindowGroup {
            HostListView()
        }
    }
}
```

```bash
rm SSHTerminal/PlaceholderView.swift
```

- [ ] **Step 4: ビルド確認**

Run: `xcodebuild ... build`
Expected: `BUILD SUCCEEDED`

- [ ] **Step 5: 全テスト実行**

Run: `xcodebuild test -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,name=<シミュレータ名>'`
Expected: 全14テスト PASS

- [ ] **Step 6: コミット**

```bash
git add -A && git commit -m "feat: ホスト一覧・編集画面とアプリ配線"
```

---

### Task 11: 手動E2E検証

**Files:** なし (検証のみ)

- [ ] **Step 1: シミュレータで起動**

```bash
xcrun simctl boot '<シミュレータ名>' 2>/dev/null || true
open -a Simulator
xcodebuild -project SSHTerminal.xcodeproj -scheme SSHTerminal -destination 'platform=iOS Simulator,name=<シミュレータ名>' -derivedDataPath ./DerivedData build
xcrun simctl install booted ./DerivedData/Build/Products/Debug-iphonesimulator/SSHTerminal.app
xcrun simctl launch booted local.sshterm.SSHTerminal
```

- [ ] **Step 2: パスワード認証で接続確認**

実際のSSHサーバ (ローカルMac等 `sudo systemsetup -setremotelogin on` または既知のサーバ) に対し:
1. + でホスト追加 (IP, ユーザ名, パスワード)
2. 一覧からタップ → ターミナルにシェルプロンプトが出る
3. `ls` `top` 等を実行、色付き表示を確認

- [ ] **Step 3: 特殊キー確認**

- CtrlをONにして `c` を入力 → `^C` として中断されること
- ^C/^D/^Lボタンが直接効くこと
- Esc/Tab/矢印キーで `vim` やシェルの履歴操作ができること

- [ ] **Step 4: 鍵認証で接続確認**

1. ed25519鍵をインポートしてホスト追加
2. 接続できること

- [ ] **Step 5: 切断・再接続確認**

- サーバ側から切断 → アラートが出て一覧に戻ること
- 一覧に戻って再度接続できること

- [ ] **Step 6: 結果をユーザーに報告**

---

## 完了条件

- 全ユニットテスト (14件) がシミュレータでPASS
- シミュレータ上でパスワード/鍵の両認証でSSH接続・ターミナル操作・特殊キー入力ができる
