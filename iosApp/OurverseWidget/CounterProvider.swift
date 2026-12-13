import OurverseCore
import SwiftUI
import WidgetKit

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
