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
        _ = try CaptureApplier.apply(.init(actions: [action(.complete, "answer from brian")], reply: "ok"), rawText: "got the answer", in: ctx)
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

@MainActor @Suite struct RelatedItemTests {
    let context: ModelContext
    let project = Project(name: "SU8")
    let logs = WorkItem(title: "Analyze Brian logs", status: .actionable)

    init() throws {
        context = ModelContext(try ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self,
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        context.insert(project)
        context.insert(logs)
        logs.project = project
    }

    func apply(_ kind: ActionKind, _ title: String, _ text: String, note: String = "", current: Project? = nil) throws -> Capture {
        let action = CaptureAction(action: kind, title: title, status: .unchanged, kind: .unchanged, priority: .unchanged,
                                   waitingOn: "", due: "", project: "", note: note, makeFocus: false)
        return try CaptureApplier.apply(.init(actions: [action], reply: ""), rawText: text, in: context, project: current).capture
    }

    func items() throws -> [WorkItem] { try context.fetch(FetchDescriptor<WorkItem>()) }

    @Test func relatedMessageBecomesItsOwnItemInTheSameProject() throws {
        let capture = try apply(.update, "Analyze Brian logs", "I need to send Brian the log summary")
        #expect(try items().count == 2)
        #expect(logs.title == "Analyze Brian logs" && logs.entries.isEmpty)
        let offer = try #require(CaptureApplier.mergeOffer(for: capture, in: try items()))
        #expect(offer.related === logs && offer.new.project === project)
    }

    @Test func mergingFoldsTheNewItemIntoTheRelatedOne() throws {
        let capture = try apply(.update, "Analyze Brian logs", "Brian sent a second log file")
        try CaptureApplier.merge(capture, in: context)
        #expect(try items() == [logs])
        #expect(logs.entries.map(\.text) == ["Brian sent a second log file"])
        #expect(capture.itemIDs == [logs.id] && capture.newItemID == nil)
    }

    @Test func explicitNotesAndCompletionsStillApplyDirectly() throws {
        _ = try apply(.addEntry, "Analyze Brian logs", "Tried filtering the logs, no change", note: "Filtering: no change")
        #expect(try items().count == 1 && logs.entries.count == 1)
        _ = try apply(.complete, "Analyze Brian logs", "I finished the log analysis")
        #expect(try items().count == 1 && logs.status == .done)
    }

    @Test func namingAProjectOrTypingInsideOneFilesTheItem() throws {
        _ = try apply(.create, "Write release notes", "Write release notes for su8")
        _ = try apply(.create, "Order hardware", "Order hardware", current: project)
        _ = try apply(.create, "Add tests", "Add tests")
        let byTitle = Dictionary(uniqueKeysWithValues: try items().map { ($0.title, $0.project?.name) })
        #expect(byTitle["Write release notes"] == "SU8")
        #expect(byTitle["Order hardware"] == "SU8")
        #expect(byTitle["Add tests"] == .some(nil))
    }

    @Test(arguments: [ActionKind.complete, .drop, .unblock, .block])
    func shortMessageIsSavedWhenTheModelMisreadsIt(_ misread: ActionKind) throws {
        let capture = try apply(misread, "Test RC", "Test RC for SU8")
        let new = try #require(try items().first { $0 !== logs })
        #expect(new.title == "Test RC for SU8" && new.project === project && new.status != .done && !new.isBlocked)
        #expect(!capture.reply.contains("couldn't find"))
    }

    @Test func misreadNeverChangesAnExistingItem() throws {
        _ = try apply(.complete, "Analyze Brian logs", "Analyze the new logs")
        #expect(logs.status == .actionable)
        #expect(try items().count == 2)
    }

    @Test func projectNamesMatchWholeWordsOnly() {
        #expect(!Project(name: "DD").matches("add a test"))
        #expect(Project(name: "SU8").matches("the SU8, then"))
    }

    @Test func checkpointGroupsByProject() {
        let other = WorkItem(title: "Loose end", status: .actionable)
        let text = Summaries.checkpoint([logs, other], days: 1)
        #expect(text.hasPrefix("— SU8 —"))
        #expect(text.contains("— No project —"))
    }
}
