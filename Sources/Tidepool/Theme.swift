import SwiftUI

enum Theme {
    static let deep = Color(hex: 0x0E2A33)
    static let pool = Color(hex: 0x173943)
    static let poolHigh = Color(hex: 0x1F4753)
    static let foam = Color(hex: 0xE8F4F3)
    static let mist = Color(hex: 0x9FC4C4)
    static let coral = Color(hex: 0xFF8A5C)
    static let coralInk = Color(hex: 0x3A1406)
    static let sun = Color(hex: 0xFFD27A)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    func card(_ fill: Color = Theme.pool) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct TideButtonStyle: ButtonStyle {
    var prominent: Bool
    var large = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 15 : 13, weight: .medium, design: .rounded))
            .padding(.horizontal, large ? 32 : 14)
            .padding(.vertical, large ? 10 : 5)
            .foregroundStyle(prominent ? Theme.coralInk : Theme.foam)
            .background(prominent ? Theme.coral : Theme.poolHigh, in: Capsule())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == TideButtonStyle {
    static var tide: TideButtonStyle { TideButtonStyle(prominent: true) }
    static var tideLarge: TideButtonStyle { TideButtonStyle(prominent: true, large: true) }
    static var tideQuiet: TideButtonStyle { TideButtonStyle(prominent: false) }
}
