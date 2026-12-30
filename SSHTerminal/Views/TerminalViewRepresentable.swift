import SwiftUI
import SwiftTerm

/// 設定画面で変えられる端末の見た目。
struct TerminalAppearance: Equatable {
    let fontSize: Double
    let backgroundHex: String
    let foregroundHex: String

    @MainActor
    func apply(to view: TerminalView) {
        applyFont(to: view)
        applyColors(to: view)
    }

    /// SwiftTermはフォントを設定すると、サイズがある端末のモード(カーソルキーやスクロール領域など)を初期化する。
    /// 動作中のプログラムの表示を崩さないよう、変わったときだけ、サイズを0にした状態で設定する。
    @MainActor
    private func applyFont(to view: TerminalView) {
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        guard font != view.font else { return }
        let size = view.frame.size
        view.frame.size = .zero
        view.layoutIfNeeded()
        view.font = font
        view.frame.size = size
        view.layoutIfNeeded()
    }

    @MainActor
    func applyColors(to view: TerminalView) {
        if let background = UIColor(hex: backgroundHex) {
            view.nativeBackgroundColor = background
        }
        if let foreground = UIColor(hex: foregroundHex) {
            view.nativeForegroundColor = foreground
        }
    }
}

struct TerminalViewRepresentable: UIViewRepresentable {
    let onReady: (TerminalView) -> Void
    let onInput: ([UInt8]) -> Void
    let onResize: (_ cols: Int, _ rows: Int) -> Void
    let fontSize: Double
    let backgroundHex: String
    let foregroundHex: String

    func makeUIView(context: Context) -> TerminalView {
        let view = IMETerminalView(frame: .zero)
        view.terminalDelegate = context.coordinator
        view.inputAccessoryView = SpecialKeysInputAccessory(terminalView: view)
        applyAppearance(to: view)
        context.coordinator.terminalView = view
        DispatchQueue.main.async { onReady(view) }
        return view
    }

    func updateUIView(_ uiView: TerminalView, context: Context) {
        applyAppearance(to: uiView)
    }

    private func applyAppearance(to view: TerminalView) {
        TerminalAppearance(fontSize: fontSize, backgroundHex: backgroundHex, foregroundHex: foregroundHex)
            .apply(to: view)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onInput: onInput, onResize: onResize)
    }

    @MainActor
    final class Coordinator: NSObject, TerminalViewDelegate {
        weak var terminalView: TerminalView?
        /// テストでは専用のものに差し替える。
        var pasteboard = UIPasteboard.general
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
            guard let url = URL(string: link),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else { return }
            UIApplication.shared.open(url)
        }

        func bell(source: TerminalView) {}

        /// 見えていないタブのサーバーに、別のタブへ貼り付ける内容をすり替えさせない。
        func clipboardCopy(source: TerminalView, content: Data) {
            guard source.window != nil else { return }
            pasteboard.string = String(data: content, encoding: .utf8)
        }

        func clipboardRead(source: TerminalView) -> Data? { nil }
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
