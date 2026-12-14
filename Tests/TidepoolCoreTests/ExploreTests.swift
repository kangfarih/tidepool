import Foundation
import Testing
@testable import TidepoolCore

private let home = URL(fileURLWithPath: "/Users/someone")

@Suite struct LabelRules {
    private func kind(_ path: String, folder: Bool = false) -> ItemLabel.Kind? {
        label(for: home.appendingPathComponent(path), isDirectory: folder, home: home)?.kind
    }

    @Test func knownItemsAreNamed() {
        #expect(kind("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw") == .manage)
        #expect(kind("Library/Android/sdk/system-images/android-34/system.img") == .manage)
        #expect(kind("Library/Caches/ms-playwright/chromium", folder: true) == .rebuilds)
        #expect(kind("Models/a.gguf") == .keep)
        #expect(kind(".local/share/opencode/opencode.db") == .keep)
    }

    @Test func unknownAndLookAlikeItemsGetNoLabel() {
        #expect(kind("Documents/Docker.raw") == nil)
        #expect(kind("Library/Caches/ms-playwright-mine/a") == nil)
        #expect(kind("Documents/node_modules", folder: true) == nil)
        #expect(kind("Documents/report.pdf") == nil)
        #expect(label(for: URL(fileURLWithPath: "/Applications/a.db"), isDirectory: false, home: home) == nil)
    }
}

@Suite struct SearchAndSavedScan {
    private func tree() -> Node {
        let top = Node(name: "top", path: "/top", isDirectory: true)
        let folder = Node(name: "Movies", path: "/top/Movies", isDirectory: true)
        let film = Node(name: "Film.MOV", path: "/top/Movies/Film.MOV", isDirectory: false)
        film.bytes = 5_000_000; film.modified = Date(timeIntervalSince1970: 0)
        let small = Node(name: "smaller files", path: "/top/Movies", isDirectory: false)
        small.isSummary = true; small.bytes = 10
        folder.children = [film, small]; folder.bytes = 5_000_010; folder.parent = top
        film.parent = folder; small.parent = folder
        top.children = [folder]; top.bytes = folder.bytes
        return top
    }

    @Test func searchAndFilters() {
        let index = Search.index(tree())
        #expect(Search.results(index, query: "film", filter: .all).map(\.name) == ["Film.MOV"])
        #expect(Search.results(index, query: "", filter: .videos).map(\.name) == ["Film.MOV"])
        #expect(Search.results(index, query: "", filter: .old).map(\.name) == ["Film.MOV"])
        #expect(Search.results(index, query: "movies", filter: .videos).isEmpty)
        #expect(Search.results(index, query: "smaller", filter: .all).isEmpty)
    }

    @Test func aSavedScanComesBackTheSame() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tidepool-scan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ScanStore(home: folder)
        #expect(store.load() == nil)
        store.save(tree(), root: URL(fileURLWithPath: "/top"))
        let loaded = try #require(store.load())
        let movies = try #require(loaded.tree.children.first)
        #expect(movies.path == "/top/Movies" && movies.bytes == 5_000_010)
        #expect(movies.children.map(\.path) == ["/top/Movies/Film.MOV", "/top/Movies"])
        #expect(movies.children.last?.isSummary == true)
        #expect(movies.children.first?.parent === movies)
        try Data("damaged".utf8).write(to: store.file)
        #expect(store.load() == nil)
    }
}

@Suite struct MapAndSelection {
    @Test(arguments: [[60.0, 30, 10], [1.0], [500, 1, 1, 1, 1], Array(repeating: 7.0, count: 61)])
    func mapBlocksFillTheSpaceInProportion(_ values: [Double]) {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 300)
        let rects = Treemap.layout(values, in: bounds)
        let total = values.reduce(0, +)
        #expect(rects.count == values.count)
        for (value, rect) in zip(values, rects) {
            #expect(abs(rect.width * rect.height - 240_000 * value / total) < 1)
            #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(rect))
        }
        for (i, a) in rects.enumerated() {
            for b in rects.dropFirst(i + 1) {
                let shared = a.intersection(b)
                #expect(shared.isNull || shared.width * shared.height < 1)
            }
        }
    }

    @Test func emptyMapsDoNotCrash() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(Treemap.layout([], in: bounds).isEmpty)
        #expect(Treemap.layout([0, 0], in: bounds) == [.zero, .zero])
        #expect(Treemap.layout([5], in: .zero) == [.zero])
    }

    @Test func aFolderAndSomethingInItCountOnce() {
        #expect(outermost(["/a/b/c/d", "/a/b", "/a/bc", "/x"]) == ["/a/b", "/a/bc", "/x"])
    }
}

@Suite struct OutOfDateScans {
    @Test func aChangedOrReplacedItemIsCaught() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tidepool-now-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("stuff"), withIntermediateDirectories: true)
        try Data(count: 2_000_000).write(to: folder.appendingPathComponent("stuff/a"))
        let stuff = try #require(try await DiskTree().scan(folder).children.first { $0.name == "stuff" })
        #expect(currentState(stuff).refusal == nil && currentState(stuff).change == nil)
        try Data(repeating: 1, count: 5_000_000).write(to: folder.appendingPathComponent("stuff/b"))
        #expect(currentState(stuff).change != nil)
        try FileManager.default.moveItem(atPath: stuff.path, toPath: stuff.path + "-old")
        try FileManager.default.createDirectory(atPath: stuff.path, withIntermediateDirectories: false)
        #expect(currentState(stuff).refusal != nil)
        try FileManager.default.removeItem(atPath: stuff.path)
        #expect(!isSameItem(stuff))
    }

    @Test func removedItemsStayGoneAndDeepTreesStillSave() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tidepool-scan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let top = Node(name: "top", path: "/top", isDirectory: true)
        var parent = top
        for _ in 0..<400 {
            let child = Node(name: "d", path: parent.path + "/d", isDirectory: true)
            child.bytes = 10; parent.children = [child]; parent = child
        }
        top.bytes = 10
        let store = ScanStore(home: folder)
        store.save(top, root: URL(fileURLWithPath: "/top"))
        #expect(store.load() != nil)
        store.markRemoved(["/top/d"])
        let loaded = try #require(store.load())
        #expect(loaded.tree.children.isEmpty && loaded.tree.bytes == 0)
    }
}
