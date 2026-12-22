import Foundation
import Testing
@testable import Untak

@MainActor
struct ItemListTests {
    let now = Date.now

    @Test func newItemAppearsInTheListItWasAddedFrom() {
        for section in SidebarSection.allCases {
            guard let item = section.newItem() else { continue }
            #expect(section.items(from: [item], now: now).count == 1, "\(section)")
        }
    }

    @Test func snoozedItemMovesToSnoozedUntilItsDay() {
        let item = WorkItem(title: "a", status: .committed)
        item.isBlocked = true
        item.lastTouchedAt = now.addingTimeInterval(-10 * 86_400)
        item.snooze(days: 1, now: now)

        #expect(SidebarSection.now.items(from: [item], now: now).isEmpty)
        #expect(SidebarSection.snoozed.items(from: [item], now: now) == [item])
        #expect(PrioritizationEngine.forgotten([item], now: now).isEmpty)

        let later = now.addingTimeInterval(2 * 86_400)
        #expect(SidebarSection.now.items(from: [item], now: later) == [item])
        #expect(SidebarSection.snoozed.items(from: [item], now: later).isEmpty)
    }
}
