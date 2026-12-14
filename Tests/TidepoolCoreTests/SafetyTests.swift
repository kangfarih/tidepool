import Foundation
import Testing
@testable import TidepoolCore

/// A throwaway home folder, removed afterwards. Nothing here may call `moveToTrash`:
/// macOS would put the item in the real Trash whatever home is given.
private final class Home {
    let url: URL
    var remover: Remover { Remover(home: url) }

    init() throws {
        url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tidepool-check-\(UUID().uuidString)", isDirectory: true).standardizedFileURL
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    func path(_ relative: String) -> URL { url.appendingPathComponent(relative) }

    @discardableResult func folder(_ relative: String) throws -> URL {
        try FileManager.default.createDirectory(at: path(relative), withIntermediateDirectories: true)
        return path(relative)
    }

    @discardableResult func file(_ relative: String, _ text: String = "x") throws -> URL {
        let target = path(relative)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: target)
        return target
    }

    func link(_ relative: String, to target: URL) throws {
        try FileManager.default.createSymbolicLink(at: path(relative), withDestinationURL: target)
    }

    func git(_ folder: String, _ args: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", path(folder).path] + args
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    func builds() async -> [String] {
        await ProjectFinder(home: url).find(roots: [path("code")])
            .map { String($0.url.path.dropFirst(path("code").path.count + 1)) }.sorted()
    }
}

@Suite struct ExploreRules {
    @Test(arguments: ["Library", "Library/Caches", "Library/Keychains/a", "Library/Containers/a/b",
                      "Library/Mail/a", ".ssh/id", ".gnupg/a", ".aws/credentials", ".Trash/a"])
    func protectedPlacesAreRefused(_ relative: String) throws {
        let home = try Home()
        #expect(home.remover.checkUserChoice(home.path(relative)) != nil)
    }

    @Test func onlyRealItemsInsideHomeAreAllowed() throws {
        let home = try Home()
        let file = try home.file("Documents/report.txt")
        try home.link("shortcut", to: home.path("Documents"))
        #expect(home.remover.checkUserChoice(file) == nil)
        #expect(home.remover.checkUserChoice(home.url) != nil)
        #expect(home.remover.checkUserChoice(URL(fileURLWithPath: "/Applications")) != nil)
        #expect(home.remover.checkUserChoice(home.path("shortcut")) != nil)
        #expect(home.remover.checkUserChoice(home.path("shortcut/report.txt")) != nil)
    }
}

@Suite struct BuildFolderRules {
    @Test func onlyRebuildableFoldersAreOffered() async throws {
        let home = try Home()
        try home.file("code/web/package.json")
        try home.file("code/web/node_modules/a")
        try home.file("code/nomarker/node_modules/a")
        try home.file("code/app/build.gradle")
        try home.file("code/app/build/classes/a")
        try home.file("code/src/build.gradle")
        try home.file("code/src/build/handwritten.sh")
        try home.file("code/py/requirements.txt")
        try home.file("code/py/.venv/pyvenv.cfg")
        try home.file("code/barepy/.venv/pyvenv.cfg")
        #expect(await home.builds() == ["app/build", "py/.venv", "web/node_modules"])
    }

    @Test func workThatGitKnowsAboutIsKept() async throws {
        let home = try Home()
        try home.file("code/tracked/package.json")
        try home.file("code/tracked/node_modules/mine.js")
        try home.git("code/tracked", "init", "-q")
        try home.git("code/tracked", "add", "-f", "node_modules/mine.js")
        try home.file("code/checkout/package.json")
        try home.folder("code/checkout/node_modules/dep/.git")
        #expect(await home.builds() == [])
    }

    @Test func foldersChangedAfterTheScanAreRefused() async throws {
        let home = try Home()
        try home.file("code/web/package.json")
        try home.file("code/web/node_modules/a")
        let roots = [home.path("code")]
        let found = try #require(await ProjectFinder(home: home.url).find(roots: roots).first)
        #expect(home.remover.check(found, roots: roots) == nil)
        #expect(home.remover.check(found, roots: []) != nil)
        try FileManager.default.moveItem(at: found.url, to: home.path("code/web/old"))
        try home.file("code/web/node_modules/b")
        #expect(home.remover.check(found, roots: roots) == "changed since the scan")
    }
}

@Suite struct TrashRules {
    /// Puts a file in the throwaway Trash with the note `moveToTrash` would have written.
    private func trashed(_ home: Home, _ name: String, from original: String) throws -> TrashItem {
        let file = try home.file(".Trash/\(name)", "old")
        let id = try #require(identity(of: file.path))
        let record = TrashRecord(original: home.path(original).path, trashed: file.path, device: id.device, inode: id.inode)
        try home.folder("Library/Application Support/Tidepool")
        try JSONEncoder().encode([record]).write(to: home.remover.recordFile)
        return try #require(home.remover.trashContents()?.first { $0.url.lastPathComponent == name })
    }

    @Test func putBackNeverOverwrites() throws {
        let home = try Home()
        try home.folder("Documents")
        let item = try trashed(home, "a.txt", from: "Documents/a.txt")
        let existing = try home.file("Documents/a.txt", "new")
        #expect(home.remover.putBack(item) != nil)
        #expect(try String(contentsOf: existing, encoding: .utf8) == "new")
        try FileManager.default.removeItem(at: existing)
        #expect(home.remover.putBack(item) == nil)
        #expect(try String(contentsOf: existing, encoding: .utf8) == "old")
    }

    @Test func emptyingSparesWhatWasNotListed() throws {
        let home = try Home()
        try home.file(".Trash/one")
        try home.file(".Trash/two")
        let listed = try #require(home.remover.trashContents())
        // A different file takes a listed name, and another one arrives.
        try FileManager.default.moveItem(at: home.path(".Trash/one"), to: home.path("elsewhere"))
        try home.file(".Trash/one", "new")
        try home.file(".Trash/later")
        #expect(home.remover.emptyTrash(listed).removed == 1)
        #expect(home.remover.trashContents()?.map { $0.url.lastPathComponent }.sorted() == ["later", "one"])
    }

    @Test func emptyingDoesNotFollowLinks() throws {
        let home = try Home()
        let kept = try home.file("Documents/keep")
        try home.folder(".Trash")
        try home.link(".Trash/link", to: home.path("Documents"))
        _ = home.remover.emptyTrash(try #require(home.remover.trashContents()))
        #expect(FileManager.default.fileExists(atPath: kept.path))
    }
}

@Suite struct CacheRules {
    private let item = Catalog.item("t", "Test", ["Library/Caches/tool"], "")

    @Test func onlyDirectChildrenOfAListedFolderCanBeRemoved() throws {
        let home = try Home()
        try home.file("Library/Caches/tool/entry/a")
        try home.file("Documents/a")
        let allowed = home.path("Library/Caches/tool/entry")
        #expect(home.remover.check(allowed, for: item) == nil)
        for refused in ["Library/Caches/tool", "Library/Caches/tool/entry/a", "Library/Caches/other", "Documents/a",
                        "Library/Caches/tool/../../../Documents"] {
            #expect(home.remover.check(home.path(refused), for: item) != nil, "\(refused)")
        }
    }

    @Test func aLinkedCacheFolderIsRefused() throws {
        let home = try Home()
        try home.file("Documents/entry/a")
        try home.folder("Library/Caches")
        try home.link("Library/Caches/tool", to: home.path("Documents"))
        #expect(home.remover.check(home.path("Library/Caches/tool/entry"), for: item) != nil)
    }
}
