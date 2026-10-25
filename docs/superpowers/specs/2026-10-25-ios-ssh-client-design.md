# iOS SSHクライアント 設計書

日付: 2026-10-25

## 目的

iOSデバイスから指定したIPアドレスのホストへ、ユーザ名+パスワードまたは秘密鍵でSSH接続し、ターミナル操作を行えるアプリを作る。iOS標準キーボードで入力困難なキー(Esc, Tab, Ctrl, Alt, 矢印など)は専用ツールバーでサポートする。

## 技術スタック

- **言語/UI**: Swift / SwiftUI (iOS 17+。CitadelがiOS 17を要求)
- **SSH**: [Citadel](https://github.com/orlandos-nl/Citadel) (Pure Swift, SwiftNIOベース, SPM)
- **ターミナルエミュレーション**: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (VT100互換)
- **ビルド**: Xcodeプロジェクト + Swift Package Manager

## スコープ

### 含む
- ホストへのSSH接続 (パスワード認証 / 秘密鍵認証)
- ターミナル表示・操作 (SwiftTerm)
- 接続情報の保存・一覧・選択・削除
- 秘密鍵ファイルのインポート (ファイルピッカー)
- 特殊キーバー (Esc, Tab, Ctrl, Alt, 矢印, Home/End/PgUp/PgDn, Ctrl組合せ)

### 含まない
- known_hosts によるホストキー検証 (初版は accept-anything)
- ポートフォワーディング、SFTP、Mosh等
- iPad最適化・マルチセッション

## アーキテクチャ

SwiftUI + MV。画面3つ + サービス層。

```
SSHTerminalApp
├── HostListView          … 保存ホスト一覧 / 追加・削除 / タップで接続
├── HostEditView          … ホスト追加・編集 (名前, ホスト, ポート, ユーザ名, 認証方式)
│                            認証方式=鍵 の場合は鍵ファイルインポートボタン
└── TerminalSessionView   … ターミナル画面
    ├── TerminalViewRepresentable … SwiftTerm TerminalView のSwiftUIラップ
    └── SpecialKeysBar    … キーボード上部の特殊キーツールバー
```

### コンポーネント

| コンポーネント | 責務 | 依存 |
|---|---|---|
| `Host` (Model, Codable, Identifiable) | 接続情報: id, 名前, ホスト, ポート, ユーザ名, 認証方式(password/key), (keyの場合)鍵識別子 | なし |
| `HostStore` (ObservableObject) | ホスト一覧のCRUDとJSON永続化 (Application Support) | Foundation |
| `KeychainStore` | パスワード・秘密鍵データの保存/取得/削除 (kSecClassGenericPassword) | Security |
| `SSHSession` | Citadel SSHClientのラップ。接続→PTY付きシェル要求→入出力ストリーム仲介。切断処理 | Citadel |
| `TerminalViewRepresentable` (UIViewRepresentable) | SwiftTerm TerminalViewをSwiftUIに橋渡し。`TerminalDelegate.send` → SSH書込み、SSH出力 → `feed` | SwiftTerm |
| `SpecialKeysBar` | 特殊キー入力。TerminalViewの`inputAccessoryView`を差し替えるUIKitビューとして実装。Ctrl/Altはトグル式モディファイア(SwiftTermの`controlModifier`/`metaModifier`を利用し、次の1文字を制御コード化: Ctrl+C→0x03)。^C/^D/^Lは直接バイト送信 | SwiftTerm |

### データフロー

```
[入力] キーボード / SpecialKeysBar
  → TerminalView (TerminalDelegate.send(source:data:))
  → TerminalViewRepresentable.Coordinator
  → SSHSession.write(Data)
  → SSH channel (stdin)

[出力] SSH channel (stdout/stderr)
  → SSHSession.onOutput クロージャ
  → TerminalView.feed(byteArray:)
  → 画面描画
```

### 接続シーケンス

1. HostListViewでホストをタップ → TerminalSessionViewへ遷移
2. SSHSession.connect(host):
   - KeychainStoreからパスワード or 秘密鍵を取得
   - `SSHClient.connect(host:port:authenticationMethod:hostKeyValidator:)` (hostKeyValidator は accept-anything)
   - PTY要求 (端末サイズはTerminalViewのcols/rowsから。初期値 80x24)
   - シェルチャネル開通
3. 入出力ループ開始
4. 画面を閉じる / エラー → 切断して一覧へ

### 特殊キー仕様

- **Esc**: 0x1B
- **Tab**: 0x09
- **矢印/Home/End/PgUp/PgDn**: VT100エスケープシーケンス (SwiftTermの`TerminalView`が持つキー送信API経由、なければ自前でバイト列送信)
- **Ctrl**: トグルボタン。ONの状態で英字キー等を押すと制御コード送信 (a=0x01 ... z=0x1A, [=0x1B, \\=0x1C, ]=0x1D, ^=0x1E, _=0x1F)。送信後は自動でOFF
- **Alt**: トグルボタン。ONの状態で次の1文字の前にESC(0x1B)を付与

### 認証情報の保存

- パスワード: Keychain (`service=app.bundle.id`, `account=host.id`)
- 秘密鍵: ファイルピッカー(UIDocumentPicker)でインポート → 鍵データをKeychainに保存。ホストモデルには参照用の識別子のみ保持
- ホスト一覧(非秘匿情報): Application Support内のJSONファイル

### エラーハンドリング

| エラー | 挙動 |
|---|---|
| 接続タイムアウト/到達不能 | アラート「接続できませんでした」→ 一覧へ戻る |
| 認証失敗 | アラート「認証に失敗しました」→ 一覧へ戻る |
| セッション切断 (リモートclose/ネットワーク断) | アラート「切断されました」→ 一覧へ戻る |
| 鍵ファイル読込失敗 (不正形式) | 編集画面でアラート表示、画面遷移なし |

### テスト方針

- **ユニットテスト**: Host の Codable 往復、HostStore の CRUD/永続化、KeychainStore の保存/取得/削除、制御コード変換ロジック (Ctrl+文字 → バイト値)
- **手動テスト (実機/シミュレータ)**: ローカル/既知のSSHサーバへ接続し、shell操作・特殊キー・切断を確認

## ファイル構成 (予定)

```
SSHTerminal/
├── SSHTerminalApp.swift
├── Models/
│   ├── Host.swift
│   └── AuthMethod.swift
├── Services/
│   ├── HostStore.swift
│   ├── KeychainStore.swift
│   └── SSHSession.swift
├── Views/
│   ├── HostListView.swift
│   ├── HostEditView.swift
│   ├── TerminalSessionView.swift
│   ├── TerminalViewRepresentable.swift
│   └── SpecialKeysBar.swift
└── SSHTerminalTests/
    ├── HostStoreTests.swift
    ├── KeychainStoreTests.swift
    └── ControlCodeTests.swift
```
