import SwiftUI
import XCTest
@testable import SSHTerminal

/// 編集画面をウィンドウに表示し、入力欄と「保存」を実際に操作して確かめる。
@MainActor
final class HostEditViewTests: XCTestCase {
    private var dir: URL!
    private var store: HostStore!
    private var groupStore: HostGroupStore!
    private var window: UIWindow!

    override func setUp() async throws {
        try await super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = HostStore(fileURL: dir.appendingPathComponent("hosts.json"))
        groupStore = HostGroupStore(fileURL: dir.appendingPathComponent("hostGroups.json"))
    }

    override func tearDown() async throws {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        store = nil
        groupStore = nil
        try? FileManager.default.removeItem(at: dir)
        try await super.tearDown()
    }

    // MARK: - 準備

    /// ショートカットを登録済みのホストを、編集画面で開く
    private func showEditView(shortcuts: [String]) async throws {
        var host = makeHost()
        host.shortcuts = shortcuts
        try await showEditView(host)
    }

    private func showEditView(_ host: Host) async throws {
        store.add(host)
        try show(existing: host)
        await waitUntil("編集画面の表示") { self.field("web1") != nil && self.saveButton != nil }
    }

    private func show(existing: Host?) throws {
        let keyStore = KeyStore(fileURL: dir.appendingPathComponent("keys.json"))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        // 画面外の行は作られないため、全体が収まる高さにする
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 1600)
        window.rootViewController = UIHostingController(
            rootView: NavigationStack { HostEditView(store: store, keyStore: keyStore, groupStore: groupStore, existing: existing) }
        )
        window.makeKeyAndVisible()
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + views(type, in: $0) }
    }

    private func field(_ text: String) -> UITextField? {
        views(UITextField.self, in: window).first { $0.text == text }
    }

    private var saveButton: UIBarButtonItem? {
        views(UINavigationBar.self, in: window)
            .flatMap { $0.topItem?.trailingItemGroups.flatMap(\.barButtonItems) ?? [] }
            .first { $0.title == "保存" }
    }

    private func append(_ text: String, to field: UITextField) {
        XCTAssertTrue(field.becomeFirstResponder())
        field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
        field.insertText(text)
    }

    /// 「保存」を押し、ファイルから読み直したホストを返す
    private func save(file: StaticString = #filePath, line: UInt = #line) async throws -> Host {
        let before = store.hosts
        let button = try XCTUnwrap(saveButton, file: file, line: line)
        let action = try XCTUnwrap(button.action, file: file, line: line)
        XCTAssertTrue(button.isEnabled, file: file, line: line)
        XCTAssertTrue(UIApplication.shared.sendAction(action, to: button.target, from: button, for: nil), file: file, line: line)
        await waitUntil("保存", file: file, line: line) { self.store.hosts != before }
        let reloaded = HostStore(fileURL: dir.appendingPathComponent("hosts.json"))
        XCTAssertEqual(reloaded.hosts.count, 1, file: file, line: line)
        return try XCTUnwrap(reloaded.hosts.first, file: file, line: line)
    }

    // MARK: - テスト

    func test_saveAfterEditingOtherField_keepsShortcuts() async throws {
        let shortcuts = [" cd /home/sites/xxx ", "ls", "ls", "echo \"日本語\" --all"]
        try await showEditView(shortcuts: shortcuts)
        append("-renamed", to: try XCTUnwrap(field("web1")))

        let saved = try await save()
        XCTAssertEqual(saved.name, "web1-renamed")
        XCTAssertEqual(saved.shortcuts, shortcuts)
    }

    func test_saveAfterEditingShortcuts_storesInputAndDropsBlankItems() async throws {
        try await showEditView(shortcuts: ["ls", "pwd", "  "])
        append(" --all \"日本語\" ", to: try XCTUnwrap(field("ls"), "ショートカットの入力欄"))

        let saved = try await save()
        XCTAssertEqual(saved.shortcuts, ["ls --all \"日本語\" ", "pwd"])
    }

    /// `--`や`"`が置き換わるとコマンドが壊れる
    func test_shortcutFields_disableTextSubstitutions() async throws {
        try await showEditView(shortcuts: ["ls", "pwd"])
        for text in ["ls", "pwd"] {
            let field = try XCTUnwrap(field(text), "ショートカットの入力欄")
            XCTAssertEqual(field.smartQuotesType, .no)
            XCTAssertEqual(field.smartDashesType, .no)
            XCTAssertEqual(field.autocapitalizationType, .none)
            XCTAssertEqual(field.autocorrectionType, .no)
            XCTAssertFalse([.asciiCapable, .asciiCapableNumberPad].contains(field.keyboardType), "日本語を入力できること")
        }
    }

    // MARK: グループ

    func test_saveAfterEditingOtherField_keepsGroupAndOtherSettings() async throws {
        try groupStore.add(name: "本番")
        var host = makeHost()
        host.groupID = try XCTUnwrap(groupStore.groups.first).id
        host.jumpHostID = UUID()
        host.shortcuts = ["ls"]
        try await showEditView(host)
        append("-renamed", to: try XCTUnwrap(field("web1")))

        host.name = "web1-renamed"
        let saved = try await save()
        XCTAssertEqual(saved, host)
    }

    /// グループの一覧を読み込めないときに編集しても、所属を失わない
    func test_saveWithUnknownGroup_keepsGroupID() async throws {
        var host = makeHost()
        host.groupID = UUID()
        try await showEditView(host)
        append("-renamed", to: try XCTUnwrap(field("web1")))

        let saved = try await save()
        XCTAssertEqual(saved.groupID, host.groupID)
    }

    func test_changeGroup_keepsOtherSettings() async throws {
        try groupStore.add(name: "本番")
        try groupStore.add(name: "検証")
        let ids = groupStore.groups.map(\.id)
        var host = makeHost()
        host.groupID = ids[0]
        host.jumpHostID = UUID()
        host.shortcuts = ["ls"]
        try await showEditView(host)
        try await selectGroup("検証")

        host.groupID = ids[1]
        let saved = try await save()
        XCTAssertEqual(saved, host)
    }

    func test_changeGroupToUngrouped_clearsGroupID() async throws {
        try groupStore.add(name: "本番")
        var host = makeHost()
        host.groupID = groupStore.groups[0].id
        try await showEditView(host)
        try await selectGroup("未分類")

        host.groupID = nil
        let saved = try await save()
        XCTAssertEqual(saved, host)
    }

    func test_addHost_savesSelectedGroup() async throws {
        try groupStore.add(name: "本番")
        try show(existing: nil)
        let placeholders = ["名前 (例: 自宅サーバ)", "ホスト (IPアドレス/ホスト名)", "ユーザ名", "パスワード"]
        await waitUntil("追加画面の表示") { placeholders.allSatisfy { self.field(placeholder: $0) != nil } }
        for placeholder in placeholders {
            append("x", to: try XCTUnwrap(field(placeholder: placeholder)))
        }
        try await selectGroup("本番")
        await waitUntil("保存ボタンの有効化") { self.saveButton?.isEnabled == true }

        let saved = try await save()
        addTeardownBlock { try KeychainStore.delete(account: saved.id.uuidString) }
        XCTAssertEqual(saved.groupID, groupStore.groups[0].id)
    }

    private func field(placeholder: String) -> UITextField? {
        views(UITextField.self, in: window).first { $0.placeholder == placeholder }
    }

    /// グループの選択メニューから選び、画面に反映されるまで待つ
    private func selectGroup(_ name: String) async throws {
        func action() -> UIAction? {
            views(UIButton.self, in: window)
                .compactMap { $0.menu?.children.compactMap { $0 as? UIAction } }
                .first { $0.contains { $0.title == "未分類" } }?
                .first { $0.title == name }
        }
        await waitUntil("グループの選択肢") { action() != nil }
        try XCTUnwrap(action()).performWithSender(nil, target: nil)
        await waitUntil("グループの選択") { action()?.state == .on }
    }
}
