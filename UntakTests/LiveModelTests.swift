import Foundation
import SwiftData
import Testing
@testable import Untak

@MainActor @Suite struct LiveModelTests {
    /// Manual: UNTAK_LIVE=1 swift test --filter LiveModelTests
    @Test(.enabled(if: ProcessInfo.processInfo.environment["UNTAK_LIVE"] != nil)) func replayExamples() async throws {
        print("AVAILABILITY:", AIAvailability.message ?? "available")
        let ctx = ModelContext(try ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self,
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        for m in ["Need to investigate whether DDM handles app install restrictions",
                  "SU8 is the priority now",
                  "Waiting on Brian for an answer about the enrollment issue",
                  "Maybe App Attest could help registration",
                  "I finished the enrollment issue",
                  "I need to get the HTTP/HTTPS issue for SU8 fixed ASAP",
                  "I need to make sure the agentless rc has been released to EA",
                  "At some point I need to review my email inbox",
                  "Test RC for SU8"] {
            let reply = await CaptureService.capture(m, in: ctx)?.reply ?? ""
            print("YOU:", m, "\nBOT:", reply)
        }
        for i in try ctx.fetch(FetchDescriptor<WorkItem>()) {
            print("ITEM:", i.title, "|", i.status, i.kind, i.priority, i.project?.name ?? "-", i.waitingOn ?? "-")
        }
        print("NEXT:", await AdvisorService.whatNext(items: try ctx.fetch(FetchDescriptor<WorkItem>())))
    }
}

@MainActor @Suite struct LiveSummaryTests {
    /// Manual: UNTAK_LIVE=1 swift test --filter LiveSummaryTests
    @Test(.enabled(if: ProcessInfo.processInfo.environment["UNTAK_LIVE"] != nil)) func summaries() async throws {
        let ctx = ModelContext(try ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self,
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        func add(_ title: String, _ status: ItemStatus, _ kind: ItemKind = .task, daysAgo: Double, waitingOn: String? = nil, blocked: String? = nil, note: String? = nil) {
            let i = WorkItem(title: title, kind: kind, status: status)
            ctx.insert(i)
            i.waitingOn = waitingOn
            if let blocked { i.isBlocked = true; i.blockedReason = blocked }
            if let note { i.addEntry(note, type: .learned) }
            i.lastTouchedAt = .now.addingTimeInterval(-daysAgo * 86_400)
        }
        add("Cert answer from Brian", .waiting, daysAgo: 6, waitingOn: "Brian")
        add("Investigate DDM app install restrictions", .committed, .investigation, daysAgo: 4, note: "Restrictions payload only covers managed apps")
        add("SU8 installer signing", .committed, daysAgo: 1, blocked: "signing certs")
        add("Fix enrollment issue", .done, daysAgo: 0.5)
        add("App Attest for registration", .someday, .idea, daysAgo: 10)
        let items = try ctx.fetch(FetchDescriptor<WorkItem>())
        print("FORGETTING:\n", await AdvisorService.forgetting(items: items))
        print("DAILY:\n", await AdvisorService.checkpoint(items: items, days: 1))
        print("WEEKLY:\n", await AdvisorService.checkpoint(items: items, days: 7))
    }
}
