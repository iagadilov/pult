import AppKit
import SwiftUI
import PultCore

/// Tabs of the open panel. Exactly one is always open.
enum PanelTab: String, CaseIterable {
    case waiting, tails, working, unseen, others, goals, summary

    /// Tabs with a list of sessions, in display order.
    static let sessionTabs: [PanelTab] = [.waiting, .tails, .working, .unseen, .others]

    var isSessions: Bool { self != .goals && self != .summary }

    var title: String {
        switch self {
        case .waiting: return L("Ждут", "Waiting")
        case .tails: return L("Хвосты", "Loose ends")
        case .working: return L("Работают", "Running")
        case .unseen: return L("Не смотрел", "Unread")
        case .others: return L("Прочие", "Other")
        case .goals: return L("Цели", "Goals")
        case .summary: return L("Сводка", "Status")
        }
    }

    var hint: String {
        switch self {
        case .waiting: return L("ждут твоего ответа, свежие сверху", "waiting for your answer, newest first")
        case .tails: return L("закончились просьбой к тебе, ты их открывал, но не ответил", "ended with a request to you; you opened them but did not answer")
        case .working: return L("идут сами, можно не трогать", "running on their own, leave them be")
        case .unseen: return L("работа закончена, результат ты ещё не открывал", "finished, but you have not opened the result yet")
        case .others: return L("спокойные сессии за две недели", "quiet sessions from the last two weeks")
        case .goals: return L("что сейчас в работе и что уже закрыто", "what is in progress and what is done")
        case .summary: return L("что по статусам: всё главное на одной странице", "where everything stands, on one page")
        }
    }

    var empty: String {
        switch self {
        case .waiting: return L("Никто не ждёт. Можно работать спокойно.", "Nobody is waiting. Work in peace.")
        case .tails: return L("Хвостов нет.", "No loose ends.")
        case .working: return L("Сейчас ничего не работает.", "Nothing is running right now.")
        case .unseen: return L("Всё готовое ты уже посмотрел.", "You have seen everything that finished.")
        case .others: return L("Пусто.", "Empty.")
        case .goals: return L("Целей пока нет.", "No goals yet.")
        case .summary: return L("Всё спокойно.", "All quiet.")
        }
    }

    var emptySymbol: String {
        switch self {
        case .waiting: return "checkmark.circle"
        case .tails: return "tray"
        case .working: return "moon.zzz"
        case .unseen: return "eye"
        case .others: return "tray"
        case .goals: return "target"
        case .summary: return "list.bullet.rectangle"
        }
    }
}

/// A button in the event line, for example "Go back" in the focus nudge.
struct PeekAction: Identifiable {
    var title: String
    var run: () -> Void
    var id: String { title }
}

/// What is being edited on the Goals tab. The panel never has more than one input field.
enum GoalEdit: Equatable {
    case newGoal
    case renameGoal(String)
    case newTask(goal: String)
    case renameTask(id: String)
}

/// A column of the goal map and the goal's counters on the Goals tab.
struct GoalColumn: Identifiable {
    var name: String
    var isPile: Bool          // the "no goal" pile
    var isDone = false        // the goal is checked off
    var sessions: [SessionInfo]
    var waiting = 0
    var tails = 0
    var working = 0
    var done7 = 0
    var id: String { name }
}

/// Everything the island draws. Changes on the main thread only.
@MainActor
final class IslandModel: ObservableObject {
    @Published var mode: IslandMode = .collapsed {
        didSet {
            guard oldValue != mode else { return }
            if mode != .expanded {
                showAll = false
                selection = nil
                hoverOpened = false
                listHover = false
                // Unfinished text in the field is not saved: an edit reaches the file only on Enter.
                editing = nil
                draft = ""
                pinnedForEdit = false
            }
            if oldValue == .expanded { lastClosedAt = Date() }
            if mode == .expanded {
                handBackOnCollapse = false
                listBoard = board
                // After a break the panel opens on the main tab: who is waiting. Within a couple of minutes
                // it stays on the tab you were going through (opened a loose end, came back for the next one).
                if let closed = lastClosedAt, Date().timeIntervalSince(closed) > 120 { tab = .waiting }
            }
            onModeChange?(mode)
        }
    }
    private var lastClosedAt: Date?
    /// Why the panel closed last time. For diagnostics only.
    var lastCollapse = ""
    /// Whether to return the keyboard to the previous app on close. Only when the person left
    /// with a key or a click on the island. After a click in another window, or after opening a session
    /// or the map, the app they chose is already in front.
    private(set) var handBackOnCollapse = false

    func collapse(_ reason: String) {
        if mode != .collapsed {
            lastCollapse = reason
            handBackOnCollapse = ["esc", "toggle", "command"].contains(reason)
        }
        mode = .collapsed
    }

    /// Fresh data: the "ears" at the notch count from it.
    @Published private(set) var board = Board()
    /// What the list currently draws. While the mouse is choosing a row the list is not rebuilt:
    /// otherwise a poll every 10 seconds would slip another session under the click.
    @Published private(set) var listBoard = Board()
    @Published var overlay = Overlay()
    @Published var allSessions: [SessionInfo] = []
    @Published var now = Date()
    @Published var peekText = ""
    @Published var peekActions: [PeekAction] = []
    /// How long sessions of each goal were open. Written by the engine.
    @Published var timeLog = TimeLog()
    @Published var warnings: [String] = []
    @Published var tab: PanelTab = .waiting
    @Published var showAll = false
    /// The panel was opened by hover: it does not take the keyboard and closes when the mouse leaves.
    @Published var hoverOpened = false
    /// The panel holds the keyboard: digits, arrows and Esc work.
    @Published var keyboardMode = false
    /// The row selected with the arrows.
    @Published var selection: Int?
    @Published var layout: IslandLayout?

    // The Goals tab.
    @Published var editing: GoalEdit?
    @Published var draft = ""
    @Published var expandedGoal: String?
    @Published var showDoneGoals = false

    // A message at the bottom of the panel, sometimes with an Undo button.
    @Published var toast: String?
    @Published var toastActionTitle: String?
    private var toastAction: (() -> Void)?
    private var toastSerial = 0

    /// How many rows are visible at first. The rest is behind the "more" button.
    let waitingCap = 5
    let foldCap = 6

    var metrics = IslandMetrics()
    var geometry: NotchGeometry?
    var byId: [String: SessionInfo] = [:]
    var commonFolder = ""
    var peekSessionId: String?
    /// The panel was pinned only for the input field: after the edit it closes by itself again.
    private var pinnedForEdit = false
    private var lastListMove = Date.distantPast

    // Actions are set by the engine; the model itself reads and writes nothing.
    var onModeChange: ((IslandMode) -> Void)?
    var onOpen: ((SessionInfo) -> Void)?
    var onMutate: (((inout Overlay) -> Void) -> Void)?
    var onOpenMap: (() -> Void)?
    var onPin: (() -> Void)?
    var onQuit: (() -> Void)?
    var onGoalRenamed: ((String, String) -> Void)?

    var waiting: Int { board.waitingCount }
    var working: Int { board.workingCount }
    var waitingOverLimit: Bool { waiting > overlay.waitingLimit }
    var workingOverLimit: Bool { working > overlay.workingLimit }
    var isQuiet: Bool { overlay.isQuiet(now: now) }
    var hiddenCount: Int { board.laterCount + board.closedCount }
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Glass is turned off by its own setting or by the system "Reduce transparency".
    var glass: Bool { overlay.glass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

    // MARK: list data

    /// The mouse is over the list and moved recently: the person is aiming at a row.
    var listHover = false {
        didSet {
            if listHover { lastListMove = Date() }
            if oldValue, !listHover, listBoard != board { listBoard = board }
        }
    }

    func listMoved() { lastListMove = Date() }

    /// New poll data. `force`: the person made the edit, so update the list at once.
    func setBoard(_ fresh: Board, force: Bool) {
        board = fresh
        let aiming = mode == .expanded && listHover && Date().timeIntervalSince(lastListMove) < 12
        if force || !aiming { listBoard = fresh }
    }

    func toggle() {
        if mode == .expanded, hoverOpened {
            // The panel was opened by hover, and the person clicked or pressed a key:
            // pin it and give it the keyboard instead of pulling it away.
            hoverOpened = false
            onPin?()
            return
        }
        if mode == .expanded { collapse("toggle") } else { mode = .expanded }
    }

    func select(_ next: PanelTab) {
        guard tab != next else { return }
        if editing != nil { endEdit() }
        tab = next
        showAll = false
        selection = nil
    }

    func sessions(in tab: PanelTab) -> [SessionInfo] {
        switch tab {
        case .waiting: return listBoard.waiting
        case .tails: return listBoard.tails
        case .working: return listBoard.working
        case .unseen: return listBoard.unseen
        case .others: return listBoard.others
        case .goals, .summary: return []
        }
    }

    func count(in tab: PanelTab) -> Int {
        tab == .goals ? overlay.openGoals.count : sessions(in: tab).count
    }

    /// Sessions of the open tab. On the Goals tab the list is empty and session keys open nothing.
    var currentList: [SessionInfo] { sessions(in: tab) }

    /// Rows currently visible in the list.
    var visibleList: [SessionInfo] {
        let all = currentList
        let cap = tab == .waiting ? waitingCap : foldCap
        return showAll ? all : Array(all.prefix(cap))
    }

    // MARK: keyboard

    func moveSelection(_ delta: Int) {
        let count = tab == .goals ? overlay.openGoals.count : currentList.count
        guard count > 0 else { selection = nil; return }
        let next = max(0, min(count - 1, (selection ?? (delta > 0 ? -1 : 0)) + delta))
        if tab != .goals, next >= visibleList.count { showAll = true }
        selection = next
    }

    /// Enter: open the selected session (or the top one if none is selected) or expand the selected goal.
    func openSelected() {
        if tab == .goals {
            let open = overlay.openGoals
            if let i = selection, open.indices.contains(i) { toggleGoal(open[i]) }
            return
        }
        let all = currentList
        let i = selection ?? 0
        guard all.indices.contains(i) else { return }
        open(all[i])
    }

    /// A digit: open the row with this number.
    func openIndex(_ i: Int) {
        guard tab.isSessions else { return }
        let rows = visibleList
        guard rows.indices.contains(i) else { return }
        open(rows[i])
    }

    func closeSelected() {
        guard tab.isSessions else { return }
        let all = currentList
        guard let i = selection, all.indices.contains(i) else { return }
        close(all[i])
        let left = currentList.count
        selection = left == 0 ? nil : min(i, left - 1)
    }

    func cycleTab(_ delta: Int) {
        let tabs = PanelTab.allCases
        let current = tabs.firstIndex(of: tab) ?? 0
        select(tabs[(current + delta + tabs.count) % tabs.count])
    }

    func goal(of s: SessionInfo) -> String? { overlay.goal(for: s, byId: byId) }

    /// The color belongs to the goal: the eye finds the same goal everywhere, even after reordering.
    func goalColor(_ name: String) -> Color {
        Palette.goal(overlay.colorIndex(of: name))
    }

    /// Where the session lives, if not in an app tab, and its folder, if it is an unusual one.
    func placeTag(for s: SessionInfo) -> String? {
        var parts: [String] = []
        switch s.place {
        case .terminal: parts.append(L("терминал", "terminal"))
        case .background: parts.append(L("фон", "background"))
        case .app: break
        }
        if !s.folder.isEmpty, s.folder != commonFolder || s.place != .app { parts.append(s.folder) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: session actions

    func open(_ s: SessionInfo) { onOpen?(s) }

    func openPeeked() {
        if let id = peekSessionId, let s = byId[id] { open(s) } else { mode = .expanded }
    }

    func mutate(_ change: (inout Overlay) -> Void) { onMutate?(change) }

    func setFocus(_ s: SessionInfo) {
        mutate { o in o.focusId = (o.focusId == s.id) ? nil : s.id }
    }

    func later(_ s: SessionInfo, until: Date) {
        let wasFocus = overlay.focusId == s.id
        mutate { o in
            o.later[s.id] = until
            if o.focusId == s.id { o.focusId = nil }
        }
        flash(L("Спрятал до \(Self.dayClock.string(from: until))", "Hidden until \(Self.dayClock.string(from: until))"), actionTitle: L("Вернуть", "Undo")) { [weak self] in
            self?.mutate { o in
                o.later[s.id] = nil
                if wasFocus { o.focusId = s.id }
            }
        }
    }

    func laterTillMorning(_ s: SessionInfo) {
        later(s, until: Self.laterOptions()[1].1)
    }

    func close(_ s: SessionInfo) {
        let wasFocus = overlay.focusId == s.id
        mutate { o in
            o.closed[s.id] = Date()
            if o.focusId == s.id { o.focusId = nil }
        }
        flash(L("Убрал из пульта. Вернётся сама, если оживёт", "Removed from Pult. It comes back if it wakes up"), actionTitle: L("Вернуть", "Undo")) { [weak self] in
            self?.mutate { o in
                o.closed[s.id] = nil
                if wasFocus { o.focusId = s.id }
            }
        }
    }

    func setGoal(_ s: SessionInfo, _ goal: String?) {
        mutate { o in o.goalOf[s.id] = goal }
    }

    func restoreHidden() {
        mutate { o in o.later = [:]; o.closed = [:] }
        flash(L("Вернул всё спрятанное", "Everything hidden is back"))
    }

    func setQuiet(minutes: Int?) {
        mutate { o in o.quietUntil = minutes.map { Date().addingTimeInterval(Double($0) * 60) } }
        flash(minutes.map { L("Тихо \($0) минут: события не всплывают", "Quiet for \($0) minutes: nothing pops up") } ?? L("Тихий режим выключен", "Quiet mode is off"))
    }

    // MARK: goal focus and status page

    static var timeHint: String {
        L("Время, когда открыта вкладка сессии этой цели в приложении Claude. Терминал пульт не видит",
          "Time a session of this goal was open in the Claude app. Terminal tabs are not counted")
    }

    var goalFocus: GoalFocus? { overlay.goalFocus.flatMap { $0.until > now ? $0 : nil } }

    func startGoalFocus(_ goal: String, minutes: Int) {
        now = Date()
        mutate { $0.startFocus(on: goal, minutes: minutes, now: Date()) }
        flash(L("Держим «\(goal)» \(minutes) минут. Всплывать будут только события этой цели",
                "Holding “\(goal)” for \(minutes) minutes. Only its events will pop up"))
    }

    func stopGoalFocus() {
        guard let old = overlay.goalFocus else { return }
        mutate { $0.goalFocus = nil }
        flash(L("Фокус закончен", "Focus ended"), actionTitle: L("Вернуть", "Undo")) { [weak self] in
            self?.mutate { if $0.goalFocus == nil { $0.goalFocus = old } }
        }
    }

    /// The last opened session of the goal: this is where "Go back" leads.
    func lastSession(of goal: String) -> SessionInfo? {
        board.all.filter { $0.appId != nil && self.goal(of: $0) == goal }
            .max { ($0.lastFocused ?? .distantPast) < ($1.lastFocused ?? .distantPast) }
    }

    func toggleSummary() { select(tab == .summary ? .waiting : .summary) }

    func summary() -> StatusSummary {
        StatusSummary.make(board: listBoard, overlay: overlay, byId: byId, time: timeLog, now: now)
    }

    func copySummary() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary().plainText(clock: Self.dayClock.string(from: now)), forType: .string)
        flash(L("Сводка скопирована", "Summary copied"))
    }

    // MARK: message at the bottom

    /// A message for a few seconds. With a button it stays longer: the mouse needs time to get there.
    func flash(_ text: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        toastSerial += 1
        let serial = toastSerial
        toast = text
        toastActionTitle = action == nil ? nil : actionTitle
        toastAction = action
        let seconds = action == nil ? 3.5 : 7
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.toastSerial == serial else { return }
            self.clearToast()
        }
    }

    func runToastAction() {
        let action = toastAction
        clearToast()
        action?()
    }

    private func clearToast() {
        toast = nil
        toastActionTitle = nil
        toastAction = nil
    }

    // MARK: goals and tasks

    func toggleGoal(_ name: String) {
        if editing != nil { endEdit() }
        expandedGoal = (expandedGoal == name) ? nil : name
    }

    /// Opens the input field. The panel takes the keyboard even if it was opened by hover.
    func beginEdit(_ edit: GoalEdit) {
        guard mode == .expanded else { return }
        switch edit {
        case .newGoal:
            draft = ""
        case .renameGoal(let name):
            draft = name
        case .newTask(let goal):
            draft = ""
            expandedGoal = goal
        case .renameTask(let id):
            draft = overlay.tasks.first { $0.id == id }?.title ?? ""
        }
        if tab != .goals { tab = .goals; selection = nil }
        if hoverOpened {
            hoverOpened = false
            pinnedForEdit = true
        }
        editing = edit
        onPin?()
    }

    /// Enter in the field. A new goal or task keeps the field open, so you can type the next one.
    func commitEdit() {
        guard let edit = editing else { return }
        let text = draft
        if Overlay.cleanTitle(text).isEmpty { endEdit(); return }
        var result = GoalEditResult.ok
        switch edit {
        case .newGoal:
            mutate { result = $0.addGoal(text) }
            if report(result) { draft = "" }
        case .renameGoal(let old):
            mutate { result = $0.renameGoal(old, to: text) }
            if report(result) {
                onGoalRenamed?(old, Overlay.cleanTitle(text, limit: 60))
                if expandedGoal == old { expandedGoal = Overlay.cleanTitle(text, limit: 60) }
                endEdit()
            }
        case .newTask(let goal):
            mutate { result = $0.addTask(goal: goal, title: text, now: Date()) }
            if report(result) { draft = "" }
        case .renameTask(let id):
            mutate { result = $0.renameTask(id, to: text) }
            if report(result) { endEdit() }
        }
    }

    /// Esc in the field or the end of an edit: the field closes, unfinished text is dropped.
    func endEdit() {
        editing = nil
        draft = ""
        guard pinnedForEdit else { return }
        pinnedForEdit = false
        if mode == .expanded {
            hoverOpened = true
            onPin?()
        }
    }

    private func report(_ result: GoalEditResult) -> Bool {
        switch result {
        case .ok: return true
        case .empty: return false
        case .duplicate: flash(L("Такая цель уже есть", "That goal already exists"))
        case .reserved: flash(L("«\(Overlay.noGoal)» занято: так называется куча неразобранных сессий", "“\(Overlay.noGoal)” is taken: it is the pile of unsorted sessions"))
        case .missing:
            flash(L("Не нашёл, что править: список успел измениться", "Nothing to edit: the list has changed"))
            endEdit()
        }
        return false
    }

    func setGoalDone(_ name: String, _ done: Bool) {
        mutate { $0.setGoalDone(name, done, now: Date()) }
        if done {
            if expandedGoal == name { expandedGoal = nil }
            selection = nil
            flash(L("Цель закрыта: \(name)", "Goal done: \(name)"), actionTitle: L("Вернуть", "Undo")) { [weak self] in
                self?.mutate { $0.setGoalDone(name, false, now: Date()) }
            }
        }
    }

    func moveGoal(_ name: String, by delta: Int) {
        mutate { $0.moveGoal(name, by: delta) }
        selection = nil
    }

    func removeGoal(_ name: String) {
        var backup: GoalBackup?
        mutate { backup = $0.removeGoal(name) }
        guard let backup else { return }
        if expandedGoal == name { expandedGoal = nil }
        selection = nil
        let extras = backup.tasks.count + backup.goalOf.count
        let note = extras > 0 ? L(" с задачами и привязками сессий", " with its tasks and session links") : ""
        flash(L("Удалил цель «\(name)»\(note)", "Deleted goal “\(name)”\(note)"), actionTitle: L("Вернуть", "Undo")) { [weak self] in
            var back = false
            self?.mutate { back = $0.restoreGoal(backup) }
            if !back { self?.flash(L("Не вернул: цель с таким названием уже появилась", "Not restored: a goal with this name exists now")) }
        }
    }

    func toggleTask(_ id: String) {
        mutate { $0.toggleTask(id, now: Date()) }
    }

    func removeTask(_ id: String) {
        var backup: TaskBackup?
        mutate { backup = $0.removeTask(id) }
        guard let backup else { return }
        flash(L("Удалил задачу «\(backup.task.title)»", "Deleted task “\(backup.task.title)”"), actionTitle: L("Вернуть", "Undo")) { [weak self] in
            self?.mutate { $0.restoreTask(backup) }
        }
    }

    /// Adding from the map window: it has its own field.
    func addGoal(_ name: String) {
        var result = GoalEditResult.ok
        mutate { result = $0.addGoal(name) }
        _ = report(result)
    }

    // MARK: goal map

    /// All goals with counters: open ones in their own order, done ones, the "no goal" pile.
    func goalColumns() -> [GoalColumn] {
        let weekAgo = now.addingTimeInterval(-7 * 86400)
        var columns: [String: GoalColumn] = [:]
        let names = overlay.openGoals + overlay.doneGoals + [Overlay.noGoal]
        for n in names {
            columns[n] = GoalColumn(name: n, isPile: n == Overlay.noGoal, isDone: overlay.isGoalDone(n), sessions: [])
        }

        for s in allSessions {
            let name = goal(of: s) ?? Overlay.noGoal
            guard var c = columns[name] else { continue }
            let closed = overlay.isClosed(s)
            if closed || s.summaryCategory == "completed", (s.lastActivity ?? .distantPast) >= weekAgo {
                c.done7 += 1
            }
            if !closed {
                c.sessions.append(s)
                switch s.state {
                case .waiting: c.waiting += 1
                case .tail: c.tails += 1
                case .working: c.working += 1
                default: break
                }
            }
            columns[name] = c
        }
        let order: [SessionState: Int] = [.waiting: 0, .tail: 1, .working: 2, .unseen: 3, .other: 4]
        return names.compactMap { n in
            guard var c = columns[n] else { return nil }
            c.sessions.sort { a, b in
                let oa = order[a.state] ?? 9, ob = order[b.state] ?? 9
                if oa != ob { return oa < ob }
                return (a.lastActivity ?? .distantPast) > (b.lastActivity ?? .distantPast)
            }
            return c
        }
    }

    func goalStats() -> [String: GoalColumn] {
        Dictionary(goalColumns().map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: time

    static var clock: DateFormatter { formatter(ru: "HH:mm", en: "HH:mm") }
    static var dayClock: DateFormatter { formatter(ru: "d MMM, HH:mm", en: "MMM d, HH:mm") }
    static var day: DateFormatter { formatter(ru: "d MMM", en: "MMM d") }

    private static var formatters: [String: DateFormatter] = [:]
    private static func formatter(ru: String, en: String) -> DateFormatter {
        let format = L(ru, en), locale = L("ru_RU", "en_US")
        if let ready = formatters[locale + format] { return ready }
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.dateFormat = format
        formatters[locale + format] = f
        return f
    }

    /// Options for the "later" mark.
    static func laterOptions(now: Date = Date()) -> [(String, Date)] {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        let morning = cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        return [
            (L("На 2 часа", "For 2 hours"), now.addingTimeInterval(2 * 3600)),
            (L("До завтра, 9:00", "Until tomorrow, 9:00"), morning),
            (L("На 3 дня", "For 3 days"), now.addingTimeInterval(3 * 86400)),
        ]
    }
}
