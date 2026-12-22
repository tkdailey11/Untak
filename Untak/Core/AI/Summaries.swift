import Foundation

/// Plain-text summaries built only from stored fields.
public enum Summaries {
    public static func forgetting(_ items: [WorkItem], now: Date = .now) -> String {
        let loops = PrioritizationEngine.forgotten(items, now: now)
        guard !loops.isEmpty else { return "No quiet open loops." }
        return loops.prefix(10).map { i in
            let days = Int(now.timeIntervalSince(i.lastTouchedAt) / 86_400)
            var why: [String] = []
            if let w = i.waitingOn { why.append("waiting on \(w)") } else if i.status == .waiting { why.append("waiting") }
            if i.isBlocked { why.append("blocked" + (i.blockedReason.map { ": \($0)" } ?? "")) }
            if why.isEmpty { why.append(i.kind == .investigation ? "investigation" : i.status.rawValue) }
            return "• \(i.title) — \(why.joined(separator: ", ")), quiet \(days) day\(days == 1 ? "" : "s")"
        }.joined(separator: "\n")
    }

    /// `days: 1` means since the start of today, `7` since the start of six days ago.
    public static func checkpoint(_ items: [WorkItem], days: Int, now: Date = .now, calendar: Calendar = .current) -> String {
        let since = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
        let recent = items.filter { $0.lastTouchedAt >= since }.sorted { $0.lastTouchedAt > $1.lastTouchedAt }
        let label = days == 1 ? "today" : "the last \(days) days"
        guard !recent.isEmpty else { return "Nothing touched \(label)." }

        let groups = Dictionary(grouping: recent) { $0.project?.name ?? "" }
        guard groups.keys.contains(where: { !$0.isEmpty }) else { return sections(recent, since: since) }
        // Projects by name, items without one last.
        return groups.keys.sorted { ($0.isEmpty ? 1 : 0, $0) < ($1.isEmpty ? 1 : 0, $1) }
            .map { "— \($0.isEmpty ? "No project" : $0) —\n\(sections(groups[$0]!, since: since))" }
            .joined(separator: "\n\n")
    }

    private static func sections(_ recent: [WorkItem], since: Date) -> String {

        let learnings = recent.flatMap { i in
            i.entries.filter { $0.createdAt >= since && [.learned, .decision, .tried].contains($0.type) }
                .sorted { $0.createdAt < $1.createdAt }
                .map { "• \(i.title): \($0.text) (\($0.type.rawValue))" }
        }
        let active = recent.filter { $0.status.isActive }
        let sections: [(String, [String])] = [
            ("Moved forward", recent.filter { $0.status == .done }.map { "• \($0.title)" }),
            ("Decisions and learnings", learnings),
            ("Open work", active.filter { !$0.isBlocked && $0.status != .waiting && $0.status != .someday }.map { "• \($0.title) (\($0.status.rawValue))" }),
            ("Waiting", active.filter { $0.status == .waiting && !$0.isBlocked }.map { "• \($0.title)" + ($0.waitingOn.map { " — on \($0)" } ?? "") }),
            ("Blockers", active.filter(\.isBlocked).map { "• \($0.title)" + ($0.blockedReason.map { " — \($0)" } ?? "") }),
            ("Someday", active.filter { $0.status == .someday }.map { "• \($0.title)" }),
        ]
        return sections.filter { !$0.1.isEmpty }
            .map { "\($0.0)\n\($0.1.joined(separator: "\n"))" }
            .joined(separator: "\n\n")
    }
}
