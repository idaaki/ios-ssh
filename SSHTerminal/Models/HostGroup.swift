import Foundation

struct HostGroup: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
}

/// ホスト一覧の区分け。グループか未分類 (group = nil) に対応する。
struct HostSection: Identifiable, Equatable {
    let group: HostGroup?
    let hosts: [Host]

    var id: UUID? { group?.id }
    var title: String { group?.name ?? "未分類" }

    /// グループの並び順で、最後が未分類。ホストは登録順のままにする。
    /// 参照先のグループが見つからないホストも未分類に含める。
    static func sections(hosts: [Host], groups: [HostGroup]) -> [HostSection] {
        let groupIDs = Set(groups.map(\.id))
        let ungrouped = hosts.filter { host in
            guard let groupID = host.groupID else { return true }
            return !groupIDs.contains(groupID)
        }
        let grouped = groups.map { group in
            HostSection(group: group, hosts: hosts.filter { $0.groupID == group.id })
        }
        return ungrouped.isEmpty ? grouped : grouped + [HostSection(group: nil, hosts: ungrouped)]
    }
}
