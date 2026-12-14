import SwiftUI
import TidepoolCore

private let repository = "https://github.com/kangfarih/tidepool"

struct SettingsView: View {
    @ObservedObject var updates: Updates
    let showSetup: () -> Void
    let forgetScan: () -> Void
    // The same key as the box in Clean's review.
    @AppStorage("permanentDelete") private var permanent = false

    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }
    private var log: URL { userHome.appendingPathComponent("Library/Logs/Tidepool/removals.log") }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                section("Updates") {
                    if updates.available {
                        Toggle("Check for updates automatically", isOn: Binding(get: { updates.automaticChecks }, set: { updates.automaticChecks = $0 }))
                        Toggle("Install updates automatically", isOn: Binding(get: { updates.automaticInstall }, set: { updates.automaticInstall = $0 }))
                            .disabled(!updates.automaticChecks)
                        HStack {
                            Text(updates.lastCheck.map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not checked yet")
                                .foregroundStyle(Theme.mist)
                            Spacer()
                            Button("Check Now") { updates.check() }.buttonStyle(.tideQuiet)
                        }
                    } else {
                        Text("This build cannot update itself.").foregroundStyle(Theme.mist)
                    }
                }
                section("Cleaning") {
                    Toggle("Delete caches permanently", isOn: $permanent)
                    Text("Off moves them to the Trash. Installers always go to the Trash.").font(.caption).foregroundStyle(Theme.mist)
                }
                section("Explore") {
                    Button("Forget Saved Scan", action: forgetScan).buttonStyle(.tideQuiet)
                    Text("Explore keeps your last scan, with file names, on this Mac.").font(.caption).foregroundStyle(Theme.mist)
                }
                section("Setup") {
                    Button("Setup Checklist…", action: showSetup).buttonStyle(.tideQuiet)
                }
                section("About") {
                    HStack(spacing: 12) {
                        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 48, height: 48)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text("Tidepool").font(.title3)
                            Text("Version \(info["CFBundleShortVersionString"] as? String ?? "—") (\(info["CFBundleVersion"] as? String ?? "—"))")
                                .foregroundStyle(Theme.mist)
                        }
                    }
                    Link("Source code on GitHub", destination: URL(string: repository)!)
                    Link("What Tidepool removes", destination: URL(string: repository + "/blob/main/docs/safety.md")!)
                    Link("GPL-3.0 license", destination: URL(string: repository + "/blob/main/LICENSE")!)
                    Link("Updates use Sparkle", destination: URL(string: "https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE")!)
                    // There is no log until something has been removed or refused.
                    Button("Show Removal Log") { NSWorkspace.shared.activateFileViewerSelecting([log]) }
                        .buttonStyle(.tideQuiet)
                        .disabled(!FileManager.default.fileExists(atPath: log.path))
                }
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card()
    }
}
