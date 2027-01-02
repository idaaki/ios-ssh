import SwiftTerm
import SwiftUI

/// 選択中のタブの端末を表示する。
struct TerminalTabContainer: UIViewRepresentable {
    let tab: TerminalTab
    let appearance: TerminalAppearance

    func makeUIView(context: Context) -> TerminalContainerView {
        TerminalContainerView()
    }

    func updateUIView(_ uiView: TerminalContainerView, context: Context) {
        tab.apply(appearance)
        uiView.show(tab)
    }
}

/// タブが持つ端末のViewを1つだけ載せ、切り替える。
final class TerminalContainerView: UIView {
    /// 画面遷移や回転の途中のサイズとみなして待つ時間
    private static let fallbackDelay: TimeInterval = 0.5

    private var tab: TerminalTab?
    private var pendingFallback: DispatchWorkItem?
    private var windowSizeObservation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ newTab: TerminalTab) {
        guard newTab !== tab else { return }
        tab = newTab
        addSubview(newTab.terminalView)
        setNeedsLayout()
        if outgoingViews.contains(where: \.isFirstResponder) {
            // SwiftUIの更新中にファーストレスポンダを移すと更新が循環するため、更新が終わってから行う
            DispatchQueue.main.async { [weak self] in
                self?.layoutIfNeeded()
                self?.finishSwitching()
            }
        } else {
            finishSwitching()
        }
    }

    private var terminalViews: [TerminalView] {
        subviews.compactMap { $0 as? TerminalView }
    }

    /// 切替元の端末。続けて切り替えると複数になる。
    private var outgoingViews: [TerminalView] {
        terminalViews.filter { $0 !== tab?.terminalView }
    }

    private func finishSwitching() {
        let oldViews = outgoingViews
        commitComposingText(in: oldViews)
        // 古い端末を外す前に移すと、キーボードが閉じずに引き継がれる
        if oldViews.contains(where: \.isFirstResponder), let view = tab?.terminalView, view.superview === self {
            _ = view.becomeFirstResponder()
        }
        oldViews.forEach { $0.removeFromSuperview() }
    }

    /// 変換中のテキストを元のタブの入力として確定し、切替先へ送られたり残ったりしないようにする。
    private func commitComposingText(in views: [TerminalView]) {
        for view in views where view.markedTextRange != nil {
            view.unmarkText()
        }
    }

    /// 一覧へ戻るときなど
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            commitComposingText(in: terminalViews)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        observeWindowSize()
        setNeedsLayout()
    }

    /// 折りたたみ端末の開閉では、windowの大きさがこのViewのレイアウトより後に変わることがあるため、判定をやり直す。
    /// windowの`frame`と`bounds`は片方しか通知されないことがあるので、どちらでも変わるlayerを見る。
    private func observeWindowSize() {
        windowSizeObservation = window?.layer.observe(\.bounds) { [weak self] _, _ in
            self?.setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 画面遷移中は、次の画面が先に端末を引き取っていることがある
        guard let tab, tab.terminalView.superview === self else { return }
        guard isUsableSize(for: tab.terminalView) else {
            scheduleFallbackConnection()
            return
        }
        tab.terminalView.frame = bounds
        tab.terminalView.layoutIfNeeded()
        // 端末の初期サイズと一致するとsizeChangedが呼ばれないため、ここで接続を始める
        connectIfIdle(tab)
    }

    private func connectIfIdle(_ tab: TerminalTab) {
        guard tab.status == .idle,
              let dimensions = tab.terminalView.terminalContentSnapshot(region: .viewport)?.inputState.dimensions
        else { return }
        tab.handleSize(cols: dimensions.cols, rows: dimensions.rows)
    }

    /// 横向きのキーボード表示中など、狭いままで使えるサイズにならない場合は、端末の初期サイズで接続を始める。
    /// 広がった時点で実際のサイズを送る。
    private func scheduleFallbackConnection() {
        pendingFallback?.cancel()
        guard tab?.status == .idle else { return }
        let fallback = DispatchWorkItem { [weak self] in
            guard let self, self.window != nil, let tab = self.tab, tab.terminalView.superview === self else { return }
            self.connectIfIdle(tab)
        }
        pendingFallback = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fallbackDelay, execute: fallback)
    }

    /// 端末は画面幅いっぱいに置くため、そうでないサイズは遷移中の一時的なものとみなす。
    /// 回転中はwindowと更新順が前後しうるので、向きによらない範囲で判定する。
    private func isUsableSize(for view: TerminalView) -> Bool {
        guard let window else { return false }
        let shortSide = min(window.bounds.width, window.bounds.height)
        let longSide = max(window.bounds.width, window.bounds.height)
        return (shortSide / 2...longSide).contains(bounds.width)
            && (view.font.lineHeight...longSide).contains(bounds.height)
    }
}
