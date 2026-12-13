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
        case "--check-path" where args.count == 3:
            guard let item = Catalog.items.first(where: { $0.id == args[1] }) else { print("unknown id"); return true }
            print(Remover(home: userHome).check(URL(fileURLWithPath: args[2]), for: item) ?? "allowed")
        default:
            // An unknown flag must not open the window.
            guard let flag = args.first, flag.hasPrefix("--") else { return false }
            print("unknown or incomplete option: \(flag)")
        }
        return true
    }
}
