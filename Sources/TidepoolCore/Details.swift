import CoreServices
import Foundation
import UniformTypeIdentifiers

/// Who most likely made something. Only `recorded` and `downloaded` are facts.
public enum Maker: Sendable, Equatable {
    case recorded(String)
    case downloaded(String)
    /// Worked out from the folder it sits in.
    case likely(String)
    /// Like `likely`, when the folder is named by an app's bundle id.
    case likelyBundle(String)
    case unknown
}

/// What can be told about one file or folder. Read only when asked for.
public struct FileDetails: Sendable {
    public var whatItIs = ""
    public var howToFree: String?
    /// A warning about removing it, for things that are not simply freed.
    public var note: String?
    public var madeBy = Maker.unknown
    public var created: Date?
    public var changed: Date?
    public var inUse: String?
    public var files: Int?
    public var folders: Int?
    /// The folder held more than was looked at.
    public var countStopped = false
    /// Some of the folder could not be read.
    public var countIncomplete = false
    public var gitProject: String?
    public var gitChanged: Date?
    public var modelName: String?
    public var modelMaker: String?
    public var downloadedFrom: String?
    public var lastOpened: Date?
}

public func fileDetails(_ url: URL, isDirectory: Bool, home: URL) -> FileDetails {
    var out = FileDetails()
    let item = MDItemCreate(nil, url.path as CFString)
    func recorded(_ name: CFString) -> Any? { item.flatMap { MDItemCopyAttribute($0, name) } }

    let kind = isDirectory && url.pathExtension.isEmpty ? "Folder"
        : UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? (isDirectory ? "Folder" : "File")
    if let found = label(for: url, isDirectory: isDirectory, home: home) {
        // Labels read "what it is · what to do about it".
        let parts = found.text.components(separatedBy: " · ")
        out.whatItIs = parts[0].prefix(1).uppercased() + parts[0].dropFirst()
        if parts.count > 1 {
            let rest = parts[1].prefix(1).uppercased() + parts[1].dropFirst()
            if found.kind == .keep { out.note = rest } else { out.howToFree = rest }
        }
    } else {
        out.whatItIs = kind
    }

    let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .quarantinePropertiesKey])
    out.created = values?.creationDate
    out.changed = values?.contentModificationDate
    out.lastOpened = recorded(kMDItemLastUsedDate) as? Date
    // Only the site: a full address can carry a sign-in token.
    out.downloadedFrom = (recorded(kMDItemWhereFroms) as? [String])?.lazy.compactMap { URL(string: $0)?.host }.first

    let author = recorded(kMDItemCreator) as? String ?? (recorded(kMDItemAuthors) as? [String])?.first
    let agent = values?.quarantineProperties?[kLSQuarantineAgentNameKey as String] as? String
    if let author, !author.isEmpty { out.madeBy = .recorded(author) }
    else if let agent, !agent.isEmpty { out.madeBy = .downloaded(agent) }
    else { out.madeBy = maker(fromLocation: url, home: home) }

    out.inUse = useWarning(url)
    if let project = gitProject(holding: url, isDirectory: isDirectory, home: home) {
        out.gitProject = project.lastPathComponent
        let git = project.appendingPathComponent(".git")
        out.gitChanged = ["index", "HEAD"].lazy.compactMap {
            try? git.appendingPathComponent($0).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.first
    }
    if url.pathExtension.lowercased() == "gguf" { (out.modelName, out.modelMaker) = ggufInfo(url) }

    return out
}

/// What is inside a folder. Separate from the rest, because it can take long.
public func addContents(_ details: FileDetails, of url: URL, countLimit: Int = 200_000) -> FileDetails {
    var out = details
    var files = 0, folders = 0, failed = false
    let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                                              errorHandler: { _, _ in failed = true; return true })
    while let next = walk?.nextObject() as? URL {
        if Task.isCancelled || files + folders >= countLimit { out.countStopped = true; break }
        let info = try? next.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
        if info?.isDirectory == true { folders += 1 } else { files += 1 }
        if let date = info?.contentModificationDate, date > (out.changed ?? .distantPast) { out.changed = date }
    }
    out.files = files
    out.folders = folders
    out.countIncomplete = failed || walk == nil
    return out
}

/// The usual owner of a place. A guess, and always shown as one.
public func maker(fromLocation url: URL, home: URL) -> Maker {
    var path = url.path
    if path.hasPrefix("/System/Volumes/Data/") { path.removeFirst("/System/Volumes/Data".count) }
    guard path.hasPrefix(home.path + "/") else { return .unknown }
    let parts = path.dropFirst(home.path.count + 1).split(separator: "/").map(String.init)
    let tools = [".android": "Android Studio", ".lmstudio": "LM Studio", ".ollama": "Ollama", ".claude": "Claude Code",
                 ".vscode": "Visual Studio Code", ".cursor": "Cursor", ".gradle": "Gradle", ".npm": "npm",
                 ".cargo": "Cargo", ".rustup": "rustup", ".nvm": "nvm", ".docker": "Docker", ".orbstack": "OrbStack"]
    if let first = parts.first, let name = tools[first] { return .likely(name) }
    if parts.contains("node_modules") { return .likely("a package manager such as npm") }
    guard parts.count > 2, parts[0] == "Library" else { return .unknown }
    switch parts[1] {
    case "Android": return .likely("Android Studio")
    case "Containers": return .likelyBundle(parts[2])
    case "Group Containers":
        if parts[2].hasSuffix(".dev.orbstack") { return .likely("OrbStack") }
        return .unknown
    case "Application Support", "Caches", "Logs":
        // A reverse domain name is a bundle id.
        return parts[2].split(separator: ".").count >= 3 ? .likelyBundle(parts[2]) : .likely(parts[2])
    default: return .unknown
    }
}

/// The nearest folder at or above the item that holds a Git repository, inside the home folder.
func gitProject(holding url: URL, isDirectory: Bool, home: URL) -> URL? {
    var path = url.path
    if path.hasPrefix("/System/Volumes/Data/") { path.removeFirst("/System/Volumes/Data".count) }
    var folder = URL(fileURLWithPath: path)
    if !isDirectory { folder.deleteLastPathComponent() }
    while folder.path.hasPrefix(home.path + "/") {
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) { return folder }
        folder.deleteLastPathComponent()
    }
    return nil
}

/// Name and maker from a model file's header. The file is untrusted: every length is checked.
func ggufInfo(_ url: URL) -> (name: String?, maker: String?) {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return (nil, nil) }
    defer { try? handle.close() }
    let data = [UInt8]((try? handle.read(upToCount: 1 << 20)) ?? Data())
    var at = 0
    func number(_ size: Int) -> UInt64? {
        guard data.count - at >= size else { return nil }
        let value = (0..<size).reduce(UInt64(0)) { $0 | UInt64(data[at + $1]) << (8 * $1) }
        at += size
        return value
    }
    func take(_ length: UInt64) -> ArraySlice<UInt8>? {
        guard length <= UInt64(data.count - at) else { return nil }
        defer { at += Int(length) }
        return data[at..<at + Int(length)]
    }
    // Shown on screen, so nothing that could add lines or reorder text.
    func text() -> String? {
        number(8).flatMap(take).map { bytes in
            let plain = String(decoding: bytes.prefix(200), as: UTF8.self).unicodeScalars.map {
                [.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) ? " " : Character($0)
            }
            return String(plain).split(separator: " ").joined(separator: " ")
        }
    }
    let sizes: [UInt64: UInt64] = [0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8]
    func skip(_ type: UInt64) -> Bool {
        if type == 8 { return number(8).flatMap(take) != nil }
        if let size = sizes[type] { return take(size) != nil }
        guard type == 9, let inner = number(4), inner != 9, let count = number(8) else { return false }
        if let size = sizes[inner] { return count <= UInt64(data.count) && take(count * size) != nil }
        for _ in 0..<min(count, UInt64(data.count)) where !skip(inner) { return false }
        return count <= UInt64(data.count)
    }
    guard take(4).map(Array.init) == Array("GGUF".utf8), number(4) != nil, number(8) != nil, let pairs = number(8) else { return (nil, nil) }
    var name: String?, author: String?, organization: String?
    for _ in 0..<min(pairs, 10_000) {
        guard let key = text(), let type = number(4) else { break }
        if type == 8, ["general.name", "general.author", "general.organization"].contains(key) {
            guard let value = text() else { break }
            if key == "general.name" { name = value } else if key == "general.author" { author = value } else { organization = value }
        } else if !skip(type) { break }
        if name != nil && author != nil { break }
    }
    return (name, author ?? organization)
}
