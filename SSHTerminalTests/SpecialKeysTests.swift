import XCTest
import SwiftTerm
@testable import SSHTerminal

@MainActor
final class SpecialKeysTests: XCTestCase {
    final class Delegate: NSObject, TerminalViewDelegate {
        var sent: [[UInt8]] = []
        func send(source: TerminalView, data: ArraySlice<UInt8>) { sent.append(Array(data)) }
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
        func bell(source: TerminalView) {}
        func clipboardCopy(source: TerminalView, content: Data) {}
        func clipboardRead(source: TerminalView) -> Data? { nil }
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }

    private func makeBar() -> (TerminalView, Delegate, SpecialKeysInputAccessory) {
        let view = TerminalView(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let delegate = Delegate()
        view.terminalDelegate = delegate
        let bar = SpecialKeysInputAccessory(terminalView: view)
        view.inputAccessoryView = bar
        return (view, delegate, bar)
    }

    private func button(titled title: String, in root: UIView) -> UIButton? {
        for sub in root.subviews {
            if let button = sub as? UIButton, button.configuration?.title == title { return button }
            if let found = button(titled: title, in: sub) { return found }
        }
        return nil
    }

    private func tap(_ title: String, bar: SpecialKeysInputAccessory) throws {
        let key = try XCTUnwrap(button(titled: title, in: bar), "\(title) ボタンが見つからない")
        key.sendActions(for: .touchUpInside)
    }

    func test_escButton_sendsEscape() throws {
        let (view, delegate, bar) = makeBar()
        try tap("Esc", bar: bar)
        XCTAssertEqual(delegate.sent, [[0x1b]])
    }

    func test_tabButton_sendsTab() throws {
        let (view, delegate, bar) = makeBar()
        try tap("Tab", bar: bar)
        XCTAssertEqual(delegate.sent, [[0x09]])
    }

    func test_arrowUpButton_sendsMoveUpNormal() throws {
        let (view, delegate, bar) = makeBar()
        try tap("↑", bar: bar)
        XCTAssertEqual(delegate.sent, [EscapeSequences.moveUpNormal])
    }

    func test_pageUpButton_sendsCmdPageUp() throws {
        let (view, delegate, bar) = makeBar()
        try tap("PgUp", bar: bar)
        XCTAssertEqual(delegate.sent, [EscapeSequences.cmdPageUp])
    }

    func test_ctrlCButton_sendsControlC() throws {
        let (view, delegate, bar) = makeBar()
        try tap("^C", bar: bar)
        XCTAssertEqual(delegate.sent, [[0x03]])
    }

    func test_ctrlModifier_appliesToNextCharacter() throws {
        let (view, delegate, bar) = makeBar()
        try tap("Ctrl", bar: bar)
        XCTAssertTrue(view.controlModifier)

        view.insertText("c")

        XCTAssertTrue(delegate.sent.contains([0x03]), "Ctrl+C のバイトが送信されていない: \(delegate.sent)")
        XCTAssertFalse(view.controlModifier)
    }

    func test_altModifier_prefixesEscapeAndResets() throws {
        let (view, delegate, bar) = makeBar()
        try tap("Alt", bar: bar)
        XCTAssertTrue(view.metaModifier)

        view.insertText("b")

        let escapeIndex = try XCTUnwrap(delegate.sent.firstIndex(of: [0x1b]), "ESCプレフィックスがない: \(delegate.sent)")
        let bIndex = try XCTUnwrap(delegate.sent.firstIndex(of: Array("b".utf8)), "\"b\" の送信がない: \(delegate.sent)")
        XCTAssertLessThan(escapeIndex, bIndex)
        XCTAssertFalse(view.metaModifier)
    }
}
