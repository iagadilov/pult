import AppKit
import PultCore

/// Commands that can be sent to a running Pult: `pult --send expand`.
enum PultCommand {
    static let name = Notification.Name("com.gadilovtech.session-pult.command")
    /// Always available: they show, hide and refresh the panel and change no data.
    static let everyday = ["toggle", "expand", "collapse", "poll", "map", "goals"]
    static let all = ["toggle", "expand", "collapse", "poll", "map", "peek", "hover", "goals", "newgoal", "undo"]
    /// Commands with a tail, for testing without a real mouse and keyboard: `key:enter`, `type:text`,
    /// `rmgoal:name`, `tab:goals`. Keys go into Pult's own event queue and take
    /// the same path as real ones, but never reach other apps.
    static let prefixes = ["key:", "type:", "rmgoal:", "tab:", "openGoal:", "newtask:", "open:"]

    static func isValid(_ command: String) -> Bool {
        all.contains(command) || prefixes.contains { command.hasPrefix($0) && command.count > $0.count }
    }
}

/// Connects data collection, Pult's own marks and the island. Runs on the main thread,
/// disk reads go to a background queue.
@MainActor
final class Engine {
    let model: IslandModel
    let island: IslandController
    private let sources = LiveSources()
    private let store = OverlayStore(url: PultPaths.state)
    private let opener = SessionOpener()
    private let worker = DispatchQueue(label: "pult.collect", qos: .utility)
    private var snapshot = Snapshot(generatedAt: Date(), sessions: [])
    private var firstPoll = true
    private var watch = FocusWatch()
    private var lastTick: Date?
    private var ticksUnsaved = 0
    private var openGoalNow: String?
    private var nudges = 0
    private var polling = false
    private var timer: Timer?
    private var lastPollSeconds = 0.0
    private var polls = 0
    private var announcementsTotal = 0
    private var lastAnnouncement = ""
    private lazy var map = GoalMapWindow(model: model)
    var hotKeyRegistered = false

    init(model: IslandModel, island: IslandController) {
        self.model = model
        self.island = island
        opener.claudePath = sources.claudePath
        var loaded = store.load()
        let before = loaded
        loaded.assignGoalColors()
        if loaded != before { store.save(loaded) }
        model.overlay = loaded
        Lang.chosen = loaded.language
        if let data = try? Data(contentsOf: PultPaths.time), let log = TimeLog.decode(data) { model.timeLog = log }
        model.onGoalRenamed = { [weak self] old, new in
            guard let self else { return }
            self.model.timeLog.rename(old, to: new)
            self.saveTime()
        }
        model.onOpen = { [weak self] s in self?.open(s) }
        model.onMutate = { [weak self] change in self?.mutate(change) }
        model.onOpenMap = { [weak self] in self?.showMap() }
        model.onQuit = { NSApp.terminate(nil) }
        island.syncHover()
    }

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    /// One poll: reading happens in the background, the finished list returns to the main thread.
    func poll() {
        guard !polling else { return }
        polling = true
        let sources = self.sources
        worker.async { [weak self] in
            let started = Date()
            let snap = buildSnapshot(sources.load())
            let took = Date().timeIntervalSince(started)
            DispatchQueue.main.async {
                self?.apply(snap, took: took)
            }
        }
    }

    private func apply(_ snap: Snapshot, took: Double) {
        polling = false
        polls += 1
        snapshot = snap
        lastPollSeconds = took
        let now = Date()

        var o = model.overlay
        // With incomplete data nothing is forgotten: a session may simply have failed to load.
        if snap.warnings.isEmpty {
            o.prune(known: Set(snap.sessions.map(\.id)), now: now)
        }
        let board = makeBoard(snapshot: snap, overlay: o, now: now)
        let news = announcements(board: board, overlay: &o, now: now, firstPoll: firstPoll)
        firstPoll = false
        if o != model.overlay {
            model.overlay = o
            store.save(o)
        }
        publish(board: board, now: now, force: false)

        let focusSaid = trackFocus(now: now)
        // During a focus only events of its goal pop up. The rest is visible in the counters.
        let loud = news.filter { n in
            guard let f = model.goalFocus else { return true }
            return snap.sessions.first { $0.id == n.sessionId }.flatMap { model.goal(of: $0) } == f.goal
        }
        if !focusSaid, let first = loud.first {
            model.peekActions = []
            announcementsTotal += loud.count
            lastAnnouncement = first.text
            model.peekText = first.text + (loud.count > 1 ? L("   и ещё \(loud.count - 1)", "   and \(loud.count - 1) more") : "")
            model.peekSessionId = first.sessionId
            island.peek()
        }
        writeHealth()
    }

    // MARK: goal focus and time

    /// Which session is on screen now: the tab shown last, while the Claude app is in front
    /// and the person is at the Mac. The app records tab views itself, no macOS permission is needed.
    private func sessionOnScreen() -> SessionInfo? {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.anthropic.claudefordesktop",
              let any = CGEventType(rawValue: ~0),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) < 120 else { return nil }
        return snapshot.sessions.filter { $0.appId != nil && $0.lastFocused != nil }
            .max { $0.lastFocused! < $1.lastFocused! }
    }

    /// One accounting step. Returns true if it took the event line.
    private func trackFocus(now: Date) -> Bool {
        let elapsed = min(15, lastTick.map { now.timeIntervalSince($0) } ?? 0)   // do not add extra time after the Mac wakes up
        lastTick = now
        let shown = sessionOnScreen()
        let goal = shown.flatMap { model.goal(of: $0) }
        openGoalNow = goal
        if shown != nil, elapsed > 0 {
            var log = model.timeLog
            log.add(goal: goal ?? TimeLog.noGoalKey, seconds: elapsed, now: now, focus: model.overlay.goalFocus)
            model.timeLog = log
            ticksUnsaved += 1
            if ticksUnsaved >= 6 { saveTime() }
        }
        let focus = model.overlay.goalFocus
        switch watch.step(now: now, focus: focus, openGoal: goal, canShow: model.mode == .collapsed && !model.isQuiet) {
        case .none:
            return false
        case .finished:
            guard let focus else { return false }
            let spent = model.timeLog.onGoal(in: focus)
            mutate { $0.goalFocus = nil }
            saveTime()
            guard model.mode != .expanded, !model.isQuiet else { return false }
            say(L("Фокус «\(focus.goal)» закончен. В деле \(TextTools.duration(spent)), ждут \(model.waiting)",
                  "Focus “\(focus.goal)” is over. \(TextTools.duration(spent)) on goal, \(model.waiting) waiting"),
                actions: [], seconds: 10)
            return true
        case .drift(let other):
            guard let focus else { return false }
            nudges += 1
            let back = PeekAction(title: L("Вернуться", "Go back")) { [weak self] in
                guard let self else { return }
                // No open tab for this goal: show the goal itself and let the person choose.
                if let s = self.model.lastSession(of: focus.goal) { self.open(s); return }
                self.model.mode = .expanded
                self.model.select(.goals)
                self.model.expandedGoal = focus.goal
            }
            let change = PeekAction(title: L("Сменить фокус", "Switch")) { [weak self] in
                self?.mutate { $0.switchFocus(to: other, now: Date()) }
                self?.model.collapse("focus-switch")
            }
            say(L("Держим «\(focus.goal)», ещё \(TextTools.duration(focus.left(now: now)))",
                  "Holding “\(focus.goal)”, \(TextTools.duration(focus.left(now: now))) left"),
                actions: [back, change], seconds: 12)
            return true
        }
    }

    private func say(_ text: String, actions: [PeekAction], seconds: TimeInterval) {
        model.peekText = text
        model.peekActions = actions
        model.peekSessionId = nil
        island.peek(seconds: seconds)
    }

    func saveTime() {
        ticksUnsaved = 0
        model.timeLog.prune(now: Date())
        AtomicFile.write(model.timeLog.encoded(), to: PultPaths.time)
    }

    /// `force`: a person made the edit, so the list updates at once, even under the mouse.
    private func publish(board: Board, now: Date, force: Bool) {
        var folders: [String: Int] = [:]
        for s in snapshot.sessions where !s.folder.isEmpty { folders[s.folder, default: 0] += 1 }
        model.commonFolder = folders.max { $0.value < $1.value }?.key ?? ""
        model.byId = Dictionary(snapshot.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        model.now = now
        model.allSessions = snapshot.sessions
        model.warnings = snapshot.warnings
        model.setBoard(board, force: force)
        island.syncHover()
    }

    private func mutate(_ change: (inout Overlay) -> Void) {
        var o = model.overlay
        change(&o)
        guard o != model.overlay else { return }
        Lang.chosen = o.language
        model.overlay = o
        store.save(o)
        let now = Date()
        publish(board: makeBoard(snapshot: snapshot, overlay: o, now: now), now: now, force: true)
    }

    // MARK: open a session

    private func open(_ s: SessionInfo) {
        switch opener.open(s, all: snapshot.sessions) {
        case .opened: model.collapse("open-session")
        case .message(let text): model.flash(text)
        }
    }

    func showMap() {
        model.collapse("map")
        map.show()
    }

    // MARK: commands from outside

    /// Test commands edit goals and press keys, and any program on this Mac can send them.
    /// So they work only if the person has created the file `~/.session-pult/debug`.
    private var debugAllowed: Bool {
        FileManager.default.fileExists(atPath: PultPaths.dir.appendingPathComponent("debug").path)
    }

    func handle(command: String) {
        guard PultCommand.everyday.contains(command) || debugAllowed else { return }
        island.hoverTick()
        switch command {
        case "toggle": model.toggle()
        case "expand": model.mode = .expanded
        case "collapse": model.collapse("command")
        case "poll": poll()
        case "map": showMap()
        case "hover": island.debugHoverOpen()
        case "goals":
            if model.mode != .expanded { model.mode = .expanded }
            model.select(.goals)
        case "newgoal":
            if model.mode != .expanded { model.mode = .expanded }
            model.beginEdit(.newGoal)
        case "peek":
            model.peekText = model.board.waiting.first.map { $0.title + ($0.text.map { ": " + $0 } ?? "") }
                ?? L("Никто не ждёт", "Nobody is waiting")
            model.peekSessionId = model.board.waiting.first?.id
            model.peekActions = []
            island.peek()
        case "undo": model.runToastAction()
        default: handleDebug(command)
        }
        writeHealth()
        // Queued keys reach the field a moment later: write the state once more.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.writeHealth() }
    }

    private static let keyCodes: [String: UInt16] = [
        "enter": 36, "esc": 53, "backspace": 51, "down": 125, "up": 126, "left": 123, "right": 124,
        "tab": 48, "space": 49, "n": 45,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
    ]

    private func handleDebug(_ command: String) {
        func tail(_ prefix: String) -> String? {
            command.hasPrefix(prefix) ? String(command.dropFirst(prefix.count)) : nil
        }
        if let name = tail("key:"), let code = Self.keyCodes[name] {
            // The same characters a real keyboard sends.
            let special: [String: String] = [
                "enter": "\r", "esc": "\u{1B}", "backspace": "\u{7F}", "tab": "\t", "space": " ",
                "up": "\u{F700}", "down": "\u{F701}", "left": "\u{F702}", "right": "\u{F703}",
            ]
            postKey(code: code, chars: special[name] ?? name)
        } else if let text = tail("type:") {
            for ch in text { postKey(code: Self.keyCodes[String(ch)] ?? 0, chars: String(ch)) }
        } else if let name = tail("rmgoal:") {
            model.removeGoal(name)
        } else if let name = tail("openGoal:") {
            model.expandedGoal = name
        } else if let id = tail("open:") {
            // The same path as a click on a row. Matches the beginning of the session id.
            if let s = snapshot.sessions.first(where: { $0.id.hasPrefix(id) }) { open(s) }
        } else if let name = tail("newtask:") {
            model.beginEdit(.newTask(goal: name))
        } else if let raw = tail("tab:"), let tab = PanelTab(rawValue: raw) {
            if model.mode != .expanded { model.mode = .expanded }
            model.select(tab)
        }
    }

    private func postKey(code: UInt16, chars: String) {
        for kind in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: island.panel.windowNumber, context: nil, characters: chars,
                charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code
            ) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    // MARK: health file

    func writeHealth() {
        let b = model.board
        var payload: [String: Any] = [
            "mode": model.mode.rawValue,
            "waiting": model.waiting,
            "working": model.working,
            "tails": b.tails.count,
            "unseen": b.unseen.count,
            "others": b.others.count,
            "hiddenLater": b.laterCount,
            "hiddenClosed": b.closedCount,
            "focus": b.focus != nil,
            "sessions": snapshot.sessions.count,
            "warnings": model.warnings,
            "claudePath": sources.claudePath ?? "",
            "hotKey": hotKeyRegistered,
            "polls": polls,
            "pollSeconds": (lastPollSeconds * 1000).rounded() / 1000,
            "announcementsTotal": announcementsTotal,
            "quiet": model.isQuiet,
            "hoverOpened": model.hoverOpened,
            "keyboardMode": model.keyboardMode,
            "tab": model.tab.rawValue,
            "lastCollapse": model.lastCollapse,
            "lastOutsideClick": island.lastOutsideClick,
            "outsideClicks": island.outsideClicks,
            "goalFocus": model.goalFocus != nil,
            "openHasGoal": openGoalNow != nil,
            "openKnown": sessionOnScreen() != nil,
            "timeToday": model.timeLog.total(on: Date()).rounded(),
            "nudges": nudges,
            "lastOpen": opener.last,
            "editing": model.editing != nil,
            "draft": model.draft.count,
            "expandedGoal": model.expandedGoal != nil,
            "selection": model.selection ?? -1,
            "toastHasAction": model.toastActionTitle != nil,
            "fieldIsEditing": island.fieldIsEditing,
            "goalsOpen": model.overlay.openGoals.count,
            "goalsDone": model.overlay.doneGoals.count,
            "tasks": model.overlay.tasks.count,
            "frontApp": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "",
            "keyReturnTarget": island.keyReturnTarget,
            "hover": [
                "enabled": model.overlay.hoverExpand,
                "watching": island.hoverWatching,
                "events": island.hoverEvents,
                "expands": island.hoverExpands,
                "collapses": island.hoverCollapses,
            ] as [String: Any],
            "mouse": ["x": Double(NSEvent.mouseLocation.x.rounded()), "y": Double(NSEvent.mouseLocation.y.rounded())],
            "panelFrame": Health.rect(island.panel.frame),
            "panelLevel": island.panel.level.rawValue,
            "panelVisible": island.panel.isVisible,
            "panelIsKey": island.panel.isKeyWindow,
            "appIsActive": NSApp.isActive,
            "bundle": Bundle.main.bundlePath,
        ]
        if let g = model.geometry {
            payload["notch"] = Health.rect(g.notch)
            payload["hasNotch"] = g.hasNotch
            payload["screen"] = Health.rect(g.screenFrame)
        }
        // Mouse position and the front app are needed for debugging only, otherwise they are not recorded.
        if debugAllowed {
            // Reads one variable from the environment of every terminal session, so never on ordinary polls.
            payload["openMethods"] = Dictionary(
                grouping: snapshot.sessions.filter { $0.place != .app }, by: opener.plannedMethod).mapValues(\.count)
        } else {
            for key in ["mouse", "frontApp", "keyReturnTarget", "lastOutsideClick"] { payload[key] = nil }
            var opened = opener.last
            opened["front"] = nil
            payload["lastOpen"] = opened
        }
        Health.write(payload)
    }
}
