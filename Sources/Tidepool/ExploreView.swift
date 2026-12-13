import SwiftUI
import TidepoolCore

@MainActor final class ExploreModel: ObservableObject {
    @Published var root = userHome
    @Published var tree: Node?
    @Published var expanded: Set<String> = []
    @Published var scanned = 0
    @Published var scannedBytes: Int64 = 0
    @Published var scanning = false
    @Published var message: String?
    private var task: Task<Void, Never>?

    func scan() {
        task?.cancel()
        scanning = true; tree = nil; expanded = []; scanned = 0; scannedBytes = 0
        let target = root
        task = Task {
            let work = Task.detached {
                try await DiskTree().scan(target) { files, bytes in
                    Task { @MainActor in self.scanned = files; self.scannedBytes = bytes }
                }
            }
            let result = await withTaskCancellationHandler { try? await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            tree = result
            scanning = false
        }
    }

    func cancel() { task?.cancel(); scanning = false }

    /// Visible rows, depth first through the expanded folders.
    var rows: [(node: Node, depth: Int)] {
        var out: [(Node, Int)] = []
        func add(_ node: Node, _ depth: Int) {
            for child in node.children {
                out.append((child, depth))
                if expanded.contains(child.id) { add(child, depth + 1) }
            }
        }
        if let tree { add(tree, 0) }
        return out
    }

    func trash(_ node: Node) async {
        let url = node.url, bytes = node.bytes
        if let reason = await Task.detached(operation: { Remover(home: userHome).trashUserChoice(url, bytes: bytes) }).value {
            message = reason
            return
        }
        var parent = node.parent
        parent?.children.removeAll { $0 === node }
        while let current = parent { current.bytes -= node.bytes; parent = current.parent }
        objectWillChange.send()
    }
}

struct ExploreView: View {
    @StateObject private var model = ExploreModel()
    @State private var pending: Node?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.root.path).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Home") { model.root = userHome; model.scan() }
                Button("Whole disk") { model.root = URL(fileURLWithPath: "/System/Volumes/Data"); model.scan() }
                Button("Choose…", action: choose)
                Button(model.tree == nil ? "Scan" : "Rescan") { model.scan() }.disabled(model.scanning)
            }.padding()
            if model.scanning {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("\(model.scanned) files, \(formatBytes(model.scannedBytes))").monospacedDigit()
                    Button("Cancel") { model.cancel() }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let tree = model.tree {
                if tree.unreadable { Text("Needs access to read this folder").foregroundStyle(.orange) }
                List(model.rows, id: \.node.id) { row($0.node, depth: $0.depth) }
                Text("Total \(formatBytes(tree.bytes))").font(.headline).padding(8)
            } else {
                Text("Scan a folder to see what takes space. The whole disk needs Full Disk Access.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .confirmationDialog("Move “\(pending?.name ?? "")” to Trash?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Move to Trash", role: .destructive) { if let node = pending { Task { await model.trash(node) } }; pending = nil }
        } message: { Text(pending.map { "\($0.path)\n\(formatBytes($0.bytes))" } ?? "") }
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {}
    }

    func row(_ node: Node, depth: Int) -> some View {
        let share = Double(node.bytes) / Double(max(node.parent?.bytes ?? 1, 1))
        let open = model.expanded.contains(node.id)
        return HStack {
            Image(systemName: node.isDirectory ? (open ? "chevron.down" : "chevron.right") : "doc")
                .frame(width: 14).padding(.leading, CGFloat(depth) * 16)
            Text(node.name).lineLimit(1).foregroundStyle(node.isSummary ? .secondary : .primary)
            if node.unreadable { Text("needs access").font(.caption).foregroundStyle(.orange) }
            Spacer()
            Text(node.unreadable && node.children.isEmpty ? "—" : formatBytes(node.bytes)).monospacedDigit()
            ProgressView(value: min(max(share, 0), 1)).frame(width: 120)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard node.isDirectory else { return }
            if open { model.expanded.remove(node.id) } else { model.expanded.insert(node.id) }
        }
        .contextMenu {
            if !node.isSummary {
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
                Button("Move to Trash…") { pending = node }
                    .disabled(Remover(home: userHome).checkUserChoice(node.url) != nil)
            }
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url { model.root = url; model.scan() }
    }
}
