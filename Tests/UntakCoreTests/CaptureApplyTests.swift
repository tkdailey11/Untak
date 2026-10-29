import Foundation
import SwiftData
import Testing
@testable import UntakCore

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
        _ = try CaptureApplier.apply(.init(actions: [action(.create, "Answer from Brian", waitingOn: "Brian")], reply: "ok"), rawText: "waiting on Brian", in: ctx)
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
}
