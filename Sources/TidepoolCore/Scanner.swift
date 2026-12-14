import AppKit

public struct Finding: Identifiable, Sendable {
    public let item: CatalogItem
    public let paths: [URL]
    public let bytes: Int64
    public let sizes: [URL: Int64]
    public let blockedBy: String?
    public let needsAccess: Bool
    public let identities: [URL: FileIdentity]
    public let linked: Bool
    public var id: String { item.id }

    /// The same row limited to the files the user ticked.
    public func only(_ picked: Set<URL>) -> Finding {
        let kept = paths.filter { picked.contains($0) }
        return Finding(item: item, paths: kept, bytes: kept.reduce(0) { $0 + (sizes[$1] ?? 0) },
                       sizes: sizes, blockedBy: blockedBy, needsAccess: needsAccess,
                       identities: identities, linked: linked)
    }
}

public func processCommands() -> [String] {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/ps")
    process.arguments = ["-axo", "command="]
    process.standardOutput = pipe
    guard (try? process.run()) != nil else { return [] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
}

/// Name of the running app or tool that owns this cache, if any.
public func runningBlocker(_ rule: RunGuard, commands: [String]) -> String? {
    for app in NSWorkspace.shared.runningApplications {
        if let id = app.bundleIdentifier, id != "com.jetbrains.toolbox", rule.bundleIDPrefixes.contains(where: { id.hasPrefix($0) }) {
            return app.localizedName ?? id
        }
    }
    for command in commands {
        let tokens = command.split(separator: " ").map(String.init)
        let names = tokens.filter { !$0.hasPrefix("-") }.prefix(6).map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        for marker in rule.processMarkers {
            if names.contains(marker) { return marker }
            if marker == "GradleDaemon", tokens.contains(where: { $0.hasSuffix(".GradleDaemon") || $0.hasSuffix(".GradleWrapperMain") }) { return "Gradle" }
            if marker == "ms-playwright", command.contains("/ms-playwright/") { return "Playwright browser" }
        }
    }
    return nil
}

let installerExtensions: Set<String> = ["dmg", "pkg", "xip", "iso"]

public struct Scanner: Sendable {
    let home: URL
    public init(home: URL) { self.home = home }

    public func scan() async -> [Finding] {
        let commands = processCommands()
        let open = openFiles() ?? [:]
        return await withTaskGroup(of: (Int, Finding?).self) { group in
            for (index, item) in Catalog.items.enumerated() {
                group.addTask { (index, self.find(item, commands: commands, open: open)) }
            }
            var results: [(Int, Finding)] = []
            for await (index, finding) in group { if let finding { results.append((index, finding)) } }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    func find(_ item: CatalogItem, commands: [String], open: [String: String]) -> Finding? {
        let roots = item.relativePaths.map { home.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        if roots.isEmpty { return nil }
        var paths: [URL] = []
        var bytes: Int64 = 0
        var sizes: [URL: Int64] = [:]
        var denied = false
        var linked = false
        let links = LinkRegistry()
        for root in roots {
            if item.kind == .report {
                let size = allocatedSize(root.path, links: links)
                paths.append(root); bytes += size.bytes; denied = denied || size.unreadable
                continue
            }
            // A linked cache folder or a mounted drive is left alone: it is not this Mac's cache.
            let remover = Remover(home: home)
            if isLink(root.path) || remover.parentIsLinked(root) || remover.onMountedDrive(root) { linked = true; continue }
            let children: [URL]
            do { children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) }
            catch { denied = true; continue }
            var candidates = children
            if !item.subfolders.isEmpty {
                candidates = children.filter { !isLink($0.path) }.flatMap { child in
                    item.subfolders.map { child.appendingPathComponent($0) }
                        .filter { FileManager.default.fileExists(atPath: $0.path) }
                }
            }
            if item.kind == .installers {
                candidates += children.filter { !isLink($0.path) && $0.hasDirectoryPath && !installerExtensions.contains($0.pathExtension.lowercased()) }
                    .flatMap { folder -> [URL] in
                        do { return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) }
                        catch { denied = true; return [] }
                    }
                candidates = candidates.filter { installerExtensions.contains($0.pathExtension.lowercased()) && isRegularFile($0.path) }
            }
            // A mounted drive is never cleaned, so it is not listed or counted.
            for url in candidates where !holdsMountPoint(url.path) {
                let size = allocatedSize(url.path, links: links)
                paths.append(url); sizes[url] = size.bytes; bytes += size.bytes; denied = denied || size.unreadable
            }
        }
        if paths.isEmpty && !denied && !linked { return nil }
        return Finding(item: item, paths: paths, bytes: bytes, sizes: sizes,
                       blockedBy: item.kind == .report ? nil : runningBlocker(item.guardRule, commands: commands) ?? userOfFiles(paths, open: open),
                       needsAccess: denied,
                       identities: Dictionary(paths.compactMap { url in identity(of: url.path).map { (url, $0) } },
                                              uniquingKeysWith: { first, _ in first }),
                       linked: linked)
    }
}
