import Foundation

/// The status page: one page by goal instead of asking every session.
public struct StatusSummary: Equatable {
    public struct Group: Equatable, Identifiable {
        public var goal: String?              // nil: sessions without a goal
        public var lines: [SessionInfo]       // the most important ones, at most `cap`
        public var more: Int                  // how many did not fit
        public var seconds: Double            // time spent on the goal today
        public var id: String { goal ?? "" }
    }

    public var at: Date
    public var waiting: Int
    public var tails: Int
    public var working: Int
    public var unseen: Int
    public var doneToday: Int
    public var groups: [Group]

    public static func make(
        board: Board, overlay: Overlay, byId: [String: SessionInfo], time: TimeLog, now: Date,
        cap: Int = 3, calendar: Calendar = .current
    ) -> StatusSummary {
        let rank: [SessionState: Int] = [.waiting: 0, .unseen: 1, .working: 2, .tail: 3]
        var buckets: [String?: [SessionInfo]] = [:]
        for s in board.all where rank[s.state] != nil {
            buckets[overlay.goal(for: s, byId: byId), default: []].append(s)
        }
        // Goals keep their own order, but those with waiting sessions go first. The "no goal" pile is always last.
        let order = Dictionary(uniqueKeysWithValues: overlay.goals.enumerated().map { ($0.element, $0.offset) })
        func waits(_ key: String?) -> Bool { buckets[key]?.contains { $0.state == .waiting } ?? false }
        let keys = buckets.keys.sorted { a, b in
            if (a == nil) != (b == nil) { return b == nil }
            if waits(a) != waits(b) { return waits(a) }
            return (a.flatMap { order[$0] } ?? .max) < (b.flatMap { order[$0] } ?? .max)
        }
        let groups = keys.map { key -> Group in
            let all = (buckets[key] ?? []).sorted { a, b in
                let ra = rank[a.state] ?? 9, rb = rank[b.state] ?? 9
                if ra != rb { return ra < rb }
                return (a.since ?? a.lastActivity ?? .distantPast) > (b.since ?? b.lastActivity ?? .distantPast)
            }
            return Group(goal: key, lines: pick(all, cap: cap), more: max(0, all.count - cap),
                         seconds: key.map { time.seconds(goal: $0, on: now, calendar: calendar) } ?? 0)
        }
        let today = calendar.startOfDay(for: now)
        let done = byId.values.filter {
            $0.summaryCategory == "completed" && $0.state != .working && ($0.lastActivity ?? .distantPast) >= today
        }.count
        return StatusSummary(
            at: now, waiting: board.waitingCount, tails: board.all.filter { $0.state == .tail }.count,
            working: board.workingCount, unseen: board.all.filter { $0.state == .unseen }.count,
            doneToday: done, groups: groups
        )
    }

    /// What to show when not everything fits: waiting ones first, then in turn one finished, one running,
    /// one loose end. Otherwise a dozen finished sessions would push out what is running now.
    static func pick(_ sorted: [SessionInfo], cap: Int) -> [SessionInfo] {
        guard sorted.count > cap else { return sorted }
        var chosen = Array(sorted.filter { $0.state == .waiting }.prefix(cap))
        var queues = [SessionState.unseen, .working, .tail].map { st in sorted.filter { $0.state == st } }
        while chosen.count < cap, queues.contains(where: { !$0.isEmpty }) {
            for i in queues.indices where chosen.count < cap && !queues[i].isEmpty { chosen.append(queues[i].removeFirst()) }
        }
        let ids = Set(chosen.map(\.id))
        return sorted.filter { ids.contains($0.id) }
    }

    public static func word(_ state: SessionState) -> String {
        switch state {
        case .waiting: return L("ответь", "answer")
        case .tail: return L("хвост", "loose end")
        case .working: return L("идёт", "running")
        case .unseen: return L("готово", "done")
        case .other: return L("спокойна", "idle")
        }
    }

    /// The same page as plain text, for the clipboard.
    public func plainText(clock: String) -> String {
        var out = [L("Сводка, \(clock)", "Status, \(clock)")]
        out.append(L(
            "Ждут ответа: \(waiting). Хвосты: \(tails). Идут: \(working). Готово, не смотрел: \(unseen). Закончено сегодня: \(doneToday).",
            "Waiting: \(waiting). Loose ends: \(tails). Running: \(working). Done, not opened: \(unseen). Finished today: \(doneToday)."
        ))
        for g in groups {
            let time = g.seconds >= 60 ? L(" (сегодня \(TextTools.duration(g.seconds)))", " (\(TextTools.duration(g.seconds)) today)") : ""
            out.append("")
            out.append((g.goal ?? Overlay.noGoal) + time)
            for s in g.lines {
                out.append("- \(StatusSummary.word(s.state)): \(s.title)" + (s.text.map { ". " + $0 } ?? ""))
            }
            if g.more > 0 { out.append(L("- и ещё \(g.more)", "- and \(g.more) more")) }
        }
        return out.joined(separator: "\n")
    }
}
