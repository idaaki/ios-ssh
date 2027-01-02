import SwiftTerm
import UIKit

/// タブが使う接続。テストでは偽の実装に差し替える。
protocol TerminalConnection: AnyObject {
    func start(cols: Int, rows: Int)
    func write(_ bytes: [UInt8])
    func resize(cols: Int, rows: Int)
    func disconnect()
}

extension SSHSession: TerminalConnection {}

/// 1つのタブ。接続と端末の画面を、表示中かどうかに関係なく保持する。
@MainActor
final class TerminalTab: ObservableObject, Identifiable {
    enum Status: Equatable {
        case idle
        case connecting
        case connected
        case closed
        case failed(String)
    }

    private static let resizeDelay: TimeInterval = 0.15

    let id = UUID()
    let title: String
    let terminalView: TerminalView
    private(set) var host: Host
    @Published private(set) var status: Status = .idle

    private let makeConnection: TerminalTabStore.ConnectionFactory
    private var connection: TerminalConnection?
    /// 現在の接続の識別子。古い接続から遅れて届くイベントを見分ける。
    private var connectionID: UUID?
    private var size: TerminalDimensions?
    /// サーバーに伝え済みのサイズ
    private var sentSize: TerminalDimensions?
    private var pendingResize: DispatchWorkItem?
    private var appearance: TerminalAppearance?
    /// terminalViewからは弱参照されるため保持する。
    private var delegate: TerminalViewRepresentable.Coordinator?

    init(host: Host, title: String, makeConnection: @escaping TerminalTabStore.ConnectionFactory) {
        self.host = host
        self.title = title
        self.makeConnection = makeConnection
        terminalView = IMETerminalView(frame: .zero)
        terminalView.inputAccessoryView = SpecialKeysInputAccessory(terminalView: terminalView)
        let delegate = TerminalViewRepresentable.Coordinator(
            onInput: { [weak self] in self?.handleInput($0) },
            onResize: { [weak self] in self?.handleSize(cols: $0, rows: $1) }
        )
        terminalView.terminalDelegate = delegate
        self.delegate = delegate
    }

    // MARK: - 端末からの通知

    func handleInput(_ bytes: [UInt8]) {
        connection?.write(bytes)
    }

    /// 初回はこのcols/rowsで接続し、以降はリサイズ通知に使う。
    /// 接続中の変更は接続完了時に、切断後の変更は再接続時に反映する。
    func handleSize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0 else { return }
        size = TerminalDimensions(cols: cols, rows: rows)
        switch status {
        case .idle:
            connect()
        case .connected:
            scheduleSendingSize()
        case .connecting, .closed, .failed:
            break
        }
    }

    /// 回転やキーボードの表示で続けて変わる途中のサイズは送らず、落ち着いてから送る。
    private func scheduleSendingSize() {
        pendingResize?.cancel()
        let resize = DispatchWorkItem { [weak self] in self?.sendSizeIfNeeded() }
        pendingResize = resize
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.resizeDelay, execute: resize)
    }

    private func sendSizeIfNeeded() {
        guard status == .connected, let size, size != sentSize else { return }
        sentSize = size
        connection?.resize(cols: size.cols, rows: size.rows)
    }

    // MARK: - 接続

    /// 切断・失敗後に、画面の内容を残したまま接続し直す。
    func reconnect(host: Host? = nil) {
        switch status {
        case .closed, .failed: break
        case .idle, .connecting, .connected: return
        }
        if let host { self.host = host }
        resetTerminalModes()
        connect()
    }

    private func connect() {
        guard let size else {
            // サイズが決まり次第接続する
            status = .idle
            return
        }
        let id = UUID()
        connectionID = id
        status = .connecting
        do {
            let connection = try makeConnection(host) { [weak self] event in
                // 発生順に反映するため、Taskでなくメインキューに積む
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.handle(event, from: id) }
                }
            }
            self.connection = connection
            sentSize = size
            connection.start(cols: size.cols, rows: size.rows)
        } catch let error as JumpHostError {
            status = .failed(error.localizedDescription)
        } catch {
            status = .failed("認証情報の読み込みに失敗しました")
        }
    }

    private func handle(_ event: SSHSession.Event, from id: UUID) {
        guard id == connectionID else { return }
        switch event {
        case .connected:
            guard status == .connecting else { return }
            status = .connected
            sendSizeIfNeeded()
        case .output(let bytes):
            terminalView.feed(byteArray: bytes[...])
        case .closed:
            finish(.closed)
        case .failed(let message):
            finish(.failed(message))
        }
    }

    /// 最初に届いた終了理由だけを残す。
    private func finish(_ newStatus: Status) {
        guard status == .connecting || status == .connected else { return }
        status = newStatus
        connection?.disconnect()
        connection = nil
    }

    func disconnect() {
        connectionID = nil
        connection?.disconnect()
        connection = nil
        switch status {
        case .idle, .connecting, .connected: status = .closed
        case .closed, .failed: break
        }
    }

    /// 切断時に動いていたプログラム(vimなど)が残した代替画面やマウス通知などを、内容を消さずに戻す。
    private func resetTerminalModes() {
        // 途中で切れたエスケープシーケンスを打ち切る
        terminalView.feed(text: "\u{18}")
        if terminalView.terminalContentSnapshot(region: .viewport)?.inputState.isAlternateBuffer == true {
            terminalView.feed(text: "\u{1b}[?1049l")
        }
        // 罫線などの文字セット(G0〜G3)。DECSTRはG0を選び直すだけなので、先にASCIIへ戻す
        terminalView.feed(text: "\u{1b}(B\u{1b})B\u{1b}*B\u{1b}+B")
        // 反転表示、左右マージン、マウス、フォーカス通知、括弧付き貼り付け、同期出力、
        // 配色・表示状態・サイズの通知
        terminalView.feed(text: "\u{1b}[?5;69;1000;1002;1003;1004;1006;2004;2026;2031;2033;2048l")
        // キーボード拡張は画面ごとに残るため、代替画面にも一度入って両方を解除する。
        // 保存数の上限(16)より多く取り出すと、保存された設定もまとめて消える
        let resetKeyboard = "\u{1b}[<99u"
        terminalView.feed(text: resetKeyboard + "\u{1b}[?1047h" + resetKeyboard + "\u{1b}[?1047l")
        // その他(DECSTR)
        terminalView.feed(text: "\u{1b}[!p")
        moveCursorBelowContent()
        // 接続先が変えた文字色と背景色(OSC 10/11)は、上のリセットでは戻らない
        appearance?.applyColors(to: terminalView)
    }

    /// 新しい出力が残っている内容に重ならないようにする。topなどはカーソルより下にも表示を残す。
    private func moveCursorBelowContent() {
        guard let screen = terminalView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)) else { return }
        let lastRow = screen.rows.last { !$0.text.allSatisfy(\.isWhitespace) }?.absoluteRow
        guard let lastRow, lastRow >= screen.cursorRow else {
            terminalView.feed(text: "\r")
            return
        }
        if lastRow > screen.cursorRow {
            terminalView.feed(text: "\u{1b}[\(lastRow - screen.cursorRow)B")
        }
        terminalView.feed(text: "\r\n")
    }

    // MARK: - 表示

    /// 接続先が変えた色を切替のたびに戻さないよう、設定が変わったときだけ反映する。
    func apply(_ newAppearance: TerminalAppearance) {
        guard newAppearance != appearance else { return }
        appearance = newAppearance
        newAppearance.apply(to: terminalView)
    }

    /// キーボードの表示・非表示を切り替える。
    func toggleKeyboard() {
        if terminalView.isFirstResponder {
            _ = terminalView.resignFirstResponder()
        } else {
            _ = terminalView.becomeFirstResponder()
        }
    }

    /// herdrを起動する。
    func launchHerdr() {
        runShortcut("herdr")
    }

    /// テキストとEnterを送る。特殊キーバーのCtrl/Altで文字が変わらないよう、端末を通さずに送る。
    func runShortcut(_ shortcut: String) {
        guard status == .connected else { return }
        handleInput(Array("\(shortcut)\r".utf8))
    }
}
