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
    init() {
        // Needed when started as a bare binary rather than from the .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }
    var body: some Scene {
        WindowGroup("Tidepool") { RootView().frame(minWidth: 800, minHeight: 520) }
    }
}

struct RootView: View {
    enum Screen: String, CaseIterable, Identifiable { case clean = "Clean", explore = "Explore", apps = "Apps", status = "Status"; var id: Self { self } }
    @State private var screen: Screen? = .clean

    var body: some View {
        NavigationSplitView {
            List(Screen.allCases, selection: $screen) { Text($0.rawValue) }
                .navigationSplitViewColumnWidth(150)
        } detail: {
            switch screen ?? .clean {
            case .clean: CleanView()
            case .explore: ExploreView()
            case .apps: AppsView()
            case .status: StatusView()
            }
        }
    }
}
