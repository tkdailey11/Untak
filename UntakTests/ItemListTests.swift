import Foundation
import SwiftData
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

@MainActor
struct ProjectAndNavigationTests {
    @Test func everyItemIsShownInTheListItOpens() {
        let done = WorkItem(title: "d", status: .done)
        let snoozed = WorkItem(title: "z", status: .committed)
        snoozed.snooze(days: 1)
        let blocked = WorkItem(title: "b", status: .captured)
        blocked.isBlocked = true
        let items = [done, snoozed, blocked, WorkItem(title: "s", status: .someday), WorkItem(title: "w", status: .waiting),
                     WorkItem(title: "i", kind: .investigation, status: .actionable), WorkItem(title: "n")]
        for item in items {
            #expect(SidebarSection.containing(item).items(from: items).contains(item), "\(item.title)")
        }
    }

    @Test func focusIsExclusiveAndClearable() {
        let a = Project(name: "SU8"), b = Project(name: "DDM")
        Project.setFocus(a, among: [a, b])
        Project.setFocus(b, among: [a, b])
        #expect(!a.isCurrentFocus && b.isCurrentFocus)
        Project.setFocus(nil, among: [a, b])
        #expect(!a.isCurrentFocus && !b.isCurrentFocus)
    }

    @Test func projectIsReusedByNameAndBlankIsIgnored() throws {
        let context = ModelContext(try ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self,
                                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let su8 = try #require(Project.named("SU8", among: [], in: context))
        #expect(Project.named(" su8 ", among: [su8], in: context) === su8)
        #expect(Project.named("  ", among: [su8], in: context) == nil)
    }
}
