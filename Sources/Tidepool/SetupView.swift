import SwiftUI
import TidepoolCore

/// One optional checklist, shown on first launch and reachable again from Settings.
struct SetupView: View {
    @ObservedObject var clean: CleanModel
    @ObservedObject var updates: Updates
    @Environment(\.dismiss) private var dismiss
    @State private var diskAccess = SetupView.canReadTrash()

    /// The Trash is one of the places macOS hides without Full Disk Access.
    private static func canReadTrash() -> Bool {
        let trash = userHome.appendingPathComponent(".Trash").path
        return !FileManager.default.fileExists(atPath: trash)
            || (try? FileManager.default.contentsOfDirectory(atPath: trash)) != nil
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Set up Tidepool").font(.system(size: 22, weight: .semibold, design: .rounded))
            Text("All optional. You can do this later.").foregroundStyle(Theme.mist)
            VStack(spacing: 10) {
                row("Full Disk Access", "To see the Trash and some caches. Reopen Tidepool after turning it on.",
                    done: diskAccess, action: "Open Settings") {
                    NSWorkspace.shared.open(fullDiskAccessSettings)
                }
                row("Code folder", "To find old node_modules and build folders",
                    done: !clean.projectFolders.isEmpty, action: "Choose Folder") { clean.chooseProjectFolder() }
                if updates.available {
                    row("Automatic update checks", "To hear about new versions",
                        done: updates.automaticChecks, action: "Turn On") { updates.automaticChecks = true }
                }
            }
            HStack {
                Button("Set Up Later") { dismiss() }.buttonStyle(.tideQuiet).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.tideLarge).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .foregroundStyle(Theme.foam)
        .background(Theme.deep)
        // Coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            diskAccess = Self.canReadTrash()
        }
    }

    private func row(_ title: String, _ detail: String, done: Bool, action: String,
                     run: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Theme.coral : Theme.mist)
                .accessibilityLabel(done ? "Done" : "Not set up")
            VStack(alignment: .leading) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(Theme.mist)
            }
            Spacer()
            if !done { Button(action, action: run).buttonStyle(.tideQuiet) }
        }
        .padding(12)
        .card()
    }
}

let fullDiskAccessSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
