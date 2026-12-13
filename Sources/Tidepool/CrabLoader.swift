import SwiftUI

/// Pixel crab that runs along the tide line and hops over rocks while work is in progress.
struct CrabLoader: View {
    let label: String
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // O is the white of an eye, K is dark (pupils and mouth).
    private static let body = [
        ".XX..............XX.",
        "XX.X............X.XX",
        "XX.XX..OO..OO..XX.XX",
        "XXXXX..OK..KO..XXXXX",
        ".XXX....X..X....XXX.",
        "..XX..XXXXXXXX..XX..",
        "...XXXXXXXXXXXXXX...",
        "....XXXXXXXXXXXX....",
        "..XXXXXKXXXXKXXXXX..",
        ".X..XXXXKKKKXXXX..X.",
    ]
    private static let legs = [
        ["X..XXXXXXXXXXXXXX..X", "..X..XXXXXXXXXX..X..", ".X..X..........X..X."],
        ["..XXXXXXXXXXXXXXXX..", ".X...XXXXXXXXXX...X.", "X...X..........X...X"],
    ]
    private static let rock = ["..XX..", ".XXXX.", "XXXXXX"]

    private let pixel: CGFloat = 3
    private let width: CGFloat = 320
    private let height: CGFloat = 90

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                Canvas { context, size in
                    draw(context, size, reduceMotion ? 0 : timeline.date.timeIntervalSince(start))
                }
            }
            .frame(width: width, height: height)
            .accessibilityHidden(true)
            Text(label).monospaced().foregroundStyle(.secondary)
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ time: TimeInterval) {
        let ground = size.height - 12
        let travelled = CGFloat(time) * 110
        let crabX: CGFloat = 36
        let crabWidth = CGFloat(Self.body[0].count) * pixel

        // Tide line with scrolling pebbles.
        context.fill(Path(CGRect(x: 0, y: ground, width: size.width, height: 2)), with: .color(.secondary))
        for index in 0..<12 {
            let x = wrap(CGFloat(index) * 31 - travelled, size.width)
            context.fill(Path(CGRect(x: x, y: ground + 5 + CGFloat(index % 3) * 2, width: pixel, height: 2)),
                         with: .color(.secondary.opacity(0.6)))
        }

        // One rock at a time. The hop is centred on the moment it passes under the crab.
        let spacing = size.width + 40
        let rockX = wrap(size.width * 0.75 - travelled, spacing) - 30
        let distance = (rockX + 12) - (crabX + crabWidth / 2)
        let reach: CGFloat = 60
        let lift = abs(distance) < reach ? (1 - pow(distance / reach, 2)) * 30 : 0

        sprite(context, Self.rock, at: CGPoint(x: rockX, y: ground - 3 * pixel), color: .gray)

        let frame = lift > 0 ? 1 : Int(time * 8) % 2
        let rows = Self.body + Self.legs[frame]
        sprite(context, rows, at: CGPoint(x: crabX, y: ground - CGFloat(rows.count) * pixel - lift), color: Color(red: 0.92, green: 0.43, blue: 0.24))
    }

    private func wrap(_ value: CGFloat, _ length: CGFloat) -> CGFloat {
        let rest = value.truncatingRemainder(dividingBy: length)
        return rest < 0 ? rest + length : rest
    }

    private func sprite(_ context: GraphicsContext, _ rows: [String], at origin: CGPoint, color: Color) {
        for (y, row) in rows.enumerated() {
            for (x, cell) in row.enumerated() where cell != "." {
                let square = CGRect(x: (origin.x + CGFloat(x) * pixel).rounded(), y: (origin.y + CGFloat(y) * pixel).rounded(),
                                    width: pixel, height: pixel)
                context.fill(Path(square), with: .color(cell == "O" ? .white : cell == "K" ? .black : color))
            }
        }
    }
}
