import Foundation

private func output(_ tool: String, _ args: [String]) -> (status: Int32, text: String)? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = args
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// Every open file and working folder, with the command holding it. Nil when it cannot be known.
public func openFiles() -> [String: String]? {
    guard let result = output("/usr/sbin/lsof", ["-n", "-P", "-w", "-Fcn"]), !result.text.isEmpty else { return nil }
    var files: [String: String] = [:]
    var command = ""
    for line in result.text.split(separator: "\n") {
        if line.hasPrefix("c") { command = String(line.dropFirst()) }
        else if line.hasPrefix("n/") { files[String(line.dropFirst())] = command }
    }
    return files
}

func resolved(_ path: String) -> String {
    guard let real = realpath(path, nil) else { return path }
    defer { free(real) }
    return String(cString: real)
}

/// Command holding a file at or inside one of `urls`.
public func userOfFiles(_ urls: [URL], open: [String: String]) -> String? {
    let wanted = Set(urls.map { resolved($0.path) })
    if wanted.isEmpty { return nil }
    for (path, command) in open {
        var current = path
        while current.count > 1 {
            if wanted.contains(current) { return command }
            current = (current as NSString).deletingLastPathComponent
        }
    }
    return nil
}

/// Unloads a launch agent. False when it is, or may still be, loaded.
func unloadAgent(_ plist: URL) -> Bool {
    guard let label = NSDictionary(contentsOf: plist)?["Label"] as? String else { return false }
    let domain = "gui/\(getuid())"
    _ = output("/bin/launchctl", ["bootout", domain, plist.path])
    guard let still = output("/bin/launchctl", ["print", "\(domain)/\(label)"]) else { return false }
    return still.status != 0
}
