import Foundation
import Testing
@testable import UntakCore

@Suite struct PrioritizationEngineTests {
    @Test func blockedTopPriorityIsBypassedButReported() {
        let blocked = WorkItem(title: "SU8", status: .committed, priority: .urgent)
        blocked.isBlocked = true
        let other = WorkItem(title: "Docs", status: .actionable, priority: .normal)
        let rec = PrioritizationEngine.recommend(from: [blocked, other])
        #expect(rec?.item.title == "Docs")
        #expect(rec?.bypassedBlocked?.title == "SU8")
    }

    @Test func dueSoonBeatsNormal() {
        let a = WorkItem(title: "A", status: .actionable)
        let b = WorkItem(title: "B", status: .actionable)
        b.dueDate = Date.now.addingTimeInterval(3600)
        #expect(PrioritizationEngine.rank([a, b]).first?.title == "B")
    }

    @Test func focusProjectBoosts() {
        let p = Project(name: "SU8"); p.isCurrentFocus = true
        let a = WorkItem(title: "A", status: .actionable)
        let b = WorkItem(title: "B", status: .actionable); b.project = p
        #expect(PrioritizationEngine.rank([a, b]).first?.title == "B")
    }

    @Test func excludesWaitingSomedayDoneSnoozed() {
        let items = [
            WorkItem(title: "w", status: .waiting), WorkItem(title: "s", status: .someday),
            WorkItem(title: "d", status: .done),
        ]
        let sn = WorkItem(title: "sn", status: .actionable); sn.snoozeUntil = .now.addingTimeInterval(9999)
        #expect(PrioritizationEngine.rank(items + [sn]).isEmpty)
    }

    @Test func forgottenFindsStaleWaiting() {
        let w = WorkItem(title: "Brian", status: .waiting)
        w.lastTouchedAt = .now.addingTimeInterval(-5 * 86_400)
        #expect(PrioritizationEngine.forgotten([w]).count == 1)
    }
}
