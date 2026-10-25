# ターミナル外観設定 実装計画 (Bounded)

**Goal:** 設定画面で文字サイズ・背景色・文字色を変更でき、ターミナルに即時反映される。

**承認済み設計 (2026-10-25 チャット):**
- 永続化: `@AppStorage` (UserDefaults)。キー: `terminalFontSize` (Double, デフォルト13), `terminalBackgroundColor` / `terminalForegroundColor` (hex文字列 "#RRGGBB", デフォルト `#000000` / `#FFFFFF`)
- SettingsView: Form — 文字サイズスライダー(8〜24, step 1, pt表示) / 背景色・文字色のColorPicker / 等幅フォントでのプレビュー
- ホスト一覧ツールバー左上に歯車ボタン → シート表示
- TerminalViewへの適用: `font` (monospacedSystemFont) / `nativeBackgroundColor` / `nativeForegroundColor` (いずれもpublic確認済み)。値はTerminalSessionViewが@AppStorageで保持しTerminalViewRepresentableにplain propertyとして渡す。updateUIViewで再適用→接続中も即時反映
- スコープ外: ANSIパレット個別変更、太字/イタリック

## Global Constraints

- iOS 17.0, SWIFT_VERSION 5.0, UIテキストは日本語
- 新規ファイル追加後は `xcodegen` 再生成
- xcodebuildに `-skipPackagePluginValidation -skipMacroValidation` 必須
- シミュレータ destination: `-destination 'platform=iOS Simulator,id=60BDD207-1337-454C-A085-54CBF461975C'`

---

### Task S1: UIColor↔hex変換ヘルパー

**Files:**
- Create: `SSHTerminal/Utilities/UIColorHex.swift`
- Test: `SSHTerminalTests/UIColorHexTests.swift`

**Interfaces:**
- Produces: `extension UIColor` — `convenience init?(hex: String)` ("#RRGGBB"、"#"省略可、大文字小文字不問、不正はnil) / `var hexString: String` ("#RRGGBB"大文字、アルファ無視)

- [ ] **Step 1: 失敗するテストを書く**

```swift
import XCTest
@testable import SSHTerminal

final class UIColorHexTests: XCTestCase {
    func test_init_parsesValidHex() {
        let color = UIColor(hex: "#FF8000")
        XCTAssertNotNil(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(color!.getRed(&r, green: &g, blue: &b, alpha: &a))
        XCTAssertEqual(r, 1.0, accuracy: 0.01)
        XCTAssertEqual(g, 0x80 / 255.0, accuracy: 0.01)
        XCTAssertEqual(b, 0.0, accuracy: 0.01)
    }

    func test_init_acceptsNoHashAndLowercase() {
        XCTAssertNotNil(UIColor(hex: "ff8000"))
    }

    func test_init_rejectsInvalid() {
        XCTAssertNil(UIColor(hex: "xyz"))
        XCTAssertNil(UIColor(hex: "#12345"))   // 5桁
        XCTAssertNil(UIColor(hex: ""))
    }

    func test_hexString_roundTrip() {
        XCTAssertEqual(UIColor(hex: "#1A2B3C")?.hexString, "#1A2B3C")
        XCTAssertEqual(UIColor.red.hexString, "#FF0000")
    }
}
```

- [ ] **Step 2: 失敗を確認** (`xcodebuild test ... -only-testing:SSHTerminalTests/UIColorHexTests` → コンパイルエラー)
- [ ] **Step 3: 実装**

```swift
import UIKit

extension UIColor {
    /// "#RRGGBB" / "RRGGBB" 形式のhex文字列から生成。不正な形式はnil。
    convenience init?(hex: String) {
        var string = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if string.hasPrefix("#") { string.removeFirst() }
        guard string.count == 6, let value = UInt64(string, radix: 16) else { return nil }
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    /// "#RRGGBB" 形式 (大文字)。アルファは無視。
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X",
                      Int((r * 255).rounded()),
                      Int((g * 255).rounded()),
                      Int((b * 255).rounded()))
    }
}
```

- [ ] **Step 4: パスを確認**
- [ ] **Step 5: コミット** `feat: UIColorのhex変換ヘルパー`

---

### Task S2: SettingsView + 一覧への歯車ボタン

**Files:**
- Create: `SSHTerminal/Views/SettingsView.swift`
- Modify: `SSHTerminal/Views/HostListView.swift` (歯車ボタン+シート)

**Interfaces:**
- Consumes: Task S1のUIColor hex拡張
- Produces: `struct SettingsView: View`。@AppStorageキー: `terminalFontSize`/`terminalBackgroundColor`/`terminalForegroundColor`

- [ ] **Step 1: 実装**

```swift
import SwiftUI

struct SettingsView: View {
    @AppStorage("terminalFontSize") private var fontSize = 13.0
    @AppStorage("terminalBackgroundColor") private var backgroundHex = "#000000"
    @AppStorage("terminalForegroundColor") private var foregroundHex = "#FFFFFF"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("文字サイズ") {
                HStack {
                    Slider(value: $fontSize, in: 8...24, step: 1)
                    Text("\(Int(fontSize)) pt")
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
            }

            Section("色") {
                ColorPicker("背景色", selection: backgroundColor, supportsOpacity: false)
                ColorPicker("文字色", selection: foregroundColor, supportsOpacity: false)
            }

            Section("プレビュー") {
                Text("user@host:~$ ls -la")
                    .font(.system(size: fontSize, design: .monospaced))
                    .foregroundStyle(Color(UIColor(hex: foregroundHex) ?? .white))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color(UIColor(hex: backgroundHex) ?? .black))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
        }
        .navigationTitle("設定")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完了") { dismiss() }
            }
        }
    }

    private var backgroundColor: Binding<Color> {
        Binding(
            get: { Color(UIColor(hex: backgroundHex) ?? .black) },
            set: { backgroundHex = UIColor($0).hexString }
        )
    }

    private var foregroundColor: Binding<Color> {
        Binding(
            get: { Color(UIColor(hex: foregroundHex) ?? .white) },
            set: { foregroundHex = UIColor($0).hexString }
        )
    }
}
```

- [ ] **Step 2: HostListView に歯車ボタンを追加**

`HostListView.swift` の変更:
- `@State private var showingSettings = false` を追加
- `.toolbar` 内に先頭で以下を追加:
```swift
ToolbarItem(placement: .topBarLeading) {
    Button { showingSettings = true } label: {
        Image(systemName: "gearshape")
    }
}
```
- 既存の `.sheet(item: $editingHost)` の後に追加:
```swift
.sheet(isPresented: $showingSettings) {
    NavigationStack { SettingsView() }
}
```

- [ ] **Step 3: ビルド確認** → BUILD SUCCEEDED
- [ ] **Step 4: コミット** `feat: 設定画面 (文字サイズ/背景色/文字色)`

---

### Task S3: ターミナルへの外観反映

**Files:**
- Modify: `SSHTerminal/Views/TerminalViewRepresentable.swift`
- Modify: `SSHTerminal/Views/TerminalSessionView.swift`

**Interfaces:**
- Consumes: Task S1のUIColor hex拡張
- Produces: `TerminalViewRepresentable` に `fontSize: Double` / `backgroundHex: String` / `foregroundHex: String` プロパティ追加

- [ ] **Step 1: TerminalViewRepresentable を変更**

- 構造体に3プロパティを追加 (let)。既存の onReady/onInput/onResize はそのまま。
- `makeUIView` で `applyAppearance(to: view)` を呼ぶ (SpecialKeysInputAccessory設定の後)
- `updateUIView` で `applyAppearance(to: uiView)` を呼ぶ
- 追加:

```swift
    private func applyAppearance(to view: TerminalView) {
        view.font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        if let background = UIColor(hex: backgroundHex) {
            view.nativeBackgroundColor = background
        }
        if let foreground = UIColor(hex: foregroundHex) {
            view.nativeForegroundColor = foreground
        }
    }
```
- 既存の `view.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)` は applyAppearance に統合して削除

- [ ] **Step 2: TerminalSessionView を変更**

- 3つの@AppStorageを追加:
```swift
    @AppStorage("terminalFontSize") private var fontSize = 13.0
    @AppStorage("terminalBackgroundColor") private var backgroundHex = "#000000"
    @AppStorage("terminalForegroundColor") private var foregroundHex = "#FFFFFF"
```
- `TerminalViewRepresentable(...)` の呼び出しに `fontSize: fontSize, backgroundHex: backgroundHex, foregroundHex: foregroundHex` を渡す
- `.background(Color.black)` は削除 (背景色は設定に従う)

- [ ] **Step 3: ビルド + 全テスト** → BUILD SUCCEEDED / 全テストパス
- [ ] **Step 4: シミュレータで表示確認**: install+launch+screenshot (手順はTask 11と同様)
- [ ] **Step 5: コミット** `feat: ターミナルへ外観設定を反映`
