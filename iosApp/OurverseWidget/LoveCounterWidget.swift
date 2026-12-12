import OurverseCore
import SwiftUI
import WidgetKit

/// Plain Swift copy of the Kotlin `WidgetDisplay` so timeline entries are Sendable value types.
struct CounterModel: Equatable, Sendable {
    var placeholder: Bool
    var names: String
    var days: Int
    var startedOn: String
    var nextYears: Int
    var nextDate: String
    var daysUntilNext: Int
    var progress: Double
    var celebratingDays: Int
    var celebratingYears: Int

    static let empty = CounterModel(placeholder: true, names: "", days: 0, startedOn: "", nextYears: 0,
                                    nextDate: "", daysUntilNext: 0, progress: 0, celebratingDays: 0, celebratingYears: 0)

    /// Gallery/preview sample: fake data, no names (spec §3: no real private data in previews).
    static let sample = CounterModel(placeholder: false, names: "", days: 365, startedOn: "2025-12-10", nextYears: 2,
                                     nextDate: "2027-12-10", daysUntilNext: 365, progress: 0, celebratingDays: 0, celebratingYears: 1)

    init(placeholder: Bool, names: String, days: Int, startedOn: String, nextYears: Int, nextDate: String,
         daysUntilNext: Int, progress: Double, celebratingDays: Int, celebratingYears: Int) {
        self.placeholder = placeholder; self.names = names; self.days = days; self.startedOn = startedOn
        self.nextYears = nextYears; self.nextDate = nextDate; self.daysUntilNext = daysUntilNext
        self.progress = progress; self.celebratingDays = celebratingDays; self.celebratingYears = celebratingYears
    }

    init(_ d: WidgetDisplay) {
        self.init(placeholder: d.placeholder, names: d.names, days: Int(d.daysTogether), startedOn: d.startedOnIso,
                  nextYears: Int(d.nextAnniversaryYears), nextDate: d.nextAnniversaryIso,
                  daysUntilNext: Int(d.daysUntilNextAnniversary), progress: d.progressToNextAnniversary,
                  celebratingDays: Int(d.celebratingDays), celebratingYears: Int(d.celebratingYears))
    }
}

struct CounterEntry: TimelineEntry {
    let date: Date
    let model: CounterModel
}

/// Reads the App Group snapshot and evaluates the shared Kotlin calculator at each upcoming midnight
/// of the couple's timezone. The OS decides when to actually refresh (no midnight SLA, spec §9).
struct CounterProvider: TimelineProvider {
    func placeholder(in context: Context) -> CounterEntry { CounterEntry(date: .now, model: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (CounterEntry) -> Void) {
        completion(context.isPreview ? CounterEntry(date: .now, model: .sample) : Self.entries(count: 0)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CounterEntry>) -> Void) {
        let entries = Self.entries(count: 7)
        // Placeholder never changes on its own: the app reloads timelines after it syncs.
        completion(Timeline(entries: entries, policy: entries.count > 1 ? .atEnd : .never))
    }

    static func entries(count: Int32, now: Date = .now) -> [CounterEntry] {
        let presenter = WidgetPresenter()
        let json = WidgetShared.readSnapshot()
        func entry(_ date: Date) -> CounterEntry {
            let ms = Int64(date.timeIntervalSince1970 * 1000)
            return CounterEntry(date: date, model: CounterModel(presenter.displayAt(snapshotJson: json, epochMillis: ms)))
        }
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let midnights = presenter.nextMidnights(snapshotJson: json, fromEpochMillis: nowMs, count: count)
            .map { Date(timeIntervalSince1970: Double($0.int64Value) / 1000) }
        return [entry(now)] + midnights.map(entry)
    }
}

struct LoveCounterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.kind, provider: CounterProvider()) { entry in
            CounterWidgetView(model: entry.model)
        }
        .configurationDisplayName("Bộ đếm ngày yêu")
        .description("Số ngày bên nhau và kỷ niệm sắp tới.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct OurverseWidgetBundle: WidgetBundle {
    var body: some Widget { LoveCounterWidget() }
}

// MARK: - Views (concept C "Hai vì sao"; static, no animation)

struct CounterWidgetView: View {
    let model: CounterModel
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if model.placeholder {
                PlaceholderView()
            } else if family == .systemMedium {
                MediumCounter(model: model)
            } else {
                SmallCounter(model: model)
            }
        }
        .foregroundStyle(.white)
        .widgetURL(WidgetShared.homeURL)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0x2B / 255, green: 0x23 / 255, blue: 0x70 / 255),
                                    Color(red: 0x6D / 255, green: 0x2A / 255, blue: 0x66 / 255)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct SmallCounter: View {
    let model: CounterModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(model.names.isEmpty ? "Ourverse" : model.names, systemImage: "heart.fill")
                .font(.caption2.weight(.semibold)).lineLimit(1).opacity(0.85)
            Spacer(minLength: 0)
            Text(DisplayDate.number(model.days))
                .font(.system(size: 40, weight: .light)).minimumScaleFactor(0.5).lineLimit(1)
                .widgetAccentable()
            Text(celebration ?? "ngày bên nhau").font(.caption.weight(.semibold)).opacity(0.85).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.days) ngày bên nhau")
    }

    private var celebration: String? {
        if model.celebratingYears > 0 { return String(localized: "Tròn \(model.celebratingYears) năm 🎉") }
        if model.celebratingDays > 0 { return String(localized: "Tròn \(model.celebratingDays) ngày 🎉") }
        return nil
    }
}

private struct MediumCounter: View {
    let model: CounterModel
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.names.isEmpty ? String(localized: "Bên nhau") : model.names).font(.caption.weight(.semibold)).opacity(0.8).lineLimit(1)
                Text(DisplayDate.number(model.days))
                    .font(.system(size: 38, weight: .light)).minimumScaleFactor(0.5).lineLimit(1)
                    .widgetAccentable()
                Text("ngày · từ \(DisplayDate.short(model.startedOn))").font(.caption2).opacity(0.8).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(.white.opacity(0.3)).frame(width: 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.celebratingYears > 0 ? "Hôm nay" : "Kỷ niệm tới").font(.caption.weight(.semibold)).opacity(0.8)
                Text("Tròn \(model.celebratingYears > 0 ? model.celebratingYears : model.nextYears) năm")
                    .font(.subheadline.bold())
                Text(model.celebratingYears > 0 ? "Chúc mừng kỷ niệm 🎉"
                                                : "\(DisplayDate.short(model.nextDate)) · còn \(model.daysUntilNext) ngày")
                    .font(.caption2).opacity(0.85).lineLimit(1).minimumScaleFactor(0.8)
                ProgressView(value: min(max(model.progress, 0), 1))
                    .tint(.white).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PlaceholderView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.title3)
            Text("Ourverse").font(.footnote.weight(.semibold))
            Text("Mở ứng dụng\nđể đồng bộ").font(.caption2).multilineTextAlignment(.center).opacity(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
