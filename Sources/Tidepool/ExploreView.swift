import SwiftUI
import TidepoolCore

enum ExploreSort: String, CaseIterable { case size = "Size", name = "Name", oldest = "Oldest first" }
enum ExploreMode: String, CaseIterable { case folders = "Folders", largest = "Largest files", map = "Map" }

/// What one confirmation is about. The button acts on this and nothing else.
struct TrashQuestion {
    let node: Node
    let warning: String?
}

@MainActor final class ExploreModel: ObservableObject {
    @Published var sort = ExploreSort.size { didSet { order = [:] } }
    @Published var query = "" { didSet { if query != oldValue { picked = [:]; search() } } }
    @Published var filter = TypeFilter.all { didSet { if filter != oldValue { picked = [:]; search() } } }
    @Published var matches: [Node] = []
    @Published var searching = false
    /// When the shown results were saved by an earlier run. Nil for a scan made now.
    @Published var savedDate: Date?
    private var index: [SearchEntry] = []
    private var finding: Task<Void, Never>?
    @Published var question: TrashQuestion?
    @Published var checking = false
    private var check: Task<Void, Never>?
    /// Sorted children by folder, so a redraw does not sort again.
    private var order: [String: [Node]] = [:]

    var filtering: Bool { !query.isEmpty || filter != .all }

    init() {
        Task {
            let saved = await Task.detached { () -> (Node, URL, Date, [Node], [SearchEntry])? in
                guard let found = ScanStore(home: userHome).load() else { return nil }
                return (found.tree, found.root, found.date, DiskTree.largestFiles(in: found.tree), Search.index(found.tree))
            }.value
            // A scan started meanwhile wins.
            guard let saved, tree == nil, !scanning else { return }
            (tree, root, savedDate, largest, index) = saved
            search()
        }
    }

    /// Waits a moment for typing to stop, then searches off the main thread.
    private func search() {
        finding?.cancel()
        matches = []
        searching = filtering
        guard filtering else { return }
        let entries = index, text = query, type = filter
        finding = Task {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            let work = Task.detached { Search.results(entries, query: text, filter: type) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            matches = found
            searching = false
        }
    }

    func forgetSaved() {
        ScanStore(home: userHome).forget()
        guard savedDate != nil else { return }
        dropCheck()
        tree = nil; focus = nil; largest = []; index = []; order = [:]; savedDate = nil
        search()
    }
    @Published var mode = ExploreMode.folders { didSet { picked = [:] } }
    /// The folder that was opened; nil is the scanned folder itself.
    @Published var focus: Node? { didSet { picked = [:] } }
    /// Ticked items by id. Cleared whenever what is listed changes.
    @Published var picked: [String: Node] = [:]
    @Published var batch: Batch?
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
        scanning = true; tree = nil; focus = nil; largest = []; index = []; savedDate = nil; expanded = []
        search(); scanned = 0; scannedBytes = 0
        let target = root
        task = Task {
            let work = Task.detached {
                let tree = try await DiskTree().scan(target) { files, bytes in
                    Task { @MainActor in self.scanned = files; self.scannedBytes = bytes }
                }
                try Task.checkCancellation()
                ScanStore(home: userHome).save(tree, root: target)
                return (tree, DiskTree.largestFiles(in: tree), Search.index(tree))
            }
            let result = await withTaskCancellationHandler { try? await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            tree = result?.0
            largest = result?.1 ?? []
            index = result?.2 ?? []
            scanning = false
            search()
        }
    }

    func cancel() { task?.cancel(); dropCheck(); scanning = false }

    private func dropCheck() {
        check?.cancel()
        check = nil
        checking = false
        question = nil
        batch = nil
    }

    /// Looks for an app using the item before asking. One question at a time.
    func ask(_ node: Node) {
        guard !checking, question == nil, batch == nil else { return }
        // Saved results can name things that are gone by now.
        guard identity(of: node.path) != nil else {
            drop(node)
            message = "\(node.name) is no longer there"
            return
        }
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
        if let top = focus ?? tree { add(top, 0) }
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

    func toggle(_ node: Node) {
        if picked.removeValue(forKey: node.id) == nil { picked[node.id] = node }
    }

    /// Leaves a search and opens the folder that was found.
    func show(_ node: Node) {
        query = ""
        filter = .all
        mode = .folders
        focus = node
    }

    func collapse(_ node: Node) {
        expanded.remove(node.id)
        picked = picked.filter { !$0.value.path.hasPrefix(node.path + "/") }
    }

    /// The ticked items, without those inside another ticked folder.
    var chosen: [Node] {
        let nodes = Array(picked.values)
        let kept = Set(outermost(nodes.map(\.path)))
        return nodes.filter { kept.contains($0.path) }.sorted { $0.bytes > $1.bytes }
    }

    func askPicked() {
        guard !checking, question == nil, batch == nil, !picked.isEmpty else { return }
        let gone = chosen.filter { identity(of: $0.path) == nil }
        gone.forEach(drop)
        if !gone.isEmpty { message = "\(gone.count) ticked items are no longer there"; return }
        let nodes = chosen
        checking = true
        let urls = nodes.map(\.url)
        check = Task {
            let found = await Task.detached {
                (urls.map { Remover(home: userHome).checkUserChoice($0) }, useWarnings(urls))
            }.value
            if Task.isCancelled { return }
            checking = false
            batch = Batch(items: nodes.indices.map { BatchItem(node: nodes[$0], refusal: found.0[$0], warning: found.1[$0]) })
        }
    }

    func trash(_ node: Node) async { await trash([node]) }

    func trash(_ nodes: [Node]) async {
        Busy.removals += 1
        defer { Busy.removals -= 1 }
        var failed: [String] = []
        for node in nodes {
            let url = node.url, bytes = node.bytes
            if let reason = await Task.detached(operation: { Remover(home: userHome).trashUserChoice(url, bytes: bytes) }).value {
                failed.append("\(node.name): \(reason)")
            } else {
                drop(node)
            }
        }
        if !failed.isEmpty {
            message = failed.count == 1 ? failed[0] : "\(failed.count) items were not moved. \(failed[0])"
        }
    }

    /// Takes an item out of every list.
    private func drop(_ node: Node) {
        func gone(_ path: String) -> Bool { path == node.path || path.hasPrefix(node.path + "/") }
        if let open = focus, gone(open.path) { focus = node.parent === tree ? nil : node.parent }
        picked = picked.filter { !gone($0.value.path) }
        var parent = node.parent
        parent?.children.removeAll { $0 === node }
        while let current = parent { current.bytes -= node.bytes; current.modified = Date(); parent = current.parent }
        order = [:]
        largest.removeAll { $0.path == node.path || $0.path.hasPrefix(node.path + "/") }
        index.removeAll { $0.node.path == node.path || $0.node.path.hasPrefix(node.path + "/") }
        matches.removeAll { $0.path == node.path || $0.path.hasPrefix(node.path + "/") }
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
                    TextField("Search names", text: $model.query).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    Picker("Type", selection: $model.filter) {
                        ForEach(TypeFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.fixedSize()
                    Spacer()
                    if let date = model.savedDate {
                        Text("Scanned \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(Theme.mist)
                    }
                }
                HStack {
                    Picker("View", selection: $model.mode) {
                        ForEach(ExploreMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize().disabled(model.filtering)
                    if !model.filtering && model.mode != .largest { pathBar }
                    Spacer()
                    if model.mode == .folders && !model.filtering {
                        Picker("Sort", selection: $model.sort) {
                            ForEach(ExploreSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.fixedSize()
                    }
                }
                Group {
                    if model.filtering {
                        if model.matches.isEmpty {
                            Text(model.searching ? "Searching…" : "Nothing found. Files under 1 MB are not searched.")
                                .foregroundStyle(Theme.mist).frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            List(model.matches) { fileRow($0).listRowBackground(Color.clear) }
                        }
                    } else if model.mode == .map, let folder = model.focus ?? model.tree {
                        MapView(folder: folder, open: { model.focus = $0 }, trash: model.ask)
                    } else if model.mode == .folders {
                        List(model.rows, id: \.node.id) { row($0.node, depth: $0.depth).listRowBackground(Color.clear) }
                    } else {
                        List(model.largest) { fileRow($0).listRowBackground(Color.clear) }
                    }
                }
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .card()
                HStack {
                    Text(model.checking ? "Checking whether it is in use…" : "Total \(formatBytes((model.focus ?? tree).bytes))")
                        .foregroundStyle(Theme.mist).monospacedDigit()
                    if !model.picked.isEmpty {
                        Spacer()
                        Text("\(model.chosen.count) selected · \(formatBytes(model.chosen.reduce(0) { $0 + $1.bytes }))").monospacedDigit()
                        Button("Clear") { model.picked = [:] }.buttonStyle(.tideQuiet)
                        Button("Move to Trash…") { model.askPicked() }.buttonStyle(.tide).disabled(model.checking)
                    }
                }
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
            Text("\(question.node.path)\n\(formatBytes(question.node.bytes))" + (label(for: question.node.url, isDirectory: question.node.isDirectory, home: userHome).map { "\n\($0.text)" } ?? "") + (question.warning.map { "\n\n⚠️ \($0)" } ?? ""))
        }
        .sheet(item: $model.batch) { batch in
            BatchSheet(batch: batch) { Task { await model.trash(batch.allowed.map(\.node)) } }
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
            tick(node)
            Image(systemName: node.isDirectory ? "folder.fill" : "doc").foregroundStyle(Theme.coral).frame(width: 18)
            Text(node.name).lineLimit(1).foregroundStyle(node.isSummary ? Theme.mist : Theme.foam)
            labelText(node)
            if node.isDirectory {
                Button { model.focus = node } label: { Image(systemName: "arrow.right.circle") }
                    .buttonStyle(.plain).foregroundStyle(Theme.mist).help("Open this folder")
                    .accessibilityLabel("Open \(node.name)")
            }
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
            if open { model.collapse(node) } else { model.expanded.insert(node.id) }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded { if node.isDirectory { model.focus = node } })
        .contextMenu { if !node.isSummary { actions(node) } }
    }

    private func fileRow(_ node: Node) -> some View {
        HStack {
            tick(node)
            Image(systemName: node.isDirectory ? "folder.fill" : "doc").foregroundStyle(Theme.coral).frame(width: 18)
            VStack(alignment: .leading) {
                HStack(spacing: 8) {
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    labelText(node)
                    if node.isDirectory {
                        Button { model.show(node) } label: { Image(systemName: "arrow.right.circle") }
                            .buttonStyle(.plain).foregroundStyle(Theme.mist).help("Open this folder")
                            .accessibilityLabel("Open \(node.name)")
                    }
                }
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

    @ViewBuilder private func tick(_ node: Node) -> some View {
        if node.isSummary {
            Color.clear.frame(width: 16, height: 16)
        } else {
            Toggle("Select \(node.name)", isOn: Binding(get: { model.picked[node.id] != nil }, set: { _ in model.toggle(node) }))
                .toggleStyle(.checkbox).labelsHidden().frame(width: 16)
                .disabled(Remover(home: userHome).checkUserChoice(node.url) != nil)
        }
    }

    /// The scanned folder and each opened folder below it.
    @ViewBuilder private var pathBar: some View {
        if let open = model.focus, let tree = model.tree {
            let chain = sequence(first: open, next: \.parent).prefix { $0 !== tree }.reversed()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    Button(tree.name) { model.focus = nil }.buttonStyle(.plain)
                    ForEach(Array(chain)) { node in
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Theme.mist)
                        Button(node.name) { model.focus = node }.buttonStyle(.plain)
                    }
                }.font(.caption)
            }
        }
    }

    @ViewBuilder private func labelText(_ node: Node) -> some View {
        if !node.isSummary, let found = label(for: node.url, isDirectory: node.isDirectory, home: userHome) {
            Text(found.text).font(.caption).lineLimit(1)
                .foregroundStyle(found.kind == .rebuilds ? Theme.mist : Theme.sun)
        }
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
