import Shared
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = LoveCounterStore()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = model.state
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if #unavailable(iOS 26.0) {
                        Text(Self.todayText).font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let summary = store.summary {
                        PairHeader(me: s.profile?.displayName, partner: s.partner?.displayName)
                        if let text = Self.celebration(summary) {
                            CelebrationBanner(text: text)
                        }
                        OrbitCounter(days: summary.daysTogether, progress: summary.progressToNextAnniversary)
                            .frame(height: 260)
                        Label("Từ \(DisplayDate.short(summary.startedOn))", systemImage: "calendar")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .glassCapsule()
                        UpcomingCard(icon: "sparkles",
                                     title: String(localized: "Tròn \(summary.nextAnniversaryYears) năm"),
                                     date: summary.nextAnniversaryDate,
                                     daysLeft: summary.daysUntilNextAnniversary)
                        if summary.nextDayMilestone > 0 {
                            UpcomingCard(icon: "flag.checkered",
                                         title: String(localized: "Mốc \(DisplayDate.number(summary.nextDayMilestone)) ngày"),
                                         date: nil,
                                         daysLeft: summary.daysUntilNextDayMilestone)
                        }
                        TodayQuestionCard { model.selectedTab = .questions }
                        LatestMemoryCard(entry: model.diary.entries.first) { model.selectedTab = .diary }
                        if s.stale {
                            Label("Đang hiển thị dữ liệu đã lưu", systemImage: "icloud.slash")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        ProgressView().padding(.top, 80)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable { model.refresh() }
            .background(Theme.background(scheme))
            .navigationTitle("Hôm nay")
            .todaySubtitle(Self.todayText)
        }
        .task(id: s.couple?.version) { reload() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        // Day rolls over while the app is open (midnight, timezone change).
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in reload() }
    }

    private func reload() {
        if let c = model.state.couple, let start = c.startedOnIso, let tz = c.timeZone {
            store.load(startedOn: start, timeZoneId: tz)
        }
    }

    static var todayText: String {
        Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(AppLocale.current))
    }

    static func celebration(_ s: LoveCounterStore.Summary) -> String? {
        if s.celebratingYears > 0 { return String(localized: "Hôm nay tròn \(s.celebratingYears) năm bên nhau 🎉") }
        if s.celebratingDays > 0 { return String(localized: "Hôm nay là ngày thứ \(DisplayDate.number(s.celebratingDays)) 🎉") }
        if s.daysTogether == 0 { return String(localized: "Ngày đầu tiên của hai bạn ✨") }
        return nil
    }
}

private extension View {
    /// iOS 26 puts the date under the large title; earlier versions show it inline in the content.
    @ViewBuilder func todaySubtitle(_ text: String) -> some View {
        if #available(iOS 26.0, *) { self.navigationSubtitle(text) } else { self }
    }
}

private struct PairHeader: View {
    let me: String?
    let partner: String?
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: -8) {
                Initial(name: me, colors: [Color(hex: 0x5AC8FA), Color(hex: 0x3A6DF0)])
                Initial(name: partner, colors: [Color(hex: 0xFFB37B), Color(hex: 0xFF5E8A)])
            }
            Text("\(me ?? "") & \(partner ?? "")").font(.subheadline.weight(.semibold))
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private struct Initial: View {
        let name: String?
        let colors: [Color]
        var body: some View {
            Text(String((name ?? "?").prefix(1)).uppercased())
                .font(.footnote.bold()).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                .accessibilityHidden(true)
        }
    }
}

/// Home summary (spec §3): latest shared diary entry, or a nudge to write the first one.
private struct LatestMemoryCard: View {
    let entry: DiaryEntry?
    let onOpen: () -> Void
    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "book.closed.fill").font(.title3).foregroundStyle(Theme.accent).frame(width: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry == nil ? "Nhật ký chung" : "Kỷ niệm gần nhất").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let entry {
                        Text(Self.headline(entry)).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(DisplayDate.short(entry.memoryDateIso)).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Viết kỷ niệm đầu tiên của hai bạn").font(.subheadline.weight(.semibold))
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    static func headline(_ e: DiaryEntry) -> String {
        if let t = e.title, !t.isEmpty { return t }
        if !e.content.isEmpty { return e.content }
        return String(localized: "\(e.media.count) ảnh")
    }
}

private struct CelebrationBanner: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Theme.accent.opacity(0.16), in: .rect(cornerRadius: 18))
            .foregroundStyle(Theme.accent)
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

private struct UpcomingCard: View {
    let icon: String
    let title: String
    let date: String?
    let daysLeft: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 42, height: 42)
                .background(Theme.accent.opacity(0.16), in: .rect(cornerRadius: 14))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let date { Text(DisplayDate.short(date)).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(DisplayDate.number(daysLeft)).font(.title2.bold()).foregroundStyle(Theme.accent)
                Text("ngày nữa").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.background.opacity(0.35), in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}
