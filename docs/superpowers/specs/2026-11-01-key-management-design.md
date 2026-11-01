# 鍵管理機能 設計書

日付: 2026-11-01

## 目的

アプリ内でSSH鍵ペア (Ed25519) を生成・管理できるようにする。生成した鍵は複数ホストの認証に使い回せ、公開鍵をコピーしてサーバーの authorized_keys に登録できる。既存の鍵ファイルインポート機能はそのまま維持する。

## スコープ

### 含む
- 鍵管理画面 (一覧・生成・詳細・削除)
- Ed25519鍵ペア生成 (パスフレーズなし、OpenSSH形式)
- 公開鍵の表示・コピー (authorized_keys形式)
- ホスト編集画面で管理鍵を選択可能にする
- 使用中の鍵は削除不可

### 含まない
- RSA鍵の生成 (CitadelがRSA秘密鍵のOpenSSH形式書き出しに非対応のため。インポートは従来どおりRSA対応)
- パスフレーズ付き鍵の生成・利用 (アプリがパスフレーズ付き鍵の解析に非対応のため)
- 鍵のエクスポート (秘密鍵をファイルとして書き出す機能)

## データモデル

### SSHKey (新設)

```swift
struct SSHKey: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String          // ユーザーが付ける表示名
    var keyType: String       // "ssh-ed25519" (将来の拡張用に文字列で保持)
    var publicKey: String     // authorized_keys形式 ("ssh-ed25519 AAAA... comment")
    var createdAt: Date
}
```

- 一覧は Application Support 内 `keys.json` に保存 (HostStoreと同じ構造の `KeyStore`)
- 秘密鍵PEMは Keychain に `account = "key.<UUID>"` で保存。既存のホスト直保存 (`account = <host UUID>`) と名前空間を分離

### Host (変更)

```swift
var keyID: UUID?  // 追加。nil なら従来形式 (インポート鍵 or パスワード)
```

- `authMethod == .privateKey` かつ `keyID != nil` → 管理鍵を使用
- `authMethod == .privateKey` かつ `keyID == nil` → インポート鍵を使用 (従来動作)
- Optional追加のため既存の hosts.json はそのまま復号可能 (後方互換)

## 鍵生成 (SSHKeyGenerator)

```swift
enum SSHKeyGenerator {
    struct GeneratedKey {
        let privateKeyPEM: String   // OpenSSH形式
        let publicKey: String       // authorized_keys形式
    }
    static func generate(comment: String) -> GeneratedKey
}
```

- 秘密鍵: `Curve25519.Signing.PrivateKey()` (swift-crypto) で生成 → Citadelの `makeSSHRepresentation(comment:)` でOpenSSH形式PEM化
- 公開鍵: SSH wire format (`"ssh-ed25519"` 文字列 + 32バイト公開鍵、各UInt32 BE長前置) をbase64化し `"ssh-ed25519 <base64> <comment>"` 形式で構築。Citadelの該当ヘルパーはinternal参照不可のため自前実装
- 生成処理は全工程非throw (Curve25519生成・PEM化・base64化はいずれも失敗しないため)
- 生成済みPEMは `SSHKeyParser` で解析できること (ed25519判定・認証メソッド構築) をテストで保証

## 画面

```
HostListView (toolbarに鍵アイコン追加)
└── KeyListView            … 鍵一覧 (名前, 型, 作成日)。空状態はContentUnavailableView
    ├── KeyGenerateView    … sheet。名前入力 + 生成 → 結果表示 (公開鍵 + コピーボタン)
    └── KeyDetailView      … 名称編集、型、作成日、公開鍵 + コピー、使用中ホスト一覧
HostEditView (認証=秘密鍵 の場合)
    ├── 管理鍵選択 Menu     … KeyStoreの鍵を名前で選択
    └── 鍵ファイルを選択    … 従来のファイルインポート (維持)
```

### 各画面の仕様

- **KeyListView**: ForEach + swipe削除。削除時に `HostStore.hosts` に `keyID` 参照があれば削除不可のアラート (使用中ホスト名を表示)。ツールバー + ボタンで生成sheet
- **KeyGenerateView**: 名前TextField (必須) + 生成Button。名前は生成時のcommentに使用する。生成後は同一sheet内で公開鍵とコピーボタンを表示 (サーバーへの登録を促す)。完了ボタンで閉じる
- **KeyDetailView**: 名前編集 (保存はKeyStore.update)。使用中ホスト一覧を表示 (削除不可判断の根拠としても有用)
- **HostEditView**: 秘密鍵選択時のUIを「管理鍵を選択 (Menu)」と「鍵ファイルを選択」の併存に。既存ホストでインポート鍵使用中は「インポート済み」表示を維持。管理鍵→インポート、インポート→管理鍵の切り替えも可能

## 接続フロー (変更)

TerminalSessionView の認証情報読み込み:

```
if host.authMethod == .privateKey {
    if let keyID = host.keyID {
        keyPEM = KeychainStore.load(account: "key.\(keyID.uuidString)")
    } else {
        keyPEM = KeychainStore.load(account: host.id.uuidString)  // 従来
    }
}
```

SSHSession・SSHKeyParser は変更なし。

## 削除・整合性ルール

- 鍵の削除: KeyStore.delete + Keychain から秘密鍵削除。使用中 (`hosts` に参照あり) は削除不可
- ホストの削除: 従来どおり (鍵はホストと独立なので鍵側は削除しない)
- 参照切れ (`keyID` の指す鍵が存在しない): 接続時に「認証情報が保存されていません」エラーとして既存挙動に流す (keys.json欠損等の異常系のみ)

## エラーハンドリング

| エラー | 挙動 |
|---|---|
| Keychain保存/削除失敗 (鍵生成時・削除時) | 各画面でアラート表示 |
| 使用中の鍵を削除しようとした | アラート「使用中のホストがあるため削除できません (<ホスト名>)」 |
| 管理鍵の秘密鍵がKeychainに見つからない | 接続時の既存エラー (missingCredentials) に流す |

## テスト方針

- **SSHKeyGeneratorTests**
  - 生成PEMが `SSHKeyParser.detectType` で `.ed25519` と判定される
  - 生成PEMから `SSHKeyParser.authenticationMethod` (Curve25519sshEd25519初期化) が構築できる (往復)
  - 公開鍵の形式検証: `ssh-ed25519 ` 前置、base64の復号結果が wire format、埋め込み公開鍵が秘密鍵の公開鍵と一致
  - commentが公開鍵行末尾に含まれる
- **KeyStoreTests** (HostStoreTestsと同様、一時ファイルで)
  - add / delete / update のCRUD、JSON永続化の往復
  - Keychain秘密鍵の保存・読込・削除 (アカウントprefix `key.` を含む)

## ファイル構成 (予定)

```
SSHTerminal/
├── Models/
│   ├── Host.swift            (変更: keyID追加)
│   └── SSHKey.swift          (新設)
├── Services/
│   ├── KeyStore.swift        (新設)
│   ├── SSHKeyGenerator.swift (新設)
│   └── KeychainStore.swift   (変更: 鍵用アカウントヘルパー追加)
├── Views/
│   ├── HostListView.swift    (変更: 鍵管理への導線)
│   ├── HostEditView.swift    (変更: 管理鍵選択)
│   ├── KeyListView.swift     (新設)
│   ├── KeyGenerateView.swift (新設)
│   └── KeyDetailView.swift   (新設)
└── SSHTerminalTests/
    ├── SSHKeyGeneratorTests.swift (新設)
    └── KeyStoreTests.swift        (新設)
```

ビルドは xcodegen でプロジェクト再生成 (`sources: [SSHTerminal]` の自動取り込み)。
