public enum Group: String, CaseIterable, Sendable {
    case developer = "Developer", apps = "Apps", files = "Files", sizeOnly = "Shown for size only"
}

public enum Kind: Sendable { case contents, installers, trash, report }

public struct RunGuard: Sendable {
    public var bundleIDPrefixes: [String] = []
    public var processMarkers: [String] = []
}

public struct CatalogItem: Identifiable, Sendable {
    public let id, title, note: String
    public let group: Group
    public let kind: Kind
    public let relativePaths: [String]
    public let defaultOn: Bool
    public let guardRule: RunGuard
    /// When set, only these folders inside each child are cleaned, never the child itself.
    public var subfolders: [String] = []
}

public enum Catalog {
    static func item(_ id: String, _ title: String, _ paths: [String], _ note: String,
                     group: Group = .developer, kind: Kind = .contents, on: Bool = true,
                     apps: [String] = [], processes: [String] = []) -> CatalogItem {
        CatalogItem(id: id, title: title, note: note, group: group, kind: kind, relativePaths: paths,
                    defaultOn: on, guardRule: RunGuard(bundleIDPrefixes: apps, processMarkers: processes))
    }

    // Product folders also hold Local History and terminal history, which cannot be rebuilt.
    static let jetbrains: CatalogItem = {
        var row = item("jetbrains", "JetBrains indexes", ["Library/Caches/JetBrains"], "Indexes are rebuilt on next open; history is kept", apps: ["com.jetbrains"])
        row.subfolders = ["caches", "index", "compile-server", "tmp"]
        return row
    }()

    public static let items: [CatalogItem] = [
        jetbrains,
        item("gradle", "Gradle caches", [".gradle/caches", ".gradle/wrapper/dists"], "Downloaded again on next build", processes: ["GradleDaemon"]),
        item("playwright", "Playwright browsers", ["Library/Caches/ms-playwright"], "Reinstall with playwright install", on: false, processes: ["ms-playwright"]),
        item("cargo", "Cargo registry", [".cargo/registry"], "Crates are downloaded again", processes: ["cargo"]),
        item("pnpm", "pnpm store", ["Library/pnpm/store", "Library/Caches/pnpm"], "Packages are downloaded again", processes: ["pnpm"]),
        item("derived", "Xcode DerivedData", ["Library/Developer/Xcode/DerivedData"], "Rebuilt by Xcode", apps: ["com.apple.dt.Xcode"], processes: ["xcodebuild"]),
        item("brew", "Homebrew downloads", ["Library/Caches/Homebrew"], "Downloaded again when needed", processes: ["brew"]),
        item("uv", "uv cache", [".cache/uv"], "Downloaded again", processes: ["uv"]),
        item("npm", "npm cache", [".npm/_cacache"], "Downloaded again", processes: ["npm", "npm-cli"]),
        item("yarn", "Yarn cache", ["Library/Caches/Yarn"], "Downloaded again", processes: ["yarn"]),
        item("pip", "pip cache", ["Library/Caches/pip"], "Downloaded again", processes: ["pip", "pip3"]),
        item("go", "Go build cache", ["Library/Caches/go-build"], "Rebuilt by Go", processes: ["go"]),
        item("cocoapods", "CocoaPods cache", ["Library/Caches/CocoaPods"], "Downloaded again", processes: ["pod"]),
        item("swiftpm", "SwiftPM cache", ["Library/Caches/org.swift.swiftpm"], "Downloaded again", apps: ["com.apple.dt.Xcode"], processes: ["swift-build"]),
        item("flutter", "Pub cache", [".pub-cache/hosted"], "Run pub get again", processes: ["flutter", "dart"]),
        item("shipit", "VS Code update leftovers", ["Library/Caches/com.microsoft.VSCode.ShipIt"], "Old update files", group: .apps, apps: ["com.microsoft.VSCode"]),
        item("google", "Chrome and Android Studio caches", ["Library/Caches/Google"], "Rebuilt while you browse and code", group: .apps, apps: ["com.google.Chrome", "com.google.android.studio"]),
        item("opera", "Opera cache", ["Library/Caches/com.operasoftware.Opera"], "Rebuilt while you browse", group: .apps, apps: ["com.operasoftware.Opera"]),
        item("installers", "Installers", ["Downloads", "Desktop"], "dmg, pkg, xip and iso files", group: .files, kind: .installers, on: false),
        item("trash", "Trash", [".Trash"], "Deleted permanently, cannot be undone", group: .files, kind: .trash, on: false),
        item("android-sdk", "Android SDK", ["Library/Android/sdk"], "Manage in Android Studio", group: .sizeOnly, kind: .report, on: false),
        item("android-avd", "Android emulators", [".android/avd"], "Manage in Device Manager", group: .sizeOnly, kind: .report, on: false),
        item("simulators", "iOS simulators", ["Library/Developer/CoreSimulator/Devices"], "Manage in Xcode", group: .sizeOnly, kind: .report, on: false),
        item("maven", "Maven repository", [".m2/repository"], "Can hold your own builds", group: .sizeOnly, kind: .report, on: false),
    ]
}
