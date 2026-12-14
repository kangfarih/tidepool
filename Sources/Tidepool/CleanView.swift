import SwiftUI
import TidepoolCore

@MainActor final class CleanModel: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var selected: Set<String> = []
    @Published var files: Set<URL> = []
    @Published var scanning = false
    @Published var cleaning = false
    @Published var result: RemovalResult?
    // View state lives here so it survives switching tabs.
    @Published var reviewing = false
    @Published var open: Set<String> = [TidepoolCore.Group.developer.rawValue]

    // Build folders in the folders the user added.
    @Published var projectFolders = (UserDefaults.standard.stringArray(forKey: "projectFolders") ?? []).map { URL(fileURLWithPath: $0) }
    @Published var builds: [BuildFolder] = []
    @Published var pickedBuilds: Set<String> = []
    @Published var searching = false

    private var search = 0
    private var finding: Task<[BuildFolder], Never>?

    /// Runs beside the cache scan, so a large code folder does not hold up the results.
    func searchProjects() async {
        search += 1
        let this = search
        searching = true
        builds = []
        pickedBuilds = []
        let roots = projectFolders
        finding?.cancel()
        let task = Task.detached { await ProjectFinder(home: userHome).find(roots: roots) }
        finding = task
        let found = await task.value
        // A newer search has taken over.
        guard this == search else { return }
        builds = found
        searching = false
    }

    func setProjectFolders(_ folders: [URL]) async {
        projectFolders = folders
        UserDefaults.standard.set(folders.map(\.path), forKey: "projectFolders")
        await searchProjects()
    }

    var chosenBuilds: [BuildFolder] { builds.filter { pickedBuilds.contains($0.id) } }

    func scan() async {
        scanning = true
        reviewing = false
        findings = await Scanner(home: userHome).scan()
        Task { await searchProjects() }
        files = []
        selected = Set(findings.filter { $0.item.defaultOn && $0.blockedBy == nil && $0.bytes > 0 }.map(\.id))
        scanning = false
    }

    func clean(_ mode: RemovalMode) async {
        cleaning = true
        Busy.removals += 1
        let remover = Remover(home: userHome)
        let findings = chosen
        let folders = chosenBuilds
        let roots = projectFolders
        result = await Task.detached {
            var total = await remover.remove(findings, mode: mode)
            if !folders.isEmpty { total.add(await remover.remove(folders, roots: roots)) }
            return total
        }.value
        cleaning = false
        Busy.removals -= 1
        await scan()
        reviewing = true
    }

    var chosen: [Finding] {
        findings.compactMap { finding in
            if finding.item.kind == .installers {
                let picked = finding.only(files)
                return picked.paths.isEmpty ? nil : picked
            }
            return selected.contains(finding.id) ? finding : nil
        }
    }
    var total: Int64 { chosen.reduce(0) { $0 + $1.bytes } + chosenBuilds.reduce(0) { $0 + $1.bytes } }
    var skipped: Int { findings.filter { $0.item.kind != .report && ($0.blockedBy != nil || $0.needsAccess || $0.linked) }.count }
}

struct CleanView: View {
    @ObservedObject var model: CleanModel
    @AppStorage("permanentDelete") private var permanent = false
    @State private var confirming = false

    var body: some View {
        SwiftUI.Group {
            if model.cleaning {
                CrabLoader(label: "Cleaning…")
            } else if model.scanning {
                CrabLoader(label: "Scanning…")
            } else if model.findings.isEmpty {
                start
            } else if model.reviewing {
                review
            } else {
                overview
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $confirming) { confirmation }
        .sheet(isPresented: Binding(get: { model.result != nil }, set: { if !$0 { model.result = nil } })) { summary }
    }

    var start: some View {
        VStack(spacing: 14) {
            RippleHero()
            Text("See what you can reclaim").font(.system(size: 22, weight: .semibold, design: .rounded))
            Button("Scan") { Task { await model.scan() } }.buttonStyle(.tideLarge)
        }
    }

    var overview: some View {
        VStack(spacing: 10) {
            RippleHero()
            Text("\(formatBytes(model.total)) to reclaim")
                .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(model.skipped == 0 ? "Everything found can be cleaned"
                 : "\(model.skipped) \(model.skipped == 1 ? "item is" : "items are") skipped or partly hidden. Review shows why")
                .foregroundStyle(Theme.mist)
            Button("Review") { model.reviewing = true }.buttonStyle(.tideLarge).padding(.top, 6)
            Button("Scan again") { Task { await model.scan() } }.buttonStyle(.plain).foregroundStyle(Theme.mist)
        }
        .padding()
    }

    var review: some View {
        VStack(spacing: 0) {
            HStack {
                Button { model.reviewing = false } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.tideQuiet).accessibilityLabel("Back")
                Text("Ready to clean").font(.system(size: 22, weight: .semibold, design: .rounded))
                Spacer()
                Button("Scan again") { Task { await model.scan() } }.buttonStyle(.tideQuiet)
            }
            .padding(.horizontal, 24).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(TidepoolCore.Group.allCases, id: \.self) { group in
                        let rows = model.findings.filter { $0.item.group == group }
                        if !rows.isEmpty { groupCard(group, rows) }
                    }
                    ProjectsCard(model: model)
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
            }
            HStack(spacing: 14) {
                Toggle("Delete permanently", isOn: $permanent).toggleStyle(.checkbox)
                Spacer()
                Text("\(formatBytes(model.total)) selected").foregroundStyle(Theme.mist).monospacedDigit()
                Button(actionTitle) { confirming = true }.buttonStyle(.tideLarge).disabled(model.chosen.isEmpty && model.chosenBuilds.isEmpty)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .background(Theme.pool)
        }
    }

    /// True when something chosen would be deleted rather than moved to the Trash.
    var deletes: Bool { permanent && model.chosen.contains { $0.item.kind != .installers } }

    /// Says what will really happen to the current selection.
    var actionTitle: String {
        let size = formatBytes(model.total)
        if model.chosen.contains(where: { $0.item.kind == .trash }) { return "Clean \(size)…" }
        // Installers go to the Trash even when permanent deletion is on.
        if deletes {
            let alsoTrashed = !model.chosenBuilds.isEmpty || model.chosen.contains { $0.item.kind == .installers }
            return alsoTrashed ? "Clean \(size)…" : "Delete \(size)…"
        }
        return "Move \(size) to Trash…"
    }

    func groupCard(_ group: TidepoolCore.Group, _ rows: [Finding]) -> some View {
        let (symbol, detail) = switch group {
        case .developer: ("chevron.left.forwardslash.chevron.right", "Caches your tools rebuild or download again")
        case .apps: ("macwindow", "Caches of the apps you use")
        case .files: ("doc", "Installers and the Trash")
        case .sizeOnly: ("eye", "Tidepool never removes these")
        }
        let open = model.open.contains(group.rawValue)
        // Size-only rows can never be chosen, so their card shows what they hold.
        let bytes = group == .sizeOnly ? rows.reduce(0) { $0 + $1.bytes }
            : model.chosen.filter { $0.item.group == group }.reduce(0) { $0 + $1.bytes }
        return VStack(spacing: 0) {
            Button {
                if open { model.open.remove(group.rawValue) } else { model.open.insert(group.rawValue) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.title3).foregroundStyle(Theme.coral).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text(group.rawValue).fontWeight(.semibold)
                        Text(detail).font(.caption).foregroundStyle(Theme.mist)
                    }
                    Spacer()
                    Text(formatBytes(bytes)).monospacedDigit()
                    Image(systemName: open ? "chevron.up" : "chevron.down").foregroundStyle(Theme.mist)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "expanded" : "collapsed")
            if open {
                VStack(spacing: 10) { ForEach(rows) { row($0) } }
                    .padding(12)
                    .background(Theme.poolHigh.opacity(0.6))
            }
        }
        .background(Theme.pool)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    var confirmation: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(deletes ? "Delete permanently?" : "Move to Trash?").font(.title2)
            ForEach(model.chosen) { Text("\($0.item.title): \(formatBytes($0.bytes))") }
            if !model.files.isEmpty {
                Text("These files always go to the Trash:")
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.files.sorted { $0.path < $1.path }, id: \.self) { Text($0.path).font(.caption) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 140)
            }
            if !model.chosenBuilds.isEmpty {
                Text("These build folders always go to the Trash:")
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.chosenBuilds) { folder in
                            HStack(alignment: .firstTextBaseline) {
                                Text(folder.url.path.replacingOccurrences(of: userHome.path, with: "~"))
                                    .lineLimit(1).truncationMode(.middle).help(folder.url.path)
                                Spacer()
                                Text(formatBytes(folder.bytes)).monospacedDigit()
                            }.font(.caption)
                        }
                    }
                }.frame(maxHeight: 180)
            }
            Text("Total: \(formatBytes(model.total))").font(.headline)
            if model.selected.contains("trash") {
                Text("Emptying the Trash cannot be undone.").foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { confirming = false }.keyboardShortcut(.cancelAction)
                Button(deletes ? "Delete" : "Move to Trash", role: .destructive) {
                    confirming = false
                    Task { await model.clean(permanent ? .permanent : .trash) }
                }
            }
        }.padding(20).frame(width: 420).background(Theme.pool).foregroundStyle(Theme.foam)
    }

    var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let result = model.result {
                Text("Removed \(result.removed) items, up to \(formatBytes(result.removedBytes))").font(.title3)
                if result.trashed > 0 { Text("Space is freed once you empty the Trash.").foregroundStyle(.secondary) }
                ForEach(Array(result.skipped.enumerated()), id: \.offset) { Text("Skipped \($0.element.0): \($0.element.1)") }
                if !result.failures.isEmpty {
                    Text("\(result.failures.count) items could not be removed:")
                    ScrollView {
                        ForEach(result.failures, id: \.0) { Text("\($0.0.path): \($0.1)").font(.caption).textSelection(.enabled) }
                    }.frame(maxHeight: 160)
                }
            }
            HStack { Spacer(); Button("Done") { model.result = nil }.keyboardShortcut(.defaultAction) }
        }.padding(20).frame(width: 480).background(Theme.pool).foregroundStyle(Theme.foam)
    }

    func row(_ finding: Finding) -> some View {
        HStack {
            if finding.item.kind == .installers {
                DisclosureGroup("\(finding.item.title): pick files") {
                    ForEach(finding.paths, id: \.self) { url in
                        Toggle(isOn: Binding(
                            get: { model.files.contains(url) },
                            set: { if $0 { model.files.insert(url) } else { model.files.remove(url) } })) {
                            Text("\(url.path) · \(formatBytes(finding.sizes[url] ?? 0))").font(.caption)
                        }
                    }
                }
            } else if finding.item.kind != .report {
                Toggle("", isOn: Binding(
                    get: { model.selected.contains(finding.id) },
                    set: { if $0 { model.selected.insert(finding.id) } else { model.selected.remove(finding.id) } }))
                    .labelsHidden().disabled(finding.blockedBy != nil || finding.paths.isEmpty)
            }
            VStack(alignment: .leading) {
                if finding.item.kind != .installers { Text(finding.item.title) }
                Text(finding.item.relativePaths.map { "~/\($0)" }.joined(separator: ", ") + " · " + finding.item.note)
                    .font(.caption).foregroundStyle(Theme.mist)
                if let blocker = finding.blockedBy { Text("Quit \(blocker) first").font(.caption).foregroundStyle(Theme.sun) }
                if finding.linked { Text("Linked folder or drive: not cleaned").font(.caption).foregroundStyle(Theme.sun) }
                if finding.needsAccess { Text("Needs access: allow Full Disk Access for all of it").font(.caption).foregroundStyle(Theme.sun) }
            }
            Spacer()
            Text(finding.needsAccess && finding.bytes == 0 ? "—" : formatBytes(finding.bytes)).monospacedDigit()
        }
    }
}
