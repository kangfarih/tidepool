import SwiftUI
import TidepoolCore

struct StatusView: View {
    @State private var snapshot = Snapshot()
    // CPU and network are rates, so the first sample has nothing to show.
    @State private var samples = 0
    private let sampler = MetricsSampler()

    var body: some View {
        let ready = samples > 1
        ScrollView {
            VStack(spacing: 10) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                    gauge("CPU", ready ? String(format: "%.0f%%", snapshot.cpuPercent) : "—", ready ? snapshot.cpuPercent / 100 : nil)
                    gauge("Memory", ready ? formatBytes(snapshot.memUsed) : "—", ready ? ratio(snapshot.memUsed, snapshot.memTotal) : nil,
                          ready ? "of \(formatBytes(snapshot.memTotal))" : " ")
                    gauge("Disk free", ready ? formatBytes(snapshot.diskFree) : "—",
                          ready ? 1 - ratio(snapshot.diskFree, snapshot.diskTotal) : nil,
                          ready ? "of \(formatBytes(snapshot.diskTotal))" : " ")
                    if let battery = snapshot.batteryPercent { gauge("Battery", "\(battery)%", Double(battery) / 100) }
                }
                HStack(spacing: 16) {
                    Text("Network").fontWeight(.semibold)
                    Label(ready ? "\(formatBytes(snapshot.netInPerSec))/s" : "—", systemImage: "arrow.down")
                    Label(ready ? "\(formatBytes(snapshot.netOutPerSec))/s" : "—", systemImage: "arrow.up")
                    Spacer()
                }
                .monospacedDigit().padding(14).card()
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    GridRow {
                        Text("Process").frame(maxWidth: .infinity, alignment: .leading)
                        Text("CPU"); Text("Memory"); Text("PID")
                    }.font(.caption).foregroundStyle(Theme.mist)
                    ForEach(snapshot.top) { row in
                        GridRow {
                            Text(row.name).lineLimit(1)
                            Text(String(format: "%.1f%%", row.cpu))
                            Text(formatBytes(row.rssBytes))
                            Text(String(row.pid))
                        }.monospacedDigit()
                    }
                }
                .padding(14).card()
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        // Cancelled when the screen goes away, so sampling stops with it.
        .task {
            let sampler = self.sampler
            while !Task.isCancelled {
                snapshot = await Task.detached { sampler.sample() }.value
                samples += 1
                try? await Task.sleep(for: .seconds(samples < 2 ? 1 : 2))
            }
        }
    }

    func ratio(_ a: Int64, _ b: Int64) -> Double { b > 0 ? min(max(Double(a) / Double(b), 0), 1) : 0 }

    func gauge(_ title: String, _ value: String, _ fraction: Double?, _ detail: String = " ") -> some View {
        VStack(spacing: 4) {
            RingGauge(fraction: fraction)
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(title)
            Text(detail).font(.caption).foregroundStyle(Theme.mist)
        }
        .padding(12).frame(maxWidth: .infinity)
        .card()
        .accessibilityElement(children: .combine)
    }
}
