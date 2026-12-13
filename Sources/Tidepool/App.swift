import SwiftUI
import TidepoolCore

@main enum Main {
    static func main() async {
        if await CommandLineChecks.run(Array(CommandLine.arguments.dropFirst())) { return }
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
            case .explore: Text("Not built yet")
            case .apps: Text("Not built yet")
            case .status: Text("Not built yet")
            }
        }
    }
}
