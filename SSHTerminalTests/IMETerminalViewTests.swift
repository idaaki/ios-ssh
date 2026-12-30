import SwiftTerm
import SwiftUI
import XCTest
@testable import SSHTerminal

@MainActor
final class IMETerminalViewTests: XCTestCase {
    // MARK: - スパイ

    final class Delegate: NSObject, TerminalViewDelegate {
        var sent: [UInt8] = []
        func send(source: TerminalView, data: ArraySlice<UInt8>) { sent.append(contentsOf: data) }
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

    final class InputDelegateSpy: NSObject, UITextInputDelegate {
        var textWillChangeCount = 0
        var textDidChangeCount = 0
        func selectionWillChange(_ textInput: UITextInput?) {}
        func selectionDidChange(_ textInput: UITextInput?) {}
        func textWillChange(_ textInput: UITextInput?) { textWillChangeCount += 1 }
        func textDidChange(_ textInput: UITextInput?) { textDidChangeCount += 1 }
        @available(iOS 18.4, *)
        func conversationContext(_ context: UIConversationContext?, didChange textInput: UITextInput?) {}
    }

    // MARK: - 準備

    private var windows: [UIWindow] = []
    private var delegates: [Delegate] = []   // terminalDelegateはweakなので保持する

    override func tearDown() async throws {
        for window in windows {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
        }
        windows = []
        delegates = []
        try await super.tearDown()
    }

    private func makeWindow() -> UIWindow {
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: frame)
        window.frame = frame
        windows.append(window)
        return window
    }

    /// ウィンドウに載せ、レイアウト済みの状態にする
    private func mount<V: TerminalView>(_ view: V) -> (V, Delegate) {
        let delegate = Delegate()
        delegates.append(delegate)
        view.terminalDelegate = delegate
        view.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        view.nativeForegroundColor = UIColor(red: 1, green: 1, blue: 0, alpha: 1)
        view.nativeBackgroundColor = UIColor(red: 0, green: 0, blue: 0.5, alpha: 1)

        let window = makeWindow()
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.addSubview(view)
        view.layoutIfNeeded()
        waitUntil { view.caretFrame.height > 1 }
        return (view, delegate)
    }

    private func makeView(
        frame: CGRect = CGRect(x: 0, y: 100, width: 390, height: 400)
    ) -> (IMETerminalView, Delegate) {
        mount(IMETerminalView(frame: frame))
    }

    /// 描画は次フレームで反映されることがあるため、条件が成立するまで待つ
    @discardableResult
    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition() {
            if Date() >= deadline { return false }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        return true
    }

    /// 遅延して起きる更新や送信がないことを確かめるために待つ
    private func settle(_ interval: TimeInterval = 0.2) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: interval))
    }

    // MARK: - 操作

    /// UIKitと同じくObjCディスパッチで呼ぶ
    private func mark(_ text: String?, in view: TerminalView) {
        let length = text?.utf16.count ?? 0
        (view as UITextInput).setMarkedText(text, selectedRange: NSRange(location: length, length: 0))
    }

    private func unmark(_ view: TerminalView) {
        (view as UITextInput).unmarkText()
    }

    /// サーバー出力を流し、カーソル位置が変わるまで待つ
    private func feedMovingCaret(
        _ text: String, to view: TerminalView, file: StaticString = #filePath, line: UInt = #line
    ) {
        let before = view.caretFrame.origin
        view.feed(text: text)
        XCTAssertTrue(waitUntil { view.caretFrame.origin != before },
                      "前提: カーソルが動かない", file: file, line: line)
        settle()
    }

    // MARK: - 観測

    private func shownText(_ view: IMETerminalView) -> String? {
        let overlay = view.markedTextOverlay
        guard !overlay.isHidden, overlay.alpha > 0 else { return nil }
        return overlay.attributedText?.string ?? overlay.text
    }

    private func overlayFrame(_ view: IMETerminalView) -> CGRect {
        view.markedTextOverlay.convert(view.markedTextOverlay.bounds, to: view)
    }

    private func isAtCaret(_ view: IMETerminalView) -> Bool {
        let frame = overlayFrame(view)
        let caret = view.caretFrame
        return abs(frame.minX - caret.minX) <= 2
            && abs(frame.minY - caret.minY) <= caret.height / 2
            && frame.minY <= caret.midY && caret.midY <= frame.maxY
    }

    private func assertShows(
        _ text: String, _ view: IMETerminalView, file: StaticString = #filePath, line: UInt = #line
    ) {
        waitUntil { shownText(view) == text }
        XCTAssertFalse(view.markedTextOverlay.isHidden, "変換中テキストが非表示", file: file, line: line)
        XCTAssertEqual(shownText(view), text, file: file, line: line)
        XCTAssertGreaterThan(view.markedTextOverlay.bounds.width, 0, file: file, line: line)
        XCTAssertGreaterThan(view.markedTextOverlay.bounds.height, 0, file: file, line: line)
    }

    private func assertHidden(
        _ view: IMETerminalView, file: StaticString = #filePath, line: UInt = #line
    ) {
        waitUntil { view.markedTextOverlay.isHidden }
        settle()
        XCTAssertTrue(view.markedTextOverlay.isHidden,
                      "表示が残っている: \(shownText(view) ?? "nil")", file: file, line: line)
    }

    private func assertAtCaret(
        _ view: IMETerminalView, file: StaticString = #filePath, line: UInt = #line
    ) {
        waitUntil { isAtCaret(view) }
        XCTAssertTrue(isAtCaret(view),
                      "overlay=\(overlayFrame(view)) caret=\(view.caretFrame)", file: file, line: line)
    }

    private func isInsideVisibleRightAndBottom(_ view: IMETerminalView) -> Bool {
        let frame = overlayFrame(view)
        return frame.maxX <= view.bounds.maxX + 0.5 && frame.maxY <= view.bounds.maxY + 0.5
    }

    private func assertInsideVisibleRightAndBottom(
        _ view: IMETerminalView, file: StaticString = #filePath, line: UInt = #line
    ) {
        waitUntil { isInsideVisibleRightAndBottom(view) }
        XCTAssertTrue(isInsideVisibleRightAndBottom(view),
                      "overlay=\(overlayFrame(view)) visible=\(view.bounds)", file: file, line: line)
    }

    /// 折り返し・ずらしのどちらでも、ラベルの大きさが全文に足りていること(省略されないこと)
    private func assertNotTruncated(
        _ view: IMETerminalView, file: StaticString = #filePath, line: UInt = #line
    ) {
        let overlay = view.markedTextOverlay
        let unlimited = CGFloat(100_000)
        let probe = UILabel()
        probe.attributedText = overlay.attributedText
        if overlay.numberOfLines == 1 {
            probe.numberOfLines = 1
            let needed = probe.sizeThatFits(CGSize(width: unlimited, height: unlimited))
            XCTAssertLessThanOrEqual(needed.width, overlay.bounds.width + 1,
                                     "幅が足りず省略される", file: file, line: line)
            return
        }
        probe.numberOfLines = 0
        probe.lineBreakMode = overlay.lineBreakMode == .byWordWrapping ? .byWordWrapping : .byCharWrapping
        let fitting = CGSize(width: overlay.bounds.width, height: unlimited)
        let needed = probe.sizeThatFits(fitting)
        XCTAssertLessThanOrEqual(needed.height, overlay.bounds.height + 1,
                                 "高さが足りず省略される", file: file, line: line)
        probe.numberOfLines = overlay.numberOfLines
        XCTAssertEqual(probe.sizeThatFits(fitting).height, needed.height, accuracy: 1,
                       "行数の上限で省略される", file: file, line: line)
    }

    private func attribute(_ key: NSAttributedString.Key, _ view: IMETerminalView) -> Any? {
        guard let text = view.markedTextOverlay.attributedText, text.length > 0 else { return nil }
        return text.attribute(key, at: 0, effectiveRange: nil)
    }

    private func overlayFont(_ view: IMETerminalView) -> UIFont? {
        attribute(.font, view) as? UIFont ?? view.markedTextOverlay.font
    }

    private func overlayForeground(_ view: IMETerminalView) -> UIColor? {
        attribute(.foregroundColor, view) as? UIColor ?? view.markedTextOverlay.textColor
    }

    private func overlayBackground(_ view: IMETerminalView) -> UIColor? {
        view.markedTextOverlay.backgroundColor ?? attribute(.backgroundColor, view) as? UIColor
    }

    private func components(_ color: UIColor) -> [CGFloat]? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        return color.getRed(&r, green: &g, blue: &b, alpha: &a) ? [r, g, b, a] : nil
    }

    private func isSameColor(_ lhs: UIColor?, _ rhs: UIColor) -> Bool {
        guard let left = lhs.flatMap(components), let right = components(rhs) else { return false }
        return zip(left, right).allSatisfy { abs($0 - $1) < 0.01 }
    }

    // MARK: - 表示

    func test_overlay_isHiddenSubviewInitially() {
        let (view, _) = makeView()
        XCTAssertTrue(view.markedTextOverlay.isHidden)
        XCTAssertTrue(view.markedTextOverlay.superview === view)
    }

    func test_setMarkedText_showsText() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
    }

    func test_setMarkedText_underlinesWholeText() throws {
        let (view, _) = makeView()
        mark("にほんご", in: view)
        assertShows("にほんご", view)

        let text = try XCTUnwrap(view.markedTextOverlay.attributedText)
        XCTAssertGreaterThan(text.length, 0)
        text.enumerateAttribute(.underlineStyle, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            XCTAssertNotEqual((value as? NSNumber)?.intValue ?? 0, 0, "下線がない範囲: \(range)")
        }
    }

    func test_setMarkedText_updatesOnEveryCall() {
        let (view, _) = makeView()
        // 入力の進行、変換候補の切替、短い候補への変更
        for text in ["に", "にほ", "にほん", "日本", "二本", "2本", "に"] {
            mark(text, in: view)
            assertShows(text, view)
        }
    }

    func test_setMarkedText_showsTextForAnySelectedRange() {
        let (view, _) = makeView()
        // 文節選択中は範囲付きで渡される
        for range in [NSRange(location: 0, length: 0), NSRange(location: 0, length: 2), NSRange(location: 2, length: 3)] {
            (view as UITextInput).setMarkedText("今日は晴れ", selectedRange: range)
            assertShows("今日は晴れ", view)
        }
    }

    func test_setMarkedText_showsEmojiAndSurrogatePairs() {
        let (view, _) = makeView()
        for text in ["😀", "𠮷野家", "👨‍👩‍👧‍👦と🇯🇵", "か\u{3099}"] {
            mark(text, in: view)
            assertShows(text, view)
        }
    }

    func test_setMarkedText_showsHangul() {
        let (view, delegate) = makeView()
        for text in ["ㅎ", "하", "한"] {
            mark(text, in: view)
            assertShows(text, view)
        }
        view.insertText("한")
        assertHidden(view)
        XCTAssertEqual(delegate.sent, Array("한".utf8))
    }

    func test_setMarkedText_afterCommit_showsOnlyNewText() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        view.insertText("日本")
        mark("ご", in: view)
        assertShows("ご", view)
    }

    func test_setMarkedText_afterCancel_showsAgain() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        mark(nil, in: view)
        assertHidden(view)
        mark("えいご", in: view)
        assertShows("えいご", view)
    }

    func test_overlays_areIndependentBetweenViews() {
        let (first, _) = makeView()
        let (second, _) = makeView()
        mark("いち", in: first)
        assertShows("いち", first)
        assertHidden(second)

        mark("に", in: second)
        assertShows("に", second)
        assertShows("いち", first)
    }

    // MARK: - inputDelegate(UIKitが随時差し替える)

    func test_setMarkedText_afterInputDelegateReplaced_showsTextAndNotifiesDelegate() {
        let (view, _) = makeView()
        let spy = InputDelegateSpy()
        (view as UITextInput).inputDelegate = spy
        mark("にほん", in: view)
        assertShows("にほん", view)
        XCTAssertGreaterThan(spy.textWillChangeCount, 0)
        XCTAssertEqual(spy.textDidChangeCount, spy.textWillChangeCount)
    }

    func test_setMarkedText_withoutInputDelegate_showsText() {
        let (view, _) = makeView()
        (view as UITextInput).inputDelegate = nil
        mark("にほん", in: view)
        assertShows("にほん", view)
        mark(nil, in: view)
        assertHidden(view)
    }

    // MARK: - 消去

    func test_insertText_hidesOverlay() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        view.insertText("日本")
        assertHidden(view)
    }

    func test_unmarkText_hidesOverlay() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        unmark(view)
        assertHidden(view)
    }

    func test_setMarkedTextNil_hidesOverlayAndSendsNothing() {
        let (view, delegate) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        mark(nil, in: view)
        assertHidden(view)
        XCTAssertEqual(delegate.sent, [])
    }

    func test_setMarkedTextEmpty_hidesOverlayAndSendsNothing() {
        let (view, delegate) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        mark("", in: view)
        assertHidden(view)
        unmark(view)
        assertHidden(view)
        XCTAssertEqual(delegate.sent, [])
    }

    func test_setMarkedTextEmpty_withoutComposition_staysHidden() {
        let (view, _) = makeView()
        mark("", in: view)
        assertHidden(view)
        mark(nil, in: view)
        assertHidden(view)
    }

    func test_deleteBackward_duringComposition_hidesOverlay() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        view.deleteBackward()
        XCTAssertNil(view.markedTextRange, "前提: deleteBackwardはmarked textを消す")
        assertHidden(view)
    }

    func test_newline_duringComposition_hidesOverlay() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        view.insertText("\n")
        assertHidden(view)
    }

    func test_resignFirstResponder_overlayMatchesRemainingMarkedText() {
        let (view, _) = makeView()
        XCTAssertTrue(view.becomeFirstResponder(), "前提: フォーカスを得られない")
        settle()
        mark("にほん", in: view)
        assertShows("にほん", view)

        XCTAssertTrue(view.resignFirstResponder())
        settle(0.5)

        // 消えるか、残っているmarked textと一致するかのどちらか
        let remaining = view.markedTextRange.flatMap { view.text(in: $0) } ?? ""
        XCTAssertEqual(shownText(view) ?? "", remaining)
    }

    func test_plainTyping_neverShowsOverlay() {
        let (view, delegate) = makeView()
        for text in ["l", "s", " ", "あ"] {
            view.insertText(text)
            XCTAssertTrue(view.markedTextOverlay.isHidden)
        }
        view.deleteBackward()
        assertHidden(view)
        XCTAssertEqual(delegate.sent, Array("ls あ".utf8) + [0x7f])
    }

    // MARK: - フォントと色

    func test_overlay_usesTerminalFontAndColors() throws {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)

        let font = try XCTUnwrap(overlayFont(view))
        XCTAssertEqual(font.pointSize, view.font.pointSize, accuracy: 0.01)
        XCTAssertEqual(font.fontName, view.font.fontName)
        XCTAssertTrue(isSameColor(overlayForeground(view), view.nativeForegroundColor))
        XCTAssertTrue(isSameColor(overlayBackground(view), view.nativeBackgroundColor))
    }

    func test_overlay_isOpaque() throws {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)
        XCTAssertEqual(view.markedTextOverlay.alpha, 1, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(overlayBackground(view)).cgColor.alpha, 1, accuracy: 0.01)
    }

    func test_fontSizeChange_duringComposition_updatesOverlay() {
        let (view, _) = makeView()
        feedMovingCaret("user$ ", to: view)
        mark("にほん", in: view)
        assertShows("にほん", view)

        view.font = UIFont.monospacedSystemFont(ofSize: 24, weight: .regular)
        view.setNeedsLayout()
        view.layoutIfNeeded()

        XCTAssertTrue(waitUntil { overlayFont(view)?.pointSize == 24 }, "フォントサイズに追従しない")
        assertShows("にほん", view)
        assertAtCaret(view)
        assertNotTruncated(view)
    }

    func test_colorChange_duringComposition_updatesOverlay() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)

        view.nativeForegroundColor = UIColor(red: 0, green: 1, blue: 0, alpha: 1)
        view.nativeBackgroundColor = UIColor(red: 0.5, green: 0, blue: 0, alpha: 1)
        view.setNeedsLayout()
        view.layoutIfNeeded()

        XCTAssertTrue(waitUntil { isSameColor(overlayForeground(view), view.nativeForegroundColor) }, "文字色に追従しない")
        XCTAssertTrue(waitUntil { isSameColor(overlayBackground(view), view.nativeBackgroundColor) }, "背景色に追従しない")
    }

    // MARK: - 位置

    func test_overlay_isPlacedAtCaret() {
        let (view, _) = makeView()
        feedMovingCaret("line1\r\nuser$ ", to: view)
        XCTAssertGreaterThan(view.caretFrame.minX, 0)
        XCTAssertGreaterThan(view.caretFrame.minY, 0)

        mark("にほん", in: view)
        assertShows("にほん", view)
        assertAtCaret(view)
        assertInsideVisibleRightAndBottom(view)
        assertNotTruncated(view)
    }

    func test_serverOutput_duringComposition_overlayFollowsCaret() {
        let (view, delegate) = makeView()
        feedMovingCaret("$ ", to: view)
        mark("にほん", in: view)
        assertShows("にほん", view)
        assertAtCaret(view)

        feedMovingCaret("output\r\n\r\nuser$ ", to: view)

        assertShows("にほん", view)
        assertAtCaret(view)
        XCTAssertEqual(delegate.sent, [])
    }

    func test_scrolledContent_overlayUsesContentCoordinates() {
        let (view, _) = makeView()
        feedMovingCaret((1...100).map { "line\($0)\r\n" }.joined() + "$ ", to: view)
        XCTAssertTrue(waitUntil { view.contentOffset.y > 0 }, "前提: スクロールしていない")
        settle()

        mark("にほん", in: view)
        assertShows("にほん", view)
        assertAtCaret(view)
        XCTAssertTrue(view.bounds.contains(CGPoint(x: overlayFrame(view).midX, y: overlayFrame(view).midY)),
                      "可視範囲にない: overlay=\(overlayFrame(view)) visible=\(view.bounds)")
        assertInsideVisibleRightAndBottom(view)
    }

    func test_scrollbackAndReturn_overlayIsAtCaret() {
        let (view, _) = makeView()
        feedMovingCaret((1...100).map { "line\($0)\r\n" }.joined() + "$ ", to: view)
        XCTAssertTrue(waitUntil { view.contentOffset.y > 0 }, "前提: スクロールしていない")
        settle()
        let bottom = view.contentOffset

        mark("にほん", in: view)
        view.setContentOffset(.zero, animated: false)
        settle()
        view.setContentOffset(bottom, animated: false)
        settle()

        assertShows("にほん", view)
        assertAtCaret(view)
        assertInsideVisibleRightAndBottom(view)
    }

    func test_resize_duringComposition_overlayStaysAtCaretAndVisible() {
        let (view, _) = makeView()
        feedMovingCaret((1...100).map { "line\($0)\r\n" }.joined() + "$ ", to: view)
        mark("にほん", in: view)
        assertShows("にほん", view)

        // 横向き、縦向きの順に回転した相当のサイズ変更
        for size in [CGSize(width: 700, height: 200), CGSize(width: 390, height: 400)] {
            view.frame.size = size
            view.layoutIfNeeded()
            settle(0.5)
            assertShows("にほん", view)
            assertAtCaret(view)
            assertInsideVisibleRightAndBottom(view)
        }
    }

    func test_hiddenCursor_overlayIsShownAtCaret() {
        let (view, _) = makeView()
        feedMovingCaret("\u{1b}[?25l\r\n\r\nuser$ ", to: view)
        mark("にほん", in: view)
        assertShows("にほん", view)
        assertAtCaret(view)
    }

    // MARK: - はみ出し

    func test_textNearRightEdge_isFullyVisible() {
        let (view, _) = makeView()
        let cols = Int(view.bounds.width / view.caretFrame.width)
        feedMovingCaret(String(repeating: "x", count: cols - 2), to: view)

        // 画面幅には収まるが、カーソルの右側には収まらない長さ
        let text = "日本語の変換中"
        mark(text, in: view)
        assertShows(text, view)
        assertInsideVisibleRightAndBottom(view)
        XCTAssertGreaterThanOrEqual(overlayFrame(view).minX, view.bounds.minX - 0.5)
        assertNotTruncated(view)
    }

    func test_textWiderThanView_isNotTruncatedNorOverflowing() {
        let (view, _) = makeView()
        feedMovingCaret("user$ ", to: view)
        let text = String(repeating: "日本語入力", count: 12)
        mark(text, in: view)
        assertShows(text, view)
        assertInsideVisibleRightAndBottom(view)
        assertNotTruncated(view)
    }

    func test_longTextOnLastRow_doesNotOverflowBottom() {
        let (view, _) = makeView()
        feedMovingCaret((1...100).map { "line\($0)\r\n" }.joined() + "$ ", to: view)
        XCTAssertTrue(waitUntil { view.contentOffset.y > 0 }, "前提: スクロールしていない")
        settle()

        let text = String(repeating: "日本語入力", count: 12)
        mark(text, in: view)
        assertShows(text, view)
        assertInsideVisibleRightAndBottom(view)
        assertNotTruncated(view)
    }

    func test_hugeText_staysInsideVisibleArea() {
        let (view, delegate) = makeView()
        let text = String(repeating: "あ", count: 5000)
        mark(text, in: view)
        XCTAssertTrue(waitUntil { !view.markedTextOverlay.isHidden }, "表示されない")
        assertInsideVisibleRightAndBottom(view)
        view.insertText(text)
        assertHidden(view)
        XCTAssertEqual(delegate.sent, Array(text.utf8))
    }

    func test_longThenShortText_shrinksOverlay() {
        let (view, _) = makeView()
        let long = String(repeating: "日本語入力", count: 12)
        mark(long, in: view)
        assertShows(long, view)
        let longFrame = overlayFrame(view)

        mark("に", in: view)
        assertShows("に", view)
        assertAtCaret(view)
        XCTAssertLessThan(overlayFrame(view).width, longFrame.width, "前の長文の領域が残っている")
    }

    // MARK: - 送信バイト列

    func test_composition_sendsNothingUntilCommit() {
        let (view, delegate) = makeView()
        for text in ["n", "に", "にほ", "にほん", "日本", "二本"] {
            mark(text, in: view)
        }
        settle()
        XCTAssertEqual(delegate.sent, [])
    }

    func test_insertText_sendsCommittedTextOnce() {
        let (view, delegate) = makeView()
        mark("にほん", in: view)
        mark("日本", in: view)
        view.insertText("日本")
        unmark(view)   // 確定後に呼ばれても二重送信しない
        settle()
        XCTAssertEqual(delegate.sent, Array("日本".utf8))
    }

    func test_unmarkText_sendsMarkedTextOnce() {
        let (view, delegate) = makeView()
        mark("日本", in: view)
        unmark(view)
        unmark(view)
        settle()
        XCTAssertEqual(delegate.sent, Array("日本".utf8))
    }

    func test_commitThenNewline_sendsTextAndReturn() {
        let (view, delegate) = makeView()
        mark("日本", in: view)
        unmark(view)
        view.insertText("\n")
        settle()
        XCTAssertEqual(delegate.sent, Array("日本".utf8) + [0x0d])
        assertHidden(view)
    }

    /// 従来のTerminalViewに同じ操作をしたときと、送信バイト列が一致すること
    func test_sentBytes_matchPlainTerminalView() {
        let scenarios: [(name: String, run: (TerminalView) -> Void)] = [
            ("変換中に1文字削除", { self.mark("にほん", in: $0); $0.deleteBackward() }),
            ("変換中に削除して再入力", {
                self.mark("にほん", in: $0); $0.deleteBackward()
                self.mark("にほ", in: $0); $0.insertText("二歩")
            }),
            ("変換中に改行", { self.mark("にほん", in: $0); $0.insertText("\n") }),
            ("取消後に通常入力", { self.mark("にほん", in: $0); self.mark(nil, in: $0); $0.insertText("a") }),
            ("空文字の後に確定", { self.mark("に", in: $0); self.mark("", in: $0); $0.insertText("日") }),
            ("連続した変換", {
                self.mark("にほん", in: $0); $0.insertText("日本")
                self.mark("ご", in: $0); self.unmark($0)
            }),
            ("確定後に削除", { self.mark("にほん", in: $0); $0.insertText("日本"); $0.deleteBackward() }),
            ("絵文字の確定と削除", { self.mark("👨‍👩‍👧‍👦", in: $0); self.unmark($0); $0.deleteBackward() }),
            ("ハングルの再構成", {
                $0.insertText("ㅎ"); $0.deleteBackward(); $0.insertText("하")
                $0.deleteBackward(); $0.insertText("한")
            }),
            ("Ctrl修飾", { $0.controlModifier = true; $0.insertText("c") }),
        ]

        for (name, run) in scenarios {
            let (plain, plainDelegate) = mount(TerminalView(frame: CGRect(x: 0, y: 100, width: 390, height: 400)))
            let (view, delegate) = makeView()
            run(plain)
            run(view)
            settle()
            XCTAssertFalse(plainDelegate.sent.isEmpty, "前提: \(name)")
            XCTAssertEqual(delegate.sent, plainDelegate.sent, name)
        }
    }

    // MARK: - タッチ

    func test_overlay_doesNotInterceptTouches() {
        let (view, _) = makeView()
        mark("にほん", in: view)
        assertShows("にほん", view)

        let frame = overlayFrame(view)
        let hit = view.hitTest(CGPoint(x: frame.midX, y: frame.midY), with: nil)
        XCTAssertNotNil(hit)
        XCTAssertFalse(hit?.isDescendant(of: view.markedTextOverlay) ?? false, "overlayがタッチを奪っている")
    }

    // MARK: - SwiftUIへの組み込み

    func test_representable_createsIMETerminalViewWiredToInput() throws {
        var ready: TerminalView?
        var input: [UInt8] = []
        let representable = TerminalViewRepresentable(
            onReady: { ready = $0 },
            onInput: { input.append(contentsOf: $0) },
            onResize: { _, _ in },
            fontSize: 18,
            backgroundHex: "#102030",
            foregroundHex: "#FF8000"
        )
        let window = makeWindow()
        window.rootViewController = UIHostingController(rootView: representable)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        waitUntil { ready != nil }

        let view = try XCTUnwrap(ready as? IMETerminalView, "IMETerminalViewが生成されていない")
        XCTAssertTrue(view.inputAccessoryView is SpecialKeysInputAccessory)

        mark("にほん", in: view)
        assertShows("にほん", view)
        XCTAssertEqual(try XCTUnwrap(overlayFont(view)).pointSize, 18, accuracy: 0.01)
        XCTAssertTrue(isSameColor(overlayForeground(view), try XCTUnwrap(UIColor(hex: "#FF8000"))))
        XCTAssertTrue(isSameColor(overlayBackground(view), try XCTUnwrap(UIColor(hex: "#102030"))))
        XCTAssertEqual(input, [])

        view.insertText("日本")
        settle()
        XCTAssertEqual(input, Array("日本".utf8))
        assertHidden(view)
    }
}
