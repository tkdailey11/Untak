import Foundation
import FoundationModels
import SwiftData

@MainActor
public enum AIAvailability {
    public static var message: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(let reason): "On-device model unavailable (\(reason)). Captures are saved as-is."
        }
    }
}

@MainActor
public enum CaptureService {
    /// Returns the saved message and its reply. Never throws away the user's text.
    @discardableResult
    public static func capture(_ text: String, in context: ModelContext, project: Project? = nil) async -> Capture? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard AIAvailability.message == nil else { return fallback(text, in: context, project: project) }
        do {
            let items = (try? context.fetch(FetchDescriptor<WorkItem>())) ?? []
            let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
            let session = LanguageModelSession(instructions: Prompts.capture)
            let prompt = """
            Today: \(Date.now.formatted(date: .abbreviated, time: .omitted))
            Projects so far: \(projects.isEmpty ? "(none)" : projects.map(\.name).joined(separator: ", "))
            Existing items:
            \(candidates(for: text, items: items, projects: projects).map { "- \($0.title) [\($0.status.rawValue)]" }.joined(separator: "\n").nonEmpty ?? "(none)")

            Message: \(text)
            """
            let result = try await session.respond(to: prompt, generating: CaptureResult.self).content
            return try CaptureApplier.apply(result, rawText: text, in: context, project: project).capture
        } catch {
            return fallback(text, in: context, project: project)
        }
    }

    private static func fallback(_ text: String, in context: ModelContext, project: Project?) -> Capture {
        let item = WorkItem(title: text)
        context.insert(item)
        item.project = project ?? (try? context.fetch(FetchDescriptor<Project>()))?.first { $0.matches(text) }
        let capture = Capture(text: text, reply: "Saved as captured.", itemIDs: [item.id])
        context.insert(capture)
        try? context.save()
        return capture
    }

    /// Cheap keyword overlap + recency so the small context window is never an issue.
    static func candidates(for text: String, items: [WorkItem], projects: [Project], limit: Int = 15) -> [WorkItem] {
        let words = Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
        func rank(_ i: WorkItem) -> Double {
            let hay = i.title.lowercased()
            var s = Double(words.filter { hay.contains($0) }.count) * 3
            if let p = i.project, p.matches(text) { s += 4 }
            if i.status.isActive { s += 1 }
            return s - i.lastTouchedAt.timeIntervalSinceNow.magnitude / 8_640_000
        }
        return Array(items.sorted { rank($0) > rank($1) }.prefix(limit))
    }
}

@MainActor
public enum AdvisorService {
    public static func whatNext(items: [WorkItem]) async -> String {
        guard let rec = PrioritizationEngine.recommend(from: items) else {
            return "Nothing actionable right now."
        }
        // Deterministic on purpose: the small model invented reasons and dates when asked to explain.
        return "Work on \"\(rec.item.title)\". " + reasons(for: rec).joined(separator: " ")
    }

    /// Facts come straight from stored fields so the model cannot invent dates or people.
    static func reasons(for rec: Recommendation) -> [String] {
        let i = rec.item
        var r: [String] = []
        if i.priority >= .high { r.append("It is \(i.priority) priority.") }
        if i.project?.isCurrentFocus == true, let p = i.project { r.append("\(p.name) is your current focus.") }
        if let d = i.dueDate { r.append("It is due \(d.formatted(date: .abbreviated, time: .omitted)).") }
        if let e = i.entries.max(by: { $0.createdAt < $1.createdAt }) { r.append("Last note: \(e.text.prefix(120)).") }
        if let b = rec.bypassedBlocked {
            r.append("\"\(b.title)\" is higher priority but blocked\(b.blockedReason.map { " (\($0))" } ?? ""), so it was skipped.")
        }
        if r.isEmpty { r.append("It is the best available item right now.") }
        return r
    }

    // Rendered deterministically: the small model invented items and padded empty sections.
    public static func forgetting(items: [WorkItem]) async -> String {
        Summaries.forgetting(items)
    }

    public static func checkpoint(items: [WorkItem], days: Int) async -> String {
        Summaries.checkpoint(items, days: days)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
