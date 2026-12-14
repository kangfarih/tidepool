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
    @Published var selectedRunning = false

    func refreshRunning() async {
        guard let app = selected else { selectedRunning = false; return }
        let running = await Task.detached { AppInventory.isRunning(app, commands: processCommands()) }.value
        if selected?.id == app.id { selectedRunning = running }
    }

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
        // Assume running until checked, so Uninstall cannot be pressed early.
        selectedRunning = true
        await refreshRunning()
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
        Busy.removals += 1
        let result = await Task.detached { await Remover(home: userHome).uninstall(app, items: items) }.value
        Busy.removals -= 1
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
                    }.fixedSize().labelsHidden()
                    Button("Refresh") { Task { await model.load() } }.buttonStyle(.tideQuiet).disabled(model.loading)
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
                                    .font(.caption).foregroundStyle(Theme.mist)
                            }
                            Spacer()
                            Text(formatBytes(app.bytes)).monospacedDigit()
                        }.tag(app.id).listRowBackground(Color.clear)
                    }.scrollContentBackground(.hidden)
                }
            }.frame(minWidth: 320).card()
            detail.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity).card().padding(.leading, 10)
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
        .task { if model.apps.isEmpty { await model.load() } }
        .onChange(of: model.selection) { Task { await model.showLeftovers() } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in Task { await model.refreshRunning() } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in Task { await model.refreshRunning() } }
        .alert("Uninstall", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {} message: {
            Text(model.message ?? "")
        }
    }

    @ViewBuilder var detail: some View {
        if let app = model.selected {
            VStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text(app.name).font(.system(size: 22, weight: .semibold, design: .rounded)).lineLimit(1)
                Text("\(app.version.map { "Version \($0) · " } ?? "")\(formatBytes(app.bytes))").foregroundStyle(Theme.mist)
                Text("\(app.bundleID)\n\(app.url.path)").font(.caption).foregroundStyle(Theme.mist)
                    .multilineTextAlignment(.center).textSelection(.enabled)
                if model.leftovers.isEmpty {
                    Text("No leftover files found by app ID.").foregroundStyle(Theme.mist).frame(maxHeight: .infinity)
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
                        .listRowBackground(Color.clear)
                    }
                    .scrollContentBackground(.hidden)
                    .card(Theme.poolHigh)
                }
                if model.selectedRunning { Text("Quit \(app.name) first").foregroundStyle(Theme.sun) }
                Button("Uninstall…") { confirming = true }.buttonStyle(.tideLarge).disabled(model.selectedRunning)
            }
            .padding()
            .confirmationDialog("Move \(app.name) and \(model.ticked.count) related items to Trash?", isPresented: $confirming) {
                Button("Move to Trash", role: .destructive) { Task { await model.uninstall(app) } }
            }
        } else {
            Text("Pick an app").foregroundStyle(Theme.mist)
        }
    }
}
