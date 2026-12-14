import SwiftUI
import TidepoolCore

/// Build folders in the user's own projects, shown as a card in Clean's review.
struct ProjectsCard: View {
    @ObservedObject var model: CleanModel

    private var open: Bool { model.open.contains("Projects") }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                if open { model.open.remove("Projects") } else { model.open.insert("Projects") }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "hammer").font(.title3).foregroundStyle(Theme.coral).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text("Projects").fontWeight(.semibold)
                        Text("Build folders in your own code folders").font(.caption).foregroundStyle(Theme.mist)
                    }
                    Spacer()
                    Text(formatBytes(model.chosenBuilds.reduce(0) { $0 + $1.bytes })).monospacedDigit()
                    Image(systemName: open ? "chevron.up" : "chevron.down").foregroundStyle(Theme.mist)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "expanded" : "collapsed")
            if open {
                VStack(alignment: .leading, spacing: 10) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Theme.poolHigh.opacity(0.6))
            }
        }
        .background(Theme.pool)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var content: some View {
        ForEach(model.projectFolders, id: \.self) { folder in
            HStack {
                Text(folder.path).font(.caption).foregroundStyle(Theme.mist)
                Spacer()
                Button("Remove") { Task { await model.setProjectFolders(model.projectFolders.filter { $0 != folder }) } }
                    .buttonStyle(.plain).font(.caption)
            }
        }
        HStack {
            Button("Add folder…") { model.chooseProjectFolder() }.buttonStyle(.tideQuiet)
            if !model.builds.isEmpty {
                Button("Select older than 30 days") {
                    let limit = Date().addingTimeInterval(-30 * 86_400)
                    model.pickedBuilds = Set(model.builds.filter { $0.lastChanged < limit }.map(\.id))
                }.buttonStyle(.tideQuiet)
            }
        }
        if model.searching {
            Text("Searching…").font(.caption).foregroundStyle(Theme.mist)
        } else if !model.projectFolders.isEmpty && model.builds.isEmpty {
            Text("No build folders found").font(.caption).foregroundStyle(Theme.mist)
        }
        LazyVStack(spacing: 8) {
            ForEach(model.builds) { folder in
                HStack {
                    Toggle("", isOn: Binding(
                        get: { model.pickedBuilds.contains(folder.id) },
                        set: { if $0 { model.pickedBuilds.insert(folder.id) } else { model.pickedBuilds.remove(folder.id) } }))
                        .labelsHidden()
                    VStack(alignment: .leading) {
                        Text("\(folder.project.lastPathComponent) / \(folder.url.lastPathComponent)")
                        Text("\(folder.project.path) · changed \(folder.lastChanged.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(Theme.mist)
                    }
                    Spacer()
                    Text(formatBytes(folder.bytes)).monospacedDigit()
                }
            }
        }
    }

}

extension CleanModel {
    func chooseProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a folder that holds your projects"
        guard panel.runModal() == .OK, let url = panel.url?.standardizedFileURL else { return }
        guard ProjectFinder(home: userHome).accepts(url), url.resolvingSymlinksInPath().path == url.path else {
            let alert = NSAlert()
            alert.messageText = "That folder cannot be added"
            alert.informativeText = "Choose a folder inside your home folder, not the home folder itself, Library, a hidden folder or a link."
            alert.runModal()
            return
        }
        guard !projectFolders.contains(url) else { return }
        Task { await setProjectFolders(projectFolders + [url]) }
    }
}
