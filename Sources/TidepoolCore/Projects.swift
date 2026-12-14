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
/// An environment can only be made again when the project records what was in it.
private let python = ["pyproject.toml", "requirements.txt", "requirements-dev.txt", "Pipfile.lock", "poetry.lock", "uv.lock"]
/// `build` is also an ordinary name for source folders, so Gradle's or Flutter's output must be seen inside.
private let buildOutput = ["intermediates", "classes", "tmp", ".last_build_id", "flutter_assets"]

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
    ".venv": python, "venv": python,
]

/// The file that shows `url` is a build folder, or nil when nothing does.
func marker(for url: URL) -> String? {
    let name = url.lastPathComponent
    guard let names = markers[name] else { return nil }
    if (name == "venv" || name == ".venv") && !isRegularFile(url.appendingPathComponent("pyvenv.cfg").path) { return nil }
    if name == "build" && !buildOutput.contains(where: { exists(url.appendingPathComponent($0).path) }) { return nil }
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

/// True when a Git checkout sits anywhere inside `folder`: it may hold work that is nowhere else.
func holdsRepository(_ folder: URL) -> Bool {
    // fts rather than FileManager: these trees hold hundreds of thousands of files.
    let cPath = strdup(folder.path)
    defer { free(cPath) }
    var argv: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
    guard let stream = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR | FTS_NOSTAT, nil) else { return true }
    defer { fts_close(stream) }
    // SwiftPM keeps its own downloaded checkouts here.
    let downloads = folder.lastPathComponent == ".build"
    while let entry = fts_read(stream) {
        let kind = Int32(entry.pointee.fts_info)
        if kind == FTS_DP { continue }
        // A folder that cannot be read might hide one.
        if kind == FTS_DNR || kind == FTS_ERR || kind == FTS_NS || kind == FTS_DC { return true }
        let path = String(cString: entry.pointee.fts_path)
        if path.hasSuffix("/.git") { return true }
        if downloads && entry.pointee.fts_level == 1 && path.hasSuffix("/checkouts") { fts_set(stream, entry, FTS_SKIP) }
    }
    return false
}

private func modified(_ path: String) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
}

/// Git's own folder for a `.git` entry, which is a file in worktrees and submodules.
private func gitFolder(_ entry: String) -> String {
    guard isRegularFile(entry), let text = try? String(contentsOfFile: entry, encoding: .utf8), text.hasPrefix("gitdir: ") else { return entry }
    let path = String(text.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)
    return path.hasPrefix("/") ? path : ((entry as NSString).deletingLastPathComponent as NSString).appendingPathComponent(path)
}

/// When the project was last worked on: its own files and Git's index, not only the build folder.
private func lastWorked(_ project: URL, folder: URL) -> Date {
    var newest = modified(folder.path) ?? .distantPast
    if let entry = gitEntry(above: project), let date = modified(gitFolder(entry) + "/index") { newest = max(newest, date) }
    if let inside = FileManager.default.enumerator(at: project, includingPropertiesForKeys: [.contentModificationDateKey]) {
        var seen = 0
        for case let url as URL in inside {
            if markers[url.lastPathComponent] != nil || url.lastPathComponent == ".git" { inside.skipDescendants(); continue }
            seen += 1
            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate { newest = max(newest, date) }
            if seen >= 3000 { break }
        }
    }
    return newest
}

/// The outermost folder a tool for this project may be running from: its repository, or a
/// workspace above it.
func workspace(of project: URL, home: URL) -> URL {
    var top = project
    var current = project
    while current.path.count > home.path.count {
        if [".git", "package.json", "Cargo.toml", "pom.xml", "settings.gradle", "settings.gradle.kts"]
            .contains(where: { exists(current.appendingPathComponent($0).path) }) { top = current }
        current = current.deletingLastPathComponent()
    }
    return top
}

/// Whether Git tracks anything inside `folder`. Nil when it cannot be told.
/// Without developer tools, `/usr/bin/git` only opens Apple's install dialog.
private let gitAvailable = output("/usr/bin/xcode-select", ["-p"])?.status == 0

public func hasTrackedFiles(_ folder: URL) -> Bool? {
    // A folder that is a repository of its own holds somebody's work.
    if exists(folder.appendingPathComponent(".git").path) { return true }
    if gitEntry(above: folder) == nil { return false }
    guard gitAvailable else { return nil }
    // fsmonitor is off so that a repository's settings cannot make this run a program.
    guard let result = output("/usr/bin/git", ["-c", "core.fsmonitor=false", "-C", folder.path, "ls-files", "--", "."]),
          result.status == 0 else { return nil }
    return !result.text.isEmpty
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var folders: [BuildFolder] = []
    func add(_ folder: BuildFolder) { lock.withLock { folders.append(folder) } }
    var all: [BuildFolder] { lock.withLock { folders } }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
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
        let remover = Remover(home: home)
        var candidates: [String: (url: URL, project: URL, marker: String)] = [:]
        func walk(_ folder: URL, depth: Int) {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in names {
                if Task.isCancelled { return }
                let url = folder.appendingPathComponent(name, isDirectory: true)
                var isFolder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
                      !isLink(url.path), !isMountPoint(url.path) else { continue }
                // Matched folders are never searched inside, whether or not they are offered.
                if let marker = marker(for: url) {
                    candidates[url.path] = (url, folder, marker)
                } else if depth < 6 && !name.hasPrefix(".") && name != "node_modules" {
                    walk(url, depth: depth + 1)
                }
            }
        }
        for root in roots where accepts(root) && !isLink(root.path)
            && !remover.parentIsLinked(root) && !remover.onMountedDrive(root) {
            walk(root.standardizedFileURL, depth: 1)
        }

        // Checking and measuring is the slow part, so several folders are done at once.
        @Sendable func inspect(_ url: URL, _ project: URL, _ marker: String) -> BuildFolder? {
            guard hasTrackedFiles(url) == false, !holdsRepository(url), let identity = identity(of: url.path) else { return nil }
            let changed = max(lastWorked(project, folder: url), modified(marker) ?? .distantPast)
            return BuildFolder(url: url, project: project, bytes: allocatedSize(url.path).bytes,
                               lastChanged: changed, identity: identity)
        }
        // A queue of its own: this work blocks, and must not fill Swift's shared threads.
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = max(2, ProcessInfo.processInfo.activeProcessorCount - 2)
        queue.qualityOfService = .userInitiated
        let found = Collected()
        let stopped = Flag()
        for next in candidates.values {
            queue.addOperation { if !stopped.isSet, let folder = inspect(next.url, next.project, next.marker) { found.add(folder) } }
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in queue.addBarrierBlock { done.resume() } }
        } onCancel: {
            // Folders not started yet are passed over.
            stopped.set()
        }
        return found.all.sorted { $0.bytes > $1.bytes }
    }
}
