import Foundation

public enum SessionState: String, Codable, CaseIterable {
    case waiting   // ждёт ответа человека
    case tail      // хвост: закончилась просьбой, её видели, но не ответили
    case working   // работает прямо сейчас
    case unseen    // закончила работу, результат не смотрели
    case other     // всё остальное
}

public enum Place: String, Codable {
    case app          // вкладка приложения Claude
    case terminal     // claude в терминале
    case background   // фоновая сессия (claude --bg)
}

/// Одна сессия в том виде, в каком её показывает пульт.
public struct SessionInfo: Codable, Identifiable, Equatable {
    public var id: String              // номер сессии приложения, а если его нет, номер сессии Claude Code
    public var appId: String?          // local_..., по нему сессия открывается в приложении
    public var cliSessionId: String?
    public var bgId: String?           // короткий номер для `claude attach`
    public var title: String
    public var cwd: String
    public var folder: String          // короткое имя папки проекта
    public var place: Place
    public var live: Bool              // процесс сейчас запущен
    public var liveStatus: String?
    public var state: SessionState
    public var text: String?           // строка «что нужно» или краткий итог
    public var textIsRequest: Bool     // true: это просьба к человеку; false: для сведения
    public var since: Date?            // с какого момента в этом состоянии
    public var lastActivity: Date?
    public var parentAppId: String?
    public var summaryCategory: String?  // blocked / completed / review_ready
    public var starred: Bool
    public var pid: Int?               // номер живого процесса, если он есть
    public var lastFocused: Date?      // когда вкладку сессии последний раз показали на экране

    public init(
        id: String, appId: String? = nil, cliSessionId: String? = nil, bgId: String? = nil,
        title: String, cwd: String = "", folder: String = "", place: Place = .app,
        live: Bool = false, liveStatus: String? = nil, state: SessionState = .other,
        text: String? = nil, textIsRequest: Bool = false, since: Date? = nil,
        lastActivity: Date? = nil, parentAppId: String? = nil,
        summaryCategory: String? = nil, starred: Bool = false, pid: Int? = nil,
        lastFocused: Date? = nil
    ) {
        self.id = id; self.appId = appId; self.cliSessionId = cliSessionId; self.bgId = bgId
        self.title = title; self.cwd = cwd; self.folder = folder; self.place = place
        self.live = live; self.liveStatus = liveStatus; self.state = state
        self.text = text; self.textIsRequest = textIsRequest; self.since = since
        self.lastActivity = lastActivity; self.parentAppId = parentAppId
        self.summaryCategory = summaryCategory; self.starred = starred; self.pid = pid
        self.lastFocused = lastFocused
    }
}

/// Результат одного опроса.
public struct Snapshot: Codable, Equatable {
    public var generatedAt: Date
    public var sessions: [SessionInfo]
    public var warnings: [String]

    public init(generatedAt: Date, sessions: [SessionInfo], warnings: [String] = []) {
        self.generatedAt = generatedAt
        self.sessions = sessions
        self.warnings = warnings
    }

    public func count(_ state: SessionState) -> Int { sessions.filter { $0.state == state }.count }

    public func json() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        var counts: [String: Int] = [:]
        for s in SessionState.allCases { counts[s.rawValue] = count(s) }
        struct Dump: Encodable {
            var generatedAt: Date
            var counts: [String: Int]
            var warnings: [String]
            var sessions: [SessionInfo]
        }
        let dump = Dump(generatedAt: generatedAt, counts: counts, warnings: warnings, sessions: sessions)
        return (try? enc.encode(dump)) ?? Data("{}".utf8)
    }
}
