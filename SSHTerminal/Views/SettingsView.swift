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
