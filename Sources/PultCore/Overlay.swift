import Foundation

/// A "folder → goal" rule: if the session path contains the string, the session belongs to the goal.
public struct FolderRule: Codable, Equatable {
    public var contains: String
    public var goal: String
    public init(contains: String, goal: String) { self.contains = contains; self.goal = goal }
}

/// Pult's own marks on top of sessions. They live in `~/.session-pult/state.json`.
/// Nothing is ever written to the files of the Claude app.
public struct Overlay: Codable, Equatable {
    public var focusId: String?
    public var later: [String: Date] = [:]       // session → hidden until
    public var closed: [String: Date] = [:]      // session → when it was marked done
    public var goalOf: [String: String] = [:]    // session → goal set by hand
    public var goals: [String] = Overlay.defaultGoals
    public var goalsDone: [String: Date] = [:]   // goal → when it was marked done (the checkbox on the goal itself)
    public var goalColor: [String: Int] = [:]    // goal → color number; does not change when neighbors are deleted
    public var tasks: [GoalTask] = []            // tasks inside goals
    public var folderRules: [FolderRule] = []
    public var waitingLimit = 5
    public var workingLimit = 4
    public var quietUntil: Date?
    public var goalFocus: GoalFocus?       // the goal held right now
    public var language = Lang.auto
    public var hoverExpand = true          // open when hovering over the notch
    public var glass = true                // the open panel is glass, otherwise black
    public var mirrorExternal = false
    public var announced: [String: Date] = [:]   // waits that were already announced
    public var reminded: [String: Date] = [:]    // waits that already got a reminder

    /// A new person starts with an empty list.
    public static let defaultGoals: [String] = []
    /// Name of the pile without a goal. For display only: in files, no goal means no entry.
    public static var noGoal: String { L("Без цели", "No goal") }
    static let reservedNames = ["Без цели", "No goal"]

    public init() {}

    // Read leniently: any field may be missing (an old file, a manual edit).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        focusId = try c.decodeIfPresent(String.self, forKey: .focusId)
        later = try c.decodeIfPresent([String: Date].self, forKey: .later) ?? [:]
        closed = try c.decodeIfPresent([String: Date].self, forKey: .closed) ?? [:]
        goalOf = try c.decodeIfPresent([String: String].self, forKey: .goalOf) ?? [:]
        goals = try c.decodeIfPresent([String].self, forKey: .goals) ?? Overlay.defaultGoals
        goalsDone = try c.decodeIfPresent([String: Date].self, forKey: .goalsDone) ?? [:]
        goalColor = try c.decodeIfPresent([String: Int].self, forKey: .goalColor) ?? [:]
        tasks = try c.decodeIfPresent([GoalTask].self, forKey: .tasks) ?? []
        folderRules = try c.decodeIfPresent([FolderRule].self, forKey: .folderRules) ?? []
        waitingLimit = try c.decodeIfPresent(Int.self, forKey: .waitingLimit) ?? 5
        workingLimit = try c.decodeIfPresent(Int.self, forKey: .workingLimit) ?? 4
        quietUntil = try c.decodeIfPresent(Date.self, forKey: .quietUntil)
        goalFocus = try? c.decodeIfPresent(GoalFocus.self, forKey: .goalFocus)
        // A file without this field comes from the version that only spoke Russian: keep the language.
        language = (try? c.decodeIfPresent(Lang.self, forKey: .language)) ?? .ru
        hoverExpand = try c.decodeIfPresent(Bool.self, forKey: .hoverExpand) ?? true
        glass = try c.decodeIfPresent(Bool.self, forKey: .glass) ?? true
        mirrorExternal = try c.decodeIfPresent(Bool.self, forKey: .mirrorExternal) ?? false
        announced = try c.decodeIfPresent([String: Date].self, forKey: .announced) ?? [:]
        reminded = try c.decodeIfPresent([String: Date].self, forKey: .reminded) ?? [:]
    }

    public static func decode(_ data: Data) -> Overlay? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(Overlay.self, from: data)
    }

    public func encoded() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        return (try? enc.encode(self)) ?? Data("{}".utf8)
    }

    public func isQuiet(now: Date) -> Bool { (quietUntil ?? .distantPast) > now }

    /// Hidden with "later" and the time is not up yet.
    public func isLater(_ s: SessionInfo, now: Date) -> Bool {
        guard let until = later[s.id] else { return false }
        return until > now
    }

    /// Marked done and has not woken up since. New activity brings the session back.
    public func isClosed(_ s: SessionInfo) -> Bool {
        guard let at = closed[s.id] else { return false }
        var latest: Date = s.lastActivity ?? .distantPast
        if s.state == .waiting || s.state == .working, let since = s.since, since > latest {
            latest = since
        }
        return latest <= at.addingTimeInterval(1)
    }

    /// Goal of a session: set by hand, then the parent's goal, then a folder rule.
    public func goal(for s: SessionInfo, byId: [String: SessionInfo]) -> String? {
        var current: SessionInfo? = s
        var hops = 0
        while let c = current, hops < 6 {
            if let g = goalOf[c.id], goals.contains(g) { return g }
            current = c.parentAppId.flatMap { byId[$0] }
            hops += 1
        }
        for rule in folderRules where !rule.contains.isEmpty {
            if s.cwd.localizedCaseInsensitiveContains(rule.contains), goals.contains(rule.goal) { return rule.goal }
        }
        return nil
    }

    /// Drops marks of sessions that no longer exist, so the file does not grow forever.
    public mutating func prune(known: Set<String>, now: Date) {
        later = later.filter { $0.value > now }
        announced = announced.filter { known.contains($0.key) }
        reminded = reminded.filter { known.contains($0.key) }
        if let f = focusId, !known.contains(f) { focusId = nil }
        let month = now.addingTimeInterval(-30 * 86400)
        closed = closed.filter { known.contains($0.key) || $0.value > month }
        // Tasks and checkboxes of goals that are gone (the file was edited by hand).
        if tasks.contains(where: { !goals.contains($0.goal) }) { tasks.removeAll { !goals.contains($0.goal) } }
        if goalsDone.keys.contains(where: { !goals.contains($0) }) {
            goalsDone = goalsDone.filter { goals.contains($0.key) }
        }
        if let f = goalFocus, !goals.contains(f.goal) { goalFocus = nil }
        if goalColor.keys.contains(where: { !goals.contains($0) }) {
            goalColor = goalColor.filter { goals.contains($0.key) }
        }
    }
}

/// What the open panel draws: sessions sorted into sections, with marks applied.
public struct Board: Equatable {
    public var focus: SessionInfo?
    public var waiting: [SessionInfo] = []
    public var tails: [SessionInfo] = []
    public var working: [SessionInfo] = []
    public var unseen: [SessionInfo] = []
    public var others: [SessionInfo] = []
    public var laterCount = 0
    public var closedCount = 0

    public init() {}

    /// Numbers for the "ears": the pinned session counts too.
    public var waitingCount: Int { waiting.count + (focus?.state == .waiting ? 1 : 0) }
    public var workingCount: Int { working.count + (focus?.state == .working ? 1 : 0) }

    public var all: [SessionInfo] {
        (focus.map { [$0] } ?? []) + waiting + tails + working + unseen + others
    }
}

public func makeBoard(snapshot: Snapshot, overlay: Overlay, now: Date) -> Board {
    var board = Board()
    for s in snapshot.sessions {
        if overlay.isClosed(s) { board.closedCount += 1; continue }
        if s.id == overlay.focusId { board.focus = s; continue }
        if overlay.isLater(s, now: now) { board.laterCount += 1; continue }
        switch s.state {
        case .waiting: board.waiting.append(s)
        case .tail: board.tails.append(s)
        case .working: board.working.append(s)
        case .unseen: board.unseen.append(s)
        case .other: board.others.append(s)
        }
    }
    // Waiting: first those whose process is stopped and waiting right now, then the newest.
    // Old questions (weeks ago) are usually abandoned: on top they would cover today's.
    board.waiting.sort { a, b in
        let la = a.live && a.liveStatus == "waiting", lb = b.live && b.liveStatus == "waiting"
        if la != lb { return la }
        return (a.since ?? .distantPast) > (b.since ?? .distantPast)
    }
    let recentFirst: (SessionInfo, SessionInfo) -> Bool = {
        ($0.lastActivity ?? $0.since ?? .distantPast) > ($1.lastActivity ?? $1.since ?? .distantPast)
    }
    board.tails.sort(by: recentFirst)
    board.working.sort(by: recentFirst)
    board.unseen.sort(by: recentFirst)
    board.others.sort(by: recentFirst)
    return board
}

/// What to show in the event line after the next poll.
public struct Announcement: Equatable {
    public var sessionId: String
    public var text: String
    public var isReminder: Bool
}

/// Decides what to announce and records it in the marks.
/// Nothing pops up on the first poll after launch: whatever already waits is only recorded.
public func announcements(
    board: Board, overlay: inout Overlay, now: Date, firstPoll: Bool,
    remindAfter: TimeInterval = 3600
) -> [Announcement] {
    var out: [Announcement] = []
    let waiting = board.waiting + (board.focus?.state == .waiting ? [board.focus!] : [])
    for s in waiting {
        // No exact time: keep the first one we saw, otherwise the event would pop up on every poll.
        let since = s.since ?? overlay.announced[s.id] ?? now
        let known = overlay.announced[s.id]
        if known == nil || abs(known!.timeIntervalSince(since)) > 1 {
            overlay.announced[s.id] = since
            overlay.reminded[s.id] = nil
            if !firstPoll {
                let tail = s.text.map { ": " + $0 } ?? ""
                out.append(Announcement(sessionId: s.id, text: s.title + tail, isReminder: false))
            } else if now.timeIntervalSince(since) >= remindAfter {
                overlay.reminded[s.id] = since   // an old wait: no reminder after the fact
            }
            continue
        }
        if now.timeIntervalSince(since) >= remindAfter, overlay.reminded[s.id] == nil {
            overlay.reminded[s.id] = since
            if !firstPoll {
                out.append(Announcement(sessionId: s.id, text: L("Ждёт больше часа: ", "Waiting for over an hour: ") + s.title, isReminder: true))
            }
        }
    }
    if overlay.isQuiet(now: now) { return [] }
    return out
}
