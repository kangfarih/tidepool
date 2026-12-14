import Foundation

public enum TypeFilter: String, CaseIterable, Sendable {
    case all = "All", videos = "Videos", images = "Disk images", archives = "Archives", old = "Older than 6 months"

    var extensions: Set<String> {
        switch self {
        case .videos: ["mp4", "mov", "mkv", "avi", "webm", "m4v"]
        case .images: ["dmg", "iso", "img", "raw", "qcow2", "vmdk", "vdi"]
        case .archives: ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "pkg", "xip"]
        case .all, .old: []
        }
    }
}

/// A fixed copy of the scanned items, so that searching never reads the live tree off the main thread.
public struct SearchEntry: Sendable {
    public let node: Node
    let name: String
    public let bytes: Int64
    let isDirectory: Bool
    let modified: Date?
}

public enum Search {
    /// Every scanned item but the combined small-files rows, largest first.
    public static func index(_ root: Node) -> [SearchEntry] {
        var out: [SearchEntry] = []
        var folders = [root]
        while let folder = folders.popLast() {
            for child in folder.children where !child.isSummary {
                out.append(SearchEntry(node: child, name: child.name, bytes: child.bytes,
                                       isDirectory: child.isDirectory, modified: child.modified))
                if child.isDirectory { folders.append(child) }
            }
        }
        return out.sorted { $0.bytes > $1.bytes }
    }

    /// Type and age filters list files only: a folder would repeat everything inside it.
    public static func results(_ index: [SearchEntry], query: String, filter: TypeFilter,
                               now: Date = Date(), limit: Int = 200) -> [Node] {
        let cutoff = Calendar.current.date(byAdding: .month, value: -6, to: now) ?? now
        var out: [Node] = []
        for entry in index {
            if Task.isCancelled || out.count == limit { break }
            if filter != .all && entry.isDirectory { continue }
            if filter == .old && !(entry.modified.map { $0 < cutoff } ?? false) { continue }
            if !filter.extensions.isEmpty && !filter.extensions.contains((entry.name as NSString).pathExtension.lowercased()) { continue }
            if !query.isEmpty && entry.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) == nil { continue }
            out.append(entry.node)
        }
        return out
    }
}
