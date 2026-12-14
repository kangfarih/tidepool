import AppKit
import CoreServices

public struct InstalledApp: Identifiable, Sendable, Hashable {
    public let url: URL
    public let name, bundleID: String
    public let version: String?
    public var bytes: Int64
    public let lastUsed: Date?
    public let running: Bool
    public var id: String { url.path }
}

public struct AppInventory: Sendable {
    let home: URL
    public init(home: URL) { self.home = home }

    var appFolders: [URL] { [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")] }

    /// App bundles in the Applications folders, one folder deep.
    func bundles() -> [URL] {
        func list(_ url: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        }
        return appFolders.flatMap { folder in
            list(folder).flatMap { url -> [URL] in
                if url.pathExtension == "app" { return [url] }
                return isLink(url.path) ? [] : list(url).filter { $0.pathExtension == "app" }
            }
        }.filter { !isLink($0.path) }
    }

    static func info(_ url: URL) -> [String: Any] {
        NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
    }

    public static func isRunning(_ bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    /// Also true when a helper is running from inside the app.
    public static func isRunning(_ app: InstalledApp, commands: [String]) -> Bool {
        let inside = app.url.path + "/"
        // The command line also catches an interpreter running a script from the app.
        return isRunning(app.bundleID) || commands.contains { $0.contains(inside) }
            || executablePaths().contains { $0.hasPrefix(resolved(app.url.path) + "/") }
    }

    static func removable(_ bundleID: String) -> Bool {
        !bundleID.isEmpty && !bundleID.lowercased().hasPrefix("com.apple.") && bundleID != "local.tidepool"
    }

    public func apps() async -> [InstalledApp] {
        await withTaskGroup(of: InstalledApp?.self) { group in
            for url in bundles() {
                group.addTask {
                    let info = Self.info(url)
                    guard let id = info["CFBundleIdentifier"] as? String, Self.removable(id) else { return nil }
                    let item = MDItemCreate(nil, url.path as CFString)
                    let used = item.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
                    return InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id,
                                        version: info["CFBundleShortVersionString"] as? String,
                                        bytes: allocatedSize(url.path).bytes, lastUsed: used, running: Self.isRunning(id))
                }
            }
            var apps: [InstalledApp] = []
            for await app in group { if let app { apps.append(app) } }
            return apps.sorted { $0.bytes > $1.bytes }
        }
    }

    /// Only exact bundle ID names. No name matching, wildcards or shared group containers.
    public func leftovers(for app: InstalledApp) -> [URL] {
        let id = app.bundleID
        let reverseDNS = id.range(of: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9_-]+){2,}$", options: .regularExpression) != nil
        let copies = bundles().filter { Self.info($0)["CFBundleIdentifier"] as? String == id }.count
        guard reverseDNS, Self.removable(id), copies <= 1 else { return [] }
        let library = home.appendingPathComponent("Library")
        return ["Application Support/\(id)", "Caches/\(id)", "Logs/\(id)", "Preferences/\(id).plist",
                "Saved Application State/\(id).savedState", "Containers/\(id)", "HTTPStorages/\(id)",
                "WebKit/\(id)", "LaunchAgents/\(id).plist"]
            .map { library.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) && !isLink($0.path) }
    }
}
