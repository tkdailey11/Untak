import Foundation

public struct Recommendation {
    public let item: WorkItem
    public let score: Double
    /// A higher-priority item that was skipped because it is blocked.
    public let bypassedBlocked: WorkItem?
}

/// Deterministic ranking; the LLM only explains the result.
public enum PrioritizationEngine {
    public static func score(_ item: WorkItem, now: Date = .now) -> Double {
        var s = Double(item.priority.rawValue) * 10
        switch item.status {
        case .committed: s += 8
        case .actionable: s += 4
        case .waiting: s += 1
        case .captured: s += 1
        case .someday: s -= 20
        case .done, .dropped: s -= 1000
        }
        if item.project?.isCurrentFocus == true { s += 12 }
        if let due = item.dueDate {
            let days = due.timeIntervalSince(now) / 86_400
            if days < 0 { s += 25 } else if days < 1 { s += 20 } else if days < 3 { s += 12 } else if days < 7 { s += 6 }
        }
        let staleDays = now.timeIntervalSince(item.lastTouchedAt) / 86_400
        s += min(staleDays, 14) * 0.3
        return s
    }

    /// Items the user can actually advance now, best first.
    public static func rank(_ items: [WorkItem], now: Date = .now) -> [WorkItem] {
        items.filter { isAdvanceable($0, now: now) }
            .sorted { score($0, now: now) > score($1, now: now) }
    }

    public static func isAdvanceable(_ item: WorkItem, now: Date = .now) -> Bool {
        guard item.status.isActive, item.status != .someday, item.status != .waiting, !item.isBlocked else { return false }
        return !item.isSnoozed(at: now)
    }

    public static func recommend(from items: [WorkItem], now: Date = .now) -> Recommendation? {
        guard let best = rank(items, now: now).first else { return nil }
        let bestScore = score(best, now: now)
        let blocked = items
            .filter { $0.status.isActive && $0.status != .someday && $0.isBlocked && !$0.isSnoozed(at: now) && score($0, now: now) > bestScore }
            .max { score($0, now: now) < score($1, now: now) }
        return Recommendation(item: best, score: bestScore, bypassedBlocked: blocked)
    }

    /// Open loops that have gone quiet: waiting, committed, or investigations untouched for `days`.
    public static func forgotten(_ items: [WorkItem], olderThanDays days: Int = 3, now: Date = .now) -> [WorkItem] {
        items.filter {
            $0.status.isActive && $0.status != .someday && !$0.isSnoozed(at: now)
                && ($0.status == .waiting || $0.status == .committed || $0.kind == .investigation || $0.isBlocked)
                && now.timeIntervalSince($0.lastTouchedAt) > Double(days) * 86_400
        }.sorted { $0.lastTouchedAt < $1.lastTouchedAt }
    }
}
