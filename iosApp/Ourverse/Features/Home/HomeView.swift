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
