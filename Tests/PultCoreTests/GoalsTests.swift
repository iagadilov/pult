import XCTest
@testable import PultCore

final class GoalsTests: XCTestCase {
    override class func setUp() { Lang.chosen = .ru }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func base() -> Overlay {
        var o = Overlay()
        o.goals = ["Сайт", "Склад", "Найм"]
        o.goalOf = ["a": "Сайт", "b": "Склад", "c": "Сайт"]
        o.folderRules = [
            FolderRule(contains: "shop", goal: "Сайт"),
            FolderRule(contains: "stock", goal: "Склад"),
            FolderRule(contains: "landing", goal: "Сайт"),
        ]
        o.addTask(goal: "Сайт", title: "Форма заказа", now: now, id: "t1")
        o.addTask(goal: "Склад", title: "Остатки", now: now, id: "t2")
        o.addTask(goal: "Сайт", title: "Корзина", now: now, id: "t3")
        return o
    }

    // MARK: goal color

    func testGoalColorsStayPutWhenNeighboursChange() throws {
        var o = base()
        // An old file without colors: the color comes from the position, as before.
        XCTAssertEqual(o.goals.map { o.colorIndex(of: $0) }, [0, 1, 2])
        o.assignGoalColors()
        XCTAssertEqual(o.goals.map { o.colorIndex(of: $0) }, [0, 1, 2])   // assigning colors did not repaint anything

        // The first one is deleted: the rest keep their colors, a new one takes the free color.
        let backup = try XCTUnwrap(o.removeGoal("Сайт"))
        XCTAssertEqual(o.colorIndex(of: "Склад"), 1)
        XCTAssertEqual(o.colorIndex(of: "Найм"), 2)
        XCTAssertEqual(o.addGoal("Реклама"), .ok)
        XCTAssertEqual(o.colorIndex(of: "Реклама"), 0)

        // Reordering and renaming do not change the color.
        o.moveGoal("Найм", by: -1)
        XCTAssertEqual(o.colorIndex(of: "Найм"), 2)
        XCTAssertEqual(o.renameGoal("Найм", to: "Команда"), .ok)
        XCTAssertEqual(o.colorIndex(of: "Команда"), 2)

        // Restoring a deleted goal: with its own color, even if another goal has taken it.
        XCTAssertTrue(o.restoreGoal(backup))
        XCTAssertEqual(o.colorIndex(of: "Сайт"), 0)

        // Colors survive saving and loading, and are dropped for goals that are gone.
        var read = try XCTUnwrap(Overlay.decode(o.encoded()))
        XCTAssertEqual(read.goalColor, o.goalColor)
        read.goals.removeAll { $0 == "Команда" }
        read.prune(known: [], now: now)
        XCTAssertNil(read.goalColor["Команда"])
    }

    func testNinthGoalSharesTheLeastUsedColor() {
        var o = Overlay()
        for i in 1...Overlay.goalPalette { XCTAssertEqual(o.addGoal("Цель \(i)"), .ok) }
        XCTAssertEqual(Set(o.goals.map { o.colorIndex(of: $0) }).count, Overlay.goalPalette)   // the first eight are different
        XCTAssertEqual(o.addGoal("Девятая"), .ok)
        XCTAssertTrue((0..<Overlay.goalPalette).contains(o.colorIndex(of: "Девятая")))
    }

    // MARK: goals

    func testAddGoalCleansAndRejectsBadNames() {
        var o = base()
        XCTAssertEqual(o.addGoal("  Новая \n  цель  "), .ok)
        XCTAssertEqual(o.goals.last, "Новая цель")
        XCTAssertEqual(o.addGoal("   "), .empty)
        XCTAssertEqual(o.addGoal("сайт"), .duplicate)       // case does not matter
        XCTAssertEqual(o.addGoal("без цели"), .reserved)
        XCTAssertEqual(o.goals.count, 4)
    }

    func testRenameRewritesEverythingThatPointsAtTheGoal() {
        var o = base()
        o.setGoalDone("Сайт", true, now: now)
        XCTAssertEqual(o.renameGoal("Сайт", to: "Магазин"), .ok)
        XCTAssertEqual(o.goals, ["Магазин", "Склад", "Найм"])
        XCTAssertEqual(o.goalOf, ["a": "Магазин", "b": "Склад", "c": "Магазин"])
        XCTAssertEqual(o.folderRules.map(\.goal), ["Магазин", "Склад", "Магазин"])
        XCTAssertEqual(o.tasks.map(\.goal), ["Магазин", "Склад", "Магазин"])
        XCTAssertEqual(o.goalsDone["Магазин"], now)
        XCTAssertNil(o.goalsDone["Сайт"])
    }

    func testRenameRejectsDuplicateReservedEmptyAndMissing() {
        var o = base()
        let before = o
        XCTAssertEqual(o.renameGoal("Сайт", to: "склад"), .duplicate)
        XCTAssertEqual(o.renameGoal("Сайт", to: "Без цели"), .reserved)
        XCTAssertEqual(o.renameGoal("Сайт", to: "  "), .empty)
        XCTAssertEqual(o.renameGoal("Нет такой", to: "Что-то"), .missing)
        XCTAssertEqual(o, before)
        // Changing only the case of its own name is allowed.
        XCTAssertEqual(o.renameGoal("Сайт", to: "САЙТ"), .ok)
        XCTAssertEqual(o.goals.first, "САЙТ")
    }

    func testRemoveGoalCascadesAndRestoreBringsItBack() {
        var o = base()
        o.setGoalDone("Сайт", true, now: now)
        let before = o
        let backup = o.removeGoal("Сайт")
        XCTAssertNotNil(backup)
        XCTAssertEqual(o.goals, ["Склад", "Найм"])
        XCTAssertEqual(o.goalOf, ["b": "Склад"])
        XCTAssertEqual(o.folderRules.map(\.contains), ["stock"])
        XCTAssertEqual(o.tasks.map(\.id), ["t2"])
        XCTAssertNil(o.goalsDone["Сайт"])

        XCTAssertTrue(o.restoreGoal(backup!))
        XCTAssertEqual(o, before)   // in the same places, with the same tasks and links
    }

    func testRestoreDoesNotStealSessionsReassignedMeanwhile() {
        var o = base()
        let backup = o.removeGoal("Сайт")!
        o.goalOf["a"] = "Найм"                 // the session was moved while Undo was on screen
        XCTAssertTrue(o.restoreGoal(backup))
        XCTAssertEqual(o.goalOf["a"], "Найм")
        XCTAssertEqual(o.goalOf["c"], "Сайт")
    }

    func testRestoreIsRefusedWhenNameIsTakenAgain() {
        var o = base()
        let backup = o.removeGoal("Сайт")!
        o.addGoal("Сайт")
        XCTAssertFalse(o.restoreGoal(backup))
        XCTAssertEqual(o.goals.filter { $0 == "Сайт" }.count, 1)
    }

    func testDoneGoalLeavesOpenListButKeepsSessionLink() {
        var o = base()
        o.setGoalDone("Склад", true, now: now)
        XCTAssertEqual(o.openGoals, ["Сайт", "Найм"])
        XCTAssertEqual(o.doneGoals, ["Склад"])
        let s = SessionInfo(id: "b", title: "Сессия")
        XCTAssertEqual(o.goal(for: s, byId: [:]), "Склад")
        o.setGoalDone("Склад", false, now: now)
        XCTAssertEqual(o.openGoals, ["Сайт", "Склад", "Найм"])
    }

    func testMoveGoalStepsOverDoneOnes() {
        var o = base()
        o.setGoalDone("Склад", true, now: now)
        o.moveGoal("Найм", by: -1)             // "Склад" is done and hidden: go before "Сайт"
        XCTAssertEqual(o.openGoals, ["Найм", "Сайт"])
        o.moveGoal("Найм", by: -1)             // already at the top
        XCTAssertEqual(o.openGoals, ["Найм", "Сайт"])
        o.moveGoal("Найм", by: 1)
        XCTAssertEqual(o.openGoals, ["Сайт", "Найм"])
    }

    // MARK: tasks

    func testTasksAddToggleRenameRemove() {
        var o = base()
        XCTAssertEqual(o.addTask(goal: "Сайт", title: " Оплата  картой ", now: now, id: "t4"), .ok)
        XCTAssertEqual(o.addTask(goal: "Сайт", title: "  ", now: now), .empty)
        XCTAssertEqual(o.addTask(goal: "Нет такой", title: "Что-то", now: now), .missing)
        XCTAssertEqual(o.tasks(of: "Сайт").map(\.title), ["Форма заказа", "Корзина", "Оплата картой"])

        o.toggleTask("t1", now: now)
        XCTAssertEqual(o.tasks(of: "Сайт").map(\.id), ["t3", "t4", "t1"])   // a done one goes down
        XCTAssertEqual(o.taskProgress(of: "Сайт").done, 1)
        XCTAssertEqual(o.taskProgress(of: "Сайт").total, 3)
        o.toggleTask("t1", now: now)
        XCTAssertNil(o.tasks.first { $0.id == "t1" }?.doneAt)

        XCTAssertEqual(o.renameTask("t3", to: "Корзина и доставка"), .ok)
        XCTAssertEqual(o.renameTask("t3", to: ""), .empty)
        XCTAssertEqual(o.tasks.first { $0.id == "t3" }?.title, "Корзина и доставка")

        let before = o
        let backup = o.removeTask("t3")
        XCTAssertEqual(o.tasks.map(\.id), ["t1", "t2", "t4"])
        XCTAssertTrue(o.restoreTask(backup!))
        XCTAssertEqual(o, before)
        XCTAssertFalse(o.restoreTask(backup!))   // no duplicate the second time
    }

    func testLongTitleIsCut() {
        var o = base()
        o.addTask(goal: "Сайт", title: String(repeating: "я", count: 500), now: now, id: "long")
        XCTAssertEqual(o.tasks.first { $0.id == "long" }?.title.count, 120)
    }

    // MARK: file

    func testTasksSurviveSaveAndLoad() {
        var o = base()
        o.toggleTask("t2", now: now)
        o.setGoalDone("Найм", true, now: now)
        let back = Overlay.decode(o.encoded())
        XCTAssertEqual(back, o)
        XCTAssertEqual(back?.tasks.count, 3)
        XCTAssertEqual(back?.goalsDone["Найм"], now)
    }

    func testOldFileWithoutTasksStillLoads() {
        let old = """
        {"goals":["Сайт","Склад"],"goalOf":{"a":"Сайт"},
         "folderRules":[{"contains":"shop","goal":"Сайт"}],"waitingLimit":7,"hoverExpand":false}
        """
        let o = Overlay.decode(Data(old.utf8))
        XCTAssertEqual(o?.goals, ["Сайт", "Склад"])
        XCTAssertEqual(o?.goalOf, ["a": "Сайт"])
        XCTAssertEqual(o?.folderRules.count, 1)
        XCTAssertEqual(o?.waitingLimit, 7)
        XCTAssertEqual(o?.hoverExpand, false)
        XCTAssertEqual(o?.tasks, [])
        XCTAssertEqual(o?.goalsDone, [:])
    }

    func testPruneDropsTasksOfVanishedGoals() {
        var o = base()
        o.goals.removeAll { $0 == "Склад" }     // the goal was removed outside Pult
        o.goalsDone["Склад"] = now
        o.prune(known: [], now: now)
        XCTAssertEqual(o.tasks.map(\.id), ["t1", "t3"])
        XCTAssertNil(o.goalsDone["Склад"])
    }

    func testUnreadableStateFileIsSetAsideNotOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pult-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("state.json")
        let broken = Data("{\"goals\": [\"Сайт\"".utf8)   // a truncated file
        try broken.write(to: url)

        let store = OverlayStore(url: url)
        let loaded = store.load()
        XCTAssertEqual(loaded.goals, Overlay.defaultGoals)
        store.save(loaded)
        let aside = try Data(contentsOf: dir.appendingPathComponent("state.broken.json"))
        XCTAssertEqual(aside, broken)   // the original is saved next to it
    }
}
