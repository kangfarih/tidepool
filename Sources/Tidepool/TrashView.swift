import SwiftUI
import TidepoolCore

@MainActor final class TrashModel: ObservableObject {
    @Published var items: [TrashItem] = []
    @Published var unreadable = false
    @Published var busy = false
    @Published var message: String?

    func load() async {
        busy = true
        let found = await Task.detached { Remover(home: userHome).trashContents() }.value
        items = found ?? []
        unreadable = found == nil
        busy = false
    }

    func putBack(_ item: TrashItem) async {
        Busy.removals += 1
        let reason = await Task.detached { Remover(home: userHome).putBack(item) }.value
        Busy.removals -= 1
        message = reason.map { "\(item.url.lastPathComponent): \($0)" }
            ?? "Put back \(item.url.lastPathComponent)"
        await load()
    }

    func empty(_ listed: [TrashItem]) async {
        busy = true
        Busy.removals += 1
        let result = await Task.detached { Remover(home: userHome).emptyTrash(listed) }.value
        Busy.removals -= 1
        message = result.failures.isEmpty ? "Deleted \(result.removed) items"
            : "Deleted \(result.removed) items. \(result.failures.count) could not be deleted: \(result.failures[0].1)"
        await load()
    }
}

struct TrashView: View {
    @ObservedObject var model: TrashModel
    @State private var confirming = false

    private var total: Int64 { model.items.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Trash").font(.system(size: 22, weight: .semibold, design: .rounded))
                if !model.items.isEmpty { Text(formatBytes(total)).foregroundStyle(Theme.mist).monospacedDigit() }
                Spacer()
                Button("Refresh") { Task { await model.load() } }.buttonStyle(.tideQuiet).disabled(model.busy)
                Button("Empty Trash…") { confirming = true }.buttonStyle(.tideQuiet).disabled(model.items.isEmpty || model.busy)
            }
            if let message = model.message { Text(message).font(.caption).foregroundStyle(Theme.sun) }
            if model.busy {
                CrabLoader(label: "Reading the Trash…").frame(maxHeight: .infinity)
            } else if model.unreadable {
                VStack(spacing: 12) {
                    Text("macOS does not let Tidepool read the Trash yet. Turn Tidepool on under Full Disk Access, then quit and reopen it.")
                        .multilineTextAlignment(.center).foregroundStyle(Theme.mist).frame(maxWidth: 420)
                    Button("Open Full Disk Access…") {
                        NSWorkspace.shared.open(fullDiskAccessSettings)
                    }.buttonStyle(.tideLarge)
                    // The list in Settings often needs the app added by hand.
                    Button("Show Tidepool in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                        .buttonStyle(.plain).foregroundStyle(Theme.mist)
                }
                .frame(maxHeight: .infinity)
            } else if model.items.isEmpty {
                note("The Trash is empty.")
            } else {
                List(model.items) { row($0) }.scrollContentBackground(.hidden)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 12)
        .task { await model.load() }
        .confirmationDialog("Delete \(model.items.count) items (\(formatBytes(total))) for good?", isPresented: $confirming) {
            Button("Empty Trash", role: .destructive) {
                let listed = model.items
                Task { await model.empty(listed) }
            }
        } message: { Text("This cannot be undone.") }
    }

    private func note(_ text: String) -> some View {
        Text(text).multilineTextAlignment(.center).foregroundStyle(Theme.mist).frame(maxWidth: 420, maxHeight: .infinity)
    }

    private func row(_ item: TrashItem) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(item.url.lastPathComponent)
                if let original = item.original {
                    Text("from \(original.deletingLastPathComponent().path.replacingOccurrences(of: userHome.path, with: "~"))")
                        .font(.caption).foregroundStyle(Theme.mist)
                }
            }
            Spacer()
            Text(formatBytes(item.bytes)).monospacedDigit()
            if item.original != nil {
                Button("Put Back") { Task { await model.putBack(item) } }.buttonStyle(.tideQuiet)
            }
        }
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
        .listRowBackground(Color.clear)
    }
}
