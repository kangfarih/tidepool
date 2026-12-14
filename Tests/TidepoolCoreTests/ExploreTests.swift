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
