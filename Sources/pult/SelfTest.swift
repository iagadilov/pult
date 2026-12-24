import AppKit
import PultCore

/// `pult --selftest`: проходит правку целей и задач теми же вызовами, что кнопки и клавиши панели,
/// на выдуманных данных и в памяти. Окно не открывает, файл пометок не трогает.
@MainActor
enum SelfTest {
    static func run() -> Bool {
        let model = Demo.model(mode: .expanded, tab: .goals)
        model.onMutate = { change in change(&model.overlay) }
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            if !ok { failed += 1 }
            print((ok ? "  ок   " : "  СБОЙ ") + what)
        }
        func type(_ text: String) { model.draft = text; model.commitEdit() }
        let goal = "Проверка"

        // Новая цель: Enter сохраняет и оставляет поле для следующей.
        let goalsBefore = model.overlay.goals.count
        model.beginEdit(.newGoal)
        type("  \(goal)  ")
        check(model.overlay.goals.last == goal, "новая цель записана без лишних пробелов")
        check(model.editing == .newGoal && model.draft.isEmpty, "поле осталось открытым и пустым")
        type(goal.uppercased())
        check(model.overlay.goals.count == goalsBefore + 1, "повтор названия не создал вторую цель")
        check(model.toast?.contains(L("уже есть", "already exists")) == true, "про повтор сказано сообщением")
        type("   ")
        check(model.editing == nil, "пустой Enter закрыл поле")

        // Цвет цели закреплён за ней.
        let color = model.overlay.colorIndex(of: goal)
        model.moveGoal(goal, by: -1)
        check(model.overlay.colorIndex(of: goal) == color, "после перестановки цвет цели тот же")

        // Задачи: добавить две, отметить, переименовать, удалить и вернуть.
        model.beginEdit(.newTask(goal: goal))
        check(model.expandedGoal == goal, "цель раскрылась под поле задачи")
        type("Первая")
        type("Вторая")
        check(model.overlay.tasks(of: goal).map(\.title) == ["Первая", "Вторая"], "две задачи по порядку")
        check(model.editing == .newTask(goal: goal), "поле задачи осталось открытым")
        model.endEdit()
        guard let first = model.overlay.tasks(of: goal).first?.id else {
            print("  СБОЙ задача не нашлась")
            return false
        }
        model.toggleTask(first)
        check(model.overlay.taskProgress(of: goal).done == 1, "галочка поставлена")
        check(model.overlay.tasks(of: goal).last?.id == first, "сделанная задача ушла вниз")
        model.toggleTask(first)
        check(model.overlay.taskProgress(of: goal).done == 0, "галочка снята")
        model.beginEdit(.renameTask(id: first))
        check(model.draft == "Первая", "в поле подставлен прежний текст")
        type("Первая, поправлена")
        check(model.overlay.tasks.first { $0.id == first }?.title == "Первая, поправлена", "задача переименована")
        check(model.editing == nil, "после переименования поле закрылось")
        model.removeTask(first)
        check(model.overlay.tasks(of: goal).count == 1, "задача удалена")
        check(model.toastActionTitle == L("Вернуть", "Undo"), "в сообщении есть «Вернуть»")
        model.runToastAction()
        check(model.overlay.tasks(of: goal).map(\.title) == ["Первая, поправлена", "Вторая"], "задача вернулась на своё место")

        // Цель: переименовать, закрыть и вернуть, удалить и вернуть вместе с задачами.
        let renamed = "Проверка 2"
        model.beginEdit(.renameGoal(goal))
        type(renamed)
        check(model.overlay.goals.contains(renamed) && !model.overlay.goals.contains(goal), "цель переименована")
        check(model.overlay.tasks(of: renamed).count == 2, "задачи переехали за целью")
        check(model.expandedGoal == renamed, "цель осталась раскрытой")
        check(model.overlay.colorIndex(of: renamed) == color, "после переименования цвет тот же")
        model.setGoalDone(renamed, true)
        check(model.overlay.isGoalDone(renamed) && !model.overlay.openGoals.contains(renamed), "цель закрыта")
        model.runToastAction()
        check(model.overlay.openGoals.contains(renamed), "«Вернуть» вернуло цель в работу")
        let neighbours = model.overlay.goals.filter { $0 != renamed }.map { model.overlay.colorIndex(of: $0) }
        model.removeGoal(renamed)
        check(!model.overlay.goals.contains(renamed) && model.overlay.tasks(of: renamed).isEmpty, "цель удалена с задачами")
        check(model.overlay.goals.map { model.overlay.colorIndex(of: $0) } == neighbours, "соседние цели не перекрасились")
        model.runToastAction()
        check(model.overlay.goals.contains(renamed) && model.overlay.tasks(of: renamed).count == 2, "«Вернуть» вернуло цель и задачи")
        check(model.overlay.colorIndex(of: renamed) == color, "вернулась со своим цветом")

        // Фокус по цели: начать, увидеть, переименовать цель на ходу, закончить и вернуть.
        var renames: [String] = []
        model.onGoalRenamed = { old, new in renames = [old, new]; model.timeLog.rename(old, to: new) }
        model.startGoalFocus(renamed, minutes: 25)
        check(model.goalFocus?.goal == renamed, "фокус начат")
        model.timeLog.add(goal: renamed, seconds: 120, now: model.now, focus: model.overlay.goalFocus)
        model.beginEdit(.renameGoal(renamed))
        type("Проверка 3")
        check(renames == [renamed, "Проверка 3"] && model.goalFocus?.goal == "Проверка 3", "фокус переехал за названием")
        check(model.timeLog.seconds(goal: "Проверка 3", on: model.now) == 120, "время переехало за названием")
        model.stopGoalFocus()
        check(model.goalFocus == nil, "фокус закончен")
        model.runToastAction()
        check(model.goalFocus?.goal == "Проверка 3", "«Вернуть» вернуло фокус")
        model.beginEdit(.renameGoal("Проверка 3"))
        type(renamed)

        // Сводка: открывается и закрывается одной кнопкой, цифры и Backspace в ней ничего не трогают.
        model.select(.waiting)
        model.toggleSummary()
        check(model.tab == .summary, "сводка открылась")
        let sum = model.summary()
        check(sum.waiting == model.waiting && !sum.groups.isEmpty, "числа сводки те же, что у чёлки")
        var openedFromSummary = false
        model.onOpen = { _ in openedFromSummary = true }
        let closedBefore = model.overlay.closed.count
        model.openIndex(0)
        model.closeSelected()
        check(!openedFromSummary && model.overlay.closed.count == closedBefore, "клавиши списка в сводке молчат")
        model.toggleSummary()
        check(model.tab == .waiting, "сводка закрылась")
        model.select(.goals)

        // Панель раскрыта наведением: ради правки закрепляется, после правки снова сворачивается сама.
        model.hoverOpened = true
        model.beginEdit(.newTask(goal: renamed))
        check(!model.hoverOpened, "на время правки панель закреплена")
        model.endEdit()
        check(model.hoverOpened, "после правки вернулся режим наведения")

        // Сворачивание: клавиатуру возвращаем только после выхода клавишей.
        model.collapse("esc")
        check(model.handBackOnCollapse, "после Esc клавиатура возвращается прежнему окну")
        model.mode = .expanded
        check(!model.handBackOnCollapse, "при раскрытии отметка сброшена")
        model.beginEdit(.newGoal)
        model.draft = "не сохранять"
        model.collapse("click-outside")
        check(!model.handBackOnCollapse, "после клика в другое окно клавиатуру не трогаем")
        check(model.editing == nil && !model.overlay.goals.contains("не сохранять"), "недописанное при сворачивании не сохранено")
        model.mode = .expanded
        model.collapse("open-session")
        check(!model.handBackOnCollapse, "после открытия сессии клавиатуру не трогаем")

        // Язык: переключатель в меню меняет подписи сразу, без перезапуска.
        let before = Lang.chosen
        Lang.chosen = .en
        let english = [PanelTab.waiting.title, Overlay.noGoal, TextTools.plural(2, "goal", "goals", "goals")]
        Lang.chosen = .ru
        let russian = [PanelTab.waiting.title, Overlay.noGoal, TextTools.plural(2, "цель", "цели", "целей")]
        Lang.chosen = before
        check(english == ["Waiting", "No goal", "goals"], "английские подписи")
        check(russian == ["Ждут", "Без цели", "цели"], "русские подписи")

        print(failed == 0 ? L("Самопроверка пройдена", "Self-test passed") : L("Самопроверка: сбоев \(failed)", "Self-test: \(failed) failed"))
        return failed == 0
    }
}
