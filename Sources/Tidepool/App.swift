import SwiftUI
import TidepoolCore

@main enum Main {
    // Must not be async: an async main holds the main actor, so no UI task would ever run.
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first?.hasPrefix("--") == true {
            Task.detached {
                _ = await CommandLineChecks.run(args)
                exit(0)
            }
            dispatchMain()
        }
        TidepoolApp.main()
    }
}

struct TidepoolApp: App {
    @StateObject private var updates = Updates()

    init() {
        // Needed when started as a bare binary rather than from the .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }
    var body: some Scene {
        WindowGroup("Tidepool") {
            RootView()
                .frame(minWidth: 800, minHeight: 520)
                .preferredColorScheme(.dark)
                .tint(Theme.coral)
                .fontDesign(.rounded)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.check() }.disabled(!updates.available)
            }
        }
        Settings { UpdateSettings(updates: updates) }
    }
}

struct RootView: View {
    enum Screen: String, CaseIterable, Identifiable {
        case clean = "Clean", explore = "Explore", apps = "Apps", status = "Status"
        var id: Self { self }
        var symbol: String {
            switch self {
            case .clean: "water.waves"
            case .explore: "folder"
            case .apps: "square.grid.2x2"
            case .status: "waveform.path.ecg"
            }
        }
    }
    @State private var screen = Screen.clean
    // Owned here so that results survive switching screens.
    @StateObject private var clean = CleanModel()
    @StateObject private var explore = ExploreModel()
    @StateObject private var apps = AppsModel()

    var body: some View {
        VStack(spacing: 12) {
            TabBar(selection: $screen).padding(.top, 8)
            SwiftUI.Group {
                switch screen {
                case .clean: CleanView(model: clean)
                case .explore: ExploreView(model: explore)
                case .apps: AppsView(model: apps)
                case .status: StatusView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.foam)
        .background(Theme.deep)
    }
}
