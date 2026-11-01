import SwiftUI

struct PublicKeyCopyButton: View {
    let publicKey: String

    @State private var copied = false
    @State private var hideCopiedTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                UIPasteboard.general.string = publicKey
                showCopied()
            } label: {
                Label("公開鍵をコピー", systemImage: "doc.on.doc")
            }
            if copied {
                Label("コピーしました", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
            }
        }
    }

    private func showCopied() {
        withAnimation {
            copied = true
        }
        hideCopiedTask?.cancel()
        hideCopiedTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation {
                copied = false
            }
        }
    }
}
