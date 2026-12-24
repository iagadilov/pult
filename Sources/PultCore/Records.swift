import Foundation

/// A record of the Claude app about one session (a `local_*.json` file).
/// The format is internal, so only the needed fields are read and any of them may be missing.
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
    public var hasStandingAsk = false      // the app considers the session waiting for an answer
    public var standingAskAt: Date?
    public var standingAskId: String?      // id of the message with the question
    public var answerBoxAsk: String?
    public var summaryCategory: String?    // blocked / completed / review_ready
    public var summaryDetail: String?
    public var summaryNeedsAction: String?
    public var summaryUuid: String?        // which message the summary describes
    public var wrapUpNeedsUser: String?
    public var wrapUpAsksUser = false      // the turn result is marked as a question to the person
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

/// An entry of the live process registry (`~/.claude/sessions/<pid>.json`).
public struct RegistryRecord: Equatable {
    public var pid: Int
    public var sessionId: String?
    public var entrypoint: String?       // cli / claude-desktop
    public var hostSessionId: String?    // local_... for app sessions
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

/// Access to message texts. Tests replace it with a dictionary.
public protocol TranscriptReading {
    /// Text of the Claude message with this id.
    func messageText(cliSessionIds: [String], uuid: String) -> String?
    /// The last text message from Claude in the session.
    func lastAssistantText(cliSessionId: String) -> String?
}

public struct NoTranscripts: TranscriptReading {
    public init() {}
    public func messageText(cliSessionIds: [String], uuid: String) -> String? { nil }
    public func lastAssistantText(cliSessionId: String) -> String? { nil }
}

/// Everything collected from disk in one poll. After this, the pure function `buildSnapshot` takes over.
public struct RawInputs {
    public var agents: [AgentRow]?          // nil: the command did not respond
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
