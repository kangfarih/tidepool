import SwiftUI
import TidepoolCore

@MainActor final class CleanModel: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var selected: Set<String> = []
    @Published var files: Set<URL> = []
    @Published var scanning = false
    @Published var cleaning = false
    @Published var result: RemovalResult?

    func scan() async {
        scanning = true
        findings = await Scanner(home: userHome).scan()
        files = []
        selected = Set(findings.filter { $0.item.defaultOn && $0.blockedBy == nil && $0.bytes > 0 }.map(\.id))
        scanning = false
    }

    func clean(_ mode: RemovalMode) async {
        cleaning = true
        let remover = Remover(home: userHome)
        let findings = chosen
        result = await Task.detached { await remover.remove(findings, mode: mode) }.value
        cleaning = false
        await scan()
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
    var total: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
}

struct CleanView: View {
    @StateObject private var model = CleanModel()
    @AppStorage("permanentDelete") private var permanent = false
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            if model.cleaning {
                CrabLoader(label: "Cleaning…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.scanning {
                CrabLoader(label: "Scanning…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.findings.isEmpty {
                Button("Scan your Mac") { Task { await model.scan() } }
                    .controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(TidepoolCore.Group.allCases, id: \.self) { group in
                        let rows = model.findings.filter { $0.item.group == group }
                        if !rows.isEmpty { Section(group.rawValue) { ForEach(rows) { row($0) } } }
                    }
                }
                HStack {
                    Button("Scan again") { Task { await model.scan() } }
                    Spacer()
                    Toggle("Delete permanently", isOn: $permanent).toggleStyle(.checkbox)
                    Text("\(formatBytes(model.total)) selected").font(.headline)
                    Button("Clean…") { confirming = true }.disabled(model.chosen.isEmpty)
                }.padding()
            }
        }
        .sheet(isPresented: $confirming) { confirmation }
        .sheet(isPresented: Binding(get: { model.result != nil }, set: { if !$0 { model.result = nil } })) { summary }
    }

    var confirmation: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(permanent ? "Delete permanently?" : "Move to Trash?").font(.title2)
            ForEach(model.chosen) { Text("\($0.item.title): \(formatBytes($0.bytes))") }
            if !model.files.isEmpty {
                Text("These files always go to the Trash:")
                ScrollView {
                    ForEach(model.files.sorted { $0.path < $1.path }, id: \.self) { Text($0.path).font(.caption) }
                }.frame(maxHeight: 140)
            }
            Text("Total: \(formatBytes(model.total))").font(.headline)
            if model.selected.contains("trash") {
                Text("Emptying the Trash cannot be undone.").foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { confirming = false }.keyboardShortcut(.cancelAction)
                Button(permanent ? "Delete" : "Move to Trash", role: .destructive) {
                    confirming = false
                    Task { await model.clean(permanent ? .permanent : .trash) }
                }
            }
        }.padding(20).frame(width: 420)
    }

    var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let result = model.result {
                Text("Removed \(result.removed) items, up to \(formatBytes(result.removedBytes))").font(.title3)
                if !permanent { Text("Space is freed once you empty the Trash.").foregroundStyle(.secondary) }
                ForEach(result.skipped, id: \.0) { Text("Skipped \($0.0): \($0.1)") }
                if !result.failures.isEmpty {
                    Text("\(result.failures.count) items could not be removed:")
                    ScrollView {
                        ForEach(result.failures, id: \.0) { Text("\($0.0.path): \($0.1)").font(.caption).textSelection(.enabled) }
                    }.frame(maxHeight: 160)
                }
            }
            HStack { Spacer(); Button("Done") { model.result = nil }.keyboardShortcut(.defaultAction) }
        }.padding(20).frame(width: 480)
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
                    .font(.caption).foregroundStyle(.secondary)
                if let blocker = finding.blockedBy { Text("Quit \(blocker) first").font(.caption).foregroundStyle(.orange) }
                if finding.needsAccess { Text("Needs access: allow Full Disk Access for all of it").font(.caption).foregroundStyle(.orange) }
            }
            Spacer()
            Text(finding.needsAccess && finding.bytes == 0 ? "—" : formatBytes(finding.bytes)).monospacedDigit()
        }
    }
}
