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
    }

    private(set) var summary: Summary?
    private let facade = LoveCounterFacade()

    // Stage 1 demo relationship. Replaced by bootstrap data in Stage 2–3.
    func load(startedOn: String = "2023-07-10", timeZoneId: String = "Asia/Ho_Chi_Minh") {
        let s = facade.summary(startedOnIso: startedOn, timeZoneId: timeZoneId)
        summary = Summary(
            daysTogether: Int(s.daysTogether),
            startedOn: s.startedOnIso,
            nextAnniversaryYears: Int(s.nextAnniversaryYears),
            nextAnniversaryDate: s.nextAnniversaryIso,
            daysUntilNextAnniversary: Int(s.daysUntilNextAnniversary),
            progressToNextAnniversary: s.progressToNextAnniversary
        )
    }
}
