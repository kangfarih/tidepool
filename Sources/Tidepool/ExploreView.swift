import SwiftUI
import TidepoolCore

enum ExploreSort: String, CaseIterable { case size = "Size", name = "Name", oldest = "Oldest first" }
enum ExploreMode: String, CaseIterable { case folders = "Folders", largest = "Largest files" }

/// What one confirmation is about. The button acts on this and nothing else.
struct TrashQuestion {
    let node: Node
    let warning: String?
}

@MainActor final class ExploreModel: ObservableObject {
    @Published var sort = ExploreSort.size { didSet { order = [:] } }
    @Published var question: TrashQuestion?
    @Published var checking = false
    private var check: Task<Void, Never>?
    /// Sorted children by folder, so a redraw does not sort again.
    private var order: [String: [Node]] = [:]
    @Published var mode = ExploreMode.folders
    @Published var largest: [Node] = []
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
        dropCheck()
        order = [:]
        scanning = true; tree = nil; largest = []; expanded = []; scanned = 0; scannedBytes = 0
        let target = root
        task = Task {
            let work = Task.detached {
                let tree = try await DiskTree().scan(target) { files, bytes in
                    Task { @MainActor in self.scanned = files; self.scannedBytes = bytes }
                }
                return (tree, DiskTree.largestFiles(in: tree))
            }
            let result = await withTaskCancellationHandler { try? await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            tree = result?.0
            largest = result?.1 ?? []
            scanning = false
        }
    }

    func cancel() { task?.cancel(); dropCheck(); scanning = false }

    private func dropCheck() {
        check?.cancel()
        check = nil
        checking = false
        question = nil
    }

    /// Looks for an app using the item before asking. One question at a time.
    func ask(_ node: Node) {
        guard !checking, question == nil else { return }
        checking = true
        let url = node.url
        check = Task {
            let warning = await Task.detached { useWarning(url) }.value
            if Task.isCancelled { return }
            checking = false
            question = TrashQuestion(node: node, warning: warning)
        }
    }

    /// Visible rows, depth first through the expanded folders.
    var rows: [(node: Node, depth: Int)] {
        var out: [(Node, Int)] = []
        func add(_ node: Node, _ depth: Int) {
            let children = order[node.id] ?? sorted(node.children)
            order[node.id] = children
            for child in children {
                out.append((child, depth))
                if expanded.contains(child.id) { add(child, depth + 1) }
            }
        }
        if let tree { add(tree, 0) }
        return out
    }

    /// The scan already orders by size. The combined small-files row stays last otherwise.
    func sorted(_ nodes: [Node]) -> [Node] {
        switch sort {
        case .size: nodes
        case .name: nodes.sorted {
            if $0.isSummary != $1.isSummary { return $1.isSummary }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        case .oldest: nodes.sorted { ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture) }
        }
    }

    func trash(_ node: Node) async {
        let url = node.url, bytes = node.bytes
        if let reason = await Task.detached(operation: { Remover(home: userHome).trashUserChoice(url, bytes: bytes) }).value {
            message = reason
            return
        }
        var parent = node.parent
        parent?.children.removeAll { $0 === node }
        while let current = parent { current.bytes -= node.bytes; current.modified = Date(); parent = current.parent }
        order = [:]
        largest.removeAll { $0.path == node.path || $0.path.hasPrefix(node.path + "/") }
        objectWillChange.send()
    }
}

struct ExploreView: View {
    @ObservedObject var model: ExploreModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill").foregroundStyle(Theme.coral)
                Text((model.root.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Home") { model.root = userHome; model.scan() }.buttonStyle(.tideQuiet)
                Button("Whole disk") { model.root = URL(fileURLWithPath: "/System/Volumes/Data"); model.scan() }.buttonStyle(.tideQuiet)
                Button("Choose…", action: choose).buttonStyle(.tideQuiet)
                Button(model.tree == nil ? "Scan" : "Rescan") { model.scan() }.buttonStyle(.tide).disabled(model.scanning)
            }
            .padding(10)
            .card()
            if model.scanning {
                VStack(spacing: 8) {
                    CrabLoader(label: "\(model.scanned) files, \(formatBytes(model.scannedBytes))")
                    Button("Cancel") { model.cancel() }.buttonStyle(.tideQuiet)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let tree = model.tree {
                if tree.unreadable { Text("Needs access to read this folder").foregroundStyle(Theme.sun) }
                HStack {
                    Picker("View", selection: $model.mode) {
                        ForEach(ExploreMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    if model.mode == .folders {
                        Picker("Sort", selection: $model.sort) {
                            ForEach(ExploreSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.fixedSize()
                    }
                }
                Group {
                    if model.mode == .folders {
                        List(model.rows, id: \.node.id) { row($0.node, depth: $0.depth).listRowBackground(Color.clear) }
                    } else {
                        List(model.largest) { fileRow($0).listRowBackground(Color.clear) }
                    }
                }
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .card()
                Text(model.checking ? "Checking whether it is in use…" : "Total \(formatBytes(tree.bytes))")
                    .foregroundStyle(Theme.mist).monospacedDigit()
            } else {
                VStack(spacing: 14) {
                    RippleHero(symbol: "folder")
                    Text("See what takes space. The whole disk needs Full Disk Access.").foregroundStyle(Theme.mist)
                    Button("Scan home folder") { model.root = userHome; model.scan() }.buttonStyle(.tideLarge)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 12)
        .confirmationDialog("Move “\(model.question?.node.name ?? "")” to Trash?",
                            isPresented: Binding(get: { model.question != nil }, set: { if !$0 { model.question = nil } }),
                            presenting: model.question) { question in
            Button(question.warning == nil ? "Move to Trash" : "Move Anyway", role: .destructive) {
                Task { await model.trash(question.node) }
            }
        } message: { question in
            Text("\(question.node.path)\n\(formatBytes(question.node.bytes))" + (question.warning.map { "\n\n⚠️ \($0)" } ?? ""))
        }
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {}
    }

    func row(_ node: Node, depth: Int) -> some View {
        let share = Double(node.bytes) / Double(max(node.parent?.bytes ?? 1, 1))
        let open = model.expanded.contains(node.id)
        return HStack {
            Image(systemName: open ? "chevron.down" : "chevron.right")
                .font(.caption).foregroundStyle(Theme.mist).frame(width: 12).opacity(node.isDirectory ? 1 : 0)
                .padding(.leading, CGFloat(depth) * 16)
            Image(systemName: node.isDirectory ? "folder.fill" : "doc").foregroundStyle(Theme.coral).frame(width: 18)
            Text(node.name).lineLimit(1).foregroundStyle(node.isSummary ? Theme.mist : Theme.foam)
            if node.unreadable { Text("needs access").font(.caption).foregroundStyle(Theme.sun) }
            Spacer()
            dateText(node)
            Text(node.unreadable && node.children.isEmpty ? "—" : formatBytes(node.bytes)).monospacedDigit()
            // Drawn by hand: the system bar turns grey inside a list.
            Capsule().fill(Theme.poolHigh).frame(width: 120, height: 6)
                .overlay(alignment: .leading) { Capsule().fill(Theme.coral).frame(width: 120 * min(max(share, 0), 1)) }
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard node.isDirectory else { return }
            if open { model.expanded.remove(node.id) } else { model.expanded.insert(node.id) }
        }
        .contextMenu { if !node.isSummary { actions(node) } }
    }

    private func fileRow(_ node: Node) -> some View {
        HStack {
            Image(systemName: "doc").foregroundStyle(Theme.coral).frame(width: 18)
            VStack(alignment: .leading) {
                Text(node.name).lineLimit(1).truncationMode(.middle)
                Text(((node.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                    .font(.caption).foregroundStyle(Theme.mist).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            dateText(node)
            Text(formatBytes(node.bytes)).monospacedDigit().frame(width: 80, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .contextMenu { actions(node) }
    }

    private func dateText(_ node: Node) -> some View {
        Text(node.isSummary ? "" : node.modified?.formatted(date: .abbreviated, time: .omitted) ?? "")
            .font(.caption).foregroundStyle(Theme.mist).monospacedDigit()
    }

    @ViewBuilder private func actions(_ node: Node) -> some View {
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
        Button("Move to Trash…") { model.ask(node) }
            .disabled(model.checking || Remover(home: userHome).checkUserChoice(node.url) != nil)
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url { model.root = url; model.scan() }
    }
}
