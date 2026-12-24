import Foundation

/// Фокус по цели: какую цель держим и до какого времени.
public struct GoalFocus: Codable, Equatable {
    public var goal: String
    public var startedAt: Date
    public var until: Date

    public init(goal: String, startedAt: Date, until: Date) {
        self.goal = goal; self.startedAt = startedAt; self.until = until
    }

    public func left(now: Date) -> TimeInterval { max(0, until.timeIntervalSince(now)) }

    /// Доля прошедшего времени, от 0 до 1.
    public func progress(now: Date) -> Double {
        let all = until.timeIntervalSince(startedAt)
        guard all > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(startedAt) / all))
    }
}

/// Сколько времени открыты сессии каждой цели, по дням. Живёт в `~/.session-pult/time.json`.
/// Отдельно от пометок: меняется каждые 10 секунд, а пометки только от действий человека.
public struct TimeLog: Codable, Equatable {
    public var days: [String: [String: Double]] = [:]    // «2026-12-25» → цель → секунды
    public var stintStart: Date?                          // к какому фокусу относится счёт ниже
    public var stintOnGoal = 0.0                          // секунд в сессиях цели за этот фокус

    public init() {}

    /// Под этим именем копится время сессий без цели. Не зависит от языка.
    public static let noGoalKey = ""

    public static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Прибавляет время цели открытой сессии. Фокус нужен, чтобы знать, сколько из него ушло в дело.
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

    /// Цель переименовали: время едет за ней.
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
        // В первой версии время без цели лежало под подписью из интерфейса.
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

/// Замечает, что человек ушёл в сессию другой цели, и решает, пора ли мягко напомнить.
public struct FocusWatch {
    /// Сколько подряд надо пробыть в чужой цели: быстрый взгляд не считается уходом.
    public var patience: TimeInterval = 20
    /// Не чаще, чем раз в столько.
    public var pause: TimeInterval = 300
    private var offSince: Date?
    private var lastNudge: Date?
    private var focusStart: Date?

    public enum Event: Equatable {
        case none
        case drift(to: String)    // человек в сессии другой цели
        case finished             // время фокуса вышло
    }

    public init() {}

    /// `openGoal`: цель открытой сессии. nil: Claude не впереди, сессия без цели или человек отошёл.
    /// `canShow`: false, если сейчас напоминание некуда показать; тогда попробуем в следующий раз.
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
