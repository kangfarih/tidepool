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
            print(useWarning(URL(fileURLWithPath: args[1])) ?? "none of your apps has it open")
        case "--search" where args.count == 2:
            let clock = ContinuousClock()
            var index: [SearchEntry] = []
            let loading = clock.measure { if let saved = ScanStore(home: userHome).load() { index = Search.index(saved.tree) } }
            var found = 0
            let searching = clock.measure { found = Search.results(index, query: args[1], filter: .all).count }
            print("\(index.count) items, loaded in \(loading), \(found) found in \(searching)")
        case "--apps":
            let inventory = AppInventory(home: userHome)
            let commands = processCommands()
            for app in await inventory.apps() {
                let left = inventory.leftovers(for: app)
                print("\(app.bytes / 1024) KB\t\(app.name)\t\(app.bundleID)\tleftovers=\(left.count)\trunning=\(AppInventory.isRunning(app, commands: commands))\t\(left.map(\.lastPathComponent).joined(separator: " | "))")
            }
        case "--status":
            let sampler = MetricsSampler()
            _ = sampler.sample()
            try? await Task.sleep(for: .seconds(1))
            let s = sampler.sample()
            print("cpu \(Int(s.cpuPercent))%  mem \(s.memUsed)/\(s.memTotal)  disk \(s.diskFree)/\(s.diskTotal)  battery \(s.batteryPercent.map(String.init) ?? "-")  net \(s.netInPerSec)/\(s.netOutPerSec)")
            for row in s.top { print("\(row.pid)\t\(row.cpu)%\t\(row.name)") }
        #if DEBUG
        case "--replace-check":
            // Removes for real, so only ever inside a throwaway home folder.
            guard userHome.path != URL(fileURLWithPath: NSHomeDirectoryForUser(NSUserName()) ?? "/").standardizedFileURL.path,
                  userHome.lastPathComponent.hasPrefix(".tidepool-check") else { print("refused: use a throwaway HOME"); return true }
            let found = await Scanner(home: userHome).scan().filter { $0.item.kind == .contents }
            if let victim = found.flatMap(\.paths).first(where: { $0.lastPathComponent == "replaced" }) {
                try? FileManager.default.moveItem(at: victim, to: userHome.appendingPathComponent("moved-away"))
                try? FileManager.default.createDirectory(at: victim, withIntermediateDirectories: true)
            }
            let result = await Remover(home: userHome).remove(found, mode: .permanent)
            print("removed \(result.removed)")
            for (url, reason) in result.failures { print("refused \(url.lastPathComponent): \(reason)") }
            for (title, reason) in result.skipped { print("skipped \(title): \(reason)") }
        #endif
        case "--projects" where args.count == 2:
            // Read only.
            for f in await ProjectFinder(home: userHome).find(roots: [URL(fileURLWithPath: args[1]).standardizedFileURL]) {
                print("\(f.bytes / 1024) KB\t\(f.url.path)")
            }
        #if DEBUG
        case "--clean-projects" where args.count == 2:
            // Removes for real, so only ever inside a throwaway home folder.
            guard userHome.path != URL(fileURLWithPath: NSHomeDirectoryForUser(NSUserName()) ?? "/").standardizedFileURL.path,
                  userHome.lastPathComponent.hasPrefix(".tidepool-check") else { print("refused: use a throwaway HOME"); return true }
            let roots = [URL(fileURLWithPath: args[1]).standardizedFileURL]
            let found = await ProjectFinder(home: userHome).find(roots: roots)
            if let tracked = found.first(where: { $0.project.lastPathComponent == "late" }) {
                try? Data().write(to: tracked.project.appendingPathComponent("package.json.bak"))
                try? FileManager.default.removeItem(at: tracked.project.appendingPathComponent("package.json"))
            }
            let result = await Remover(home: userHome).remove(found, roots: roots)
            print("removed \(result.removed)")
            for (url, reason) in result.failures { print("refused \(url.path.suffix(30)): \(reason)") }
            for (title, reason) in result.skipped { print("skipped \(title): \(reason)") }
        #endif
        #if DEBUG
        case "--trash-check":
            // Moves and deletes for real, so only ever inside a throwaway home folder.
            guard userHome.path != URL(fileURLWithPath: NSHomeDirectoryForUser(NSUserName()) ?? "/").standardizedFileURL.path,
                  userHome.lastPathComponent.hasPrefix(".tidepool-check") else { print("refused: use a throwaway HOME"); return true }
            Remover(home: userHome).trashCheck()
        #endif
        case "--rows" where args.count == 2:
            let top = try? await DiskTree().scan(URL(fileURLWithPath: args[1]).standardizedFileURL)
            let count = await MainActor.run { () -> Int in let m = ExploreModel(); m.tree = top; m.expanded = Set(top?.children.map(\.id) ?? []); return m.rows.count }
            print("rows \(count)")
        default:
            // An unknown flag must not open the window.
            guard let flag = args.first, flag.hasPrefix("--") else { return false }
            print("unknown or incomplete option: \(flag)")
        }
        return true
    }
}
