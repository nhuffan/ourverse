import SwiftUI
import Shared

/// Two-star orbit mark; one star dims/dashes while waiting for the partner.
struct MiniOrbit: View {
    var paired = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sway = false

    var body: some View {
        ZStack {
            Ellipse().stroke(.primary.opacity(0.18), lineWidth: 1.5).frame(width: 170, height: 52)
            glow(Theme.partnerA).offset(x: -82)
            Group {
                if paired { glow(Theme.partnerB) }
                else { Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 18, height: 18) }
            }.offset(x: 82)
            Image(systemName: "heart.fill").foregroundStyle(Theme.accent.opacity(paired ? 1 : 0.4)).font(.callout)
        }
        .rotationEffect(.degrees(-20 + (sway ? 6 : -6)))
        .frame(height: 120)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { sway = true }
        }
    }

    private func glow(_ c: Color) -> some View {
        Circle().fill(RadialGradient(colors: [.white, c, c.opacity(0)], center: .center, startRadius: 0, endRadius: 18))
            .frame(width: 36, height: 36)
    }
}
