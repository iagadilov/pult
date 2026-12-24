import XCTest
@testable import PultCore

/// All names and texts in the tests are made up.
final class RulesTests: XCTestCase {
    override class func setUp() { Lang.chosen = .ru }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    private struct FakeTranscripts: TranscriptReading {
        var byUuid: [String: String] = [:]
        var last: [String: String] = [:]
        func messageText(cliSessionIds: [String], uuid: String) -> String? { byUuid[uuid] }
        func lastAssistantText(cliSessionId: String) -> String? { last[cliSessionId] }
    }

    private func record(_ id: String, _ configure: (inout AppRecord) -> Void = { _ in }) -> AppRecord {
        var r = AppRecord(sessionId: "local_" + id)
        r.title = "Сессия " + id
        r.cwd = "/Users/test/Developer/demo"
        r.cliSessionId = "cli-" + id
        r.lastActivityAt = ago(30)
        r.lastFocusedAt = ago(10)
        configure(&r)
        return r
    }

    private func snapshot(
        agents: [AgentRow]? = [], registry: [RegistryRecord] = [], records: [AppRecord],
        transcripts: TranscriptReading = NoTranscripts()
    ) -> Snapshot {
        buildSnapshot(RawInputs(agents: agents, registry: registry, appRecords: records,
                                transcripts: transcripts, now: now))
    }

    // MARK: states

    func testStandingAskMeansWaiting() {
        let r = record("a") { $0.hasStandingAsk = true; $0.standingAskId = "ask-a"; $0.standingAskAt = self.ago(120) }
        let s = snapshot(records: [r]).sessions[0]
        XCTAssertEqual(s.state, .waiting)
        XCTAssertEqual(s.since, ago(120))
        XCTAssertTrue(s.textIsRequest)
    }

    func testOldFormatAskCountsOnlyUntilOpened() {
        // A question without a message id, the session was opened later: the app considers it idle.
        let opened = record("a2") {
            $0.hasStandingAsk = true; $0.standingAskAt = self.ago(120); $0.lastFocusedAt = self.ago(10)
            $0.summaryCategory = "blocked"; $0.summaryNeedsAction = "выбери обложку"
        }
        XCTAssertEqual(snapshot(records: [opened]).sessions[0].state, .tail)

        let notOpened = record("a3") {
            $0.hasStandingAsk = true; $0.standingAskAt = self.ago(120); $0.lastFocusedAt = self.ago(300)
            $0.summaryNeedsAction = "выбери обложку"
        }
        let s = snapshot(records: [notOpened]).sessions[0]
        XCTAssertEqual(s.state, .waiting)
        XCTAssertEqual(s.text, "выбери обложку")

        let neverOpened = record("a4") {
            $0.hasStandingAsk = true; $0.standingAskAt = self.ago(120); $0.lastFocusedAt = nil
            $0.lastActivityAt = self.ago(120); $0.summaryCategory = "completed"
        }
        XCTAssertNotEqual(snapshot(records: [neverOpened]).sessions[0].state, .waiting)
    }

    func testWrapUpQuestionWaitsUntilOpened() {
        let fresh = record("a5") {
            $0.wrapUpAsksUser = true; $0.wrapUpNeedsUser = "Печатаем все три макета?"
            $0.lastActivityAt = self.ago(30); $0.lastFocusedAt = self.ago(90)
        }
        let s = snapshot(records: [fresh]).sessions[0]
        XCTAssertEqual(s.state, .waiting)
        XCTAssertEqual(s.text, "Печатаем все три макета?")

        let opened = record("a6") {
            $0.wrapUpAsksUser = true; $0.wrapUpNeedsUser = "Печатаем все три макета?"
            $0.lastActivityAt = self.ago(30); $0.lastFocusedAt = self.ago(5)
        }
        XCTAssertNotEqual(snapshot(records: [opened]).sessions[0].state, .waiting)
    }

    func testOldWaitingSessionIsKeptOutsideWindow() {
        let month = 60.0 * 24 * 30
        let old = record("a7") {
            $0.hasStandingAsk = true; $0.standingAskId = "ask-old"
            $0.lastActivityAt = self.ago(month); $0.lastFocusedAt = self.ago(month + 60)
        }
        XCTAssertEqual(snapshot(records: [old]).sessions.map(\.state), [.waiting])
    }

    func testBlockedSummaryWithoutStandingAskIsTail() {
        let r = record("b") {
            $0.summaryCategory = "blocked"
            $0.summaryNeedsAction = "напиши слово «готово» после оплаты"
        }
        let s = snapshot(records: [r]).sessions[0]
        XCTAssertEqual(s.state, .tail)
        XCTAssertEqual(s.text, "напиши слово «готово» после оплаты")
    }

    func testBlockedWithoutNeedsActionIsNotTail() {
        let r = record("c") { $0.summaryCategory = "blocked"; $0.summaryNeedsAction = "  " }
        XCTAssertEqual(snapshot(records: [r]).sessions[0].state, .other)
    }

    func testActivityAfterLastFocusIsUnseen() {
        let r = record("d") {
            $0.lastActivityAt = self.ago(5); $0.lastFocusedAt = self.ago(60)
            $0.summaryCategory = "completed"; $0.summaryDetail = "статья выложена"
        }
        let s = snapshot(records: [r]).sessions[0]
        XCTAssertEqual(s.state, .unseen)
        XCTAssertEqual(s.text, "статья выложена")
        XCTAssertFalse(s.textIsRequest)
    }

    func testNeverFocusedIsUnseen() {
        let r = record("e") { $0.lastFocusedAt = nil }
        XCTAssertEqual(snapshot(records: [r]).sessions[0].state, .unseen)
    }

    func testLiveBusyBeatsOldStandingAsk() {
        let r = record("f") { $0.hasStandingAsk = true; $0.standingAskAt = self.ago(300) }
        let a = AgentRow(pid: 10, sessionId: "cli-f", status: "busy")
        let s = snapshot(agents: [a], records: [r]).sessions[0]
        XCTAssertEqual(s.state, .working)
        XCTAssertTrue(s.live)
    }

    func testLiveWaitingIsCaughtWithoutStandingAsk() {
        let r = record("g")
        let a = AgentRow(pid: 11, sessionId: "cli-g", status: "waiting", waitingFor: "input needed")
        let reg = RegistryRecord(pid: 11, sessionId: "cli-g", entrypoint: "claude-desktop",
                                 hostSessionId: "local_g", statusUpdatedAt: ago(2))
        let t = FakeTranscripts(last: ["cli-g": "Собрал два варианта.\n\nКакой берём: первый или второй?"])
        let s = snapshot(agents: [a], registry: [reg], records: [r], transcripts: t).sessions[0]
        XCTAssertEqual(s.state, .waiting)
        XCTAssertEqual(s.text, "Какой берём: первый или второй?")
        XCTAssertEqual(s.since, ago(2))
    }

    func testPermissionPromptGetsFixedLabel() {
        let r = record("h")
        let a = AgentRow(pid: 12, sessionId: "cli-h", status: "waiting", waitingFor: "permission prompt")
        let s = snapshot(agents: [a], records: [r]).sessions[0]
        XCTAssertEqual(s.text, "ждёт разрешения на действие")
    }

    // MARK: four branches of the "what is needed" text

    func testAskTextPrefersAnswerBox() {
        let r = record("i") {
            $0.hasStandingAsk = true; $0.standingAskId = "u1"; $0.summaryUuid = "u1"
            $0.answerBoxAsk = "Берём синюю обложку или зелёную?"
            $0.summaryNeedsAction = "другое"
        }
        XCTAssertEqual(snapshot(records: [r]).sessions[0].text, "Берём синюю обложку или зелёную?")
    }

    func testAskTextUsesSummaryWhenItDescribesTheSameMessage() {
        let r = record("j") {
            $0.hasStandingAsk = true; $0.standingAskId = "u2"; $0.summaryUuid = "u2"
            $0.summaryNeedsAction = "Какой адрес указать?"
        }
        XCTAssertEqual(snapshot(records: [r]).sessions[0].text, "Какой адрес указать?")
    }

    func testAskTextReadsTranscriptWhenSummaryIsAboutAnotherTurn() {
        let r = record("k") {
            $0.hasStandingAsk = true; $0.standingAskId = "old-ask"; $0.summaryUuid = "newer-turn"
            $0.summaryCategory = "completed"; $0.summaryDetail = "статья опубликована"
        }
        let t = FakeTranscripts(byUuid: ["old-ask": "Сделал три варианта.\n\n**Красим** стену в белый цвет?"])
        let s = snapshot(records: [r], transcripts: t).sessions[0]
        XCTAssertEqual(s.text, "Красим стену в белый цвет?")
    }

    func testAskTextFallsBackToOpenHint() {
        let r = record("l") { $0.hasStandingAsk = true; $0.standingAskId = "missing"; $0.summaryUuid = "other" }
        XCTAssertEqual(snapshot(records: [r]).sessions[0].text, "открой, чтобы увидеть вопрос")
    }

    // MARK: selection

    func testArchivedSideChatAndOldAreSkipped() {
        let archived = record("m") { $0.isArchived = true }
        let side = record("n") { $0.isSideChat = true }
        let old = record("o") { $0.lastActivityAt = self.ago(60 * 24 * 30); $0.lastFocusedAt = self.ago(60 * 24 * 29) }
        let fresh = record("p")
        let s = snapshot(records: [archived, side, old, fresh])
        XCTAssertEqual(s.sessions.map(\.id), ["local_p"])
    }

    func testOldButLiveSessionIsKept() {
        let old = record("q") { $0.lastActivityAt = self.ago(60 * 24 * 30) }
        let a = AgentRow(pid: 13, sessionId: "cli-q", status: "idle")
        XCTAssertEqual(snapshot(agents: [a], records: [old]).sessions.count, 1)
    }

    func testTerminalAndBackgroundSessionsAppearOnce() {
        let appRec = record("r")
        let appRow = AgentRow(pid: 20, sessionId: "cli-r", status: "idle")
        let term = AgentRow(pid: 21, sessionId: "cli-term", cwd: "/Users/test/Developer/site",
                            name: "правка лендинга", status: "busy")
        let bg = AgentRow(pid: nil, bgId: "ab12cd34", sessionId: "ab12cd34-0000", cwd: "/Users/test/Developer/leads",
                          kind: "background", name: "поиск лидов", status: nil, state: "blocked")
        let s = snapshot(agents: [appRow, term, bg], records: [appRec])
        XCTAssertEqual(s.sessions.count, 3)
        let t = s.sessions.first { $0.id == "cli-term" }!
        XCTAssertEqual(t.place, .terminal)
        XCTAssertEqual(t.state, .working)
        XCTAssertEqual(t.folder, "site")
        let b = s.sessions.first { $0.bgId == "ab12cd34" }!
        XCTAssertEqual(b.place, .background)
        XCTAssertEqual(b.state, .waiting)
        XCTAssertFalse(b.live)
    }

    func testLiveRowOfArchivedSessionDoesNotLeakAsTerminal() {
        let archived = record("s") { $0.isArchived = true }
        let row = AgentRow(pid: 30, sessionId: "cli-s", status: "idle")
        XCTAssertTrue(snapshot(agents: [row], records: [archived]).sessions.isEmpty)
    }

    func testHostSessionIdLinksWhenCliIdChanged() {
        let r = record("t") { $0.cliSessionId = "stale-cli" }
        let row = AgentRow(pid: 40, sessionId: "fresh-cli", status: "busy")
        let reg = RegistryRecord(pid: 40, sessionId: "fresh-cli", entrypoint: "claude-desktop", hostSessionId: "local_t")
        let s = snapshot(agents: [row], registry: [reg], records: [r])
        XCTAssertEqual(s.sessions.count, 1)
        XCTAssertEqual(s.sessions[0].state, .working)
    }

    // MARK: broken format

    func testMissingAgentsListStillShowsAppSessions() {
        let r = record("u") { $0.hasStandingAsk = true; $0.standingAskId = "ask-u" }
        let s = snapshot(agents: nil, records: [r])
        XCTAssertEqual(s.sessions.count, 1)
        XCTAssertFalse(s.warnings.isEmpty)
    }

    func testParsersSurviveGarbage() {
        XCTAssertNil(AgentRow.parse(Data("not json".utf8)))
        XCTAssertNil(AgentRow.parse(Data("{\"a\":1}".utf8)))
        XCTAssertNil(AgentRow.parse(Data("[1, 2]".utf8)))
        XCTAssertEqual(AgentRow.parse(Data("[]".utf8))?.count, 0)          // no sessions is not a failure
        XCTAssertEqual(AgentRow.parse(Data("[1, {\"pid\": 7}]".utf8))?.map(\.pid), [7])
        XCTAssertNil(AppRecord.parse(["title": "без номера"]))
        XCTAssertNil(RegistryRecord.parse(["sessionId": "x"]))
        let odd = AppRecord.parse([
            "sessionId": "local_x", "standingAsk": ["at": "не число"],
            "postTurnSummary": "строка вместо словаря", "lastActivityAt": NSNull(),
        ])
        XCTAssertEqual(odd?.hasStandingAsk, true)
        XCTAssertNil(odd?.standingAskAt)
        XCTAssertNil(odd?.summaryCategory)
    }

    func testAppRecordParsesRealShape() {
        let r = AppRecord.parse([
            "sessionId": "local_y", "cliSessionId": "cli-y", "title": "Тест", "cwd": "/tmp/x",
            "lastActivityAt": 1_800_000_000_000.0, "lastFocusedAt": 1_799_999_000_000.0,
            "standingAsk": ["at": 1_799_999_500_000.0, "id": "uuid-1"],
            "answerBox": ["ask": "Да или нет?"],
            "postTurnSummary": ["status_category": "blocked", "status_detail": "d", "needs_action": "n", "summarizes_uuid": "uuid-1"],
            "turnWrapUp": ["needsUser": "w"],
            "spawnedFrom": ["sessionId": "local_parent"],
            "btwLoweredFrom": NSNull(),
        ])!
        XCTAssertEqual(r.standingAskId, "uuid-1")
        XCTAssertEqual(r.answerBoxAsk, "Да или нет?")
        XCTAssertEqual(r.summaryNeedsAction, "n")
        XCTAssertEqual(r.parentAppId, "local_parent")
        XCTAssertFalse(r.isSideChat)
        XCTAssertEqual(r.lastActivityAt, Date(timeIntervalSince1970: 1_800_000_000))
    }
}

final class TextToolsTests: XCTestCase {
    func testExtractAskPicksLastQuestionLine() {
        let text = """
        ## Итог
        Сделал таблицу.

        | a | b |
        ```
        код ? не считается
        ```
        - Что выбираем: **вариант А** или [вариант Б](https://example.com)?
        Хорошего дня.
        """
        XCTAssertEqual(TextTools.extractAsk(text), "Что выбираем: вариант А или вариант Б?")
    }

    func testExtractAskFallsBackToLastLine() {
        XCTAssertEqual(TextTools.extractAsk("Первая строка.\nВсё готово, проверь."), "Всё готово, проверь.")
        XCTAssertNil(TextTools.extractAsk("\n\n"))
    }

    func testExtractAskTrimsLongLineToQuestionSentence() {
        let long = String(repeating: "Очень длинное вступление про работу. ", count: 8) + "Запускаем сейчас?"
        XCTAssertEqual(TextTools.extractAsk(long), "Запускаем сейчас?")
    }

    func testCleanTruncates() {
        let s = TextTools.clean(String(repeating: "а", count: 300), limit: 50)
        XCTAssertEqual(s.count, 50)
        XCTAssertTrue(s.hasSuffix("…"))
    }

    func testFolderNameUsesRepoForWorktrees() {
        XCTAssertEqual(TextTools.folderName("/Users/t/Developer/shop/.claude/worktrees/brave-fox-1a2b"), "shop")
        XCTAssertEqual(TextTools.folderName("/Users/t/Developer/shop"), "shop")
        XCTAssertEqual(TextTools.folderName(""), "")
    }

    func testPlural() {
        XCTAssertEqual([1, 2, 5, 11, 21, 22, 112].map { TextTools.plural($0, "хвост", "хвоста", "хвостов") },
                       ["хвост", "хвоста", "хвостов", "хвостов", "хвост", "хвоста", "хвостов"])
    }

    func testAge() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(TextTools.age(since: now.addingTimeInterval(-20), now: now), "сейчас")
        XCTAssertEqual(TextTools.age(since: now.addingTimeInterval(-300), now: now), "5 мин")
        XCTAssertEqual(TextTools.age(since: now.addingTimeInterval(-7200), now: now), "2 ч")
        XCTAssertEqual(TextTools.age(since: now.addingTimeInterval(-3 * 86400), now: now), "3 дн")
    }
}
