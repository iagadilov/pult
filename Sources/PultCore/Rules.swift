import Foundation

/// Правила состояний. Сверены с боковой панелью приложения на 60 сессиях 24.12.2026:
/// «ждёт ответа» совпадает с её пометкой, «хвост» это наше дополнение.
public enum Rules {
    /// Сколько дней назад сессия ещё считается «недавней».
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

    /// Приложение считает, что сессия ждёт ответа. Сверено с его списком 24.12.2026: из 17 сессий,
    /// которые приложение помечает «нужен ответ», правило ловит 15. Две живые сессии оно пропускает:
    /// признака в файлах у них нет (одна из них не менялась 14 минут, так что это не гонка замера).
    /// В пульте такие попадают в «Хвосты», если итог хода заканчивается просьбой.
    public static func asksNow(_ r: AppRecord) -> Bool {
        if r.hasStandingAsk {
            // Вопрос привязан к реплике: висит, пока на него не ответят.
            if r.standingAskId != nil { return true }
            // Старый формат без номера реплики: приложение снимает пометку, когда сессию открыли.
            guard let at = r.standingAskAt, let focus = r.lastFocusedAt else { return false }
            return focus < at
        }
        // Вопроса-пометки нет, но итог хода заканчивается вопросом, и его ещё не открывали.
        if r.wrapUpAsksUser, let active = r.lastActivityAt {
            return (r.lastFocusedAt ?? .distantPast) < active
        }
        return false
    }

    /// Строка «что нужно» для сессии приложения, которая ждёт ответа.
    static func waitingText(record r: AppRecord, live: AgentRow?, transcripts: TranscriptReading) -> String {
        if live?.waitingFor == "permission prompt" {
            return TextTools.waitingLabel(live?.waitingFor)
        }
        // 1. Приложение само выделило вопрос.
        if let ask = TextTools.nonEmpty(r.answerBoxAsk) { return TextTools.clean(ask) }

        let cliIds = ([r.cliSessionId].compactMap { $0 } + r.priorCliSessionIds)
        if let askId = r.standingAskId {
            // 2. Сводка описывает ту же реплику, где задан вопрос.
            if askId == r.summaryUuid {
                if let t = TextTools.nonEmpty(r.summaryNeedsAction) ?? TextTools.nonEmpty(r.wrapUpNeedsUser) {
                    return TextTools.clean(t)
                }
            }
            // 3. Сводка уже про другой ход: берём саму реплику с вопросом.
            if let raw = transcripts.messageText(cliSessionIds: cliIds, uuid: askId),
               let ask = TextTools.extractAsk(raw) {
                return ask
            }
        } else if let t = TextTools.nonEmpty(r.wrapUpAsksUser ? r.wrapUpNeedsUser : nil)
                    ?? TextTools.nonEmpty(r.summaryNeedsAction)
                    ?? TextTools.nonEmpty(r.wrapUpNeedsUser) {
            return TextTools.clean(t)
        }
        // Живая сессия ждёт прямо сейчас: вопрос в её последней реплике.
        if live?.isWaiting == true, let cli = live?.sessionId ?? r.cliSessionId,
           let raw = transcripts.lastAssistantText(cliSessionId: cli),
           let ask = TextTools.extractAsk(raw) {
            return ask
        }
        if live?.isWaiting == true { return TextTools.waitingLabel(live?.waitingFor) }
        // 4. Ничего не нашли.
        return L("открой, чтобы увидеть вопрос", "open it to see the question")
    }
}

/// Собирает из сырых данных список сессий. Чистая функция: ничего не читает и не пишет.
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
        // Учитываем только записи живых процессов: файлы умерших могут остаться на диске.
        let alive = agentByPid[r.pid] != nil || (r.sessionId.map { agentBySession[$0] != nil } ?? false)
        if alive, let host = r.hostSessionId { registryByHost[host] = r }
    }

    let cutoff = raw.now.addingTimeInterval(-Double(Rules.windowDays) * 86400)
    var used = Set<String>()
    var sessions: [SessionInfo] = []

    // 1. Сессии приложения.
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
        // Ждущая сессия нужна в списке, сколько бы она ни ждала: приложение её тоже держит.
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

    // 2. Живые сессии без записи приложения: терминал и фон.
    for a in agents where !used.contains(key(a)) {
        let reg = a.pid.flatMap { registryByPid[$0] }
        var state = Rules.state(live: a, record: nil)
        let lastReply = a.sessionId.flatMap { raw.transcripts.lastAssistantText(cliSessionId: $0) }
        let lastSaid = lastReply.flatMap { TextTools.extractAsk($0) }
        // У терминала нет пометки «задан вопрос», как у приложения. Стоит и закончила вопросом: хвост.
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
