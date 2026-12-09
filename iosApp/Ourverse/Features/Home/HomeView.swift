import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var store = LoveCounterStore()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let s = store.summary {
                        OrbitCounter(days: s.daysTogether, progress: s.progressToNextAnniversary)
                            .frame(height: 260)
                        Label("Từ \(s.startedOn)", systemImage: "calendar")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .glassCapsule()
                        AnniversaryCard(summary: s)
                    } else {
                        ProgressView()
                    }
                }
                .padding(.horizontal, 16)
            }
            .background(Theme.background(scheme))
            .navigationTitle("Hôm nay")
        }
        .task(id: model.state.couple?.version) {
            if let c = model.state.couple, let start = c.startedOnIso, let tz = c.timeZone {
                store.load(startedOn: start, timeZoneId: tz)
            }
        }
    }
}

private struct OrbitCounter: View {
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
                Text(days.formatted(.number.locale(Locale(identifier: "vi_VN"))))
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

private struct AnniversaryCard: View {
    let summary: LoveCounterStore.Summary
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .frame(width: 42, height: 42)
                .background(Theme.accent.opacity(0.16), in: .rect(cornerRadius: 14))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tròn \(summary.nextAnniversaryYears) năm").font(.headline)
                Text(summary.nextAnniversaryDate).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(summary.daysUntilNextAnniversary)").font(.title2.bold()).foregroundStyle(Theme.accent)
                Text("ngày nữa").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.background.opacity(0.35), in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}


