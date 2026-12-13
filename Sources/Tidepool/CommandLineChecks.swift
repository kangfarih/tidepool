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
        case "--tree" where args.count == 2:
            guard let top = try? await DiskTree().scan(URL(fileURLWithPath: args[1]).standardizedFileURL) else { return true }
            print("total \(top.bytes / 1024) KB")
            for node in top.children.prefix(20) { print("\(node.bytes / 1024) KB\t\(node.name)\(node.unreadable ? "  (needs access)" : "")") }
        case "--check-trash" where args.count == 2:
            print(Remover(home: userHome).checkUserChoice(URL(fileURLWithPath: args[1])) ?? "allowed")
        case "--apps":
            let inventory = AppInventory(home: userHome)
            for app in await inventory.apps() {
                let left = inventory.leftovers(for: app)
                print("\(app.bytes / 1024) KB\t\(app.name)\t\(app.bundleID)\tleftovers=\(left.count)\t\(left.map(\.lastPathComponent).joined(separator: " | "))")
            }
        default:
            // An unknown flag must not open the window.
            guard let flag = args.first, flag.hasPrefix("--") else { return false }
            print("unknown or incomplete option: \(flag)")
        }
        return true
    }
}
