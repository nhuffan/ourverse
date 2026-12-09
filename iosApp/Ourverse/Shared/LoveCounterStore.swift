import Foundation
import Observation
import Shared

/// Swift adapter over the shared Kotlin calculator. MainActor-bound; exposes plain Swift values.
@MainActor
@Observable
final class LoveCounterStore {
    struct Summary: Equatable {
        var daysTogether: Int
        var startedOn: String
        var nextAnniversaryYears: Int
        var nextAnniversaryDate: String
        var daysUntilNextAnniversary: Int
        var progressToNextAnniversary: Double
        /// 0 = none.
        var nextDayMilestone: Int
        var daysUntilNextDayMilestone: Int
        var celebratingDays: Int
        var celebratingYears: Int
        var today: String
    }

    private(set) var summary: Summary?
    private let facade = LoveCounterFacade()

    func load(startedOn: String, timeZoneId: String) {
        let s = facade.summary(startedOnIso: startedOn, timeZoneId: timeZoneId)
        summary = Summary(
            daysTogether: Int(s.daysTogether),
            startedOn: s.startedOnIso,
            nextAnniversaryYears: Int(s.nextAnniversaryYears),
            nextAnniversaryDate: s.nextAnniversaryIso,
            daysUntilNextAnniversary: Int(s.daysUntilNextAnniversary),
            progressToNextAnniversary: s.progressToNextAnniversary,
            nextDayMilestone: Int(s.nextDayMilestone),
            daysUntilNextDayMilestone: Int(s.daysUntilNextDayMilestone),
            celebratingDays: Int(s.celebratingDays),
            celebratingYears: Int(s.celebratingYears),
            today: s.todayIso
        )
    }
}
