import AppKit
import PultCore

/// `pult --selftest`: edits goals and tasks through the same calls as the panel's buttons and keys,
/// on made-up data and in memory. Opens no window and leaves the marks file alone.
@MainActor
enum SelfTest {
    static func run() -> Bool {
        let model = Demo.model(mode: .expanded, tab: .goals)
        model.onMutate = { change in change(&model.overlay) }
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            if !ok { failed += 1 }
            print((ok ? "  ok   " : "  FAIL ") + what)
        }
        func type(_ text: String) { model.draft = text; model.commitEdit() }
        let goal = "Проверка"

        // New goal: Enter saves and keeps the field for the next one.
        let goalsBefore = model.overlay.goals.count
        model.beginEdit(.newGoal)
        type("  \(goal)  ")
        check(model.overlay.goals.last == goal, "new goal saved without extra spaces")
        check(model.editing == .newGoal && model.draft.isEmpty, "the field stayed open and empty")
        type(goal.uppercased())
        check(model.overlay.goals.count == goalsBefore + 1, "a repeated name did not create a second goal")
        check(model.toast?.contains(L("уже есть", "already exists")) == true, "the repeat was explained in a message")
        type("   ")
        check(model.editing == nil, "an empty Enter closed the field")

        // The color belongs to the goal.
        let color = model.overlay.colorIndex(of: goal)
        model.moveGoal(goal, by: -1)
        check(model.overlay.colorIndex(of: goal) == color, "the goal kept its color after moving")

        // Tasks: add two, check off, rename, delete and restore.
        model.beginEdit(.newTask(goal: goal))
        check(model.expandedGoal == goal, "the goal expanded for the task field")
        type("Первая")
        type("Вторая")
        check(model.overlay.tasks(of: goal).map(\.title) == ["Первая", "Вторая"], "two tasks in order")
        check(model.editing == .newTask(goal: goal), "the task field stayed open")
        model.endEdit()
        guard let first = model.overlay.tasks(of: goal).first?.id else {
            print("  FAIL task not found")
            return false
        }
        model.toggleTask(first)
        check(model.overlay.taskProgress(of: goal).done == 1, "the task is checked")
        check(model.overlay.tasks(of: goal).last?.id == first, "the done task went down")
        model.toggleTask(first)
        check(model.overlay.taskProgress(of: goal).done == 0, "the task is unchecked")
        model.beginEdit(.renameTask(id: first))
        check(model.draft == "Первая", "the field holds the old text")
        type("Первая, поправлена")
        check(model.overlay.tasks.first { $0.id == first }?.title == "Первая, поправлена", "the task is renamed")
        check(model.editing == nil, "the field closed after renaming")
        model.removeTask(first)
        check(model.overlay.tasks(of: goal).count == 1, "the task is deleted")
        check(model.toastActionTitle == L("Вернуть", "Undo"), "the message has Undo")
        model.runToastAction()
        check(model.overlay.tasks(of: goal).map(\.title) == ["Первая, поправлена", "Вторая"], "the task is back in its place")

        // Goal: rename, mark done and reopen, delete and restore together with its tasks.
        let renamed = "Проверка 2"
        model.beginEdit(.renameGoal(goal))
        type(renamed)
        check(model.overlay.goals.contains(renamed) && !model.overlay.goals.contains(goal), "the goal is renamed")
        check(model.overlay.tasks(of: renamed).count == 2, "tasks moved along with the goal")
        check(model.expandedGoal == renamed, "the goal stayed expanded")
        check(model.overlay.colorIndex(of: renamed) == color, "the color is the same after renaming")
        model.setGoalDone(renamed, true)
        check(model.overlay.isGoalDone(renamed) && !model.overlay.openGoals.contains(renamed), "the goal is done")
        model.runToastAction()
        check(model.overlay.openGoals.contains(renamed), "Undo reopened the goal")
        let neighbours = model.overlay.goals.filter { $0 != renamed }.map { model.overlay.colorIndex(of: $0) }
        model.removeGoal(renamed)
        check(!model.overlay.goals.contains(renamed) && model.overlay.tasks(of: renamed).isEmpty, "the goal is deleted with its tasks")
        check(model.overlay.goals.map { model.overlay.colorIndex(of: $0) } == neighbours, "neighbor goals kept their colors")
        model.runToastAction()
        check(model.overlay.goals.contains(renamed) && model.overlay.tasks(of: renamed).count == 2, "Undo restored the goal and its tasks")
        check(model.overlay.colorIndex(of: renamed) == color, "it came back with its color")

        // Goal focus: start, see it, rename the goal on the go, finish and restore.
        var renames: [String] = []
        model.onGoalRenamed = { old, new in renames = [old, new]; model.timeLog.rename(old, to: new) }
        model.startGoalFocus(renamed, minutes: 25)
        check(model.goalFocus?.goal == renamed, "focus started")
        model.timeLog.add(goal: renamed, seconds: 120, now: model.now, focus: model.overlay.goalFocus)
        model.beginEdit(.renameGoal(renamed))
        type("Проверка 3")
        check(renames == [renamed, "Проверка 3"] && model.goalFocus?.goal == "Проверка 3", "focus followed the new name")
        check(model.timeLog.seconds(goal: "Проверка 3", on: model.now) == 120, "time followed the new name")
        model.stopGoalFocus()
        check(model.goalFocus == nil, "focus ended")
        model.runToastAction()
        check(model.goalFocus?.goal == "Проверка 3", "Undo restored the focus")
        model.beginEdit(.renameGoal("Проверка 3"))
        type(renamed)

        // Status page: one button opens and closes it, digits and Backspace touch nothing there.
        model.select(.waiting)
        model.toggleSummary()
        check(model.tab == .summary, "the status page opened")
        let sum = model.summary()
        check(sum.waiting == model.waiting && !sum.groups.isEmpty, "status page numbers match the notch")
        var openedFromSummary = false
        model.onOpen = { _ in openedFromSummary = true }
        let closedBefore = model.overlay.closed.count
        model.openIndex(0)
        model.closeSelected()
        check(!openedFromSummary && model.overlay.closed.count == closedBefore, "list keys do nothing on the status page")
        model.toggleSummary()
        check(model.tab == .waiting, "the status page closed")
        model.select(.goals)

        // The panel was opened by hover: it gets pinned for an edit and closes by itself afterwards.
        model.hoverOpened = true
        model.beginEdit(.newTask(goal: renamed))
        check(!model.hoverOpened, "the panel is pinned during an edit")
        model.endEdit()
        check(model.hoverOpened, "hover mode is back after the edit")

        // Closing: the keyboard is returned only after leaving with a key.
        model.collapse("esc")
        check(model.handBackOnCollapse, "after Esc the keyboard returns to the previous window")
        model.mode = .expanded
        check(!model.handBackOnCollapse, "the flag is reset on open")
        model.beginEdit(.newGoal)
        model.draft = "не сохранять"
        model.collapse("click-outside")
        check(!model.handBackOnCollapse, "after a click in another window the keyboard is left alone")
        check(model.editing == nil && !model.overlay.goals.contains("не сохранять"), "unfinished text is not saved on close")
        model.mode = .expanded
        model.collapse("open-session")
        check(!model.handBackOnCollapse, "after opening a session the keyboard is left alone")

        // Language: the switch in the menu changes labels at once, without a restart.
        let before = Lang.chosen
        Lang.chosen = .en
        let english = [PanelTab.waiting.title, Overlay.noGoal, TextTools.plural(2, "goal", "goals", "goals")]
        Lang.chosen = .ru
        let russian = [PanelTab.waiting.title, Overlay.noGoal, TextTools.plural(2, "цель", "цели", "целей")]
        Lang.chosen = before
        check(english == ["Waiting", "No goal", "goals"], "English labels")
        check(russian == ["Ждут", "Без цели", "цели"], "Russian labels")

        print(failed == 0 ? L("Самопроверка пройдена", "Self-test passed") : L("Самопроверка: сбоев \(failed)", "Self-test: \(failed) failed"))
        return failed == 0
    }
}
