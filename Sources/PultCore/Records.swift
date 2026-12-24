import Foundation

/// Запись приложения Claude об одной сессии (файл `local_*.json`).
/// Формат внутренний, поэтому читаем только нужные поля и терпим их отсутствие.
public struct AppRecord: Equatable {
    public var sessionId: String
    public var cliSessionId: String?
    public var priorCliSessionIds: [String] = []
    public var title: String = ""
    public var cwd: String = ""
    public var isArchived = false
    public var isSideChat = false
    public var isStarred = false
    public var lastActivityAt: Date?
    public var lastFocusedAt: Date?
    public var hasStandingAsk = false      // приложение считает, что сессия ждёт ответа
    public var standingAskAt: Date?
    public var standingAskId: String?      // номер реплики с вопросом
    public var answerBoxAsk: String?
    public var summaryCategory: String?    // blocked / completed / review_ready
    public var summaryDetail: String?
    public var summaryNeedsAction: String?
    public var summaryUuid: String?        // к какой реплике относится сводка
    public var wrapUpNeedsUser: String?
    public var wrapUpAsksUser = false      // итог хода помечен как вопрос к человеку
    public var wrapUpDescription: String?
    public var parentAppId: String?

    public init(sessionId: String) { self.sessionId = sessionId }

    public static func parse(_ d: [String: Any]) -> AppRecord? {
        guard let id = d["sessionId"] as? String, id.hasPrefix("local_") else { return nil }
        var r = AppRecord(sessionId: id)
        r.cliSessionId = JSONValue.string(d["cliSessionId"])
        r.priorCliSessionIds = (d["priorCliSessionIds"] as? [String]) ?? []
        r.title = JSONValue.string(d["title"]) ?? L("Без названия", "Untitled")
        r.cwd = JSONValue.string(d["cwd"]) ?? ""
        r.isArchived = (d["isArchived"] as? Bool) ?? false
        r.isSideChat = d["btwLoweredFrom"] != nil && !(d["btwLoweredFrom"] is NSNull) || r.title == "Side chat"
        r.isStarred = (d["isStarred"] as? Bool) ?? false
        r.lastActivityAt = JSONValue.dateMs(d["lastActivityAt"])
        r.lastFocusedAt = JSONValue.dateMs(d["lastFocusedAt"])

        if let ask = JSONValue.dict(d["standingAsk"]) {
            r.hasStandingAsk = true
            r.standingAskAt = JSONValue.dateMs(ask["at"])
            r.standingAskId = JSONValue.string(ask["id"])
        }
        if let box = JSONValue.dict(d["answerBox"]) {
            r.answerBoxAsk = JSONValue.string(box["ask"])
        }
        if let s = JSONValue.dict(d["postTurnSummary"]) {
            r.summaryCategory = JSONValue.string(s["status_category"])
            r.summaryDetail = JSONValue.string(s["status_detail"])
            r.summaryNeedsAction = JSONValue.string(s["needs_action"])
            r.summaryUuid = JSONValue.string(s["summarizes_uuid"])
        }
        if let w = JSONValue.dict(d["turnWrapUp"]) {
            r.wrapUpNeedsUser = JSONValue.string(w["needsUser"])
            r.wrapUpAsksUser = (w["asksUser"] as? Bool) == true
            r.wrapUpDescription = JSONValue.string(w["description"])
        }
        if let spawned = JSONValue.dict(d["spawnedFrom"]), let p = JSONValue.string(spawned["sessionId"]) {
            r.parentAppId = p
        } else {
            r.parentAppId = JSONValue.string(d["forkedFromSessionId"])
        }
        return r
    }
}

/// Запись реестра живых процессов (`~/.claude/sessions/<pid>.json`).
public struct RegistryRecord: Equatable {
    public var pid: Int
    public var sessionId: String?
    public var entrypoint: String?       // cli / claude-desktop
    public var hostSessionId: String?    // local_... у сессий приложения
    public var statusUpdatedAt: Date?

    public init(pid: Int, sessionId: String? = nil, entrypoint: String? = nil,
                hostSessionId: String? = nil, statusUpdatedAt: Date? = nil) {
        self.pid = pid; self.sessionId = sessionId; self.entrypoint = entrypoint
        self.hostSessionId = hostSessionId; self.statusUpdatedAt = statusUpdatedAt
    }

    public static func parse(_ d: [String: Any]) -> RegistryRecord? {
        guard let pid = JSONValue.int(d["pid"]) else { return nil }
        return RegistryRecord(
            pid: pid,
            sessionId: JSONValue.string(d["sessionId"]),
            entrypoint: JSONValue.string(d["entrypoint"]),
            hostSessionId: JSONValue.string(d["hostSessionId"]),
            statusUpdatedAt: JSONValue.dateMs(d["statusUpdatedAt"])
        )
    }
}

/// Доступ к текстам реплик. В тестах подменяется словарём.
public protocol TranscriptReading {
    /// Текст реплики Claude с данным номером.
    func messageText(cliSessionIds: [String], uuid: String) -> String?
    /// Последняя текстовая реплика Claude в сессии.
    func lastAssistantText(cliSessionId: String) -> String?
}

public struct NoTranscripts: TranscriptReading {
    public init() {}
    public func messageText(cliSessionIds: [String], uuid: String) -> String? { nil }
    public func lastAssistantText(cliSessionId: String) -> String? { nil }
}

/// Всё, что собрано с диска за один опрос. Дальше работает чистая функция `buildSnapshot`.
public struct RawInputs {
    public var agents: [AgentRow]?          // nil: команда не ответила
    public var registry: [RegistryRecord]
    public var appRecords: [AppRecord]
    public var transcripts: TranscriptReading
    public var now: Date
    public var warnings: [String]

    public init(agents: [AgentRow]?, registry: [RegistryRecord] = [], appRecords: [AppRecord] = [],
                transcripts: TranscriptReading = NoTranscripts(), now: Date = Date(), warnings: [String] = []) {
        self.agents = agents; self.registry = registry; self.appRecords = appRecords
        self.transcripts = transcripts; self.now = now; self.warnings = warnings
    }
}
