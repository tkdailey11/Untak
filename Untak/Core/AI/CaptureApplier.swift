import Foundation
import SwiftData

/// Applies model output to SwiftData. Kept free of the model so it is unit-testable.
@MainActor
public enum CaptureApplier {
    /// `current` is the project the message was typed under, if any.
    @discardableResult
    public static func apply(_ result: CaptureResult, rawText: String, in context: ModelContext, project current: Project? = nil, now: Date = .now) throws -> (items: [WorkItem], reply: String, capture: Capture) {
        var touched: [WorkItem] = []
        var created: [WorkItem] = []
        var offer: (new: WorkItem, related: WorkItem)?
        var handled = false
        var notes: [String] = []
        let items = try context.fetch(FetchDescriptor<WorkItem>())
        var projects = try context.fetch(FetchDescriptor<Project>())

        // "I need to…" must end up on a list, whatever the model makes of it.
        let task = newTaskTitle(in: rawText)
        var focused = false

        // Don't finish, drop or block anything the message didn't ask to. If that's all the
        // model came up with, the message is something new.
        var actions = result.actions.filter { supports($0.action, rawText) }
        if actions.isEmpty, var first = result.actions.first {
            first.action = .create
            first.title = "" // the user's words, not the model's reading of them
            actions = [first]
        }

        for a in actions {
            var title = a.title.trimmingCharacters(in: .whitespacesAndNewlines)
            // A project name alone isn't a title for the task.
            if title.isEmpty || isProjectName(title, a, projects) { title = task ?? rawText }

            // "X is the priority now" sets the focus project; it is not an item.
            if a.makeFocus, impliesFocus(rawText), let name = grounded(clean(a.project) ?? clean(title), in: rawText, projects: projects) {
                let p = project(named: name, in: &projects, context: context)
                for other in projects where other !== p { other.isCurrentFocus = false }
                p.isCurrentFocus = true
                handled = true
                focused = true
                notes.append("\(p.name) is now your focus.")
                continue
            }

            var item = find(title, in: items.filter { $0.status.isActive || a.action == .update }) ?? find(title, in: items)
            // Related isn't the same: keep the message as its own item and offer to merge.
            var related: WorkItem?
            if let match = item, match.status.isActive, [.create, .update, .addEntry].contains(a.action),
               !namesExplicitly(match, a.action, in: rawText) {
                related = match
                item = nil
            }

            if let related {
                let new = WorkItem(title: task ?? rawText)
                context.insert(new)
                new.project = related.project
                item = new
                created.append(new)
                if offer == nil { offer = (new, related) }
            } else if item == nil {
                // Never invent an item just to complete, drop or unblock it.
                guard [.create, .update, .addEntry, .block].contains(a.action) else {
                    handled = true
                    notes.append("I couldn't find an item matching \"\(title)\".")
                    continue
                }
                let new = WorkItem(title: grounded(title: title, in: rawText) ?? task ?? rawText)
                context.insert(new)
                item = new
                created.append(new)
            } else if a.action == .create, item!.status.isActive == false {
                let new = WorkItem(title: grounded(title: title, in: rawText) ?? task ?? rawText)
                context.insert(new)
                item = new
                created.append(new)
            }
            guard let item else { continue }

            let waitingCue = impliesWaiting(rawText)
            if let s = ItemStatus(rawValue: a.status.rawValue), s != .waiting || waitingCue { item.status = s }
            if let k = ItemKind(rawValue: a.kind.rawValue) { item.kind = k }
            if impliesPriority(rawText), let p = ["low": ItemPriority.low, "normal": .normal, "high": .high, "urgent": .urgent][a.priority.rawValue] { item.priority = p }
            if waitingCue, let w = clean(a.waitingOn) { item.waitingOn = w; item.status = .waiting }
            if impliesDate(rawText), let d = parseDate(clean(a.due) ?? "") { item.dueDate = d }
            if let name = grounded(clean(a.project), in: rawText, projects: projects) { item.project = project(named: name, in: &projects, context: context) }
            if task != nil {
                if impliesUrgency(rawText) { item.priority = .urgent }
                if item.status == .captured { item.status = .actionable }
            }
            switch a.action {
            case .complete: item.status = .done; item.isBlocked = false
            case .drop: item.status = .dropped
            case .block: item.isBlocked = true; item.blockedReason = a.note.isEmpty ? nil : a.note
            case .unblock: item.isBlocked = false; item.blockedReason = nil
            case .addEntry: if !a.note.isEmpty && related == nil { item.addEntry(a.note) }
            case .create, .update: break
            }
            item.touch(now)
            touched.append(item)
            notes.append(describe(related == nil ? a.action : .create, item))
        }

        if let task, touched.isEmpty, !(focused && rawText.localizedCaseInsensitiveContains("focus")) {
            let item = WorkItem(title: task, status: .actionable)
            context.insert(item)
            if impliesUrgency(rawText) { item.priority = .urgent }
            touched.append(item)
            created.append(item)
            notes.removeAll { $0.hasPrefix("I couldn't find") }
            notes.append(describe(.create, item))
        }

        if touched.isEmpty && !handled {
            let item = WorkItem(title: rawText)
            context.insert(item)
            touched.append(item)
            created.append(item)
        }
        // Naming a project files new items under it; so does typing inside one.
        let named = projects.first { $0.matches(rawText) }
        for item in created {
            if let project = named ?? current ?? item.project { item.project = project }
        }
        if touched.isEmpty && notes.isEmpty { notes.append("Saved as captured.") }
        if task == nil && touched.count == 1 && result.actions.isEmpty { notes = ["Saved as captured."] }
        let reply = notes.joined(separator: " ")
        let capture = Capture(text: rawText, reply: reply, itemIDs: touched.map(\.id))
        capture.newItemID = offer?.new.id
        capture.relatedItemID = offer?.related.id
        context.insert(capture)
        try context.save()
        return (touched, reply, capture)
    }

    /// The items a capture could still merge; nil once merged or if either is gone.
    static func mergeOffer(for capture: Capture, in items: [WorkItem]) -> (new: WorkItem, related: WorkItem)? {
        guard let new = items.first(where: { $0.id == capture.newItemID }),
              let related = items.first(where: { $0.id == capture.relatedItemID }) else { return nil }
        return (new, related)
    }

    /// Folds the new item into the related one as a note.
    static func merge(_ capture: Capture, in context: ModelContext) throws {
        let items = try context.fetch(FetchDescriptor<WorkItem>())
        guard let (new, related) = mergeOffer(for: capture, in: items) else { return }
        related.addEntry(capture.text)
        for entry in new.entries { entry.item = related }
        capture.itemIDs = capture.itemIDs.map { $0 == new.id ? related.id : $0 }
        capture.newItemID = nil
        capture.relatedItemID = nil
        capture.reply = "Added to \"\(related.title)\"."
        context.delete(new)
        try context.save()
    }

    /// A change goes straight to an existing item only when the message says which.
    static func namesExplicitly(_ item: WorkItem, _ action: ActionKind, in text: String) -> Bool {
        if item.title.contains(" ") && text.localizedCaseInsensitiveContains(item.title) && newTaskTitle(in: text) == nil { return true }
        let noteCues = ["tried", "found", "learned", "decided", "turns out", "realized", "note:"]
        return action == .addEntry && newTaskTitle(in: text) == nil && noteCues.contains { text.localizedCaseInsensitiveContains($0) }
    }

    /// The model often invents a priority; only honor one when the message signals it.
    static func impliesPriority(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["priority", "urgent", "asap", "important", "critical", "blocker", "high", "low", "can wait", "not a rush", "no rush", "before", "today", "tomorrow"]
            .contains { t.contains($0) }
    }

    /// The task itself when the message states one ("I need to X" -> "X"), else nil.
    static func newTaskTitle(in text: String) -> String? {
        let negated = ["no need", "don't need", "don’t need", "no longer need"]
        guard !negated.contains(where: text.localizedCaseInsensitiveContains) else { return nil }
        let cues = ["i need to ", "need to ", "i have to ", "i should ", "i've got to ", "i gotta ", "i want to ", "remind me to "]
        for cue in cues {
            guard let range = text.range(of: cue, options: .caseInsensitive) else { continue }
            let rest = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !rest.isEmpty else { return nil }
            return rest.prefix(1).uppercased() + rest.dropFirst()
        }
        return nil
    }

    /// Whether the message itself asks for a state change. Creating and updating always pass.
    static func supports(_ action: ActionKind, _ text: String) -> Bool {
        let cues: [String]
        switch action {
        case .create, .update, .addEntry: return true
        case .block: cues = ["block", "stuck", "waiting", "can't", "cannot", "depends on", "held up", "on hold"]
        case .unblock: cues = ["unblock", "no longer blocked"]
        case .complete: cues = ["finished", "completed", "done", "i fixed", "i released", "resolved", "shipped", "closed", "merged", "wrapped up", "got the"]
        case .drop: cues = ["drop", "cancel", "no longer"]
        }
        return cues.contains { text.localizedCaseInsensitiveContains($0) }
    }

    static func impliesFocus(_ text: String) -> Bool {
        ["focus", "the priority", "top priority", "priority now"].contains { text.localizedCaseInsensitiveContains($0) }
    }

    static func impliesUrgency(_ text: String) -> Bool {
        ["asap", "urgent", "critical"].contains { text.localizedCaseInsensitiveContains($0) }
    }

    static func isProjectName(_ title: String, _ action: CaptureAction, _ projects: [Project]) -> Bool {
        let names = projects.flatMap { [$0.name] + $0.aliases } + [action.project]
        return names.contains { $0.caseInsensitiveCompare(title) == .orderedSame }
    }

    static func impliesDate(_ text: String) -> Bool {
        let t = text.lowercased()
        let cues = ["today", "tomorrow", "tonight", "eod", "end of", "next week", "this week", "by ", "before ", "due", "deadline",
                    "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        // Whole words only, so "SU8" isn't a day number and "decide" isn't December.
        let month = #"\b(jan(uary)?|feb(ruary)?|mar(ch)?|apr(il)?|june?|july?|aug(ust)?|sep(t(ember)?)?|oct(ober)?|nov(ember)?|dec(ember)?)\b|\bmay \d"#
        let numericDate = #"\b\d{1,2}(/\d{1,2}|st|nd|rd|th)\b|\b\d{4}-\d{2}-\d{2}\b"#
        return cues.contains { t.contains($0) }
            || [month, numericDate].contains { t.range(of: $0, options: .regularExpression) != nil }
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

    /// The model's title, unless it brings in words the message never used (it copies from
    /// the prompt's examples). Endings may differ: "handling" matches "handles".
    static func grounded(title: String, in text: String) -> String? {
        func words(_ s: String) -> [String] {
            s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let said = words(text)
        let invented = words(title).contains { word in
            word.count >= 4 && !said.contains { $0.hasPrefix(word.prefix(5)) }
        }
        return title.isEmpty || invented ? nil : title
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

    /// Exact (case-insensitive) match first, then containment either way. A one-word title
    /// such as "SU8" is too vague to match by containment.
    static func find(_ title: String, in items: [WorkItem]) -> WorkItem? {
        let t = title.lowercased()
        guard !t.isEmpty else { return nil }
        return items.first { $0.title.lowercased() == t }
            ?? items.first {
                let other = $0.title.lowercased()
                let shorter = other.count < t.count ? other : t
                return shorter.contains(" ") && (other.contains(t) || t.contains(other))
            }
    }

    static func parseDate(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        return try? Date(s, strategy: .iso8601.year().month().day())
    }
}
