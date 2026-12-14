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
    @State private var screen = RootView.Screen.clean

    init() {
        // Needed when started as a bare binary rather than from the .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }
    var body: some Scene {
        WindowGroup("Tidepool") {
            RootView(screen: $screen, updates: updates)
                .frame(minWidth: 800, minHeight: 520)
                .preferredColorScheme(.dark)
                .tint(Theme.coral)
                .fontDesign(.rounded)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { screen = .settings }.keyboardShortcut(",")
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.check() }.disabled(!updates.available)
            }
        }
    }
}

struct RootView: View {
    enum Screen: String, CaseIterable, Identifiable {
        case clean = "Clean", explore = "Explore", apps = "Apps", status = "Status", trash = "Trash", settings = "Settings"
        var id: Self { self }
        var symbol: String {
            switch self {
            case .clean: "water.waves"
            case .explore: "folder"
            case .apps: "square.grid.2x2"
            case .status: "waveform.path.ecg"
            case .settings: "gearshape"
            case .trash: "trash"
            }
        }
    }
    @Binding var screen: Screen
    let updates: Updates
    @AppStorage("setupSeen") private var setupSeen = false
    @State private var showingSetup = false
    // Owned here so that results survive switching screens.
    @StateObject private var clean = CleanModel()
    @StateObject private var explore = ExploreModel()
    @StateObject private var apps = AppsModel()
    @StateObject private var trash = TrashModel()

    var body: some View {
        VStack(spacing: 12) {
            TabBar(selection: $screen).padding(.top, 8)
            SwiftUI.Group {
                switch screen {
                case .clean: CleanView(model: clean)
                case .explore: ExploreView(model: explore)
                case .apps: AppsView(model: apps)
                case .status: StatusView()
                case .trash: TrashView(model: trash)
                case .settings: SettingsView(updates: updates, showSetup: { showingSetup = true }, forgetScan: explore.forgetSaved)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.foam)
        .background(Theme.deep)
        .onAppear { if !setupSeen { showingSetup = true } }
        .sheet(isPresented: $showingSetup, onDismiss: { setupSeen = true }) {
            SetupView(clean: clean, updates: updates)
        }
    }
}
