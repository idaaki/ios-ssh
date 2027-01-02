import SwiftUI

/// ショートカットの入力欄。SwiftUIのTextFieldではスマート引用符とスマートダッシュを無効にできず、
/// `"`や`--`が置き換わってコマンドが壊れるため、UITextFieldを使う。
struct ShortcutTextField: UIViewRepresentable {
    let text: String
    let onChange: (String) -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = "例: cd /home/sites/xxx"
        field.accessibilityLabel = "ショートカット"
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.returnKeyType = .done
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        // 長いテキストで行の幅を広げない
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged), for: .editingChanged)
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.onChange = onChange
        // 同じ内容でも代入すると、変換中のテキストが確定してしまう
        if uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var onChange: (String) -> Void

        init(onChange: @escaping (String) -> Void) {
            self.onChange = onChange
        }

        @objc func textChanged(_ field: UITextField) {
            onChange(field.text ?? "")
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
}
