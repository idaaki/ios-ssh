import SwiftTerm
import XCTest
@testable import SSHTerminal

/// タブの切替と表示サイズの追従。偽の接続はTerminalTabTestsのものを使う。
@MainActor
final class TerminalTabContainerTests: XCTestCase {
    private let portrait = CGRect(x: 0, y: 0, width: 390, height: 600)
    private let appearance = TerminalAppearance(fontSize: 13, backgroundHex: "#000000", foregroundHex: "#FFFFFF")
    private var factory: FakeConnectionFactory!
    private var store: TerminalTabStore!
    private var window: UIWindow!
    private var container: TerminalContainerView!

    override func setUp() async throws {
        try await super.setUp()
        factory = FakeConnectionFactory()
        store = factory.makeStore()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        container = TerminalContainerView(frame: portrait)
        window.rootViewController?.view.addSubview(container)
    }

    override func tearDown() async throws {
        window.endEditing(true)
        window.isHidden = true
        window = nil
        container = nil
        store = nil
        factory = nil
        try await super.tearDown()
    }

    private func show(_ tab: TerminalTab) {
        tab.apply(appearance)
        container.show(tab)
        container.layoutIfNeeded()
    }

    private func resizeContainer(_ width: CGFloat, _ height: CGFloat) {
        container.frame.size = CGSize(width: width, height: height)
        container.layoutIfNeeded()
    }

    /// 表示して接続完了まで進める
    private func openShown(_ name: String) async throws -> (TerminalTab, FakeTerminalConnection) {
        let tab = store.open(makeHost(name: name))
        show(tab)
        let connection = try XCTUnwrap(factory.connections.last)
        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        return (tab, connection)
    }

    private func dimensions(_ tab: TerminalTab) -> TerminalSize? {
        tab.terminalView.terminalContentSnapshot(region: .viewport).map {
            TerminalSize(cols: $0.inputState.dimensions.cols, rows: $0.inputState.dimensions.rows)
        }
    }

    private func inputState(_ tab: TerminalTab) -> TerminalInputStateSnapshot? {
        tab.terminalView.terminalContentSnapshot(region: .viewport)?.inputState
    }

    /// 遅延して送られるものがないことを確かめるために待つ
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    // MARK: - サイズ

    func test_show_connectsWithLaidOutSize() async throws {
        let (tab, connection) = try await openShown("a")
        XCTAssertEqual(tab.terminalView.frame, container.bounds)
        XCTAssertEqual(connection.starts, [try XCTUnwrap(dimensions(tab))])
        XCTAssertGreaterThan(connection.starts[0].cols, 40)
    }

    /// 端末の初期サイズと同じときはsizeChangedが呼ばれない
    func test_show_connectsEvenWhenSizeEqualsInitialSize() throws {
        let tab = store.open(makeHost())
        let initial = try XCTUnwrap(dimensions(tab))
        tab.apply(TerminalAppearance(fontSize: 5, backgroundHex: "#000000", foregroundHex: "#FFFFFF"))
        let cell = tab.terminalView.caretFrame.size
        container.frame.size = CGSize(
            width: CGFloat(initial.cols) * cell.width + 1, height: CGFloat(initial.rows) * cell.height + 1
        )
        container.show(tab)
        container.layoutIfNeeded()
        XCTAssertEqual(dimensions(tab), initial, "前提: 初期サイズと一致している")
        XCTAssertEqual(factory.connections.first?.starts, [initial])
    }

    func test_transientSizes_areNotSentAndKeepContentWidth() async throws {
        let (tab, connection) = try await openShown("a")
        let size = dimensions(tab)
        for (width, height) in [(0, 0), (390, 0), (0, 600), (3, 600), (390, 5), (100_000, 600), (390, 100_000)] {
            resizeContainer(CGFloat(width), CGFloat(height))
            try await settle()
            XCTAssertEqual(dimensions(tab), size, "\(width)x\(height)")
        }
        XCTAssertEqual(connection.resizes, [])
    }

    func test_transientSize_doesNotStartConnection() {
        container.frame.size = .zero
        let tab = store.open(makeHost())
        show(tab)
        XCTAssertEqual(tab.status, .idle)
        resizeContainer(390, 600)
        XCTAssertEqual(tab.status, .connecting)
    }

    /// 横向きのキーボード表示中など、狭いままの場合は既定のサイズで接続し、広がったら追従する
    func test_areaStaysTooSmall_connectsWithDefaultSizeThenFollows() async throws {
        resizeContainer(390, 5)
        let tab = store.open(makeHost())
        let initial = try XCTUnwrap(dimensions(tab))
        show(tab)
        XCTAssertEqual(tab.status, .idle, "一時的なサイズかもしれない間は待つ")
        await waitUntil("接続の開始") { tab.status == .connecting }
        let connection = try XCTUnwrap(factory.connections.first)
        XCTAssertEqual(connection.starts, [initial])

        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        resizeContainer(390, 600)
        try await settle()
        XCTAssertNotEqual(dimensions(tab), initial)
        XCTAssertEqual(connection.resizes, [try XCTUnwrap(dimensions(tab))])
        XCTAssertEqual(factory.callCount, 1)
    }

    /// 狭い間に切り替えたり画面を離れたりしたタブは接続しない
    func test_areaTooSmall_doesNotConnectTabNoLongerShown() async throws {
        resizeContainer(390, 5)
        let a = store.open(makeHost(name: "a"))
        show(a)
        let b = store.open(makeHost(name: "b"))
        show(b)
        await waitUntil("表示中のタブの接続") { b.status == .connecting }
        XCTAssertEqual(a.status, .idle)

        show(a)
        container.removeFromSuperview()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(a.status, .idle)
        XCTAssertEqual(factory.callCount, 1)
    }

    func test_consecutiveSizeChanges_sendOnlyLastSize() async throws {
        let (tab, connection) = try await openShown("a")
        resizeContainer(390, 300)
        resizeContainer(390, 400)
        try await settle()
        XCTAssertEqual(connection.resizes, [try XCTUnwrap(dimensions(tab))])
    }

    func test_sizeChangedWhileHidden_isAppliedOnSwitch() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, _) = try await openShown("b")
        let before = dimensions(a)
        resizeContainer(800, 300)
        try await settle()
        XCTAssertEqual(aConnection.resizes, [], "非表示の間は送らない")

        show(a)
        try await settle()
        XCTAssertNotEqual(dimensions(a), before)
        XCTAssertEqual(dimensions(a), dimensions(b))
        XCTAssertEqual(aConnection.resizes, [try XCTUnwrap(dimensions(a))])
    }

    func test_fontSizeChange_isAppliedToHiddenTabOnSwitch() async throws {
        let (a, aConnection) = try await openShown("a")
        _ = try await openShown("b")
        let before = try XCTUnwrap(dimensions(a))
        a.apply(TerminalAppearance(fontSize: 20, backgroundHex: "#102030", foregroundHex: "#FF8000"))
        container.show(a)
        container.layoutIfNeeded()
        try await settle()

        XCTAssertEqual(a.terminalView.font.pointSize, 20)
        XCTAssertEqual(a.terminalView.nativeBackgroundColor, UIColor(hex: "#102030"))
        XCTAssertEqual(a.terminalView.nativeForegroundColor, UIColor(hex: "#FF8000"))
        XCTAssertLessThan(try XCTUnwrap(dimensions(a)).cols, before.cols)
        XCTAssertEqual(aConnection.resizes, [try XCTUnwrap(dimensions(a))])
    }

    /// フォントを再設定するとDECSTRが起き、vimなどの表示が崩れる
    func test_switchingWithSameAppearance_keepsTerminalModes() async throws {
        let (a, connection) = try await openShown("a")
        connection.emit(output: "\u{1b}[?1h")
        let (b, _) = try await openShown("b")
        show(a)
        show(b)
        show(a)
        XCTAssertEqual(a.terminalView.terminalContentSnapshot(region: .viewport)?.inputState.applicationCursor, true)
    }

    /// 代替画面、カーソルキー、スクロール領域を設定し、領域の下端で改行したときに領域内だけが動くかを確かめる
    func test_colorChange_keepsTerminalModesAndScrollRegion() async throws {
        let (tab, connection) = try await openShown("a")
        connection.emit(output: "\u{1b}[?1049h\u{1b}[?1h\u{1b}[1;5r")
        await waitUntil("モードの設定") { self.inputState(tab)?.applicationCursor == true }
        tab.apply(TerminalAppearance(fontSize: 13, backgroundHex: "#102030", foregroundHex: "#FF8000"))
        container.layoutIfNeeded()
        XCTAssertEqual(tab.terminalView.nativeBackgroundColor, UIColor(hex: "#102030"))
        XCTAssertEqual(tab.terminalView.nativeForegroundColor, UIColor(hex: "#FF8000"))
        XCTAssertEqual(inputState(tab)?.applicationCursor, true)

        connection.emit(output: "\u{1b}[5;1HX\r\nY")
        await waitUntil("領域内の出力") { self.screenText(tab).contains("Y") }
        let rows = tab.terminalView.terminalContentSnapshot(region: .viewport)?.rows.map(\.text) ?? []
        XCTAssertEqual(rows.firstIndex { $0.hasPrefix("X") }, 3)
        XCTAssertEqual(rows.firstIndex { $0.hasPrefix("Y") }, 4)
    }

    func test_fontSizeChange_keepsTerminalModesAndFollowsSize() async throws {
        let (shown, shownConnection) = try await openShown("a")
        shownConnection.emit(output: "\u{1b}[?1049h\u{1b}[?1h")
        await waitUntil("モードの設定") { self.inputState(shown)?.applicationCursor == true }
        let before = try XCTUnwrap(dimensions(shown))
        let frame = shown.terminalView.frame
        shown.apply(TerminalAppearance(fontSize: 20, backgroundHex: "#000000", foregroundHex: "#FFFFFF"))
        container.layoutIfNeeded()
        try await settle()

        XCTAssertEqual(inputState(shown)?.applicationCursor, true)
        XCTAssertEqual(shown.terminalView.frame, frame)
        let after = try XCTUnwrap(dimensions(shown))
        XCTAssertLessThan(after.cols, before.cols)
        XCTAssertLessThan(after.rows, before.rows)
        XCTAssertEqual(shownConnection.resizes, [after])
    }

    func test_fontSizeChange_keepsShowingLastLine() async throws {
        let (tab, connection) = try await openShown("a")
        let view = tab.terminalView
        connection.emit(output: (1...200).map { "line\($0)\r\n" }.joined())
        await waitUntil("出力") { self.screenText(tab).contains("line200") }
        for size in [20.0, 8.0] {
            tab.apply(TerminalAppearance(fontSize: size, backgroundHex: "#000000", foregroundHex: "#FFFFFF"))
            container.layoutIfNeeded()
            await waitUntil("\(size)ptでの最新行の表示") {
                view.contentOffset.y > 0 && abs(view.contentSize.height - view.bounds.maxY) < view.caretFrame.height
            }
            let shown = view.terminalContentSnapshot(region: .viewport)?.rows.map(\.text) ?? []
            XCTAssertTrue(shown.contains { $0.contains("line200") }, "\(shown)")
        }
    }

    // MARK: - 開閉 (windowの更新がcontainerのレイアウトより後になる場合)

    private static let closedWindow = CGSize(width: 390, height: 844)
    private static let closedArea = CGSize(width: 390, height: 600)
    private static let openWindow = CGSize(width: 1000, height: 800)
    private static let openArea = CGSize(width: 1000, height: 650)

    /// windowだけを変える。containerのレイアウトは促さない
    private func resizeWindow(_ size: CGSize) {
        window.frame.size = size
        XCTAssertEqual(window.bounds.size, size, "前提: windowの大きさが変わる")
    }

    private func resizeContainer(_ size: CGSize) {
        resizeContainer(size.width, size.height)
    }

    /// 外からレイアウトを促さずに、端末が表示領域に追従し、最終サイズが1回だけ送られることを確かめる
    private func assertFollowsAndSendsOnce(
        _ tab: TerminalTab, _ connection: FakeTerminalConnection,
        file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let before = connection.starts.last
        await waitUntil("表示領域への追従", file: file, line: line) { tab.terminalView.frame == self.container.bounds }
        await waitUntil("サイズの送信", file: file, line: line) { !connection.resizes.isEmpty }
        try await settle()
        XCTAssertEqual(tab.terminalView.frame, container.bounds, file: file, line: line)
        XCTAssertNotEqual(dimensions(tab), before, "前提: 行数か列数が変わる", file: file, line: line)
        XCTAssertEqual(connection.resizes, [try XCTUnwrap(dimensions(tab))], file: file, line: line)
        XCTAssertEqual(connection.starts.count, 1, file: file, line: line)
    }

    func test_openingWithLateWindowUpdate_followsAndSendsFinalSizeOnce() async throws {
        let (tab, connection) = try await openShown("a")
        resizeContainer(Self.openArea)
        resizeWindow(Self.openWindow)
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    func test_closingWithLateWindowUpdate_followsAndSendsFinalSizeOnce() async throws {
        resizeWindow(Self.openWindow)
        resizeContainer(Self.openArea)
        let (tab, connection) = try await openShown("a")
        XCTAssertEqual(tab.terminalView.frame, container.bounds, "前提: 開いた状態で表示している")
        resizeContainer(Self.closedArea)
        resizeWindow(Self.closedWindow)
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    /// windowの更新が同じ処理の中で終わらない場合
    func test_windowUpdatedLaterThanLayout_sendsNothingUntilThenFollows() async throws {
        let (tab, connection) = try await openShown("a")
        resizeContainer(Self.openArea)
        try await settle()
        XCTAssertEqual(connection.resizes, [], "windowに合わない間は送らない")
        resizeWindow(Self.openWindow)
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    func test_windowUpdatedBeforeLayout_sendsFinalSizeOnce() async throws {
        let (tab, connection) = try await openShown("a")
        resizeWindow(Self.openWindow)
        resizeContainer(Self.openArea)
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    func test_repeatedOpeningAndClosing_sendsOnlyFinalSize() async throws {
        let (tab, connection) = try await openShown("a")
        for (area, size) in [
            (Self.openArea, Self.openWindow), (Self.closedArea, Self.closedWindow), (Self.openArea, Self.openWindow)
        ] {
            resizeContainer(area)
            resizeWindow(size)
        }
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    func test_openingThenClosingAtOnce_sendsNothing() async throws {
        let (tab, connection) = try await openShown("a")
        let size = dimensions(tab)
        resizeContainer(Self.openArea)
        resizeWindow(Self.openWindow)
        resizeContainer(Self.closedArea)
        resizeWindow(Self.closedWindow)
        try await settle()
        XCTAssertEqual(tab.terminalView.frame, container.bounds)
        XCTAssertEqual(dimensions(tab), size)
        XCTAssertEqual(connection.resizes, [])
    }

    /// Split Viewなどでwindow自体が狭くなる場合
    func test_windowBecomesNarrowAfterLayout_followsAndSendsFinalSizeOnce() async throws {
        let (tab, connection) = try await openShown("a")
        resizeContainer(180, 600)
        resizeWindow(CGSize(width: 180, height: 844))
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    /// 接続前に開閉した場合。どのサイズで接続を始めても、最後に伝わるのは実際のサイズになる
    func test_idleTabWithLateWindowUpdate_connectsOnceAndEndsWithFinalSize() async throws {
        resizeContainer(Self.openArea)
        let tab = store.open(makeHost())
        show(tab)
        XCTAssertEqual(tab.status, .idle, "前提: まだ接続していない")
        resizeWindow(Self.openWindow)
        await waitUntil("接続の開始") { tab.status == .connecting }
        let connection = try XCTUnwrap(factory.connections.first)
        connection.emit(.connected)
        await waitUntil("接続完了") { tab.status == .connected }
        await waitUntil("表示領域への追従") { tab.terminalView.frame == self.container.bounds }
        try await settle()
        XCTAssertEqual((connection.starts + connection.resizes).last, try XCTUnwrap(dimensions(tab)))
        XCTAssertEqual(connection.starts.count, 1)
        XCTAssertEqual(factory.callCount, 1)
    }

    func test_switchBeforeWindowUpdate_resizesOnlyShownTab() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        let hiddenFrame = b.terminalView.frame
        resizeContainer(Self.openArea)
        show(a)
        resizeWindow(Self.openWindow)
        try await assertFollowsAndSendsOnce(a, aConnection)
        XCTAssertEqual(b.terminalView.frame, hiddenFrame)
        XCTAssertEqual(bConnection.resizes, [], "非表示のタブには送らない")
        XCTAssertEqual(container.subviews, [a.terminalView])
    }

    func test_leavingScreenBeforeWindowUpdate_sendsNothingUntilReturn() async throws {
        let (tab, connection) = try await openShown("a")
        let frame = tab.terminalView.frame
        resizeContainer(Self.openArea)
        container.removeFromSuperview()
        resizeWindow(Self.openWindow)
        try await settle()
        XCTAssertEqual(tab.terminalView.frame, frame)
        XCTAssertEqual(connection.resizes, [])

        window.rootViewController?.view.addSubview(container)
        try await assertFollowsAndSendsOnce(tab, connection)
    }

    func test_terminalMovedBeforeWindowUpdate_followsOnlyNewContainer() async throws {
        let (tab, connection) = try await openShown("a")
        resizeContainer(Self.openArea)
        // どちらのwindowの大きさでも使えるサイズ
        let next = TerminalContainerView(frame: CGRect(x: 0, y: 0, width: 500, height: 300))
        window.rootViewController?.view.addSubview(next)
        next.show(tab)
        next.layoutIfNeeded()
        resizeWindow(Self.openWindow)
        await waitUntil("サイズの送信") { !connection.resizes.isEmpty }
        try await settle()
        XCTAssertTrue(tab.terminalView.superview === next)
        XCTAssertEqual(tab.terminalView.frame, next.bounds)
        XCTAssertEqual(connection.resizes, [try XCTUnwrap(dimensions(tab))])
    }

    func test_tabClosedBeforeWindowUpdate_neitherSendsNorReconnects() async throws {
        let (tab, connection) = try await openShown("a")
        resizeContainer(Self.openArea)
        store.close(tab.id)
        resizeWindow(Self.openWindow)
        try await settle()
        XCTAssertTrue(connection.isDisconnected)
        XCTAssertEqual(connection.resizes, [])
        XCTAssertEqual(factory.callCount, 1)
    }

    func test_containerReleasedBeforeWindowUpdate_isNotRetained() async throws {
        let (_, connection) = try await openShown("a")
        resizeContainer(Self.openArea)
        weak var released = container
        container.removeFromSuperview()
        container = nil
        resizeWindow(Self.openWindow)
        await waitUntil("containerの解放") { released == nil }
        try await settle()
        XCTAssertEqual(connection.resizes, [])
    }

    func test_openingWhileComposing_keepsKeyboardAndComposingText() async throws {
        let (tab, connection) = try await openShown("a")
        tab.toggleKeyboard()
        (tab.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        resizeContainer(Self.openArea)
        resizeWindow(Self.openWindow)
        try await assertFollowsAndSendsOnce(tab, connection)
        XCTAssertTrue(tab.terminalView.isFirstResponder)
        XCTAssertNotNil(tab.terminalView.markedTextRange)
        XCTAssertEqual(connection.written, [])
    }

    /// 使えないサイズが続いても、レイアウトを繰り返し続けない
    func test_areaStaysUnusable_stopsLayingOut() async throws {
        let (tab, connection) = try await openShown("a")
        let size = dimensions(tab)
        let method = try XCTUnwrap(
            class_getInstanceMethod(TerminalContainerView.self, #selector(UIView.layoutSubviews))
        )
        let original = method_getImplementation(method)
        typealias Layout = @convention(c) (UIView, Selector) -> Void
        let callOriginal = unsafeBitCast(original, to: Layout.self)
        var lastLayout = Date.distantPast
        let counting: @convention(block) (UIView) -> Void = { view in
            lastLayout = Date()
            callOriginal(view, #selector(UIView.layoutSubviews))
        }
        method_setImplementation(method, imp_implementationWithBlock(counting))
        defer { method_setImplementation(method, original) }

        resizeContainer(3, 600)
        resizeWindow(Self.openWindow)
        XCTAssertGreaterThan(lastLayout, .distantPast, "前提: レイアウトを記録できている")
        await waitUntil("レイアウトの停止", timeout: 10) { Date().timeIntervalSince(lastLayout) > 1 }
        XCTAssertEqual(dimensions(tab), size)
        XCTAssertEqual(connection.resizes, [])
    }

    // MARK: - クリップボード

    /// 見えていないタブのサーバーに、別のタブへ貼り付ける内容をすり替えさせない。
    /// 他のアプリの内容を読むと許可の確認で止まるため、専用のクリップボードを使う
    func test_clipboardCopyFromServer_isAcceptedOnlyWhileShown() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        for tab in [a, b] {
            let delegate = try XCTUnwrap(tab.terminalView.terminalDelegate as? TerminalViewRepresentable.Coordinator)
            XCTAssertEqual(delegate.pasteboard, .general)
            delegate.pasteboard = pasteboard
        }
        pasteboard.string = "user-copied"

        aConnection.emit(output: "\u{1b}]52;c;\(Data("hidden".utf8).base64EncodedString())\u{07}done")
        await waitUntil("非表示中の出力") { self.screenText(a).contains("done") }
        try await settle()
        XCTAssertEqual(pasteboard.string, "user-copied")

        bConnection.emit(output: "\u{1b}]52;c;\(Data("shown".utf8).base64EncodedString())\u{07}")
        await waitUntil("表示中のタブからのコピー") { pasteboard.string == "shown" }
    }

    // MARK: - 表示の切替

    func test_switch_showsOnlySelectedTerminal() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, _) = try await openShown("b")
        XCTAssertEqual(container.subviews, [b.terminalView])
        XCTAssertNil(a.terminalView.window)

        aConnection.emit(output: "hidden-output")
        await waitUntil("非表示中の出力") { self.screenText(a).contains("hidden-output") }
        show(a)
        await waitUntil("表示の切替") { self.container.subviews == [a.terminalView] }
    }

    /// 遷移中に、前の画面が端末を取り返さない
    func test_oldContainer_doesNotTakeBackTerminal() async throws {
        let (a, _) = try await openShown("a")
        let next = TerminalContainerView(frame: portrait)
        window.rootViewController?.view.addSubview(next)
        next.show(a)
        show(a)
        resizeContainer(390, 200)
        XCTAssertTrue(a.terminalView.superview === next)
        XCTAssertEqual(a.terminalView.frame.height, 600)
    }

    // MARK: - キーボード

    func test_switch_movesFirstResponderOnlyWhenKeyboardIsShown() async throws {
        let (a, _) = try await openShown("a")
        let (b, _) = try await openShown("b")
        XCTAssertFalse(b.terminalView.isFirstResponder)

        b.toggleKeyboard()
        XCTAssertTrue(b.terminalView.isFirstResponder)
        show(a)
        await waitUntil("キーボードの引き継ぎ") { a.terminalView.isFirstResponder }
        XCTAssertFalse(b.terminalView.isFirstResponder)
        await waitUntil("切替元の取り外し") { self.container.subviews == [a.terminalView] }

        a.toggleKeyboard()
        show(b)
        try await settle()
        XCTAssertFalse(b.terminalView.isFirstResponder)
        XCTAssertEqual(container.subviews, [b.terminalView])
    }

    /// 引き継ぎが済むまでの入力は、変換中の文字と同じ切替元のタブに届く
    func test_inputBeforeKeyboardMoves_goesToPreviousTabOnly() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        b.toggleKeyboard()
        (b.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        show(a)
        XCTAssertTrue(b.terminalView.isFirstResponder, "前提: まだ引き継いでいない")
        XCTAssertFalse(a.terminalView.isFirstResponder)
        (b.terminalView as UITextInput).setMarkedText("日本", selectedRange: NSRange(location: 2, length: 0))
        b.terminalView.insertText("日本")
        b.terminalView.insertText("x")

        await waitUntil("キーボードの引き継ぎ") { a.terminalView.isFirstResponder }
        a.terminalView.insertText("y")
        try await settle()
        XCTAssertEqual(bConnection.written, Array("日本x".utf8))
        XCTAssertEqual(aConnection.written, [0x79])
    }

    /// 引き継ぎの前に続けて切り替えても、最後に選んだタブだけに引き継ぐ
    func test_consecutiveSwitches_moveKeyboardToLastTabOnly() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        let (c, cConnection) = try await openShown("c")
        c.toggleKeyboard()
        (c.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        show(a)
        show(b)

        await waitUntil("キーボードの引き継ぎ") { b.terminalView.isFirstResponder }
        try await settle()
        XCTAssertTrue(b.terminalView.isFirstResponder)
        XCTAssertEqual(container.subviews, [b.terminalView])
        XCTAssertEqual(cConnection.written, Array("にほん".utf8))
        XCTAssertEqual(aConnection.written, [])
        XCTAssertEqual(bConnection.written, [])
    }

    func test_switchBackBeforeKeyboardMoves_keepsKeyboardAndComposingText() async throws {
        let (a, _) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        b.toggleKeyboard()
        (b.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        show(a)
        show(b)
        try await settle()

        XCTAssertEqual(container.subviews, [b.terminalView])
        XCTAssertTrue(b.terminalView.isFirstResponder)
        XCTAssertNotNil(b.terminalView.markedTextRange)
        XCTAssertEqual(bConnection.written, [])
    }

    /// 引き継ぎの前にキーボードボタンが押された場合
    func test_keyboardToggledBeforeItMoves_commitsToPreviousTab() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        b.toggleKeyboard()
        (b.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        show(a)
        a.toggleKeyboard()

        await waitUntil("切替元の取り外し") { self.container.subviews == [a.terminalView] }
        try await settle()
        XCTAssertTrue(a.terminalView.isFirstResponder)
        XCTAssertNil(b.terminalView.markedTextRange)
        XCTAssertEqual(bConnection.written, Array("にほん".utf8))
        XCTAssertEqual(aConnection.written, [])
    }

    func test_switchWhileComposing_doesNotSendToOtherTab() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        b.toggleKeyboard()
        (b.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        show(a)
        try await settle()

        XCTAssertNil(b.terminalView.markedTextRange)
        XCTAssertNil(a.terminalView.markedTextRange)
        XCTAssertEqual(aConnection.written, [])
        XCTAssertEqual(bConnection.written, Array("にほん".utf8), "元のタブで確定する")

        a.terminalView.insertText("x")
        await waitUntil("切替先への入力") { aConnection.written == [0x78] }
    }

    func test_leavingScreenWhileComposing_commitsToOwnTab() async throws {
        let (tab, connection) = try await openShown("a")
        tab.toggleKeyboard()
        (tab.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        container.removeFromSuperview()
        await waitUntil("確定") { connection.written == Array("にほん".utf8) }
        XCTAssertNil(tab.terminalView.markedTextRange)
    }

    /// 引き継ぎの前に一覧へ戻った場合
    func test_leavingScreenBeforeKeyboardMoves_commitsToPreviousTab() async throws {
        let (a, aConnection) = try await openShown("a")
        let (b, bConnection) = try await openShown("b")
        b.toggleKeyboard()
        (b.terminalView as UITextInput).setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        show(a)
        container.removeFromSuperview()
        try await settle()

        XCTAssertNil(b.terminalView.markedTextRange)
        XCTAssertEqual(bConnection.written, Array("にほん".utf8))
        XCTAssertEqual(aConnection.written, [])
        XCTAssertFalse(a.terminalView.isFirstResponder)
        XCTAssertEqual(container.subviews, [a.terminalView])
    }

    // MARK: - 再接続

    func test_reconnect_resetsModesLeftByPreviousProgram() async throws {
        let (tab, old) = try await openShown("a")
        old.emit(output: "before\r\n\u{1b}[?1049h\u{1b}[?1000;1004;1006;2004h\u{1b}[?1h\u{1b}[>1uVIM\u{1b}]0;途中")
        old.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }

        tab.reconnect()
        let new = try XCTUnwrap(factory.connections.last)
        new.emit(output: "after")
        await waitUntil("再接続後の出力") { self.screenText(tab).contains("after") }
        XCTAssertTrue(screenText(tab).contains("before"))
        let state = try XCTUnwrap(tab.terminalView.terminalContentSnapshot(region: .viewport)?.inputState)
        XCTAssertFalse(state.isAlternateBuffer)
        XCTAssertFalse(state.applicationCursor)
        XCTAssertFalse(state.bracketedPasteMode)
        XCTAssertFalse(state.focusReportingEnabled)
        XCTAssertEqual(state.mouseMode, .off)
        XCTAssertTrue(state.keyboardEnhancementFlags.isEmpty)
    }

    /// 出力の後に切断し、再接続を完了させる
    private func reconnect(_ tab: TerminalTab, _ old: FakeTerminalConnection, after output: String) async throws -> FakeTerminalConnection {
        old.emit(output: output)
        old.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }
        tab.reconnect()
        let new = try XCTUnwrap(factory.connections.last)
        new.emit(.connected)
        await waitUntil("再接続の完了") { tab.status == .connected }
        return new
    }

    /// サイズ(2048)、表示状態(2033)、配色(2031)の通知が残ると、新しいシェルへの入力になってしまう
    func test_reconnect_stopsReportsRequestedByPreviousProgram() async throws {
        for mode in [2031, 2033, 2048] {
            let (tab, old) = try await openShown("a")
            let new = try await reconnect(tab, old, after: "\u{1b}[?\(mode)h")
            resizeContainer(390, 400)
            try await settle()
            tab.terminalView.updateColorScheme(.light)
            tab.terminalView.updateColorScheme(.dark)
            _ = try await openShown("b")
            try await settle()
            XCTAssertEqual(String(decoding: new.written, as: UTF8.self), "", "モード\(mode)")
            resizeContainer(390, 600)
        }
    }

    /// キーボード拡張は通常画面と代替画面で別々に残る。解除しないとCtrl+Cなどが別の列で送られる
    func test_reconnect_resetsKeyboardEnhancementOfBothScreens() async throws {
        let outputs = [
            "\u{1b}[>1u",
            "\u{1b}[?1049h\u{1b}[>1u",
            "\u{1b}[?1049h\u{1b}[>31u\u{1b}[>1u",
            "\u{1b}[?1049h\u{1b}[>1u\u{1b}[?1049l"   // 代替画面から戻った後の切断
        ]
        for output in outputs {
            let (tab, old) = try await openShown("a")
            let new = try await reconnect(tab, old, after: "before\r\n" + output)
            XCTAssertTrue(screenText(tab).contains("before"), output.debugDescription)
            // 通常画面、代替画面、保存された設定を取り出した後の順に確かめる
            for (index, sequence) in ["", "\u{1b}[?1049h", "\u{1b}[<u"].enumerated() {
                new.emit(output: sequence + "ready\(index)")
                await waitUntil("再接続後の出力") { self.screenText(tab).contains("ready\(index)") }
                XCTAssertEqual(inputState(tab)?.keyboardEnhancementFlags, [], "\(output.debugDescription) \(index)")
                tab.terminalView.controlModifier = true
                tab.terminalView.insertText("c")
                await waitUntil("Ctrl+Cの送信") { new.written.count > index }
                XCTAssertEqual(new.written, Array(repeating: 0x03, count: index + 1), "\(output.debugDescription) \(index)")
            }
        }
    }

    func test_reconnect_resetsLineDrawingCharset() async throws {
        for designation in ["\u{1b}(0", "\u{1b})0\u{0e}", "\u{1b}[?1049h\u{1b}(0"] {
            let (tab, old) = try await openShown("a")
            let new = try await reconnect(tab, old, after: designation + "lqqk")
            // SO(0x0E)で切り替わる文字セットも戻っている
            new.emit(output: "user@server \u{0e}shifted\u{0f} end")
            await waitUntil("再接続後の出力") { self.screenText(tab).contains("end") }
            XCTAssertTrue(screenText(tab).contains("user@servershiftedend"), screenText(tab))
        }
    }

    private func screenRows(_ tab: TerminalTab) -> [String] {
        let rows = tab.terminalView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))?.rows ?? []
        return rows.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// topのように、代替画面を使わずカーソルより下にも表示を残すプログラム
    func test_reconnect_writesBelowRemainingContent() async throws {
        let (first, firstConnection) = try await openShown("a")
        let height = try XCTUnwrap(dimensions(first)).rows
        // 画面の途中まで、最下行まで
        for count in [10, height] {
            let (tab, old) = count == 10 ? (first, firstConnection) : try await openShown("b")
            let lines = (1...count).map { "process-\($0)" }
            let new = try await reconnect(
                tab, old, after: "\u{1b}[H\u{1b}[J" + lines.joined(separator: "\r\n") + "\u{1b}[6;1H"
            )
            new.emit(output: "Welcome\r\nuser@web1:~$ ")
            await waitUntil("再接続後の出力") { self.screenText(tab).contains("user@web1") }
            XCTAssertEqual(screenRows(tab), lines + ["Welcome", "user@web1:~$"])
        }
    }

    /// 内容より下にカーソルがあるときは動かさず、空の画面では先頭から書く
    func test_reconnect_keepsCursorAlreadyBelowContent() async throws {
        for (output, row) in [("", 0), ("before\r\n", 1), ("before\r\n\r\n", 2), ("before", 1)] {
            let (tab, old) = try await openShown("a")
            _ = try await reconnect(tab, old, after: output)
            let screen = try XCTUnwrap(tab.terminalView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)))
            XCTAssertEqual(screen.cursorRow - screen.liveTopRow, row, output.debugDescription)
            XCTAssertEqual(screen.cursorColumn, 0, output.debugDescription)
        }
    }

    /// 前の接続先がOSC 10/11や反転表示で変えた色を、設定の色に戻す
    func test_reconnect_restoresConfiguredColors() async throws {
        let (tab, old) = try await openShown("a")
        let view = tab.terminalView
        let layerColor = view.layer.backgroundColor
        old.emit(output: "\u{1b}]11;#ff0000\u{07}\u{1b}]10;#00ff00\u{07}\u{1b}[?5h")
        await waitUntil("接続先による色の変更") {
            self.isSameColor(view.nativeBackgroundColor, "#FF0000") && self.isSameColor(view.nativeForegroundColor, "#00FF00")
        }
        old.emit(.closed)
        await waitUntil("切断") { tab.status == .closed }

        tab.reconnect()
        try await settle()
        XCTAssertTrue(isSameColor(view.nativeBackgroundColor, appearance.backgroundHex))
        XCTAssertTrue(isSameColor(view.nativeForegroundColor, appearance.foregroundHex))
        XCTAssertEqual(view.layer.backgroundColor, layerColor, "反転表示が残っていない")
    }

    private func isSameColor(_ color: UIColor, _ hex: String) -> Bool {
        color.hexString.caseInsensitiveCompare(hex) == .orderedSame
    }

    func test_closedTab_doesNotConnectLater() {
        let tab = store.open(makeHost())
        store.close(tab.id)
        show(tab)
        XCTAssertEqual(factory.callCount, 0)
    }

    func test_title_isUniqueAcrossDifferentHostsWithSameName() {
        let titles = (0..<2).map { _ in store.open(makeHost()).title }
        XCTAssertEqual(titles, ["web1", "web1 (2)"])
    }
}
