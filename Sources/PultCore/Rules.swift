import Foundation

/// State rules. Compared with the app's sidebar on 60 sessions on 2026-12-24:
/// "waiting" matches its mark, "loose end" is our own addition.
public enum Rules {
    /// For how many days a session still counts as recent.
    public static let windowDays = 14

    public static func state(live: AgentRow?, record: AppRecord?) -> SessionState {
        if let live {
            if live.isWaiting { return .waiting }
            if live.isBusy { return .working }
        }
        guard let r = record else { return .other }
        if asksNow(r) { return .waiting }
        if r.summaryCategory == "blocked", TextTools.nonEmpty(r.summaryNeedsAction) != nil { return .tail }
        if let active = r.lastActivityAt, (r.lastFocusedAt ?? .distantPast) < active { return .unseen }
        return .other
    }

    /// The app considers the session waiting for an answer. Compared with its own list on 2026-12-24: of 17
    /// sessions the app marks as needing an answer, this rule catches 15. It misses two live sessions:
    /// their files hold no sign of it (one had not changed for 14 minutes, so this is not a timing race).
    /// Pult puts those into "loose ends" if the turn result ends with a request.
    public static func asksNow(_ r: AppRecord) -> Bool {
        if r.hasStandingAsk {
            // The question is tied to a message: it stays until someone answers.
            if r.standingAskId != nil { return true }
            // The old format without a message id: the app clears the mark once the session is opened.
            guard let at = r.standingAskAt, let focus = r.lastFocusedAt else { return false }
            return focus < at
        }
        // There is no question mark-up, but the turn result ends with a question and has not been opened yet.
        if r.wrapUpAsksUser, let active = r.lastActivityAt {
            return (r.lastFocusedAt ?? .distantPast) < active
        }
        return false
    }

    /// The "what is needed" line for an app session that waits for an answer.
    static func waitingText(record r: AppRecord, live: AgentRow?, transcripts: TranscriptReading) -> String {
        if live?.waitingFor == "permission prompt" {
            return TextTools.waitingLabel(live?.waitingFor)
        }
        // 1. The app itself extracted the question.
        if let ask = TextTools.nonEmpty(r.answerBoxAsk) { return TextTools.clean(ask) }

        let cliIds = ([r.cliSessionId].compactMap { $0 } + r.priorCliSessionIds)
        if let askId = r.standingAskId {
            // 2. The summary describes the same message that holds the question.
            if askId == r.summaryUuid {
                if let t = TextTools.nonEmpty(r.summaryNeedsAction) ?? TextTools.nonEmpty(r.wrapUpNeedsUser) {
                    return TextTools.clean(t)
                }
            }
            // 3. The summary is already about another turn: take the message with the question itself.
            if let raw = transcripts.messageText(cliSessionIds: cliIds, uuid: askId),
               let ask = TextTools.extractAsk(raw) {
                return ask
            }
        } else if let t = TextTools.nonEmpty(r.wrapUpAsksUser ? r.wrapUpNeedsUser : nil)
                    ?? TextTools.nonEmpty(r.summaryNeedsAction)
                    ?? TextTools.nonEmpty(r.wrapUpNeedsUser) {
            return TextTools.clean(t)
        }
        // A live session waits right now: the question is in its last message.
        if live?.isWaiting == true, let cli = live?.sessionId ?? r.cliSessionId,
           let raw = transcripts.lastAssistantText(cliSessionId: cli),
           let ask = TextTools.extractAsk(raw) {
            return ask
        }
        if live?.isWaiting == true { return TextTools.waitingLabel(live?.waitingFor) }
        // 4. Nothing found.
        return L("открой, чтобы увидеть вопрос", "open it to see the question")
    }
}

/// Builds the list of sessions from raw data. A pure function: reads and writes nothing.
public func buildSnapshot(_ raw: RawInputs) -> Snapshot {
    var warnings = raw.warnings
    let agents = raw.agents ?? []
    if raw.agents == nil { warnings.append(L("нет списка живых сессий: показываю только записи приложения", "no list of live sessions: showing app records only")) }

    func key(_ a: AgentRow) -> String {
        if let s = a.sessionId { return "s:" + s }
        if let p = a.pid { return "p:\(p)" }
        return "b:" + (a.bgId ?? a.name)
    }

    var agentBySession: [String: AgentRow] = [:]
    var agentByPid: [Int: AgentRow] = [:]
    for a in agents {
        if let s = a.sessionId { agentBySession[s] = a }
        if let p = a.pid { agentByPid[p] = a }
    }
    var registryByPid: [Int: RegistryRecord] = [:]
    var registryByHost: [String: RegistryRecord] = [:]
    for r in raw.registry {
        registryByPid[r.pid] = r
        // Only entries of live processes count: files of dead ones may stay on disk.
        let alive = agentByPid[r.pid] != nil || (r.sessionId.map { agentBySession[$0] != nil } ?? false)
        if alive, let host = r.hostSessionId { registryByHost[host] = r }
    }

    let cutoff = raw.now.addingTimeInterval(-Double(Rules.windowDays) * 86400)
    var used = Set<String>()
    var sessions: [SessionInfo] = []

    // 1. App sessions.
    for rec in raw.appRecords {
        var live: AgentRow?
        var reg: RegistryRecord?
        if let cli = rec.cliSessionId, let a = agentBySession[cli] {
            live = a
            reg = a.pid.flatMap { registryByPid[$0] }
        } else if let r = registryByHost[rec.sessionId] {
            reg = r
            live = agentByPid[r.pid] ?? r.sessionId.flatMap { agentBySession[$0] }
        }
        if let live { used.insert(key(live)) }
        if rec.isArchived || rec.isSideChat { continue }
        let recent = (rec.lastActivityAt ?? .distantPast) >= cutoff
        let state = Rules.state(live: live, record: rec)
        // A waiting session stays in the list no matter how long it waits: the app keeps it too.
        guard live != nil || recent || state == .waiting else { continue }
        var text: String?
        var isRequest = false
        var since: Date?
        switch state {
        case .waiting:
            text = Rules.waitingText(record: rec, live: live, transcripts: raw.transcripts)
            isRequest = true
            since = live?.isWaiting == true
                ? (reg?.statusUpdatedAt ?? rec.standingAskAt ?? rec.lastActivityAt)
                : (rec.standingAskAt ?? rec.lastActivityAt)
        case .tail:
            text = TextTools.nonEmpty(rec.summaryNeedsAction).map { TextTools.clean($0) }
            isRequest = true
            since = rec.lastActivityAt
        case .working:
            since = reg?.statusUpdatedAt
        case .unseen, .other:
            text = (TextTools.nonEmpty(rec.summaryDetail) ?? TextTools.nonEmpty(rec.wrapUpDescription))
                .map { TextTools.clean($0) }
            since = rec.lastActivityAt
        }

        sessions.append(SessionInfo(
            id: rec.sessionId, appId: rec.sessionId,
            cliSessionId: live?.sessionId ?? rec.cliSessionId, bgId: nil,
            title: rec.title, cwd: rec.cwd, folder: TextTools.folderName(rec.cwd), place: .app,
            live: live != nil, liveStatus: live?.status, state: state,
            text: text, textIsRequest: isRequest, since: since,
            lastActivity: rec.lastActivityAt, parentAppId: rec.parentAppId,
            summaryCategory: rec.summaryCategory, starred: rec.isStarred, pid: live?.pid,
            lastFocused: rec.lastFocusedAt
        ))
    }

    // 2. Live sessions without an app record: terminal and background.
    for a in agents where !used.contains(key(a)) {
        let reg = a.pid.flatMap { registryByPid[$0] }
        var state = Rules.state(live: a, record: nil)
        let lastReply = a.sessionId.flatMap { raw.transcripts.lastAssistantText(cliSessionId: $0) }
        let lastSaid = lastReply.flatMap { TextTools.extractAsk($0) }
        // Terminals have no "question asked" mark like the app does. Stopped and ended with a question: a loose end.
        if state == .other, let lastReply, TextTools.endsWithQuestion(lastReply) { state = .tail }
        var text: String?
        var isRequest = false
        switch state {
        case .waiting:
            isRequest = true
            let label = TextTools.waitingLabel(a.waitingFor)
            if a.waitingFor == "permission prompt" || lastSaid == nil {
                text = label
            } else {
                text = lastSaid
            }
        case .working:
            text = nil
        case .tail:
            isRequest = true
            text = lastSaid
        default:
            text = lastSaid
        }
        let id = a.sessionId ?? a.bgId ?? "pid-\(a.pid ?? 0)"
        sessions.append(SessionInfo(
            id: id, appId: nil, cliSessionId: a.sessionId,
            bgId: a.kind == "background" ? a.bgId : nil,
            title: a.name.isEmpty ? L("Без названия", "Untitled") : a.name, cwd: a.cwd,
            folder: TextTools.folderName(a.cwd),
            place: a.kind == "background" ? .background : .terminal,
            live: a.pid != nil, liveStatus: a.status, state: state,
            text: text, textIsRequest: isRequest,
            since: reg?.statusUpdatedAt ?? a.startedAt,
            lastActivity: reg?.statusUpdatedAt ?? a.startedAt,
            parentAppId: nil, summaryCategory: nil, starred: false, pid: a.pid
        ))
    }

    return Snapshot(generatedAt: raw.now, sessions: sessions, warnings: warnings)
}
