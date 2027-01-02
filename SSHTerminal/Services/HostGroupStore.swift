import SwiftUI

enum HostGroupStoreError: LocalizedError, Equatable {
    /// hostGroups.jsonが存在するのに読み込めない状態での操作 (保存による上書きを防ぐ)
    case storeUnavailable
    case blankName
    case duplicateName(String)

    var errorDescription: String? {
        switch self {
        case .storeUnavailable:
            return "グループの読み込みに失敗したため、グループの保存・変更はできません。"
        case .blankName:
            return "グループの名前を入力してください。"
        case .duplicateName(let name):
            return "「\(name)」という名前のグループはすでにあります。"
        }
    }
}

/// ホストのグループを表示順に保持する。
@MainActor
final class HostGroupStore: ObservableObject {
    private static let collapsedKey = "collapsedHostGroups"
    private static let ungroupedKey = "ungrouped"

    @Published private(set) var groups: [HostGroup] = []
    /// 折りたたんでいるグループ。失っても支障がないため、グループとは別に保存する。
    @Published private var collapsed: Set<String>
    /// hostGroups.jsonが存在するのに読み込めない場合true (保存による破壊を防ぐ)
    private(set) var loadFailed = false
    private let fileURL: URL
    private let defaults: UserDefaults

    init(fileURL: URL = HostGroupStore.defaultFileURL(), defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
        collapsed = Set(defaults.stringArray(forKey: Self.collapsedKey) ?? [])
        load()
    }

    nonisolated static func defaultFileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("hostGroups.json")
    }

    func add(name: String) throws {
        try preflight()
        try save(groups + [HostGroup(name: validated(name))])
    }

    func rename(id: UUID, to name: String) throws {
        try preflight()
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        var renamed = groups
        renamed[index].name = try validated(name, excluding: id)
        try save(renamed)
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        try preflight()
        var moved = groups
        moved.move(fromOffsets: source, toOffset: destination)
        try save(moved)
    }

    /// グループを削除し、所属していたホストを未分類に戻す。
    /// 参照先のないホストは未分類として表示されるため、途中で失敗しても支障がないよう、グループを先に消す。
    func delete(id: UUID, hostStore: HostStore) throws {
        try preflight()
        try save(groups.filter { $0.id != id })
        hostStore.removeAllFromGroup(id: id)
        if isCollapsed(id) { toggleCollapsed(id) }
    }

    // MARK: - 折りたたみ

    /// groupID: nilは未分類
    func isCollapsed(_ groupID: UUID?) -> Bool {
        collapsed.contains(Self.collapsedEntry(for: groupID))
    }

    func toggleCollapsed(_ groupID: UUID?) {
        collapsed.formSymmetricDifference([Self.collapsedEntry(for: groupID)])
        defaults.set(collapsed.sorted(), forKey: Self.collapsedKey)
    }

    private static func collapsedEntry(for groupID: UUID?) -> String {
        groupID?.uuidString ?? ungroupedKey
    }

    // MARK: - 保存

    /// 前後の空白を除いた、登録できる名前を返す。
    private func validated(_ name: String, excluding id: UUID? = nil) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw HostGroupStoreError.blankName }
        guard !groups.contains(where: { $0.id != id && $0.name == trimmed }) else {
            throw HostGroupStoreError.duplicateName(trimmed)
        }
        return trimmed
    }

    private func load() {
        do {
            groups = try JSONDecoder().decode([HostGroup].self, from: Data(contentsOf: fileURL))
        } catch CocoaError.fileReadNoSuchFile {
            // まだグループを作っていない
        } catch {
            loadFailed = true
        }
    }

    /// 書き込めた場合だけ一覧に反映する。
    private func save(_ newGroups: [HostGroup]) throws {
        let data = try JSONEncoder().encode(newGroups)
        try data.write(to: fileURL, options: .atomic)
        groups = newGroups
    }

    private func preflight() throws {
        if loadFailed { throw HostGroupStoreError.storeUnavailable }
    }
}
