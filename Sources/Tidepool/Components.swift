import SwiftUI

struct TabBar: View {
    @Binding var selection: RootView.Screen

    var body: some View {
        HStack(spacing: 2) {
            ForEach(RootView.Screen.allCases) { screen in
                let on = screen == selection
                Button { selection = screen } label: {
                    Label(screen.rawValue, systemImage: screen.symbol)
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .foregroundStyle(on ? Theme.deep : Theme.foam)
                        .background(on ? Theme.foam : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.pool, in: Capsule())
    }
}

/// Three slow rings around a symbol.
struct RippleHero: View {
    var symbol = "water.waves"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ring(150, Color(hex: 0x12343E), time, 0)
                ring(114, Color(hex: 0x1D5C63), time, 1)
                ring(78, Color(hex: 0x2E8C8A), time, 2)
                Image(systemName: symbol).font(.system(size: 30, weight: .medium)).foregroundStyle(Theme.coral)
            }
        }
        .frame(width: 160, height: 160)
        .accessibilityHidden(true)
    }

    private func ring(_ size: CGFloat, _ color: Color, _ time: TimeInterval, _ index: Double) -> some View {
        Circle().fill(color).frame(width: size, height: size)
            .scaleEffect(1 + 0.03 * sin(time * 1.4 - index))
    }
}

struct RingGauge: View {
    let fraction: Double?

    var body: some View {
        ZStack {
            Circle().stroke(Theme.poolHigh, lineWidth: 8)
            Circle().trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
                .stroke(Theme.coral, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 58, height: 58)
        .padding(4)
        .accessibilityHidden(true)
    }
}
