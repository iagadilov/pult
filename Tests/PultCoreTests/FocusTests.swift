import XCTest
@testable import PultCore

final class FocusTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Almaty")!; return c }()

    override func setUp() { Lang.chosen = .ru }

    private func overlay() -> Overlay {
        var o = Overlay()
        o.goals = ["Сайт", "Продажи"]
        return o
    }

    // MARK: пометка фокуса

    func testStartSwitchAndEndTime() {
        var o = overlay()
        XCTAssertFalse(o.startFocus(on: "Нет такой", minutes: 25, now: t0))
        XCTAssertTrue(o.startFocus(on: "Сайт", minutes: 25, now: t0))
        let end = o.goalFocus!.until
        XCTAssertTrue(o.switchFocus(to: "Продажи", now: t0.addingTimeInterval(300)))
        XCTAssertEqual(o.goalFocus?.goal, "Продажи")
        XCTAssertEqual(o.goalFocus?.until, end)
        XCTAssertFalse(o.switchFocus(to: "Сайт", now: end.addingTimeInterval(1)))
    }

    func testFocusFollowsGoalEdits() {
        var o = overlay()
        o.startFocus(on: "Сайт", minutes: 25, now: t0)
        o.renameGoal("Сайт", to: "Новый сайт")
        XCTAssertEqual(o.goalFocus?.goal, "Новый сайт")
        let backup = o.removeGoal("Новый сайт")!
        XCTAssertNil(o.goalFocus)
        XCTAssertTrue(o.restoreGoal(backup))
        XCTAssertEqual(o.goalFocus?.goal, "Новый сайт")
        o.setGoalDone("Новый сайт", true, now: t0)
        XCTAssertNil(o.goalFocus)
    }

    func testFocusSurvivesSaveAndOldFileKeepsRussian() throws {
        var o = overlay()
        o.startFocus(on: "Сайт", minutes: 50, now: t0)
        o.language = .en
        let back = try XCTUnwrap(Overlay.decode(o.encoded()))
        XCTAssertEqual(back.goalFocus, o.goalFocus)
        XCTAssertEqual(back.language, .en)
        let old = try XCTUnwrap(Overlay.decode(Data(#"{"goals":["А"]}"#.utf8)))
        XCTAssertEqual(old.language, .ru)
        XCTAssertNil(old.goalFocus)
        XCTAssertEqual(Overlay().language, .auto)
        XCTAssertEqual(Overlay.decode(Overlay().encoded())?.language, .auto)   // новый человек не съезжает на русский
    }

    func testTimeWithoutGoalMovesToLanguageFreeKey() throws {
        let old = Data(#"{"days":{"2026-12-25":{"Без цели":90,"":10,"Сайт":5}},"stintOnGoal":0}"#.utf8)
        let log = try XCTUnwrap(TimeLog.decode(old))
        XCTAssertEqual(log.days["2026-12-25"], ["": 100, "Сайт": 5])
        XCTAssertEqual(TimeLog.decode(log.encoded()), log)
    }

    // MARK: журнал времени

    func testTimeGoesToGoalAndDay() {
        var log = TimeLog()
        let focus = GoalFocus(goal: "Сайт", startedAt: t0, until: t0.addingTimeInterval(1500))
        log.add(goal: "Сайт", seconds: 10, now: t0, focus: nil, calendar: cal)
        log.add(goal: "Сайт", seconds: 10, now: t0, focus: focus, calendar: cal)
        log.add(goal: "Продажи", seconds: 5, now: t0, focus: focus, calendar: cal)
        log.add(goal: "Сайт", seconds: 7, now: t0.addingTimeInterval(86400), focus: nil, calendar: cal)
        XCTAssertEqual(log.seconds(goal: "Сайт", on: t0, calendar: cal), 20)
        XCTAssertEqual(log.total(on: t0, calendar: cal), 25)
        XCTAssertEqual(log.onGoal(in: focus), 10)
        // Новый фокус считается с нуля.
        let next = GoalFocus(goal: "Продажи", startedAt: t0.addingTimeInterval(60), until: t0.addingTimeInterval(1500))
        XCTAssertEqual(log.onGoal(in: next), 0)
    }

    func testRenameMovesTimeAndPruneDropsOldDays() {
        var log = TimeLog()
        log.add(goal: "Сайт", seconds: 30, now: t0, focus: nil, calendar: cal)
        log.add(goal: "Лендинг", seconds: 5, now: t0, focus: nil, calendar: cal)
        log.rename("Сайт", to: "Лендинг")
        XCTAssertEqual(log.seconds(goal: "Лендинг", on: t0, calendar: cal), 35)
        XCTAssertEqual(log.seconds(goal: "Сайт", on: t0, calendar: cal), 0)
        log.prune(now: t0.addingTimeInterval(200 * 86400), calendar: cal)
        XCTAssertTrue(log.days.isEmpty)
        XCTAssertEqual(TimeLog.decode(log.encoded()), log)
    }

    // MARK: напоминание

    private func run(_ watch: inout FocusWatch, _ focus: GoalFocus?, _ steps: [(Double, String?)], canShow: Bool = true) -> [Double] {
        steps.compactMap { at, goal in
            if case .drift = watch.step(now: t0.addingTimeInterval(at), focus: focus, openGoal: goal, canShow: canShow) { return at }
            return nil
        }
    }

    func testShortGlanceIsNotDrift() {
        var w = FocusWatch()
        let f = GoalFocus(goal: "Сайт", startedAt: t0, until: t0.addingTimeInterval(1500))
        XCTAssertEqual(run(&w, f, [(0, "Сайт"), (10, "Продажи"), (20, "Сайт"), (30, "Продажи"), (40, "Продажи"), (45, nil), (50, "Продажи")]), [])
    }

    func testNudgesOnceThenWaits() {
        var w = FocusWatch()
        let f = GoalFocus(goal: "Сайт", startedAt: t0, until: t0.addingTimeInterval(1500))
        let long = stride(from: 0.0, through: 400, by: 10).map { ($0, Optional("Продажи")) }
        XCTAssertEqual(run(&w, f, long), [20, 320])
    }

    func testHiddenNudgeIsNotLost() {
        var w = FocusWatch()
        let f = GoalFocus(goal: "Сайт", startedAt: t0, until: t0.addingTimeInterval(1500))
        XCTAssertEqual(run(&w, f, [(0, "Продажи"), (30, "Продажи")], canShow: false), [])
        XCTAssertEqual(run(&w, f, [(40, "Продажи")]), [40])
    }

    func testFinishAndNoFocus() {
        var w = FocusWatch()
        let f = GoalFocus(goal: "Сайт", startedAt: t0, until: t0.addingTimeInterval(60))
        XCTAssertEqual(w.step(now: t0.addingTimeInterval(60), focus: f, openGoal: nil, canShow: true), .finished)
        XCTAssertEqual(w.step(now: t0.addingTimeInterval(70), focus: nil, openGoal: "Продажи", canShow: true), .none)
    }

    // MARK: сводка

    func testSummaryGroupsByGoalWaitingFirst() {
        var o = overlay()
        o.goalOf = ["a": "Сайт", "b": "Продажи", "c": "Продажи", "d": "Продажи", "e": "Продажи", "h": "Сайт"]
        func s(_ id: String, _ st: SessionState, _ ago: Double, done: Bool = false) -> SessionInfo {
            SessionInfo(id: id, title: id.uppercased(), state: st, text: st == .working ? nil : "текст \(id)",
                        since: t0.addingTimeInterval(-ago), lastActivity: t0.addingTimeInterval(-ago),
                        summaryCategory: done ? "completed" : nil)
        }
        let all = [s("a", .working, 5), s("b", .tail, 5), s("c", .waiting, 50), s("d", .waiting, 5),
                   s("e", .unseen, 5, done: true), s("f", .waiting, 1), s("h", .other, 1, done: true)]
        let snap = Snapshot(generatedAt: t0, sessions: all)
        let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        var log = TimeLog()
        log.add(goal: "Продажи", seconds: 4800, now: t0, focus: nil, calendar: cal)
        let sum = StatusSummary.make(board: makeBoard(snapshot: snap, overlay: o, now: t0), overlay: o, byId: byId,
                                     time: log, now: t0, calendar: cal)
        XCTAssertEqual(sum.groups.map(\.goal), ["Продажи", "Сайт", nil])
        XCTAssertEqual(sum.groups[0].lines.map(\.id), ["d", "c", "e"])
        XCTAssertEqual(sum.groups[0].more, 1)
        XCTAssertEqual([sum.waiting, sum.tails, sum.working, sum.unseen, sum.doneToday], [3, 1, 1, 1, 2])
        let text = sum.plainText(clock: "10:42")
        XCTAssertTrue(text.contains("Продажи (сегодня 1 ч 20 мин)\n- ответь: D. текст d\n"), text)
        XCTAssertTrue(text.contains("- и ещё 1"))
        XCTAssertTrue(text.contains("- идёт: A\n"))
        XCTAssertTrue(text.contains("Без цели\n- ответь: F"))
    }

    func testManyFinishedDoNotHideRunning() {
        func s(_ id: String, _ st: SessionState) -> SessionInfo { SessionInfo(id: id, title: id, state: st) }
        let many = (1...5).map { s("u\($0)", .unseen) } + [s("r1", .working), s("t1", .tail)]
        XCTAssertEqual(StatusSummary.pick(many, cap: 3).map(\.id), ["u1", "r1", "t1"])
        let asks = (1...4).map { s("w\($0)", .waiting) } + many
        XCTAssertEqual(StatusSummary.pick(asks, cap: 3).map(\.id), ["w1", "w2", "w3"])
        XCTAssertEqual(StatusSummary.pick([s("u1", .unseen), s("u2", .unseen)], cap: 3).map(\.id), ["u1", "u2"])
    }

    func testDurationWords() {
        XCTAssertEqual([0, 59, 60, 3599, 3600, 4800].map(TextTools.duration),
                       ["меньше минуты", "меньше минуты", "1 мин", "59 мин", "1 ч", "1 ч 20 мин"])
        Lang.chosen = .en
        XCTAssertEqual(TextTools.duration(4800), "1 h 20 min")
        Lang.chosen = .ru
    }
}
