import XCTest
@testable import PultCore

final class OverlayTests: XCTestCase {
    override class func setUp() { Lang.chosen = .ru }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    private func session(_ id: String, _ state: SessionState, since: Double = 10,
                         live: Bool = false, liveStatus: String? = nil, parent: String? = nil,
                         cwd: String = "/Users/test/Developer/demo") -> SessionInfo {
        SessionInfo(id: id, appId: id, title: "Сессия " + id, cwd: cwd, folder: "demo",
                    live: live, liveStatus: liveStatus, state: state, text: "вопрос " + id,
                    textIsRequest: state == .waiting, since: ago(since), lastActivity: ago(since),
                    parentAppId: parent)
    }

    private func snap(_ sessions: [SessionInfo]) -> Snapshot { Snapshot(generatedAt: now, sessions: sessions) }

    func testBoardSplitsByStateAndSortsWaiting() {
        let s = snap([
            session("new", .waiting, since: 5),
            session("old", .waiting, since: 500),
            session("livePrompt", .waiting, since: 1, live: true, liveStatus: "waiting"),
            session("t", .tail), session("w", .working), session("u", .unseen), session("o", .other),
        ])
        let b = makeBoard(snapshot: s, overlay: Overlay(), now: now)
        // First the one whose process is stopped right now, then the newest.
        XCTAssertEqual(b.waiting.map(\.id), ["livePrompt", "new", "old"])
        XCTAssertEqual(b.tails.count, 1)
        XCTAssertEqual(b.working.count, 1)
        XCTAssertEqual(b.unseen.count, 1)
        XCTAssertEqual(b.others.count, 1)
        XCTAssertEqual(b.waitingCount, 3)
    }

    func testFocusIsPulledOutAndStillCounted() {
        var o = Overlay()
        o.focusId = "a"
        let b = makeBoard(snapshot: snap([session("a", .waiting), session("b", .waiting)]), overlay: o, now: now)
        XCTAssertEqual(b.focus?.id, "a")
        XCTAssertEqual(b.waiting.map(\.id), ["b"])
        XCTAssertEqual(b.waitingCount, 2)
    }

    func testLaterHidesUntilTime() {
        var o = Overlay()
        o.later["a"] = now.addingTimeInterval(3600)
        o.later["b"] = now.addingTimeInterval(-60)   // time is up
        let b = makeBoard(snapshot: snap([session("a", .waiting), session("b", .waiting)]), overlay: o, now: now)
        XCTAssertEqual(b.waiting.map(\.id), ["b"])
        XCTAssertEqual(b.laterCount, 1)
    }

    func testClosedHidesUntilNewActivity() {
        var o = Overlay()
        o.closed["quiet"] = ago(5)     // marked done after its last activity
        o.closed["revived"] = ago(60)  // the session woke up after it was marked done
        let b = makeBoard(snapshot: snap([
            session("quiet", .tail, since: 30),
            session("revived", .waiting, since: 10),
        ]), overlay: o, now: now)
        XCTAssertTrue(b.tails.isEmpty)
        XCTAssertEqual(b.waiting.map(\.id), ["revived"])
        XCTAssertEqual(b.closedCount, 1)
    }

    func testGoalOrderManualThenParentThenFolder() {
        var o = Overlay()
        o.goals = ["Продажи и лиды", "Магазин", "Обучение"]
        o.goalOf["parent"] = "Продажи и лиды"
        o.goalOf["own"] = "Обучение"
        o.folderRules = [FolderRule(contains: "shop", goal: "Магазин")]
        let parent = session("parent", .other)
        let child = session("child", .other, parent: "parent")
        let own = session("own", .other, parent: "parent")
        let byFolder = session("f", .other, cwd: "/Users/test/Developer/shop-alpha")
        let none = session("n", .other)
        let byId = Dictionary(uniqueKeysWithValues: [parent, child, own, byFolder, none].map { ($0.id, $0) })
        XCTAssertEqual(o.goal(for: child, byId: byId), "Продажи и лиды")
        XCTAssertEqual(o.goal(for: own, byId: byId), "Обучение")
        XCTAssertEqual(o.goal(for: byFolder, byId: byId), "Магазин")
        XCTAssertNil(o.goal(for: none, byId: byId))
    }

    func testGoalIgnoresDeletedGoalName() {
        var o = Overlay()
        o.goalOf["a"] = "Цель, которую удалили"
        let a = session("a", .other)
        XCTAssertNil(o.goal(for: a, byId: ["a": a]))
    }

    func testFirstPollIsSilentThenNewWaitingIsAnnounced() {
        var o = Overlay()
        let first = makeBoard(snapshot: snap([session("a", .waiting, since: 200)]), overlay: o, now: now)
        XCTAssertTrue(announcements(board: first, overlay: &o, now: now, firstPoll: true).isEmpty)

        let second = makeBoard(snapshot: snap([
            session("a", .waiting, since: 200), session("b", .waiting, since: 1),
        ]), overlay: o, now: now)
        let out = announcements(board: second, overlay: &o, now: now, firstPoll: false)
        XCTAssertEqual(out.map(\.sessionId), ["b"])
        XCTAssertEqual(out[0].text, "Сессия b: вопрос b")

        // The same poll again: no repeats.
        XCTAssertTrue(announcements(board: second, overlay: &o, now: now, firstPoll: false).isEmpty)
    }

    func testReminderFiresOnceAfterAnHour() {
        var o = Overlay()
        let fresh = makeBoard(snapshot: snap([session("a", .waiting, since: 10)]), overlay: o, now: now)
        _ = announcements(board: fresh, overlay: &o, now: now, firstPoll: false)

        let later = now.addingTimeInterval(61 * 60)
        let out = announcements(board: fresh, overlay: &o, now: later, firstPoll: false)
        XCTAssertEqual(out.count, 1)
        XCTAssertTrue(out[0].isReminder)
        XCTAssertTrue(announcements(board: fresh, overlay: &o, now: later.addingTimeInterval(600), firstPoll: false).isEmpty)
    }

    func testQuietModeSuppressesButRemembers() {
        var o = Overlay()
        o.quietUntil = now.addingTimeInterval(1500)
        let b = makeBoard(snapshot: snap([session("a", .waiting, since: 1)]), overlay: o, now: now)
        XCTAssertTrue(announcements(board: b, overlay: &o, now: now, firstPoll: false).isEmpty)
        // After quiet mode the same wait does not pop up again.
        o.quietUntil = nil
        XCTAssertTrue(announcements(board: b, overlay: &o, now: now, firstPoll: false).isEmpty)
    }

    func testOverlaySurvivesRoundTripAndPartialFile() {
        var o = Overlay()
        o.focusId = "a"
        o.later["b"] = now
        o.goalOf["c"] = "Магазин"
        o.waitingLimit = 7
        XCTAssertEqual(Overlay.decode(o.encoded()), o)

        let partial = Overlay.decode(Data("{\"waitingLimit\": 3}".utf8))
        XCTAssertEqual(partial?.waitingLimit, 3)
        XCTAssertEqual(partial?.goals, Overlay.defaultGoals)
        XCTAssertNil(Overlay.decode(Data("мусор".utf8)))
    }
}
