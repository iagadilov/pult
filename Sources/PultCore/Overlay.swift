import Foundation

/// Правило «папка → цель»: если путь сессии содержит строку, сессия относится к цели.
public struct FolderRule: Codable, Equatable {
    public var contains: String
    public var goal: String
    public init(contains: String, goal: String) { self.contains = contains; self.goal = goal }
}

/// Свои пометки пульта поверх сессий. Живут в `~/.session-pult/state.json`.
/// В файлы приложения Claude ничего не пишется.
public struct Overlay: Codable, Equatable {
    public var focusId: String?
    public var later: [String: Date] = [:]       // сессия → до какого времени спрятана
    public var closed: [String: Date] = [:]      // сессия → когда помечена закрытой
    public var goalOf: [String: String] = [:]    // сессия → цель, заданная руками
    public var goals: [String] = Overlay.defaultGoals
    public var goalsDone: [String: Date] = [:]   // цель → когда закрыта (галочка на самой цели)
    public var goalColor: [String: Int] = [:]    // цель → номер цвета; не меняется при удалении соседей
    public var tasks: [GoalTask] = []            // задачи внутри целей
    public var folderRules: [FolderRule] = []
    public var waitingLimit = 5
    public var workingLimit = 4
    public var quietUntil: Date?
    public var goalFocus: GoalFocus?       // какую цель держим сейчас
    public var language = Lang.auto
    public var hoverExpand = true          // раскрывать при наведении на чёлку
    public var glass = true                // раскрытая панель из стекла, иначе чёрная
    public var mirrorExternal = false
    public var announced: [String: Date] = [:]   // о каком ожидании уже сообщали
    public var reminded: [String: Date] = [:]    // о каком ожидании уже напоминали

    /// Новый человек начинает с пустого списка: чужие цели ему ни к чему.
    public static let defaultGoals: [String] = []
    /// Название кучи сессий без цели. Только для показа: в файлах отсутствие цели это отсутствие записи.
    public static var noGoal: String { L("Без цели", "No goal") }
    static let reservedNames = ["Без цели", "No goal"]

    public init() {}

    // Читаем терпимо: любого поля может не быть (старый файл, правка руками).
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
        // Файл без этого поля остался от версии, где был только русский: язык не меняем.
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

    /// Спрятана пометкой «потом» и срок ещё не вышел.
    public func isLater(_ s: SessionInfo, now: Date) -> Bool {
        guard let until = later[s.id] else { return false }
        return until > now
    }

    /// Помечена закрытой и с тех пор не оживала. Новая активность возвращает сессию в список.
    public func isClosed(_ s: SessionInfo) -> Bool {
        guard let at = closed[s.id] else { return false }
        var latest: Date = s.lastActivity ?? .distantPast
        if s.state == .waiting || s.state == .working, let since = s.since, since > latest {
            latest = since
        }
        return latest <= at.addingTimeInterval(1)
    }

    /// Цель сессии: ручная пометка, цель родителя, правило по папке.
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

    /// Убирает пометки сессий, которых больше нет в выборке, чтобы файл не рос бесконечно.
    public mutating func prune(known: Set<String>, now: Date) {
        later = later.filter { $0.value > now }
        announced = announced.filter { known.contains($0.key) }
        reminded = reminded.filter { known.contains($0.key) }
        if let f = focusId, !known.contains(f) { focusId = nil }
        let month = now.addingTimeInterval(-30 * 86400)
        closed = closed.filter { known.contains($0.key) || $0.value > month }
        // Задачи и галочки целей, которых больше нет (файл правили руками).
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

/// То, что рисует раскрытая панель: сессии, разложенные по разделам, с учётом пометок.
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

    /// Числа для «ушек»: сессия в фокусе тоже считается.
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
    // Ждущие: сначала те, чей процесс прямо сейчас стоит и ждёт, затем самые свежие.
    // Давние вопросы (недели назад) обычно уже брошены: наверху они заслоняли бы сегодняшние.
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

/// Что показать всплывающей строкой после очередного опроса.
public struct Announcement: Equatable {
    public var sessionId: String
    public var text: String
    public var isReminder: Bool
}

/// Решает, о чём сообщить, и запоминает это в пометках.
/// На первом опросе после запуска ничего не всплывает: всё, что уже ждёт, просто запоминается.
public func announcements(
    board: Board, overlay: inout Overlay, now: Date, firstPoll: Bool,
    remindAfter: TimeInterval = 3600
) -> [Announcement] {
    var out: [Announcement] = []
    let waiting = board.waiting + (board.focus?.state == .waiting ? [board.focus!] : [])
    for s in waiting {
        // Нет точного времени: держим то, что запомнили в первый раз, иначе событие всплывало бы каждый опрос.
        let since = s.since ?? overlay.announced[s.id] ?? now
        let known = overlay.announced[s.id]
        if known == nil || abs(known!.timeIntervalSince(since)) > 1 {
            overlay.announced[s.id] = since
            overlay.reminded[s.id] = nil
            if !firstPoll {
                let tail = s.text.map { ": " + $0 } ?? ""
                out.append(Announcement(sessionId: s.id, text: s.title + tail, isReminder: false))
            } else if now.timeIntervalSince(since) >= remindAfter {
                overlay.reminded[s.id] = since   // старое ожидание: не напоминаем задним числом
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
