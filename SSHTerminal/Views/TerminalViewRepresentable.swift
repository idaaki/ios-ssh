import SwiftUI
import SwiftTerm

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
        view.font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        if let background = UIColor(hex: backgroundHex) {
            view.nativeBackgroundColor = background
        }
        if let foreground = UIColor(hex: foregroundHex) {
            view.nativeForegroundColor = foreground
        }
    }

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
            guard let url = URL(string: link),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else { return }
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
