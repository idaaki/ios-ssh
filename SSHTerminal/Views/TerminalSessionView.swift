import SwiftUI
import SwiftTerm

@MainActor
final class TerminalSessionController: ObservableObject {
    enum Status: Equatable {
        case idle
        case connecting
        case connected
        case closed
        case failed(String)
    }

    @Published private(set) var status: Status = .idle

    private let host: Host
    private var session: SSHSession?
    private weak var terminalView: TerminalView?

    init(host: Host) {
        self.host = host
    }

    func attach(view: TerminalView) {
        terminalView = view
    }

    func handleInput(_ bytes: [UInt8]) {
        session?.write(bytes)
    }

    /// TerminalViewのレイアウト確定時に呼ばれる。
    /// 初回はこのcols/rowsでPTYを開き、以降はリサイズ通知に使う。
    func handleSize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0 else { return }
        if session != nil {
            session?.resize(cols: cols, rows: rows)
            return
        }
        guard status == .idle else { return }
        connect(cols: cols, rows: rows)
    }

    private func connect(cols: Int, rows: Int) {
        status = .connecting

        var password: String?
        var keyPEM: String?
        do {
            switch host.authMethod {
            case .password:
                password = try KeychainStore.loadPassword(for: host.id)
            case .privateKey:
                let account = host.keyID.map { KeychainStore.keyAccount(for: $0) } ?? host.id.uuidString
                keyPEM = try KeychainStore.load(account: account)
                    .flatMap { String(data: $0, encoding: .utf8) }
            }
        } catch {
            status = .failed("認証情報の読み込みに失敗しました")
            return
        }

        let session = SSHSession(host: host, password: password, keyPEM: keyPEM) { [weak self] event in
            Task { @MainActor in
                self?.handle(event)
            }
        }
        self.session = session
        session.start(cols: cols, rows: rows)
    }

    private func handle(_ event: SSHSession.Event) {
        switch event {
        case .connected:
            status = .connected
        case .output(let bytes):
            terminalView?.feed(byteArray: bytes[...])
        case .closed:
            status = .closed
        case .failed(let message):
            status = .failed(message)
        }
    }

    func disconnect() {
        session?.disconnect()
        session = nil
    }

    /// キーボードの表示・非表示を切り替える。
    func toggleKeyboard() {
        guard let terminalView else { return }
        if terminalView.isFirstResponder {
            terminalView.resignFirstResponder()
        } else {
            _ = terminalView.becomeFirstResponder()
        }
    }
}

struct TerminalSessionView: View {
    let host: Host
    @StateObject private var controller: TerminalSessionController
    @Environment(\.dismiss) private var dismiss
    @AppStorage("terminalFontSize") private var fontSize = 13.0
    @AppStorage("terminalBackgroundColor") private var backgroundHex = "#000000"
    @AppStorage("terminalForegroundColor") private var foregroundHex = "#FFFFFF"

    init(host: Host) {
        self.host = host
        _controller = StateObject(wrappedValue: TerminalSessionController(host: host))
    }

    var body: some View {
        TerminalViewRepresentable(
            onReady: { controller.attach(view: $0) },
            onInput: { controller.handleInput($0) },
            onResize: { controller.handleSize(cols: $0, rows: $1) },
            fontSize: fontSize,
            backgroundHex: backgroundHex,
            foregroundHex: foregroundHex
        )
        .navigationTitle(host.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    controller.toggleKeyboard()
                } label: {
                    Image(systemName: "keyboard")
                }
                .accessibilityLabel(Text("キーボード切り替え"))
            }
        }
        .onDisappear { controller.disconnect() }
        .overlay {
            if controller.status == .connecting {
                ProgressView("接続中…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .alert("エラー", isPresented: failedBinding) {
            Button("OK") { dismiss() }
        } message: {
            if case .failed(let message) = controller.status {
                Text(message)
            }
        }
        .alert("切断されました", isPresented: closedBinding) {
            Button("OK") { dismiss() }
        }
    }

    private var failedBinding: Binding<Bool> {
        Binding(
            get: {
                if case .failed = controller.status { return true }
                return false
            },
            set: { _ in }
        )
    }

    private var closedBinding: Binding<Bool> {
        Binding(
            get: { controller.status == .closed },
            set: { _ in }
        )
    }
}
