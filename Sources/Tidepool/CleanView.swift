import SwiftUI
import TidepoolCore

@MainActor final class CleanModel: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var selected: Set<String> = []
    @Published var scanning = false

    func scan() async {
        scanning = true
        findings = await Scanner(home: userHome).scan()
        selected = Set(findings.filter { $0.item.defaultOn && $0.blockedBy == nil && $0.bytes > 0 }.map(\.id))
        scanning = false
    }

    var chosen: [Finding] { findings.filter { selected.contains($0.id) } }
    var total: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
}

struct CleanView: View {
    @StateObject private var model = CleanModel()

    var body: some View {
        VStack(spacing: 0) {
            if model.scanning {
                ProgressView("Scanning…").frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    Text("\(formatBytes(model.total)) selected").font(.headline)
                }.padding()
            }
        }
    }

    func row(_ finding: Finding) -> some View {
        HStack {
            if finding.item.kind != .report {
                Toggle("", isOn: Binding(
                    get: { model.selected.contains(finding.id) },
                    set: { if $0 { model.selected.insert(finding.id) } else { model.selected.remove(finding.id) } }))
                    .labelsHidden().disabled(finding.blockedBy != nil || finding.paths.isEmpty)
            }
            VStack(alignment: .leading) {
                Text(finding.item.title)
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
