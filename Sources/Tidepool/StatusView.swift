import SwiftUI
import TidepoolCore

struct StatusView: View {
    @State private var snapshot = Snapshot()
    private let sampler = MetricsSampler()

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200))], spacing: 12) {
                card("CPU", String(format: "%.0f%%", snapshot.cpuPercent), snapshot.cpuPercent / 100)
                card("Memory", formatBytes(snapshot.memUsed), ratio(snapshot.memUsed, snapshot.memTotal),
                     "of \(formatBytes(snapshot.memTotal))")
                card("Disk free", formatBytes(snapshot.diskFree), 1 - ratio(snapshot.diskFree, snapshot.diskTotal),
                     "of \(formatBytes(snapshot.diskTotal))")
                if let battery = snapshot.batteryPercent { card("Battery", "\(battery)%", Double(battery) / 100) }
                card("Network", "↓ \(formatBytes(snapshot.netInPerSec))/s", nil, "↑ \(formatBytes(snapshot.netOutPerSec))/s")
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow { Text("Process"); Text("CPU"); Text("Memory"); Text("PID") }.font(.headline)
                ForEach(snapshot.top) { row in
                    GridRow {
                        Text(row.name)
                        Text(String(format: "%.1f%%", row.cpu))
                        Text(formatBytes(row.rssBytes))
                        Text(String(row.pid))
                    }.monospacedDigit()
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top)
        }
        .padding()
        // Cancelled when the screen goes away, so sampling stops with it.
        .task {
            let sampler = self.sampler
            while !Task.isCancelled {
                snapshot = await Task.detached { sampler.sample() }.value
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func ratio(_ a: Int64, _ b: Int64) -> Double { b > 0 ? min(max(Double(a) / Double(b), 0), 1) : 0 }

    func card(_ title: String, _ value: String, _ fraction: Double?, _ detail: String = " ") -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title).monospacedDigit()
            if let fraction { ProgressView(value: min(max(fraction, 0), 1)) }
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding().frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}
