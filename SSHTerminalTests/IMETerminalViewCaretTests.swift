import SwiftTerm
import XCTest
@testable import SSHTerminal

/// 変換中テキストの位置のうち、カーソルだけの移動とスクロールバックに関するテスト
@MainActor
final class IMETerminalViewCaretTests: XCTestCase {
    private var window: UIWindow!
    private var view: IMETerminalView!

    override func setUp() async throws {
        try await super.setUp()
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: frame)
        window.frame = frame
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()

        view = IMETerminalView(frame: CGRect(x: 0, y: 100, width: 390, height: 400))
        view.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        controller.view.addSubview(view)
        view.layoutIfNeeded()
        settle()
    }

    override func tearDown() async throws {
        window.isHidden = true
        window.rootViewController = nil
        window = nil
        view = nil
        try await super.tearDown()
    }

    // MARK: - 操作と観測

    /// 描画は次フレーム以降に反映されるため待つ
    private func settle(_ interval: TimeInterval = 0.3) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: interval))
    }

    private func feed(_ text: String) {
        view.feed(text: text)
        settle()
    }

    /// UIKitと同じくObjCディスパッチで呼ぶ
    private func mark(_ text: String) {
        (view as UITextInput).setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0))
    }

    private func lines(_ range: ClosedRange<Int>) -> String {
        range.map { "line\($0)\r\n" }.joined()
    }

    /// 最下行にプロンプトを出し、変換中にする
    private func startComposingAfterScrollback() {
        feed(lines(1...100) + "$ ")
        XCTAssertGreaterThan(view.contentOffset.y, 0, "前提: スクロールしていない")
        mark("にほん")
        assertAtCaret()
    }

    private func assertAtCaret(file: StaticString = #filePath, line: UInt = #line) {
        let overlay = view.markedTextOverlay
        let caret = view.caretFrame
        XCTAssertFalse(overlay.isHidden, "変換中テキストが非表示", file: file, line: line)
        XCTAssertEqual(overlay.frame.minX, caret.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(overlay.frame.minY, caret.minY, accuracy: caret.height / 2, file: file, line: line)
    }

    private func assertAtVisibleBottom(file: StaticString = #filePath, line: UInt = #line) {
        let overlay = view.markedTextOverlay
        XCTAssertFalse(overlay.isHidden, "変換中テキストが非表示", file: file, line: line)
        XCTAssertEqual(overlay.frame.maxY, view.bounds.maxY, accuracy: 1,
                       "caret=\(view.caretFrame)", file: file, line: line)
    }

    // MARK: - カーソルだけの移動

    /// 文字の出力を伴わないため、画面の再描画には頼れない
    func test_cursorOnlyMovement_duringComposition_overlayFollowsCaret() {
        feed("line1\r\nuser$ ")
        mark("に")
        assertAtCaret()

        for (name, sequence) in [("左", "\u{1b}[D"), ("右", "\u{1b}[C"), ("行頭", "\r")] {
            let before = view.caretFrame.minX
            feed(sequence)
            XCTAssertNotEqual(view.caretFrame.minX, before, "前提: カーソルが動かない (\(name))")
            assertAtCaret()
        }
    }

    // MARK: - スクロールバック

    func test_scrollback_overlayIsAtVisibleBottomAndKeepsScrollPosition() {
        startComposingAfterScrollback()

        view.scrollUp(lines: 50)
        settle()
        let offset = view.contentOffset
        mark("日本")

        assertAtVisibleBottom()
        XCTAssertEqual(view.contentOffset, offset)
    }

    /// 出力が増えると、更新されないcaretFrameは本来のカーソルより上に取り残される
    func test_outputDuringScrollback_overlayStaysAtVisibleBottomAtAnyScrollPosition() {
        startComposingAfterScrollback()
        view.scrollUp(lines: 50)
        settle()
        let staleCaret = view.caretFrame

        feed(lines(101...200) + "$ ")
        XCTAssertEqual(view.caretFrame, staleCaret, "前提: caretFrameが更新されている")
        assertAtVisibleBottom()

        // 古いcaretFrameが可視範囲の途中に入る位置と、可視範囲より上になる位置
        let rowsToStaleCaret = Int((staleCaret.minY - view.bounds.midY) / staleCaret.height)
        view.scrollDown(lines: rowsToStaleCaret)
        settle()
        XCTAssertEqual(view.caretFrame, staleCaret, "前提: caretFrameが更新されている")
        XCTAssertTrue(view.bounds.insetBy(dx: 0, dy: staleCaret.height * 2).contains(staleCaret.origin),
                      "前提: 古いcaretFrameが可視範囲の途中にない")
        assertAtVisibleBottom()

        view.scrollDown(lines: 30)
        settle()
        XCTAssertLessThan(view.caretFrame.maxY, view.bounds.minY, "前提: 古いcaretFrameが可視範囲より上にない")
        assertAtVisibleBottom()

        view.scroll(toPosition: 1)
        settle()
        XCTAssertGreaterThan(view.caretFrame.minY, staleCaret.minY, "前提: caretFrameが更新されない")
        assertAtCaret()
    }

    func test_hiddenCursorWithoutScrollback_overlayIsAtCaretNotBottom() {
        feed(lines(1...100) + "\u{1b}[?25l\u{1b}[5;3H")
        mark("にほん")
        assertAtCaret()
        XCTAssertLessThan(view.markedTextOverlay.frame.maxY, view.bounds.midY, "下端へ寄っている")
    }

    /// カーソル非表示でも、可視範囲内にある間は下端へ寄せない
    func test_hiddenCursorDuringScrollback_overlayIsAtCaretWhileCaretRowIsVisible() {
        feed(lines(1...100) + "\u{1b}[5;3H\u{1b}[?25l")
        mark("にほん")
        assertAtCaret()

        for lines in [3, 7] {
            view.scrollUp(lines: lines)
            settle()
            XCTAssertTrue(view.bounds.contains(view.caretFrame), "前提: カーソルが可視範囲外にある")
            assertAtCaret()
        }

        view.scrollUp(lines: 50)
        settle()
        assertAtVisibleBottom()

        view.scroll(toPosition: 1)
        settle()
        assertAtCaret()
    }

    /// 文字の出力を伴わない移動でも、可視範囲の内外が変われば追従する
    func test_hiddenCursorMovement_duringScrollback_overlayFollowsVisibility() {
        feed(lines(1...100) + "\u{1b}[5;3H\u{1b}[?25l")
        mark("にほん")
        view.scrollUp(lines: 3)
        settle()
        assertAtCaret()

        feed("\u{1b}[999;3H")
        assertAtVisibleBottom()

        feed("\u{1b}[5;3H")
        assertAtCaret()
    }

    // MARK: - 色

    private func assertColorsMatchTerminal(file: StaticString = #filePath, line: UInt = #line) {
        let overlay = view.markedTextOverlay
        let foreground = overlay.attributedText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        XCTAssertEqual(foreground, view.nativeForegroundColor, file: file, line: line)
        XCTAssertEqual(overlay.backgroundColor, view.nativeBackgroundColor, file: file, line: line)
    }

    /// カーソルが可視範囲外にある間はcaretFrameが更新されないため、カーソルの追従には頼れない
    func test_colorChange_duringScrollback_updatesOverlay() {
        startComposingAfterScrollback()
        view.scrollUp(lines: 30)
        settle()
        assertAtVisibleBottom()

        let before = view.nativeBackgroundColor
        feed("\u{1b}]11;#ffffff\u{7}\u{1b}]10;#000000\u{7}")
        XCTAssertNotEqual(view.nativeBackgroundColor, before, "前提: 端末の色が変わらない")
        assertColorsMatchTerminal()

        view.nativeForegroundColor = UIColor(red: 1, green: 0, blue: 0, alpha: 1)
        settle()
        assertColorsMatchTerminal()

        view.nativeBackgroundColor = UIColor(red: 0, green: 1, blue: 0, alpha: 1)
        settle()
        assertColorsMatchTerminal()
        assertAtVisibleBottom()
    }

    // MARK: - 折り返し

    func test_wrappedText_coversFullVisibleWidth() {
        feed("user$ ")
        // 全角文字の幅では割り切れず、右端に余りが出る長さ
        mark(String(repeating: "日本語入力", count: 12))
        let overlay = view.markedTextOverlay
        XCTAssertGreaterThan(overlay.frame.height, view.caretFrame.height * 1.5, "前提: 折り返していない")
        XCTAssertEqual(overlay.frame.minX, view.bounds.minX, accuracy: 0.5)
        XCTAssertEqual(overlay.frame.width, view.bounds.width, accuracy: 0.5)

        mark("に")
        assertAtCaret()
        XCTAssertLessThan(overlay.frame.width, view.bounds.width / 2, "全幅のまま残っている")
    }
}
