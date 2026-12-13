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
    /// Sooner of the next day milestone and the next anniversary (shared `WidgetPresenter` rule).
    var moment = Moment.none

    struct Moment: Equatable, Sendable {
        var isAnniversary: Bool
        /// Years for an anniversary, days for a day milestone.
        var value: Int
        var date: String
        var daysUntil: Int
        var progress: Double

        static let none = Moment(isAnniversary: false, value: 0, date: "", daysUntil: 0, progress: 0)
    }

    static let empty = CounterModel(placeholder: true, names: "", days: 0, startedOn: "", nextYears: 0,
                                    nextDate: "", daysUntilNext: 0, progress: 0, celebratingDays: 0, celebratingYears: 0)

    /// Gallery/preview sample: fake data, no names (spec §3: no real private data in previews).
    static let sample: CounterModel = {
        var m = CounterModel(placeholder: false, names: "", days: 420, startedOn: "2025-10-16", nextYears: 2,
                             nextDate: "2027-10-16", daysUntilNext: 310, progress: 0.15, celebratingDays: 0, celebratingYears: 0)
        m.moment = Moment(isAnniversary: false, value: 500, date: "2027-02-28", daysUntil: 80, progress: 0.41)
        return m
    }()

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
        moment = Moment(isAnniversary: d.nextMomentIsAnniversary, value: Int(d.nextMomentValue), date: d.nextMomentIso,
                        daysUntil: Int(d.daysUntilNextMoment), progress: min(max(d.progressToNextMoment, 0), 1))
    }

    /// "Tròn 2 năm 🎉" / "Tròn 100 ngày 🎉" on the day itself, else nil.
    var celebration: String? {
        if celebratingYears > 0 { return String(localized: "Tròn \(celebratingYears) năm 🎉") }
        if celebratingDays > 0 { return String(localized: "Tròn \(celebratingDays) ngày 🎉") }
        return nil
    }

    /// "500 ngày" / "Tròn 2 năm": the next moment's name.
    var momentTitle: String {
        moment.isAnniversary ? String(localized: "Tròn \(moment.value) năm") : String(localized: "\(moment.value) ngày")
    }
}
