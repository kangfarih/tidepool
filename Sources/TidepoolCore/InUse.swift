import Foundation

/// Runs a system tool. Nil if it could not start, crashed or had to be stopped after 30 seconds.
func output(_ tool: String, _ args: [String]) -> (status: Int32, text: String)? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = args
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    // lsof can hang on an unresponsive network drive.
    let pid = process.processIdentifier
    let stop = DispatchWorkItem { kill(pid, SIGKILL) }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: stop)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    stop.cancel()
    guard process.terminationReason == .exit else { return nil }
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// lsof writes bytes outside ASCII as \xNN.
private func unescaped(_ name: Substring) -> String {
    var bytes: [UInt8] = []
    var rest = Array(name.utf8)[...]
    while let byte = rest.popFirst() {
        guard byte == UInt8(ascii: "\\"), let next = rest.popFirst() else { bytes.append(byte); continue }
        if next == UInt8(ascii: "x"), let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16) {
            bytes.append(value); rest = rest.dropFirst(2)
        } else {
            let plain: [UInt8: UInt8] = [UInt8(ascii: "t"): 9, UInt8(ascii: "n"): 10, UInt8(ascii: "r"): 13,
                                         UInt8(ascii: "b"): 8, UInt8(ascii: "f"): 12]
            bytes.append(plain[next] ?? next)
        }
    }
    return String(decoding: bytes, as: UTF8.self)
}

/// Every open file, working folder and the folders above them, with a command using it.
/// Nil when it cannot be known.
public func openFiles() -> [String: String]? {
    guard let result = output("/usr/sbin/lsof", ["-n", "-P", "-w", "-Fcn"]), result.status == 0, !result.text.isEmpty else { return nil }
    var files: [String: String] = [:]
    var command = ""
    for line in result.text.split(separator: "\n") {
        if line.hasPrefix("c") { command = String(line.dropFirst()); continue }
        guard line.hasPrefix("n/") else { continue }
        var path = unescaped(line.dropFirst())
        while path.count > 1 && files[path] == nil {
            files[path] = command
            path = (path as NSString).deletingLastPathComponent
        }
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
    for url in urls {
        if let command = open[resolved(url.path)] { return command }
    }
    return nil
}

/// What to tell the user before moving something that may be in use. Nil when nothing has it open.
public func useWarning(_ url: URL) -> String? { useWarnings([url])[0] }

/// The same for several items, looking at open files only once.
public func useWarnings(_ urls: [URL]) -> [String?] {
    let open = openFiles()
    return urls.map { warning($0, open: open) }
}

private func warning(_ url: URL, open: [String: String]?) -> String? {
    var path = url.standardizedFileURL.path
    // A whole-disk scan names files by the data volume; lsof does not.
    if path.hasPrefix("/System/Volumes/Data/") { path.removeFirst("/System/Volumes/Data".count) }
    guard let open else { return "Tidepool could not check whether an app is using this." }
    guard let command = userOfFiles([URL(fileURLWithPath: path)], open: open) else { return nil }
    return "“\(command)” is using this now. Moving it can break that app or lose data. Quit it first."
}

/// Program file of every process, which stays right when a process renames itself.
func executablePaths() -> [String] {
    var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
    let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var buffer = [CChar](repeating: 0, count: 4096)
    return pids.prefix(Int(max(count, 0))).compactMap { pid in
        proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }
}

/// Unloads a launch agent. False when it is, or may still be, loaded.
func unloadAgent(_ plist: URL) -> Bool {
    guard let label = NSDictionary(contentsOf: plist)?["Label"] as? String else { return false }
    let domain = "gui/\(getuid())"
    _ = output("/bin/launchctl", ["bootout", domain, plist.path])
    guard let still = output("/bin/launchctl", ["print", "\(domain)/\(label)"]) else { return false }
    // 113 is "no such service". Any other answer leaves it in doubt.
    return still.status == 113
}
