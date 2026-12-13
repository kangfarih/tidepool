import Foundation
import TidepoolCore

/// Read-only flags used to verify the engine without the window.
enum CommandLineChecks {
    static func run(_ args: [String]) async -> Bool {
        switch args.first {
        case "--preview":
            for f in await Scanner(home: userHome).scan() {
                print("\(f.id)\ton=\(f.item.defaultOn)\t\(f.bytes / 1024) KB\tblocked=\(f.blockedBy ?? "-")\taccess=\(f.needsAccess ? "needed" : "ok")\t\(f.item.relativePaths.joined(separator: ","))")
            }
        default:
            return false
        }
        return true
    }
}
