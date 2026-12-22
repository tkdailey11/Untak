import Foundation
import SwiftData
import Testing
@testable import Untak

@MainActor @Suite struct CaptureApplyTests {
    func container() throws -> ModelContext {
        ModelContext(try ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self,
                                        configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }

    func action(_ kind: ActionKind, _ title: String, status: StatusChoice = .unchanged, project: String = "", waitingOn: String = "", focus: Bool = false, note: String = "") -> CaptureAction {
        CaptureAction(action: kind, title: title, status: status, kind: .unchanged, priority: .unchanged, waitingOn: waitingOn, due: "", project: project, note: note, makeFocus: focus)
    }

    @Test func createWaitingThenComplete() throws {
        let ctx = try container()
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "Answer from Brian", waitingOn: "Brian")], reply: "ok"), rawText: "waiting on an answer from Brian", in: ctx)
        var items = try ctx.fetch(FetchDescriptor<WorkItem>())
        #expect(items.first?.status == .waiting)
        _ = try CaptureApplier.apply(.init(actions: [action(.complete, "answer from brian")], reply: "ok"), rawText: "got it", in: ctx)
        items = try ctx.fetch(FetchDescriptor<WorkItem>())
        #expect(items.count == 1 && items[0].status == .done)
    }

    @Test func focusProjectIsExclusive() throws {
        let ctx = try container()
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "A", project: "SU8", focus: true)], reply: ""), rawText: "SU8 is the priority", in: ctx)
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "B", project: "DDM", focus: true)], reply: ""), rawText: "DDM is the priority", in: ctx)
        let focus = try ctx.fetch(FetchDescriptor<Project>()).filter(\.isCurrentFocus)
        #expect(focus.map(\.name) == ["DDM"])
    }

    @Test func emptyActionsFallBackToCaptured() throws {
        let ctx = try container()
        _ = try CaptureApplier.apply(.init(actions: [], reply: ""), rawText: "random thought", in: ctx)
        #expect(try ctx.fetch(FetchDescriptor<WorkItem>()).first?.status == .captured)
    }

    @Test func completeWithoutMatchCreatesNothing() throws {
        let ctx = try container()
        _ = try CaptureApplier.apply(.init(actions: [action(.complete, "enrollment issue")], reply: ""), rawText: "I finished the enrollment issue", in: ctx)
        #expect(try ctx.fetch(FetchDescriptor<WorkItem>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<Capture>()).count == 1)
    }

    @Test func focusMessageSetsProjectWithoutItem() throws {
        let ctx = try container()
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "SU8", focus: true)], reply: ""), rawText: "SU8 is the priority now", in: ctx)
        #expect(try ctx.fetch(FetchDescriptor<WorkItem>()).isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<Project>()).first?.isCurrentFocus == true)
    }

    @Test func invented_priorityIgnored() throws {
        let ctx = try container()
        var a = action(.create, "Investigate DDM")
        a.priority = .high
        _ = try CaptureApplier.apply(.init(actions: [a], reply: ""), rawText: "Need to investigate whether DDM handles X", in: ctx)
        #expect(try ctx.fetch(FetchDescriptor<WorkItem>()).first?.priority == .normal)
    }

    @Test func ungroundedProjectAndWaitingAreIgnored() throws {
        let ctx = try container()
        var a = action(.create, "App Attest for registration", status: .waiting, project: "SU8", waitingOn: "Brian")
        a.kind = .idea
        _ = try CaptureApplier.apply(.init(actions: [a], reply: ""), rawText: "Maybe App Attest could help registration", in: ctx)
        let item = try #require(try ctx.fetch(FetchDescriptor<WorkItem>()).first)
        #expect(item.project == nil && item.waitingOn == nil && item.status == .captured)
    }

    @Test func urgentTaskIsNotMistakenForAFocusChange() throws {
        let ctx = try container()
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "SU8", project: "SU8", focus: true)], reply: ""),
                                     rawText: "I need to get the HTTP issue for SU8 fixed ASAP", in: ctx)
        let item = try #require(try ctx.fetch(FetchDescriptor<WorkItem>()).first)
        #expect(item.title == "Get the HTTP issue for SU8 fixed ASAP")
        #expect(item.priority == .urgent)
        #expect(try ctx.fetch(FetchDescriptor<Project>()).allSatisfy { !$0.isCurrentFocus })
    }

    @Test func newTaskNeverBlocksAnotherItem() throws {
        let ctx = try container()
        let existing = WorkItem(title: "SU8", status: .actionable)
        ctx.insert(existing)
        _ = try CaptureApplier.apply(.init(actions: [action(.block, "SU8")], reply: ""),
                                     rawText: "I need to make sure the SU8 rc has been released", in: ctx)
        let items = try ctx.fetch(FetchDescriptor<WorkItem>())
        #expect(items.count == 2 && !existing.isBlocked)
    }

    @Test func newTaskWithUnmatchedCompleteIsStillSaved() throws {
        let ctx = try container()
        let reply = try CaptureApplier.apply(.init(actions: [action(.complete, "review my email inbox")], reply: ""),
                                             rawText: "At some point I need to review my email inbox", in: ctx).reply
        #expect(try ctx.fetch(FetchDescriptor<WorkItem>()).map(\.title) == ["Review my email inbox"])
        #expect(reply == "Captured \"Review my email inbox\" as actionable.")
    }

    @Test func oneWordTitleDoesNotMatchByContainment() throws {
        #expect(CaptureApplier.find("Release SU8 installer", in: [WorkItem(title: "SU8")]) == nil)
        #expect(CaptureApplier.find("enrollment issue", in: [WorkItem(title: "Fix enrollment issue")]) != nil)
    }

    @Test func productNamesAreNotDates() throws {
        #expect(!CaptureApplier.impliesDate("Get the SU8 issue fixed"))
        #expect(!CaptureApplier.impliesDate("I need to decide on the HTTP2 marker"))
        for text in ["ship it by Friday", "review on Dec 3", "due 12/28", "meet on the 3rd"] {
            #expect(CaptureApplier.impliesDate(text), "\(text)")
        }
    }

    @Test func inventedTitleWordsFallBackToTheMessage() throws {
        let ctx = try container()
        let message = "Waiting on Brian for an answer about the enrollment issue"
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "Waiting on Brian for the cert answer", waitingOn: "Brian")], reply: ""),
                                     rawText: message, in: ctx)
        _ = try CaptureApplier.apply(.init(actions: [action(.complete, "enrollment issue")], reply: ""),
                                     rawText: "I finished the enrollment issue", in: ctx)
        let items = try ctx.fetch(FetchDescriptor<WorkItem>())
        #expect(items.map(\.title) == [message])
        #expect(items.first?.status == .done)
    }

    @Test func rewordedTitlesAreKept() throws {
        #expect(CaptureApplier.grounded(title: "Investigate DDM handling of restrictions",
                                        in: "Need to investigate whether DDM handles app install restrictions") != nil)
    }
}
