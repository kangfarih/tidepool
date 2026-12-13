import SwiftUI
import TidepoolCore

struct Leftover: Identifiable {
    let url: URL
    let bytes: Int64
    var id: String { url.path }
}

@MainActor final class AppsModel: ObservableObject {
    enum Order: String, CaseIterable { case size = "Size", name = "Name", lastUsed = "Least used" }
    @Published var apps: [InstalledApp] = []
    @Published var loading = false
    @Published var search = ""
    @Published var order = Order.size
    @Published var selection: String?
    @Published var leftovers: [Leftover] = []
    @Published var ticked: Set<String> = []
    @Published var message: String?

    var selected: InstalledApp? { apps.first { $0.id == selection } }

    var visible: [InstalledApp] {
        let list = apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        switch order {
        case .size: return list.sorted { $0.bytes > $1.bytes }
        case .name: return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastUsed: return list.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        }
    }

    func load() async {
        guard !loading else { return }
        loading = true
        apps = await AppInventory(home: userHome).apps()
        loading = false
    }

    func showLeftovers() async {
        leftovers = []; ticked = []
        guard let app = selected else { return }
        let found = await Task.detached {
            AppInventory(home: userHome).leftovers(for: app).map { Leftover(url: $0, bytes: allocatedSize($0.path).bytes) }
        }.value
        guard selected?.id == app.id else { return }
        leftovers = found
        ticked = Set(found.map(\.id))
    }

    func uninstall(_ app: InstalledApp) async {
        let items = leftovers.filter { ticked.contains($0.id) }.map(\.url)
        let result = await Task.detached { await Remover(home: userHome).uninstall(app, items: items) }.value
        var lines = ["Moved \(result.removed) items to the Trash."]
        lines += result.skipped.map { "Skipped \($0.0): \($0.1)" }
        lines += result.failures.map { "\($0.0.lastPathComponent): \($0.1)" }
        message = lines.joined(separator: "\n")
        selection = nil
        await load()
    }
}

struct AppsView: View {
    @ObservedObject var model: AppsModel
    @State private var confirming = false

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    TextField("Search", text: $model.search)
                    Picker("Sort", selection: $model.order) {
                        ForEach(AppsModel.Order.allCases, id: \.self) { Text($0.rawValue) }
                    }.fixedSize()
                    Button("Refresh") { Task { await model.load() } }.disabled(model.loading)
                }.padding(8)
                if model.loading {
                    CrabLoader(label: "Reading apps…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(model.visible, selection: $model.selection) { app in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 28, height: 28)
                            VStack(alignment: .leading) {
                                Text(app.name)
                                Text(app.lastUsed.map { "Last used \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "Last use unknown")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(formatBytes(app.bytes)).monospacedDigit()
                        }.tag(app.id)
                    }
                }
            }.frame(minWidth: 320)
            detail.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { if model.apps.isEmpty { await model.load() } }
        .onChange(of: model.selection) { Task { await model.showLeftovers() } }
        .alert("Uninstall", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {} message: {
            Text(model.message ?? "")
        }
    }

    @ViewBuilder var detail: some View {
        if let app = model.selected {
            VStack(alignment: .leading, spacing: 10) {
                Text(app.name).font(.title2)
                Text("\(app.bundleID)\(app.version.map { " · \($0)" } ?? "")").font(.caption).textSelection(.enabled)
                Text("\(app.url.path) · \(formatBytes(app.bytes))").font(.caption)
                if model.leftovers.isEmpty {
                    Text("No leftover files found by app ID.").foregroundStyle(.secondary)
                } else {
                    List(model.leftovers) { item in
                        Toggle(isOn: Binding(
                            get: { model.ticked.contains(item.id) },
                            set: { if $0 { model.ticked.insert(item.id) } else { model.ticked.remove(item.id) } })) {
                            HStack {
                                Text(item.url.path.replacingOccurrences(of: userHome.path, with: "~")).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(formatBytes(item.bytes)).monospacedDigit()
                            }
                        }
                    }
                }
                if app.running { Text("Quit \(app.name) first").foregroundStyle(.orange) }
                Button("Uninstall…", role: .destructive) { confirming = true }.disabled(app.running)
                Spacer()
            }
            .padding()
            .confirmationDialog("Move \(app.name) and \(model.ticked.count) related items to Trash?", isPresented: $confirming) {
                Button("Move to Trash", role: .destructive) { Task { await model.uninstall(app) } }
            }
        } else {
            Text("Pick an app").foregroundStyle(.secondary)
        }
    }
}
