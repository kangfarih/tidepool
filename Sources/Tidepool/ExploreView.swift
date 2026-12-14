import SwiftUI
import TidepoolCore

enum ExploreSort: String, CaseIterable { case size = "Size", name = "Name", oldest = "Oldest first" }
enum ExploreMode: String, CaseIterable { case folders = "Folders", largest = "Largest files", map = "Map" }

/// What one confirmation is about. The button acts on this and nothing else.
struct TrashQuestion {
    let node: Node
    let bytes: Int64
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

    /// Read when Explore is first shown.
    func loadSaved() {
        guard !loaded else { return }
        loaded = true
        reading = true
        loading = Task {
            defer { reading = false }
            let saved = await Task.detached { () -> (Node, URL, Date, [Node], [SearchEntry])? in
                guard let found = ScanStore(home: userHome).load() else { return nil }
                return (found.tree, found.root, found.date, DiskTree.largestFiles(in: found.tree), Search.index(found.tree))
            }.value
            // A scan started or a Forget pressed meanwhile wins.
            guard !Task.isCancelled, let saved, tree == nil, !scanning else { return }
            (tree, root, savedDate, largest, index) = saved
            search()
        }
    }

    func canMove(_ node: Node) -> Bool {
        if let known = refusals[node.id] { return known }
        let allowed = Remover(home: userHome).checkUserChoice(node.url) == nil
        refusals[node.id] = allowed
        return allowed
    }

    func itemLabel(_ node: Node) -> ItemLabel? {
        if node.isSummary { return nil }
        if let known = labels[node.id] { return known }
        let found = label(for: node.url, isDirectory: node.isDirectory, home: userHome)
        labels[node.id] = found
        return found
    }

    /// Ticks changed while the check ran, so its answer is about the wrong items.
    private func stopCheck() {
        guard checking else { return }
        check?.cancel()
        check = nil
        checking = false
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
        loading?.cancel()
        if scanning { cancel() }
        ScanStore(home: userHome).forget()
        guard savedDate != nil else { return }
        dropCheck()
        closeInfo()
        tree = nil; focus = nil; largest = []; index = []; order = [:]; savedDate = nil
        search()
    }
    @Published var mode = ExploreMode.folders { didSet { picked = [:] } }
    private var loading: Task<Void, Never>?
    /// The item whose details are shown.
    @Published var info: Node?
    @Published var details: FileDetails?
    /// Measured now; nil when something else is at the path.
    @Published var detailBytes: Int64?
    /// Something else is at that path now.
    @Published var replaced = false
    private var reader: Task<Void, Never>?

    func showInfo(_ node: Node) {
        guard !node.isSummary else { return }
        reader?.cancel()
        info = node
        details = nil
        detailBytes = nil
        replaced = false
        reader = Task {
            // What is quick shows first; counting and measuring a folder follow.
            let first = await Task.detached {
                isSameItem(node) ? fileDetails(node.url, isDirectory: node.isDirectory, home: userHome) : nil
            }.value
            if Task.isCancelled { return }
            guard let first else { replaced = true; return }
            detailBytes = node.bytes
            details = first
            guard node.isDirectory else {
                detailBytes = await Task.detached { currentState(node) }.value.bytes
                return
            }
            let work = Task.detached { (addContents(first, of: node.url), currentState(node)) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            if found.1.refusal != nil { replaced = true; return }
            detailBytes = found.1.bytes
            details = found.0
        }
    }

    func closeInfo() {
        reader?.cancel()
        info = nil
        details = nil
    }
    @Published var reading = false
    private var loaded = false
    /// Worked out once per item, not on every redraw.
    private var refusals: [String: Bool] = [:]
    private var labels: [String: ItemLabel?] = [:]
    /// The folder that was opened; nil is the scanned folder itself.
    @Published var focus: Node? { didSet { picked = [:] } }
    /// Ticked items by id. Cleared whenever what is listed changes.
    @Published var picked: [String: Node] = [:] { didSet { if picked.keys != oldValue.keys { stopCheck() } } }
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
        loading?.cancel()
        loaded = true
        closeInfo()
        order = [:]
        refusals = [:]
        labels = [:]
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
        checking = true
        let url = node.url
        check = Task {
            let work = Task.detached { (currentState(node), useWarning(url)) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            checking = false
            if let refusal = found.0.refusal { message = "\(node.name) was \(refusal). Rescan to see what is there now."; return }
            let notes = [found.0.change, found.1].compactMap { $0 }
            question = TrashQuestion(node: node, bytes: found.0.bytes, warning: notes.isEmpty ? nil : notes.joined(separator: "\n\n"))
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
        let nodes = chosen
        checking = true
        let urls = nodes.map(\.url)
        check = Task {
            let work = Task.detached {
                (urls.map { Remover(home: userHome).checkUserChoice($0) }, nodes.map { currentState($0) }, useWarnings(urls))
            }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            checking = false
            batch = Batch(items: nodes.indices.map { i in
                let notes = [found.1[i].change, found.2[i]].compactMap { $0 }
                return BatchItem(node: nodes[i], bytes: found.1[i].bytes, refusal: found.1[i].refusal ?? found.0[i],
                                 warning: notes.isEmpty ? nil : notes.joined(separator: " "))
            })
        }
    }

    /// Takes each item with the size just measured, for the log.
    func trash(_ items: [(node: Node, bytes: Int64)]) async {
        Busy.removals += 1
        defer { Busy.removals -= 1 }
        var failed: [String] = []
        var moved: [Node] = []
        for (node, bytes) in items {
            let url = node.url
            let reason = await Task.detached { () -> String? in
                // Looked at once more, right before it moves.
                guard isSameItem(node) else { return "replaced or removed since the scan" }
                return Remover(home: userHome).trashUserChoice(url, bytes: bytes)
            }.value
            if let reason { failed.append("\(node.name): \(reason)") } else { moved.append(node) }
        }
        drop(moved)
        if !failed.isEmpty {
            message = failed.count == 1 ? failed[0] : "\(failed.count) items were not moved. \(failed[0])"
        }
    }

    /// Takes items out of every list, going through the long ones only once.
    private func drop(_ nodes: [Node]) {
        guard !nodes.isEmpty else { return }
        let paths = Set(nodes.map(\.path))
        func gone(_ path: String) -> Bool {
            var current = path
            while current.count > 1 {
                if paths.contains(current) { return true }
                current = (current as NSString).deletingLastPathComponent
            }
            return false
        }
        if let open = focus, gone(open.path) {
            var up = open.parent
            while let folder = up, gone(folder.path) { up = folder.parent }
            focus = up === tree ? nil : up
        }
        for node in nodes {
            var parent = node.parent
            parent?.children.removeAll { $0 === node }
            while let current = parent { current.bytes -= node.bytes; current.modified = Date(); parent = current.parent }
        }
        picked = picked.filter { !gone($0.value.path) }
        if let shown = info, gone(shown.path) { closeInfo() }
        order = [:]
        largest.removeAll { gone($0.path) }
        index.removeAll { gone($0.node.path) }
        ScanStore(home: userHome).markRemoved(Array(paths))
        // A search still running holds the old list.
        search()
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
            } else if model.reading && model.tree == nil {
                ProgressView("Loading your last scan…").frame(maxWidth: .infinity, maxHeight: .infinity)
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
                HStack(spacing: 10) {
                Group {
                    if model.filtering {
                        if model.matches.isEmpty {
                            Text(model.searching ? "Searching…" : "Nothing found. Files under 1 MB are not searched.")
                                .foregroundStyle(Theme.mist).frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            List(model.matches) { fileRow($0) }
                        }
                    } else if model.mode == .map, let folder = model.focus ?? model.tree {
                        MapView(folder: folder, open: { model.focus = $0 }, trash: model.ask, info: model.showInfo)
                    } else if model.mode == .folders {
                        List(model.rows, id: \.node.id) { row($0.node, depth: $0.depth) }
                    } else {
                        List(model.largest) { fileRow($0) }
                    }
                }
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .card()
                if let shown = model.info { InfoPanel(model: model, node: shown) }
                }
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
                Task { await model.trash([(question.node, question.bytes)]) }
            }
        } message: { question in
            Text("\(question.node.path)\n\(formatBytes(question.bytes))" + (model.itemLabel(question.node).map { "\n\($0.text)" } ?? "") + (question.warning.map { "\n\n⚠️ \($0)" } ?? ""))
        }
        .onAppear { model.loadSaved() }
        .sheet(item: $model.batch) { batch in
            BatchSheet(batch: batch) { Task { await model.trash(batch.allowed.map { ($0.node, $0.bytes) }) } }
        }
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {}
    }

    func row(_ node: Node, depth: Int) -> some View {
        let share = Double(node.bytes) / Double(max(node.parent?.bytes ?? 1, 1))
        let open = model.expanded.contains(node.id)
        return HStack {
            Button { if open { model.collapse(node) } else { model.expanded.insert(node.id) } } label: {
                Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 12, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain).font(.caption).foregroundStyle(Theme.mist)
            .opacity(node.isDirectory ? 1 : 0).disabled(!node.isDirectory)
            .accessibilityLabel(open ? "Collapse \(node.name)" : "Expand \(node.name)")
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
            if model.info == nil { dateText(node) }
            Text(node.unreadable && node.children.isEmpty ? "—" : formatBytes(node.bytes)).monospacedDigit()
            // Drawn by hand: the system bar turns grey inside a list.
            if model.info == nil {
                Capsule().fill(Theme.poolHigh).frame(width: 120, height: 6)
                    .overlay(alignment: .leading) { Capsule().fill(Theme.coral).frame(width: 120 * min(max(share, 0), 1)) }
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.showInfo(node) }
        .listRowBackground(selection(node))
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
            if model.info == nil { dateText(node) }
            Text(formatBytes(node.bytes)).monospacedDigit().frame(width: 80, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.showInfo(node) }
        .listRowBackground(selection(node))
        .contextMenu { actions(node) }
    }

    /// Marks the row whose details are showing.
    private func selection(_ node: Node) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(model.info === node ? Theme.poolHigh : Color.clear)
    }

    @ViewBuilder private func tick(_ node: Node) -> some View {
        if node.isSummary {
            Color.clear.frame(width: 16, height: 16)
        } else {
            Toggle("Select \(node.name)", isOn: Binding(get: { model.picked[node.id] != nil }, set: { _ in model.toggle(node) }))
                .toggleStyle(.checkbox).labelsHidden().frame(width: 16)
                .disabled(!model.canMove(node))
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
        if let found = model.itemLabel(node) {
            Text(found.text).font(.caption).lineLimit(1)
                .foregroundStyle(found.kind == .rebuilds ? Theme.mist : Theme.sun)
        }
    }

    private func dateText(_ node: Node) -> some View {
        Text(node.isSummary ? "" : node.modified?.formatted(date: .abbreviated, time: .omitted) ?? "")
            .font(.caption).foregroundStyle(Theme.mist).monospacedDigit()
    }

    @ViewBuilder private func actions(_ node: Node) -> some View {
        Button("Get Info") { model.showInfo(node) }
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
        Button("Move to Trash…") { model.ask(node) }
            .disabled(model.checking || !model.canMove(node))
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url { model.root = url; model.scan() }
    }
}
