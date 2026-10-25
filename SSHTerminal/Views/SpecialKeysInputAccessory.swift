import UIKit
import SwiftTerm

/// キーボード上部に表示する特殊キーバー。
/// Esc/Tab/矢印/Home/End/PgUp/PgDn はバイト列を直接送信。
/// Ctrl/Altはトグル式モディファイアで、次に打つ1文字に作用する (Ctrl+C等)。
final class SpecialKeysInputAccessory: UIView {
    private weak var terminalView: TerminalView?
    private var ctrlButton: UIButton?
    private var altButton: UIButton?

    init(terminalView: TerminalView) {
        self.terminalView = terminalView
        super.init(frame: CGRect(x: 0, y: 0, width: 100, height: 44))
        autoresizingMask = .flexibleWidth
        backgroundColor = .secondarySystemBackground
        setupButtons()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modifierDidReset),
            name: .terminalViewControlModifierReset,
            object: terminalView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modifierDidReset),
            name: .terminalViewMetaModifierReset,
            object: terminalView
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 44)
    }

    private func setupButtons() {
        let scrollView = UIScrollView(frame: bounds)
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.showsHorizontalScrollIndicator = false
        addSubview(scrollView)

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -6),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor, constant: -12),
        ])

        ctrlButton = addKey("Ctrl", to: stack) { [weak self] in self?.toggleCtrl() }
        altButton = addKey("Alt", to: stack) { [weak self] in self?.toggleAlt() }
        addKey("Esc", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdEsc) }
        addKey("Tab", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdTab) }
        addKey("←", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveLeftNormal) }
        addKey("↑", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveUpNormal) }
        addKey("↓", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveDownNormal) }
        addKey("→", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveRightNormal) }
        addKey("Home", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveHomeNormal) }
        addKey("End", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.moveEndNormal) }
        addKey("PgUp", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdPageUp) }
        addKey("PgDn", to: stack) { [weak self] in self?.sendBytes(EscapeSequences.cmdPageDown) }
        addKey("^C", to: stack) { [weak self] in self?.sendBytes([0x03]) }
        addKey("^D", to: stack) { [weak self] in self?.sendBytes([0x04]) }
        addKey("^L", to: stack) { [weak self] in self?.sendBytes([0x0c]) }
        addKey("|", to: stack) { [weak self] in self?.terminalView?.send(txt: "|") }
        addKey("~", to: stack) { [weak self] in self?.terminalView?.send(txt: "~") }
        addKey("/", to: stack) { [weak self] in self?.terminalView?.send(txt: "/") }
        addKey("-", to: stack) { [weak self] in self?.terminalView?.send(txt: "-") }
    }

    @discardableResult
    private func addKey(_ title: String, to stack: UIStackView, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.title = title
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        stack.addArrangedSubview(button)
        return button
    }

    private func sendBytes(_ bytes: [UInt8]) {
        terminalView?.send(bytes)
    }

    private func toggleCtrl() {
        guard let terminalView else { return }
        terminalView.controlModifier.toggle()
        updateModifierButton(ctrlButton, active: terminalView.controlModifier)
    }

    private func toggleAlt() {
        guard let terminalView else { return }
        terminalView.metaModifier.toggle()
        updateModifierButton(altButton, active: terminalView.metaModifier)
    }

    @objc private func modifierDidReset(_ notification: Notification) {
        updateModifierButton(ctrlButton, active: terminalView?.controlModifier ?? false)
        updateModifierButton(altButton, active: terminalView?.metaModifier ?? false)
    }

    private func updateModifierButton(_ button: UIButton?, active: Bool) {
        guard var config = button?.configuration else { return }
        config.baseBackgroundColor = active ? .systemBlue : .systemGray5
        config.baseForegroundColor = active ? .white : .label
        button?.configuration = config
    }
}
