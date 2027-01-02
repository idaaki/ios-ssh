import SwiftUI
import XCTest
@testable import SSHTerminal

/// 登録画面をウィンドウに表示し、貼り付け欄と「登録」を実際に操作して確かめる。
@MainActor
final class KeyImportViewTests: XCTestCase {
    private var dir: URL!
    private var keyStore: KeyStore!
    private var window: UIWindow!

    override func setUp() async throws {
        try await super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        keyStore = KeyStore(fileURL: dir.appendingPathComponent("keys.json"))

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 1000)
        window.rootViewController = UIHostingController(rootView: KeyImportView(keyStore: keyStore))
        window.makeKeyAndVisible()
        await waitUntil("登録画面の表示") {
            self.views(UITextView.self).count == 1 && self.views(UITextField.self).count == 1 && self.registerButton != nil
        }
    }

    override func tearDown() async throws {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        for key in keyStore?.keys ?? [] {
            try? KeychainStore.delete(account: KeychainStore.keyAccount(for: key.id))
        }
        keyStore = nil
        try? FileManager.default.removeItem(at: dir)
        try await super.tearDown()
    }

    // MARK: - 準備

    private func views<T: UIView>(_ type: T.Type, in root: UIView? = nil) -> [T] {
        (root ?? window).subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + views(type, in: $0) }
    }

    private var registerButton: UIBarButtonItem? {
        views(UINavigationBar.self)
            .flatMap { $0.topItem?.trailingItemGroups.flatMap(\.barButtonItems) ?? [] }
            .first { $0.title == "登録" }
    }

    // MARK: - テスト

    func test_pasteAndRegister_savesKey() async throws {
        XCTAssertEqual(registerButton?.isEnabled, false)
        let nameField = try XCTUnwrap(views(UITextField.self).first)
        XCTAssertTrue(nameField.becomeFirstResponder())
        nameField.insertText("home")
        let keyView = try XCTUnwrap(views(UITextView.self).first)
        XCTAssertTrue(keyView.becomeFirstResponder())
        keyView.insertText(TestKeys.ed25519)
        XCTAssertEqual(keyView.text, TestKeys.ed25519)
        await waitUntil("登録できる状態") { self.registerButton?.isEnabled == true }

        let button = try XCTUnwrap(registerButton)
        let action = try XCTUnwrap(button.action)
        XCTAssertTrue(UIApplication.shared.sendAction(action, to: button.target, from: button, for: nil))
        await waitUntil("登録") { !self.keyStore.keys.isEmpty }
        XCTAssertEqual(keyStore.keys.first?.name, "home")
        XCTAssertEqual(keyStore.keys.first?.publicKey, TestKeys.ed25519Public + " home")
    }

    /// `-----`が置き換わると鍵が壊れる
    func test_keyTextView_disablesTextSubstitutions() throws {
        let view = try XCTUnwrap(views(UITextView.self).first)
        XCTAssertEqual(view.smartQuotesType, .no)
        XCTAssertEqual(view.smartDashesType, .no)
        XCTAssertEqual(view.smartInsertDeleteType, .no)
        XCTAssertEqual(view.autocapitalizationType, .none)
        XCTAssertEqual(view.autocorrectionType, .no)
        XCTAssertEqual(view.spellCheckingType, .no)
    }
}
