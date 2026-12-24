import Foundation

/// Goal focus: which goal we hold and until when.
public struct GoalFocus: Codable, Equatable {
    public var goal: String
    public var startedAt: Date
    public var until: Date

    public init(goal: String, startedAt: Date, until: Date) {
        self.goal = goal; self.startedAt = startedAt; self.until = until
    }

    public func left(now: Date) -> TimeInterval { max(0, until.timeIntervalSince(now)) }

    /// Share of the time that has passed, from 0 to 1.
    public func progress(now: Date) -> Double {
        let all = until.timeIntervalSince(startedAt)
        guard all > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(startedAt) / all))
    }
}

/// How long sessions of each goal were open, by day. Lives in `~/.session-pult/time.json`.
/// Kept apart from the marks: this changes every 10 seconds, marks change only when a person acts.
public struct TimeLog: Codable, Equatable {
    public var days: [String: [String: Double]] = [:]    // "2026-12-25" → goal → seconds
    public var stintStart: Date?                          // which focus the count below belongs to
    public var stintOnGoal = 0.0                          // seconds spent in the goal's sessions during this focus

    public init() {}

    /// Time of sessions without a goal is kept under this name. It does not depend on the language.
    public static let noGoalKey = ""

    public static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Adds time to the goal of the open session. Focus is passed in to know how much of it went to the goal.
    public mutating func add(goal: String, seconds: Double, now: Date, focus: GoalFocus?, calendar: Calendar = .current) {
        guard seconds > 0 else { return }
        days[TimeLog.key(now, calendar: calendar), default: [:]][goal, default: 0] += seconds
        guard let focus else { return }
        if stintStart != focus.startedAt { stintStart = focus.startedAt; stintOnGoal = 0 }
        if goal == focus.goal { stintOnGoal += seconds }
    }

    public func seconds(goal: String, on date: Date, calendar: Calendar = .current) -> Double {
        days[TimeLog.key(date, calendar: calendar)]?[goal] ?? 0
    }

    public func total(on date: Date, calendar: Calendar = .current) -> Double {
        days[TimeLog.key(date, calendar: calendar)]?.values.reduce(0, +) ?? 0
    }

    public func onGoal(in focus: GoalFocus) -> Double { stintStart == focus.startedAt ? stintOnGoal : 0 }

    /// The goal was renamed: its time moves along.
    public mutating func rename(_ old: String, to new: String) {
        guard old != new else { return }
        for (day, goals) in days {
            guard let s = goals[old] else { continue }
            days[day]?[old] = nil
            days[day]?[new, default: 0] += s
        }
    }

    public mutating func prune(now: Date, keepDays: Int = 120, calendar: Calendar = .current) {
        guard let oldest = calendar.date(byAdding: .day, value: -keepDays, to: now) else { return }
        let edge = TimeLog.key(oldest, calendar: calendar)
        if days.keys.contains(where: { $0 < edge }) { days = days.filter { $0.key >= edge } }
    }

    public static func decode(_ data: Data) -> TimeLog? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard var log = try? dec.decode(TimeLog.self, from: data) else { return nil }
        // The first version stored time without a goal under the label from the UI.
        log.rename("Без цели", to: noGoalKey)
        return log
    }

    public func encoded() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return (try? enc.encode(self)) ?? Data("{}".utf8)
    }
}

/// Notices that the person moved to a session of another goal and decides whether to nudge.
public struct FocusWatch {
    /// How long in a row to stay in another goal before it counts: a quick look is not drifting.
    public var patience: TimeInterval = 20
    /// No more often than this.
    public var pause: TimeInterval = 300
    private var offSince: Date?
    private var lastNudge: Date?
    private var focusStart: Date?

    public enum Event: Equatable {
        case none
        case drift(to: String)    // the person is in a session of another goal
        case finished             // focus time is over
    }

    public init() {}

    /// `openGoal`: goal of the open session. nil: Claude is not in front, no goal, or the person is away.
    /// `canShow`: false when there is nowhere to show a nudge right now; we try again next time.
    public mutating func step(now: Date, focus: GoalFocus?, openGoal: String?, canShow: Bool) -> Event {
        guard let focus else {
            self = FocusWatch(patience: patience, pause: pause)
            return .none
        }
        if focusStart != focus.startedAt {
            self = FocusWatch(patience: patience, pause: pause)
            focusStart = focus.startedAt
        }
        if now >= focus.until { return .finished }
        guard let openGoal, openGoal != focus.goal else {
            offSince = nil
            return .none
        }
        let since = offSince ?? now
        offSince = since
        guard now.timeIntervalSince(since) >= patience, canShow else { return .none }
        if let last = lastNudge, now.timeIntervalSince(last) < pause { return .none }
        lastNudge = now
        return .drift(to: openGoal)
    }

    private init(patience: TimeInterval, pause: TimeInterval) {
        self.patience = patience
        self.pause = pause
    }
}
