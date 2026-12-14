import AppKit
import SwiftUI
import TidepoolCore

/// Details of one item, shown beside the list.
struct InfoPanel: View {
    @ObservedObject var model: ExploreModel
    let node: Node

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(node.name).font(.headline).lineLimit(2).truncationMode(.middle)
                Spacer()
                Button { model.closeInfo() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(Theme.mist).accessibilityLabel("Close details")
            }
            Text((node.path as NSString).abbreviatingWithTildeInPath)
                .font(.caption).foregroundStyle(Theme.mist).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
            if let info = model.details {
                ScrollView { facts(info).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                ProgressView("Reading…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }.buttonStyle(.tideQuiet)
                Button("Move to Trash…") { model.ask(node) }.buttonStyle(.tide)
                    .disabled(model.checking || !model.canMove(node))
            }
        }
        .padding(12)
        .frame(width: 270)
        .card()
    }

    @ViewBuilder private func facts(_ info: FileDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            fact("What it is", info.whatItIs)
            fact("How to free it", info.howToFree)
            fact("Size", model.detailBytes.map(formatBytes) ?? "Replaced or removed since the scan")
            fact("Made by", maker(info.madeBy))
            fact("Created", date(info.created))
            fact("Last changed", date(info.changed))
            fact("In use now", info.inUse ?? "None of your apps has it open")
            if node.isDirectory && info.files == nil { fact("Contains", "Counting…") }
            if let files = info.files, let folders = info.folders {
                fact("Contains", "\(info.countStopped ? "More than " : "")\(files) files, \(folders) folders")
                let largest = node.children.filter { !$0.isSummary }.sorted { $0.bytes > $1.bytes }.prefix(3)
                if !largest.isEmpty { fact("Largest inside", largest.map { "\($0.name) · \(formatBytes($0.bytes))" }.joined(separator: "\n")) }
            }
            fact("Git project", info.gitProject.map { "\($0)" + (info.gitChanged.map { ", last used by Git \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "") })
            fact("Model", info.modelName)
            fact("Model maker", info.modelMaker)
            fact("Downloaded from", info.downloadedFrom)
            fact("Last opened", info.lastOpened.map { date($0) })
        }
    }

    @ViewBuilder private func fact(_ title: String, _ value: String?) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(Theme.mist)
                Text(value).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func date(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .shortened) ?? "Not recorded"
    }

    private func maker(_ maker: Maker) -> String {
        switch maker {
        case .recorded(let name): "\(name) (recorded in the file)"
        case .downloaded(let app): "Downloaded with \(app)"
        case .likely(let name): "Probably \(name) (from its location)"
        case .likelyBundle(let id):
            "Probably \(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { $0.deletingPathExtension().lastPathComponent } ?? id) (from its location)"
        case .unknown: "Not recorded"
        }
    }
}
