import Foundation
import SwiftData

@Model
public final class WorkItem {
    public var id = UUID()
    public var title: String
    public var summary: String = ""
    public var kind: ItemKind = ItemKind.task
    public var status: ItemStatus = ItemStatus.captured
    public var priority: ItemPriority = ItemPriority.normal
    public var dueDate: Date?
    public var waitingOn: String?
    public var isBlocked = false
    public var blockedReason: String?
    public var snoozeUntil: Date?
    public var createdAt = Date.now
    public var updatedAt = Date.now
    public var lastTouchedAt = Date.now
    public var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \Entry.item)
    public var entries: [Entry] = []

    public init(title: String, kind: ItemKind = .task, status: ItemStatus = .captured, priority: ItemPriority = .normal) {
        self.title = title
        self.kind = kind
        self.status = status
        self.priority = priority
    }

    public func touch(_ date: Date = .now) {
        updatedAt = date
        lastTouchedAt = date
    }

    public func isSnoozed(at now: Date = .now) -> Bool {
        snoozeUntil.map { $0 > now } ?? false
    }

    /// Hidden until the start of the day `days` from now.
    public func snooze(days: Int, now: Date = .now, calendar: Calendar = .current) {
        snoozeUntil = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now))
        updatedAt = now
    }

    public func addEntry(_ text: String, type: EntryType = .note, at date: Date = .now) {
        entries.append(Entry(text: text, type: type, createdAt: date))
        touch(date)
    }
}

@Model
public final class Entry {
    public var text: String
    public var type: EntryType = EntryType.note
    public var createdAt = Date.now
    public var item: WorkItem?

    public init(text: String, type: EntryType = .note, createdAt: Date = .now) {
        self.text = text
        self.type = type
        self.createdAt = createdAt
    }
}

@Model
public final class Project {
    public var name: String
    public var aliases: [String] = []
    public var isCurrentFocus = false

    @Relationship(inverse: \WorkItem.project)
    public var items: [WorkItem] = []

    public init(name: String, aliases: [String] = []) {
        self.name = name
        self.aliases = aliases
    }

    /// Makes `project` the only focus; nil clears it.
    public static func setFocus(_ project: Project?, among all: [Project]) {
        for p in all { p.isCurrentFocus = p === project }
    }

    /// The project with this name (ignoring case), or a new one. Nil for a blank name.
    public static func named(_ name: String, among all: [Project], in context: ModelContext) -> Project? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let p = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return p }
        let p = Project(name: name)
        context.insert(p)
        return p
    }

    public func matches(_ text: String) -> Bool {
        // Whole words, so a project called "DD" isn't found inside "add".
        ([name] + aliases).contains { candidate in
            !candidate.isEmpty && text.range(of: "(?<![A-Za-z0-9])\(NSRegularExpression.escapedPattern(for: candidate))(?![A-Za-z0-9])",
                                             options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}

@Model
public final class Capture {
    public var text: String
    public var reply: String = ""
    public var isUser = true
    public var createdAt = Date.now
    public var itemIDs: [UUID] = []
    /// While both are set, the reply offers to fold the new item into the related one.
    public var newItemID: UUID?
    public var relatedItemID: UUID?

    public init(text: String, reply: String = "", isUser: Bool = true, itemIDs: [UUID] = []) {
        self.text = text
        self.reply = reply
        self.isUser = isUser
        self.itemIDs = itemIDs
    }
}
