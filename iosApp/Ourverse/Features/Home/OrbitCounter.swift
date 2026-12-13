import Shared
import SwiftUI

struct OrbitCounter: View {
    let days: Int
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sway = false

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: 3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(LinearGradient(colors: [Theme.partnerA, Theme.partnerB],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            ZStack {
                Ellipse().stroke(.primary.opacity(0.16), lineWidth: 1)
                    .frame(width: 210, height: 64)
                Star(color: Theme.partnerB).offset(x: -100)
                Star(color: Theme.partnerA).offset(x: 100)
            }
            .rotationEffect(.degrees(-30 + (sway ? 7 : -7)))
            VStack(spacing: 2) {
                Text(DisplayDate.number(days))
                    .font(.system(size: 58, weight: .ultraLight))
                    .contentTransition(.numericText())
                Text("ngày bên nhau").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days) ngày bên nhau")
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { sway = true }
        }
    }
}

private struct Star: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.white, color, color.opacity(0)],
                                 center: .center, startRadius: 0, endRadius: 16))
            .frame(width: 32, height: 32)
    }
}
