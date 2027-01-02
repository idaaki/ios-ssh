import Foundation

@MainActor
final class HostStore: ObservableObject {
    @Published private(set) var hosts: [Host] = []
    private let fileURL: URL

    init(fileURL: URL = HostStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    nonisolated static func defaultFileURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("hosts.json")
    }

    func add(_ host: Host) {
        hosts.append(host)
        save()
    }

    func update(_ host: Host) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        hosts[index] = host
        save()
    }

    func delete(id: UUID) {
        hosts.removeAll { $0.id == id }
        save()
    }

    /// グループに所属する全ホストを未分類に戻す。
    func removeAllFromGroup(id: UUID) {
        // 読み込めなかったhosts.jsonを空の一覧で上書きしないよう、対象がなければ保存しない
        guard hosts.contains(where: { $0.groupID == id }) else { return }
        hosts = hosts.map { host in
            var host = host
            if host.groupID == id { host.groupID = nil }
            return host
        }
        save()
    }

    /// 指定したホストを直接の踏み台にしているホスト
    func hosts(usingJumpHost id: UUID) -> [Host] {
        // 自分自身を参照する壊れたデータも削除できるよう、自身は除く
        hosts.filter { $0.jumpHostID == id && $0.id != id }
    }

    private func load() {
        guard
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([Host].self, from: data)
        else { return }
        hosts = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
