import Foundation

public struct ItemLabel: Sendable, Equatable {
    public enum Kind: Sendable {
        /// Comes back by itself.
        case rebuilds
        /// May hold something that cannot be got again.
        case keep
        /// Remove it from inside the app that owns it.
        case manage
    }
    public let text: String
    public let kind: Kind
}

/// What an item in Explore is, when Tidepool recognises it. Nil means it does not know,
/// which is never a sign that the item is safe to remove.
public func label(for url: URL, isDirectory: Bool, home: URL) -> ItemLabel? {
    var path = url.standardizedFileURL.path
    if path.hasPrefix("/System/Volumes/Data/") { path.removeFirst("/System/Volumes/Data".count) }
    let base = home.standardizedFileURL.path + "/"
    guard path.hasPrefix(base) else { return nil }
    let relative = String(path.dropFirst(base.count))
    let type = url.pathExtension.lowercased()
    func inside(_ folder: String) -> Bool { relative == folder || relative.hasPrefix(folder + "/") }

    if inside("Library/Containers/com.docker.docker") && type == "raw" {
        return ItemLabel(text: "Docker disk · clean from inside Docker", kind: .manage)
    }
    if relative.hasPrefix("Library/Group Containers/") && relative.contains("dev.orbstack") {
        return ItemLabel(text: "OrbStack data · clean from inside OrbStack", kind: .manage)
    }
    if inside("Library/Android/sdk/system-images") {
        return ItemLabel(text: "Android system image · remove in SDK Manager", kind: .manage)
    }
    if inside(".android/avd") {
        return ItemLabel(text: "Android emulator · remove in Device Manager", kind: .manage)
    }
    if inside("Library/Application Support/Claude/vm_bundles") {
        return ItemLabel(text: "Claude's virtual machine · keep", kind: .keep)
    }
    for item in Catalog.items where item.kind == .contents {
        for root in item.relativePaths where inside(root) {
            // Some rows clean only named folders two levels down.
            if !item.subfolders.isEmpty {
                let parts = relative.dropFirst(root.count).split(separator: "/")
                guard parts.count >= 2, item.subfolders.contains(String(parts[1])) else { continue }
            }
            if item.note.contains("gone for good") { return ItemLabel(text: "old logs · do not come back", kind: .keep) }
            return ItemLabel(text: "cache · Clean can remove it", kind: .rebuilds)
        }
    }
    if isDirectory && marker(for: url) != nil { return ItemLabel(text: "build folder · may hold your own files", kind: .keep) }
    if isDirectory {
        return type == "photoslibrary" ? ItemLabel(text: "photo library · keep", kind: .keep) : nil
    }
    if ["gguf", "safetensors"].contains(type) { return ItemLabel(text: "AI model · keep if you use it", kind: .keep) }
    if ["db", "sqlite", "sqlite3"].contains(type) { return ItemLabel(text: "database · may hold your data", kind: .keep) }
    return nil
}
