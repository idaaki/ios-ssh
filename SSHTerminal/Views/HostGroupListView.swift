import SwiftUI

/// グループの追加・名前の変更・並べ替え・削除をする画面。
struct HostGroupListView: View {
    let hostStore: HostStore
    @ObservedObject var groupStore: HostGroupStore

    @State private var showingAdd = false
    @State private var editingGroup: HostGroup?
    @State private var editMode = EditMode.inactive
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if groupStore.loadFailed {
                ContentUnavailableView(
                    "グループを読み込めません",
                    systemImage: "exclamationmark.triangle",
                    description: Text("グループの追加や変更はできません。ホストはすべて一覧に表示されます。")
                )
            } else if groupStore.groups.isEmpty {
                ContentUnavailableView(
                    "グループがありません",
                    systemImage: "folder",
                    description: Text("右上の + からグループを追加できます")
                )
            } else {
                List {
                    Section {
                        ForEach(groupStore.groups) { group in
                            groupRow(group)
                        }
                        .onMove(perform: move)
                    } footer: {
                        Text("グループを削除しても、ホストは未分類に残ります。")
                    }
                }
                .environment(\.editMode, $editMode)
            }
        }
        .navigationTitle("グループ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("グループを追加", systemImage: "plus") { showingAdd = true }
                    .disabled(groupStore.loadFailed)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(
                    editMode.isEditing ? "並べ替えを完了" : "並べ替え",
                    systemImage: editMode.isEditing ? "checkmark" : "arrow.up.arrow.down"
                ) {
                    withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                }
                .disabled(groupStore.groups.count < 2)
            }
        }
        .sheet(isPresented: $showingAdd) {
            NavigationStack { HostGroupEditView(groupStore: groupStore, existing: nil) }
        }
        .sheet(item: $editingGroup) { group in
            NavigationStack { HostGroupEditView(groupStore: groupStore, existing: group) }
        }
        .alert(
            "エラー",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let errorMessage { Text(errorMessage) }
        }
    }

    private func groupRow(_ group: HostGroup) -> some View {
        Button {
            editingGroup = group
        } label: {
            Text(group.name)
                .foregroundStyle(Color.primary)
        }
        .disabled(editMode.isEditing)
        .swipeActions {
            Button(role: .destructive) {
                delete(group)
            } label: {
                Label("削除", systemImage: "trash")
            }
        }
    }

    private func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        do {
            try groupStore.move(fromOffsets: source, toOffset: destination)
        } catch {
            errorMessage = "グループの並べ替えに失敗しました。"
        }
    }

    private func delete(_ group: HostGroup) {
        do {
            try groupStore.delete(id: group.id, hostStore: hostStore)
        } catch {
            errorMessage = "グループの削除に失敗しました。"
        }
    }
}

/// グループの名前を入力する画面。existingがnilなら追加する。
private struct HostGroupEditView: View {
    let groupStore: HostGroupStore
    let existing: HostGroup?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var errorMessage: String?

    init(groupStore: HostGroupStore, existing: HostGroup?) {
        self.groupStore = groupStore
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
    }

    var body: some View {
        Form {
            Section("名前") {
                TextField("名前 (例: 本番環境)", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        .navigationTitle(existing == nil ? "グループを追加" : "グループを編集")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("キャンセル") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save() }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .alert(
            "エラー",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let errorMessage { Text(errorMessage) }
        }
    }

    private func save() {
        do {
            if let existing {
                try groupStore.rename(id: existing.id, to: name)
            } else {
                try groupStore.add(name: name)
            }
            dismiss()
        } catch let error as HostGroupStoreError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "グループの保存に失敗しました。"
        }
    }
}
