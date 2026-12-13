import Foundation
import IOKit.ps

public struct ProcessRow: Identifiable, Sendable {
    public let pid: Int32
    public let name: String
    public let cpu: Double
    public let rssBytes: Int64
    public var id: Int32 { pid }
}

public struct Snapshot: Sendable {
    public var cpuPercent = 0.0
    public var memUsed: Int64 = 0, memTotal: Int64 = 0, diskFree: Int64 = 0, diskTotal: Int64 = 0
    public var batteryPercent: Int?
    public var netInPerSec: Int64 = 0, netOutPerSec: Int64 = 0
    public var top: [ProcessRow] = []
    public init() {}
}

public final class MetricsSampler: @unchecked Sendable {
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastNet: (received: UInt64, sent: UInt64, time: Date)?
    public init() {}

    /// CPU and network are rates, so they read zero until the second call.
    public func sample() -> Snapshot {
        var s = Snapshot()
        s.cpuPercent = cpu()
        (s.memUsed, s.memTotal) = memory()
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        s.diskFree = values?.volumeAvailableCapacityForImportantUsage ?? 0
        s.diskTotal = Int64(values?.volumeTotalCapacity ?? 0)
        s.batteryPercent = battery()
        (s.netInPerSec, s.netOutPerSec) = network()
        s.top = processes()
        return s
    }

    private func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        let total = busy + UInt64(t.2)
        defer { lastTicks = (busy, total) }
        guard let last = lastTicks, total > last.total, busy >= last.busy else { return 0 }
        return Double(busy - last.busy) / Double(total - last.total) * 100
    }

    private func memory() -> (Int64, Int64) {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        guard status == KERN_SUCCESS else { return (0, total) }
        // Same parts as Activity Monitor's "Memory Used": app, wired and compressed.
        let pages = Int64(info.internal_page_count) - Int64(info.purgeable_count)
            + Int64(info.wire_count) + Int64(info.compressor_page_count)
        return (pages * Int64(getpagesize()), total)
    }

    private func battery() -> Int? {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return current * 100 / max
        }
        return nil
    }

    private func network() -> (Int64, Int64) {
        var (received, sent) = (UInt64(0), UInt64(0))
        // The interface list with 64-bit counters; the getifaddrs ones wrap at 4 GB.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                if header.ifm_msglen == 0 { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    // Physical interfaces only, so VPN traffic is not counted twice.
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        received += message.ifm_data.ifi_ibytes
                        sent += message.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        let now = Date()
        defer { lastNet = (received, sent, now) }
        guard let last = lastNet, received >= last.received, sent >= last.sent else { return (0, 0) }
        let seconds = max(now.timeIntervalSince(last.time), 0.1)
        return (Int64(Double(received - last.received) / seconds), Int64(Double(sent - last.sent) / seconds))
    }

    private func processes() -> [ProcessRow] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm=", "-r"]
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").prefix(8).compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let cpu = Double(parts[1]), let rss = Int64(parts[2]) else { return nil }
            return ProcessRow(pid: pid, name: String(parts[3]), cpu: cpu, rssBytes: rss * 1024)
        }
    }
}
