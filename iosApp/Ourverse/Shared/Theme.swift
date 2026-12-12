import SwiftUI

/// Design tokens for the "Hai vì sao" (two stars) theme.
enum Theme {
    static let accent = Color(light: 0xC2306E, dark: 0xFFA8C9)
    static let partnerA = Color(hex: 0x9EC5FF)
    static let partnerB = Color(hex: 0xFFA8C9)

    static func background(_ scheme: ColorScheme) -> some View {
        Group {
            if scheme == .dark {
                ZStack {
                    Color(hex: 0x0A0C22)
                    RadialGradient(colors: [Color(hex: 0x6248D2).opacity(0.65), .clear],
                                   center: .init(x: 0.9, y: 0.05), startRadius: 0, endRadius: 380)
                    RadialGradient(colors: [Color(hex: 0x962878).opacity(0.5), .clear],
                                   center: .init(x: 0, y: 0.75), startRadius: 0, endRadius: 360)
                }
            } else {
                ZStack {
                    Color(hex: 0xF1EEFB)
                    RadialGradient(colors: [Color(hex: 0xCFC4FF), .clear],
                                   center: .init(x: 0.9, y: 0.05), startRadius: 0, endRadius: 380)
                    RadialGradient(colors: [Color(hex: 0xFFC9DF), .clear],
                                   center: .init(x: 0, y: 0.7), startRadius: 0, endRadius: 360)
                }
            }
        }
        .ignoresSafeArea()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
    }
}

extension View {
    /// Liquid Glass on iOS 26+, material fallback on 17–18.
    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: .capsule)
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }
}
