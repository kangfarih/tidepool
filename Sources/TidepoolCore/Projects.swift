import Foundation

/// A folder inside a project that the project's own tools can build again.
public struct BuildFolder: Sendable, Identifiable, Hashable {
    public let url, project: URL
    public let bytes: Int64
    public let lastChanged: Date
    public let identity: FileIdentity
    public var id: String { url.path }
}

private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

private let gradle = ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]

/// Folder name to the files of which one must sit beside it. Names such as dist, out, bin and
/// vendor are left out on purpose: they often hold things that cannot be built again.
private let markers: [String: [String]] = [
    "node_modules": ["package.json"],
    "target": ["Cargo.toml", "pom.xml"],
    "build": gradle + ["pubspec.yaml"],
    ".gradle": gradle,
    ".build": ["Package.swift"],
    "Pods": ["Podfile"],
    ".dart_tool": ["pubspec.yaml"],
    ".venv": [], "venv": [],
]

/// The file that shows `url` is a build folder, or nil when nothing does.
func marker(for url: URL) -> String? {
    guard let names = markers[url.lastPathComponent] else { return nil }
    if names.isEmpty {
        let own = url.appendingPathComponent("pyvenv.cfg").path
        return isRegularFile(own) ? own : nil
    }
    let project = url.deletingLastPathComponent()
    return names.map { project.appendingPathComponent($0).path }.first(where: isRegularFile)
}

/// The nearest `.git` at or above `folder`.
private func gitEntry(above folder: URL) -> String? {
    var current = folder.path
    while current.count > 1 {
        let entry = (current as NSString).appendingPathComponent(".git")
        if exists(entry) { return entry }
        current = (current as NSString).deletingLastPathComponent
    }
    return nil
}

/// Whether Git tracks anything inside `folder`. Nil when it cannot be told.
public func hasTrackedFiles(_ folder: URL) -> Bool? {
    // A folder that is a repository of its own holds somebody's work.
    if exists(folder.appendingPathComponent(".git").path) { return true }
    if gitEntry(above: folder) == nil { return false }
    // fsmonitor is off so that a repository's settings cannot make this run a program.
    guard let result = output("/usr/bin/git", ["-c", "core.fsmonitor=false", "-C", folder.path, "ls-files", "--", "."]),
          result.status == 0 else { return nil }
    return !result.text.isEmpty
}

public struct ProjectFinder: Sendable {
    let home: URL
    public init(home: URL) { self.home = home.standardizedFileURL }

    /// A folder the user may add: inside home, but not home itself, Library or a hidden folder.
    public func accepts(_ root: URL) -> Bool {
        let path = root.standardizedFileURL.path
        guard path.hasPrefix(home.path + "/"), !path.split(separator: "/").contains("..") else { return false }
        let first = path.dropFirst(home.path.count + 1).split(separator: "/").first.map(String.init) ?? ""
        return !first.hasPrefix(".") && first.lowercased() != "library"
    }

    public func find(roots: [URL]) async -> [BuildFolder] {
        var found: [String: BuildFolder] = [:]
        let remover = Remover(home: home)
        func walk(_ folder: URL, depth: Int) {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in names {
                let url = folder.appendingPathComponent(name, isDirectory: true)
                var isFolder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
                      !isLink(url.path), !isMountPoint(url.path) else { continue }
                if let marker = marker(for: url) {
                    // Matched folders are never searched inside, whether or not they are offered.
                    guard hasTrackedFiles(url) == false, let identity = identity(of: url.path) else { continue }
                    let files = [marker, gitEntry(above: folder).map { $0 + "/index" }].compactMap { $0 }
                    let changed = files.compactMap { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }.max()
                    found[url.path] = BuildFolder(url: url, project: folder, bytes: allocatedSize(url.path).bytes,
                                                  lastChanged: changed ?? Date(), identity: identity)
                } else if depth < 6 && !name.hasPrefix(".") && name != "node_modules" {
                    walk(url, depth: depth + 1)
                }
            }
        }
        for root in roots where accepts(root) && !isLink(root.path)
            && !remover.parentIsLinked(root) && !remover.onMountedDrive(root) {
            walk(root.standardizedFileURL, depth: 1)
        }
        return found.values.sorted { $0.bytes > $1.bytes }
    }
}
