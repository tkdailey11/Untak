import Foundation

public enum ItemStatus: String, Codable, CaseIterable, Sendable {
    case captured, actionable, committed, waiting, someday, done, dropped

    public var isActive: Bool { self != .done && self != .dropped }
}

public enum ItemKind: String, Codable, CaseIterable, Sendable {
    case task, investigation, idea, decision, context
}

public enum ItemPriority: Int, Codable, CaseIterable, Sendable, Comparable {
    case low = 0, normal, high, urgent

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum EntryType: String, Codable, CaseIterable, Sendable {
    case note, tried, learned, question, decision, update
}
