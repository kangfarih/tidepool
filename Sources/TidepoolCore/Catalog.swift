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
        // The rows from here to "shipit", and the app and log rows marked below, use locations
        // adapted from Mole (lib/clean/dev.sh), GPL-3.0, https://github.com/tw93/mole
        item("corepack", "Corepack cache", [".cache/node/corepack"], "Package managers are downloaded again", processes: ["corepack"]),
        item("node-gyp", "node-gyp cache", [".cache/node-gyp", ".node-gyp", "Library/Caches/node-gyp"], "Headers are downloaded again", processes: ["node-gyp"]),
        item("electron", "Electron downloads", [".cache/electron", "Library/Caches/electron"], "Downloaded again", processes: ["electron-builder"]),
        item("webtools", "Web build caches", [".turbo/cache", ".vite/cache", ".cache/vite", ".cache/webpack", ".parcel-cache", ".cache/eslint", ".cache/prettier"], "Turbo, Vite, webpack, Parcel, ESLint and Prettier rebuild them", processes: ["turbo", "vite", "webpack", "parcel", "eslint", "prettier"]),
        item("pytools", "Python tool caches", [".cache/ruff", ".cache/mypy", ".pytest_cache", ".cache/pre-commit"], "Rebuilt on the next run", processes: ["ruff", "mypy", "pytest", "pre-commit"]),
        item("poetry", "Poetry cache", ["Library/Caches/pypoetry/artifacts", "Library/Caches/pypoetry/cache"], "Downloaded again; environments are kept", processes: ["poetry"]),
        item("pyenv", "pyenv downloads", [".pyenv/cache"], "Downloaded again", processes: ["pyenv"]),
        item("ruby", "Ruby caches", [".gem/specs", ".bundle/cache", ".rbenv/cache"], "Downloaded again", processes: ["gem", "bundle", "rbenv"]),
        item("composer", "Composer cache", [".composer/cache", "Library/Caches/composer"], "Downloaded again", processes: ["composer"]),
        item("buildx", "Docker build cache", [".docker/buildx/cache"], "Layers are built again", processes: ["buildx"]),
        item("kube", "Kubernetes cache", [".kube/cache"], "Fetched again from the cluster", processes: ["kubectl"]),
        item("bazel", "Bazel cache", [".cache/bazel"], "Rebuilt by Bazel", processes: ["bazel"]),
        item("terraform", "Terraform cache", [".cache/terraform"], "Providers are downloaded again", processes: ["terraform"]),
        item("zig", "Zig cache", [".cache/zig"], "Rebuilt by Zig", processes: ["zig"]),
        item("prisma", "Prisma engines", [".cache/prisma"], "Downloaded again", processes: ["prisma"]),
        item("android-cache", "Android build cache", [".android/build-cache", ".android/cache"], "Rebuilt by the Android tools", apps: ["com.google.android.studio"], processes: ["GradleDaemon"]),
        item("expo", "Expo caches", [".expo/expo-go", ".expo/android-apk-cache", ".expo/ios-simulator-app-cache", ".expo/native-modules-cache", ".expo/schema-cache", ".expo/template-cache", ".expo/versions-cache"], "Downloaded again", processes: ["expo"]),
        item("shipit", "VS Code update leftovers", ["Library/Caches/com.microsoft.VSCode.ShipIt"], "Old update files", group: .apps, apps: ["com.microsoft.VSCode"]),
        item("google", "Chrome and Android Studio caches", ["Library/Caches/Google"], "Rebuilt while you browse and code", group: .apps, apps: ["com.google.Chrome", "com.google.android.studio"]),
        item("opera", "Opera cache", ["Library/Caches/com.operasoftware.Opera"], "Rebuilt while you browse", group: .apps, apps: ["com.operasoftware.Opera"]),
        item("postman", "Postman cache", ["Library/Caches/com.postmanlabs.mac"], "Rebuilt by Postman", group: .apps, apps: ["com.postmanlabs.mac"]),
        item("insomnia", "Insomnia cache", ["Library/Caches/com.konghq.insomnia"], "Rebuilt by Insomnia", group: .apps, apps: ["com.insomnia.app", "com.konghq.insomnia"]),
        item("tableplus", "TablePlus cache", ["Library/Caches/com.tinyapp.TablePlus"], "Rebuilt by TablePlus", group: .apps, apps: ["com.tinyapp.TablePlus"]),
        item("ghdesktop", "GitHub Desktop cache", ["Library/Caches/com.github.GitHubDesktop"], "Rebuilt by GitHub Desktop", group: .apps, apps: ["com.github.GitHubClient"]),
        item("compass", "MongoDB Compass cache", ["Library/Caches/com.mongodb.compass"], "Rebuilt by Compass", group: .apps, apps: ["com.mongodb.compass"]),
        // Logs are not rebuilt, so they start unticked. From Mole, as above.
        item("jetbrains-logs", "JetBrains logs", ["Library/Logs/JetBrains"], "Old IDE logs; gone for good once emptied", on: false, apps: ["com.jetbrains", "com.google.android.studio"]),
        item("cloud-logs", "Cloud CLI logs", [".config/gcloud/logs", ".azure/logs"], "Google Cloud and Azure command logs", on: false, processes: ["gcloud", "az"]),
        item("installers", "Installers", ["Downloads", "Desktop"], "dmg, pkg, xip and iso files", group: .files, kind: .installers, on: false),
        item("trash", "Trash", [".Trash"], "Deleted permanently, cannot be undone", group: .files, kind: .trash, on: false),
        item("android-sdk", "Android SDK", ["Library/Android/sdk"], "Manage in Android Studio", group: .sizeOnly, kind: .report, on: false),
        item("android-avd", "Android emulators", [".android/avd"], "Manage in Device Manager", group: .sizeOnly, kind: .report, on: false),
        item("simulators", "iOS simulators", ["Library/Developer/CoreSimulator/Devices"], "Manage in Xcode", group: .sizeOnly, kind: .report, on: false),
        item("maven", "Maven repository", [".m2/repository"], "Can hold your own builds", group: .sizeOnly, kind: .report, on: false),
    ]
}
