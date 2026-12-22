import Foundation
import SwiftData

/// Applies model output to SwiftData. Kept free of the model so it is unit-testable.
@MainActor
public enum CaptureApplier {
    public static func apply(_ result: CaptureResult, rawText: String, in context: ModelContext, now: Date = .now) throws -> (items: [WorkItem], reply: String) {
        var touched: [WorkItem] = []
        var handled = false
        var notes: [String] = []
        let items = try context.fetch(FetchDescriptor<WorkItem>())
        var projects = try context.fetch(FetchDescriptor<Project>())

        for a in result.actions {
            let title = a.title.trimmingCharacters(in: .whitespacesAndNewlines)

            // "X is the priority now" sets the focus project; it is not an item.
            if a.makeFocus, let name = grounded(clean(a.project) ?? clean(title), in: rawText, projects: projects) {
                let p = project(named: name, in: &projects, context: context)
                for other in projects where other !== p { other.isCurrentFocus = false }
                p.isCurrentFocus = true
                handled = true
                notes.append("\(p.name) is now your focus.")
                continue
            }

            var item = find(title, in: items.filter { $0.status.isActive || a.action == .update }) ?? find(title, in: items)

            if item == nil {
                // Never invent an item just to complete, drop or unblock it.
                guard [.create, .update, .addEntry, .block].contains(a.action) else {
                    handled = true
                    notes.append("I couldn't find an item matching \"\(title)\".")
                    continue
                }
                let new = WorkItem(title: title.isEmpty ? rawText : title)
                context.insert(new)
                item = new
            } else if a.action == .create, item!.status.isActive == false {
                let new = WorkItem(title: title)
                context.insert(new)
                item = new
            }
            guard let item else { continue }

            let waitingCue = impliesWaiting(rawText)
            if let s = ItemStatus(rawValue: a.status.rawValue), s != .waiting || waitingCue { item.status = s }
            if let k = ItemKind(rawValue: a.kind.rawValue) { item.kind = k }
            if impliesPriority(rawText), let p = ["low": ItemPriority.low, "normal": .normal, "high": .high, "urgent": .urgent][a.priority.rawValue] { item.priority = p }
            if waitingCue, let w = clean(a.waitingOn) { item.waitingOn = w; item.status = .waiting }
            if impliesDate(rawText), let d = parseDate(clean(a.due) ?? "") { item.dueDate = d }
            if let name = grounded(clean(a.project), in: rawText, projects: projects) { item.project = project(named: name, in: &projects, context: context) }
            switch a.action {
            case .complete: item.status = .done; item.isBlocked = false
            case .drop: item.status = .dropped
            case .block: item.isBlocked = true; item.blockedReason = a.note.isEmpty ? nil : a.note
            case .unblock: item.isBlocked = false; item.blockedReason = nil
            case .addEntry: if !a.note.isEmpty { item.addEntry(a.note) }
            case .create, .update: break
            }
            item.touch(now)
            touched.append(item)
            notes.append(describe(a.action, item))
        }

        if touched.isEmpty && !handled {
            let item = WorkItem(title: rawText)
            context.insert(item)
            touched.append(item)
        }
        if touched.isEmpty && notes.isEmpty { notes.append("Saved as captured.") }
        if touched.count == 1 && result.actions.isEmpty { notes = ["Saved as captured."] }
        let reply = notes.joined(separator: " ")
        context.insert(Capture(text: rawText, reply: reply, itemIDs: touched.map(\.id)))
        try context.save()
        return (touched, reply)
    }

    /// The model often invents a priority; only honor one when the message signals it.
    static func impliesPriority(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["priority", "urgent", "asap", "important", "critical", "blocker", "high", "low", "can wait", "not a rush", "no rush", "before", "today", "tomorrow"]
            .contains { t.contains($0) }
    }

    static func impliesDate(_ text: String) -> Bool {
        let t = text.lowercased()
        let cues = ["today", "tomorrow", "tonight", "eod", "end of", "next week", "this week", "by ", "before ", "due", "deadline",
                    "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
                    "jan", "feb", "mar", "apr", "may ", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return cues.contains { t.contains($0) } || t.contains(where: \.isNumber)
    }

    static func describe(_ action: ActionKind, _ item: WorkItem) -> String {
        let t = "\"\(item.title)\""
        switch action {
        case .complete: return "Marked \(t) done."
        case .drop: return "Dropped \(t)."
        case .block: return "Marked \(t) blocked."
        case .unblock: return "Unblocked \(t)."
        case .addEntry: return "Added a note to \(t)."
        case .create: return "Captured \(t) as \(item.status.rawValue)."
        case .update: return "Updated \(t) (\(item.status.rawValue))."
        }
    }

    static func impliesWaiting(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["wait", "hear back", "depends on", "blocked on", "need an answer", "follow up with", "get back to me"].contains { t.contains($0) }
    }

    /// A project name from the model is only trusted if the user's message actually says it.
    static func grounded(_ name: String?, in text: String, projects: [Project]) -> String? {
        guard let name else { return nil }
        if text.localizedCaseInsensitiveContains(name) || projects.contains(where: { $0.matches(text) && $0.matches(name) }) { return name }
        return nil
    }

    static func project(named name: String, in projects: inout [Project], context: ModelContext) -> Project {
        if let p = projects.first(where: { $0.matches(name) || name.lowercased().contains($0.name.lowercased()) }) { return p }
        let n = Project(name: name)
        context.insert(n)
        projects.append(n)
        return n
    }

    /// Treats empty and placeholder strings from the model as absent.
    static func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["", "none", "n/a", "na", "null", "unknown", "empty", "candidate", "known projects", "projects so far", "existing items"].contains(t.lowercased()) ? nil : t
    }

    /// Exact (case-insensitive) match first, then containment either way.
    static func find(_ title: String, in items: [WorkItem]) -> WorkItem? {
        let t = title.lowercased()
        guard !t.isEmpty else { return nil }
        return items.first { $0.title.lowercased() == t }
            ?? items.first { $0.title.lowercased().contains(t) || t.contains($0.title.lowercased()) }
    }

    static func parseDate(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        return try? Date(s, strategy: .iso8601.year().month().day())
    }
}
