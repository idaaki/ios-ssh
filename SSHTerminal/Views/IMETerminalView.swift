import UIKit
import SwiftTerm

/// 日本語IMEなどの変換中テキスト(marked text)をカーソル位置に重ねて表示するTerminalView。
/// SwiftTermはmarked textを保持するだけで描画しないため、表示のみを補う。
final class IMETerminalView: TerminalView {
    let markedTextOverlay = UILabel()
    /// SwiftTermのカーソル。可視範囲外にあるときと非表示のときはsuperviewから外れる。
    private weak var caretView: UIView?
    private var caretObservation: NSKeyValueObservation?

    override init(frame: CGRect) {
        _ = Self.installSetMarkedTextHook
        super.init(frame: frame)
        observeCaret()
        setupOverlay()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 変換中テキストの変化の検知

    /// setMarkedTextは`open`でなくoverrideできないが、UIKitはObjCディスパッチで呼ぶ。
    /// このクラスにだけメソッドを追加し、親の実装を呼んだ後に表示を更新する (TerminalView自体は変更しない)。
    private static let installSetMarkedTextHook: Void = {
        typealias SetMarkedText = @convention(c) (AnyObject, Selector, NSString?, NSRange) -> Void
        let selector = #selector(UITextInput.setMarkedText(_:selectedRange:))
        guard let method = class_getInstanceMethod(TerminalView.self, selector) else {
            assertionFailure("TerminalViewにsetMarkedTextがない")
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: SetMarkedText.self)
        let hook: @convention(block) (IMETerminalView, NSString?, NSRange) -> Void = { view, text, range in
            original(view, selector, text, range)
            view.updateOverlay()
        }
        let added = class_addMethod(
            IMETerminalView.self, selector, imp_implementationWithBlock(hook), method_getTypeEncoding(method)
        )
        assert(added, "setMarkedTextを追加できない")
    }()

    /// unmarkTextによる確定もinsertTextを通る。
    override func insertText(_ text: String) {
        super.insertText(text)
        updateOverlay()
    }

    override func deleteBackward() {
        super.deleteBackward()
        updateOverlay()
    }

    // MARK: - カーソルの追従

    /// カーソルのViewは非公開のため、生成直後のsubviewからcaretFrameの一致で特定する。
    /// SwiftTermは描画フレームごと、カーソル非表示中も`frame`のsetterで位置を更新するのでKVOで検知できる。
    private func observeCaret() {
        guard let caret = subviews.first(where: { !$0.frame.isEmpty && $0.frame == caretFrame }) else {
            assertionFailure("カーソルのViewが見つからない")
            return
        }
        caretView = caret
        caretObservation = caret.observe(\.frame) { [weak self] _, _ in
            guard let self, !self.markedTextOverlay.isHidden else { return }
            self.setNeedsLayout()
        }
    }

    /// カーソル移動のほか、スクロールやサイズ変更でも呼ばれる。
    override func layoutSubviews() {
        super.layoutSubviews()
        updateOverlay()
    }

    /// 色の変更は全体の再描画として届く。カーソルが可視範囲外にある間は`frame`が更新されないため、こちらで検知する。
    override func setNeedsDisplay(_ rect: CGRect) {
        super.setNeedsDisplay(rect)
        if !markedTextOverlay.isHidden {
            setNeedsLayout()
        }
    }

    // MARK: - 表示

    private func setupOverlay() {
        markedTextOverlay.isHidden = true
        markedTextOverlay.isUserInteractionEnabled = false
        markedTextOverlay.numberOfLines = 0
        // カーソルのViewは再表示のたびに最前面へ追加されるため、重なり順を固定する
        markedTextOverlay.layer.zPosition = 1
        addSubview(markedTextOverlay)
    }

    private func updateOverlay() {
        guard let range = markedTextRange, let text = text(in: range), !text.isEmpty else {
            markedTextOverlay.isHidden = true
            return
        }
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byCharWrapping
        markedTextOverlay.attributedText = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: nativeForegroundColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .paragraphStyle: paragraphStyle,
        ])
        markedTextOverlay.backgroundColor = opaqueBackgroundColor
        markedTextOverlay.frame = overlayFrame()
        markedTextOverlay.isHidden = false
    }

    /// 背景色が未設定(透明)の間は、SwiftTermが実際の背景をlayerに持つ。
    private var opaqueBackgroundColor: UIColor {
        var color = nativeBackgroundColor
        if color.cgColor.alpha == 0, let background = layer.backgroundColor {
            color = UIColor(cgColor: background)
        }
        return color.withAlphaComponent(1)
    }

    /// カーソル位置を起点に、可視範囲(content座標)へ収まるようずらした矩形。
    /// 幅に収まらなければ折り返して全幅を覆い、高さにも収まらなければ下端を揃えて末尾を見せる。
    private func overlayFrame() -> CGRect {
        let visible = bounds
        let caret = caretFrame
        let unlimited = CGFloat.greatestFiniteMagnitude
        let unwrapped = markedTextOverlay.sizeThatFits(CGSize(width: unlimited, height: unlimited))
        let fitting = markedTextOverlay.sizeThatFits(CGSize(width: visible.width, height: unlimited))
        // 折り返したときの幅は最長の行に合うだけなので、可視範囲いっぱいに広げて下の文字を残さない
        let width = min(unwrapped.width, visible.width)
        let height = max(fitting.height, caret.height)
        let x = max(visible.minX, min(caret.minX, visible.maxX - width))
        let caretY = isCaretOutsideVisibleArea ? visible.maxY : caret.minY
        let y = min(max(caretY, visible.minY), visible.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// スクロールバックでカーソルが可視範囲より下に外れている間は、caretFrameが更新されず古いまま残る。
    /// カーソル非表示中もsuperviewから外れるため、端末の行番号で判定する。
    private var isCaretOutsideVisibleArea: Bool {
        guard caretView?.superview == nil, let snapshot = terminalContentSnapshot(region: .viewport) else {
            return false
        }
        return !snapshot.capturedRange.contains(snapshot.cursorRow)
    }
}
