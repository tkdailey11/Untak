import Foundation
import Testing
@testable import UntakCore

@Suite struct SummariesTests {
    let now = Date.now

    func item(_ title: String, _ status: ItemStatus, daysAgo: Double, kind: ItemKind = .task) -> WorkItem {
        let i = WorkItem(title: title, kind: kind, status: status)
        i.lastTouchedAt = now.addingTimeInterval(-daysAgo * 86_400)
        return i
    }

    @Test func forgettingListsOnlyRealQuietLoops() {
        let brian = item("Cert answer", .waiting, daysAgo: 6); brian.waitingOn = "Brian"
        let fresh = item("Fresh", .committed, daysAgo: 0.1)
        let out = Summaries.forgetting([brian, fresh], now: now)
        #expect(out == "• Cert answer — waiting on Brian, quiet 6 days")
    }

    @Test func checkpointOmitsEmptySectionsAndPlacesBlockers() {
        let cal = Calendar.current
        let done = item("Fix enrollment", .done, daysAgo: 0)
        let blocked = item("SU8 signing", .committed, daysAgo: 0); blocked.isBlocked = true; blocked.blockedReason = "certs"
        let out = Summaries.checkpoint([done, blocked], days: 1, now: now, calendar: cal)
        #expect(out.contains("Moved forward\n• Fix enrollment"))
        #expect(out.contains("Blockers\n• SU8 signing — certs"))
        #expect(!out.contains("Open work") && !out.contains("Waiting") && !out.contains("No specific"))
    }

    @Test func dailyWindowStartsAtMidnightWeeklyIncludesSixDaysBack() {
        let old = item("Old", .committed, daysAgo: 3)
        #expect(Summaries.checkpoint([old], days: 1, now: now) == "Nothing touched today.")
        #expect(Summaries.checkpoint([old], days: 7, now: now).contains("Old"))
    }

    @Test func learningsComeFromEntriesInWindow() {
        let i = item("DDM", .committed, daysAgo: 0, kind: .investigation)
        i.addEntry("Payload only covers managed apps", type: .learned, at: now)
        #expect(Summaries.checkpoint([i], days: 1, now: now).contains("• DDM: Payload only covers managed apps (learned)"))
    }
}
