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
