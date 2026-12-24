import AppKit
import SwiftUI
import PultCore

/// Окно-островок: без рамки, выше строки меню, не активирует приложение.
final class IslandPanel: NSPanel {
    /// Клавиатуру берём только в раскрытом виде (Esc, поле ответа).
    var allowKey = false

    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }

    /// Система по умолчанию сдвигает окна под строку меню. Нам нужно ровно в неё.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Порядок важен: isFloatingPanel сам ставит уровень «плавающего» окна (ниже строки меню),
        // поэтому свой уровень задаём после него.
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        // Панель всегда чёрная: меню, курсор в поле и подсказки тоже берём тёмные.
        appearance = NSAppearance(named: .darkAqua)
        title = L("Пульт", "Pult")
    }
}

/// SwiftUI-содержимое, которое принимает первый же клик, даже когда окно не в фокусе.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    /// Экран с чёлкой, а если ноутбук закрыт, то основной.
    static var notchHome: NSScreen? {
        screens.first { $0.safeAreaInsets.top > 0 } ?? main ?? screens.first
    }

    var notchGeometry: NotchGeometry {
        NotchGeometry.make(
            screenFrame: frame,
            safeTop: safeAreaInsets.top,
            leftAuxWidth: auxiliaryTopLeftArea?.width,
            rightAuxWidth: auxiliaryTopRightArea?.width,
            fallbackHeight: max(24, frame.maxY - visibleFrame.maxY)
        )
    }
}

/// Получает движения мыши над островком, даже когда окно не в фокусе. Отдельный объект,
/// чтобы не мешать собственному слежению SwiftUI за наведением на строки.
final class HoverTracker: NSResponder {
    var onMove: (() -> Void)?
    override func mouseEntered(with event: NSEvent) { onMove?() }
    override func mouseExited(with event: NSEvent) { onMove?() }
    override func mouseMoved(with event: NSEvent) { onMove?() }
}

/// Держит окно на месте и переключает его вид.
@MainActor
final class IslandController {
    let panel = IslandPanel()
    let model: IslandModel
    private var outsideClickMonitor: Any?
    private var insideClickMonitor: Any?
    private var keyMonitor: Any?
    private var peekTimer: Timer?
    private var shrinkTimer: Timer?
    /// Приложение, у которого панель забрала клавиатуру: ему её и возвращаем.
    private var appBeforeKey: NSRunningApplication?

    // Наведение.
    private let tracker = HoverTracker()
    private var hoverLogic = HoverLogic()
    private var hoverMonitors: [Any] = []
    private var hoverTimer: Timer?
    private var menuOpen = false
    private var wasExpanded = false
    private var holdUntil: Date?
    private(set) var lastOutsideClick = ""
    private(set) var outsideClicks = 0
    private(set) var hoverEvents = 0
    private(set) var hoverExpands = 0
    private(set) var hoverCollapses = 0
    var hoverWatching: Bool { !hoverMonitors.isEmpty }

    init(model: IslandModel) {
        self.model = model
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        panel.acceptsMouseMovedEvents = true
        model.onModeChange = { [weak self] _ in self?.applyMode() }
        model.onPin = { [weak self] in self?.applyMode() }

        host.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: tracker, userInfo: nil
        ))
        tracker.onMove = { [weak self] in
            MainActor.assumeIsolated { self?.hoverTick(fromEvent: true) }
        }

        let center = NotificationCenter.default
        center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.applyMode() }
        }
        // Пока открыто меню строки, мышь законно уходит за край панели.
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuOpen = true }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.menuOpen = false
                self?.hoverTick()
            }
        }
        applyMode()
        panel.orderFrontRegardless()
    }

    /// Пересчитывает рамку под текущий вид и экран.
    func applyMode() {
        guard let screen = NSScreen.notchHome else { return }
        let geo = screen.notchGeometry
        let layout = islandLayout(geometry: geo, mode: model.mode, metrics: model.metrics)
        model.geometry = geo
        model.layout = layout
        resize(to: layout.panel)

        if model.mode == .expanded {
            if model.hoverOpened {
                // Раскрыта наведением: клавиатуру не берём, иначе перехватили бы набор текста
                // в том окне, где человек сейчас печатает. Сюда же приходим после правки в поле:
                // тогда клавиатуру возвращаем тому, у кого взяли.
                releaseKey(handBack: true)
            } else {
                takeKey()
            }
            installDismissMonitors()
        } else {
            removeDismissMonitors()
            // Возвращаем клавиатуру, только если человек сам вышел клавишей. После клика в другое окно,
            // открытия сессии или карты впереди уже то, что он выбрал: тянуть назад прежнее нельзя.
            releaseKey(handBack: model.handBackOnCollapse)
            if wasExpanded { hoverLogic.didCollapse() }
        }
        wasExpanded = model.mode == .expanded
        let keyboard = model.mode == .expanded && panel.allowKey
        if model.keyboardMode != keyboard { model.keyboardMode = keyboard }
        panel.orderFrontRegardless()
    }

    /// Окно растёт сразу, а сжимается после того, как островок доиграл сворачивание:
    /// иначе край окна обрезал бы его на полпути.
    private func resize(to target: NSRect) {
        shrinkTimer?.invalidate()
        shrinkTimer = nil
        let current = panel.frame
        guard current != target else { return }
        let shrinking = current.contains(target)
        if !shrinking || model.reduceMotion || !panel.isVisible {
            panel.setFrame(target, display: true, animate: false)
            return
        }
        shrinkTimer = Timer.scheduledTimer(withTimeInterval: IslandMotion.close + 0.04, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shrinkTimer = nil
                // За это время вид мог снова смениться: берём рамку под то, что сейчас на экране.
                if let geo = self.model.geometry {
                    let now = islandLayout(geometry: geo, mode: self.model.mode, metrics: self.model.metrics).panel
                    self.panel.setFrame(now, display: true, animate: false)
                }
            }
        }
    }

    // MARK: клавиатура: взять и вернуть

    private func takeKey() {
        if !panel.isKeyWindow {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { appBeforeKey = front }
        }
        panel.allowKey = true
        panel.makeKey()
    }

    /// Панель перестаёт слушать клавиатуру. `handBack`: вернуть её приложению, у которого взяли.
    /// Без этого после Esc набор текста уходил бы в никуда, пока человек не кликнет в своё окно.
    private func releaseKey(handBack: Bool) {
        let wasKey = panel.isKeyWindow
        if wasKey { panel.resignKey() }
        panel.allowKey = false
        let back = appBeforeKey
        appBeforeKey = nil
        guard handBack, wasKey, let back, !back.isTerminated else { return }
        back.activate()
    }

    var keyReturnTarget: String { appBeforeKey?.bundleIdentifier ?? "" }
    var fieldIsEditing: Bool { panel.firstResponder is NSText }

    // MARK: наведение

    /// Включает и выключает слежение за мышью вслед за настройкой.
    func syncHover() {
        let want = model.overlay.hoverExpand
        if want, hoverMonitors.isEmpty {
            // Движения мыши в других приложениях. Доступ «Универсальный доступ» для этого не нужен.
            if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.hoverTick(fromEvent: true) }
            }) { hoverMonitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] event in
                MainActor.assumeIsolated { self?.hoverTick(fromEvent: true) }
                return event
            }) { hoverMonitors.append(m) }
        } else if !want, !hoverMonitors.isEmpty {
            hoverMonitors.forEach { NSEvent.removeMonitor($0) }
            hoverMonitors = []
            hoverTimer?.invalidate()
            hoverTimer = nil
            hoverLogic = HoverLogic()
            // Наведение выключили из самой панели: закрепляем её, иначе она осталась бы висеть
            // без клавиатуры и без правила «мышь ушла, сворачиваем».
            if model.hoverOpened, model.mode == .expanded {
                model.hoverOpened = false
                applyMode()
            }
        }
    }

    /// Один шаг: смотрим, где мышь, и решаем, раскрыть, свернуть или спросить ещё раз позже.
    func hoverTick(fromEvent: Bool = false) {
        guard model.overlay.hoverExpand else { return }
        if fromEvent { hoverEvents += 1 }
        let mouse = NSEvent.mouseLocation
        let expanded = model.mode == .expanded
        let frame = panel.frame
        // Раскрывает только сама полоса у чёлки (свёрнутый островок), а не всплывшая строка события.
        let hot = model.geometry.map { islandLayout(geometry: $0, mode: .collapsed, metrics: model.metrics).panel } ?? frame
        // Верхний край включаем: у самой кромки экрана координата мыши равна высоте экрана.
        let insideHot = !expanded
            && mouse.x >= hot.minX && mouse.x <= hot.maxX
            && mouse.y >= hot.minY && mouse.y <= hot.maxY
        let roomy = frame.insetBy(dx: -14, dy: -14)
        let insidePanel = expanded
            && mouse.x >= roomy.minX && mouse.x <= roomy.maxX
            && mouse.y >= roomy.minY && mouse.y <= roomy.maxY
        let held = holdUntil.map { $0 > Date() } ?? false
        let tracking = menuOpen || held || RunLoop.main.currentMode == .eventTracking

        let step = hoverLogic.step(
            now: Date(), expanded: expanded, hoverOpened: model.hoverOpened,
            insideHot: insideHot, insidePanel: insidePanel, menuOpen: tracking
        )
        hoverTimer?.invalidate()
        hoverTimer = nil
        switch step.action {
        case .expand:
            hoverExpands += 1
            model.hoverOpened = true
            model.mode = .expanded
        case .collapse:
            hoverCollapses += 1
            model.collapse("hover")
        case .none:
            break
        }
        if let after = step.recheckAfter {
            // Мышь могла остановиться: без новых событий проверяем сами по таймеру.
            hoverTimer = Timer.scheduledTimer(withTimeInterval: after + 0.02, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.hoverTick() }
            }
        }
    }

    /// Для проверки: раскрывает панель так же, как наведение, и держит её несколько секунд,
    /// даже если мышь далеко. Потом действует обычное правило «мышь ушла, сворачиваем».
    func debugHoverOpen(hold: TimeInterval = 6) {
        if model.mode == .expanded { model.collapse("debug") }
        holdUntil = Date().addingTimeInterval(hold)
        model.hoverOpened = true
        model.mode = .expanded
        Timer.scheduledTimer(withTimeInterval: hold + 0.05, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.hoverTick() }
        }
    }

    /// Показывает строку события на несколько секунд. Раскрытую панель не трогает.
    func peek(seconds: TimeInterval = 6) {
        guard model.mode != .expanded else { return }
        model.mode = .peek
        peekTimer?.invalidate()
        peekTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.mode == .peek else { return }
                // Мышь уже на строке события: человек тянется к кнопке, не убираем её из-под руки.
                if self.panel.frame.contains(NSEvent.mouseLocation) { self.peek(seconds: 2); return }
                self.model.collapse("peek-end")
            }
        }
    }

    // MARK: клавиши и клик мимо

    /// Клавиши раскрытой панели. Работают, только когда панель держит клавиатуру.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard model.mode == .expanded, panel.isKeyWindow else { return false }
        // Идёт набор в поле: все клавиши его, включая цифры, стрелки, Backspace, Enter и Esc.
        if panel.firstResponder is NSText { return false }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if model.tab == .goals {
            switch event.keyCode {
            case 53: model.collapse("esc")                         // Esc
            case 125: model.moveSelection(1)
            case 126: model.moveSelection(-1)
            case 36, 76, 49: model.openSelected()                  // Enter, пробел: раскрыть цель
            case 124: model.cycleTab(1)
            case 123: model.cycleTab(-1)
            case 48: model.cycleTab(event.modifierFlags.contains(.shift) ? -1 : 1)
            case 45: model.beginEdit(.newGoal)                     // N: новая цель
            case 1: model.toggleSummary()                          // S: сводка
            default: return false
            }
            return true
        }
        switch event.keyCode {
        case 53: model.collapse("esc")                         // Esc
        case 125: model.moveSelection(1)                       // вниз
        case 126: model.moveSelection(-1)                      // вверх
        case 36, 76: model.openSelected()                      // Enter
        case 124: model.cycleTab(1)                            // вправо
        case 123: model.cycleTab(-1)                           // влево
        case 48: model.cycleTab(event.modifierFlags.contains(.shift) ? -1 : 1)   // Tab
        case 1: model.toggleSummary()                          // S: сводка
        case 51: model.closeSelected()                         // Backspace: «закрыто» для выбранной
        default:
            guard let text = event.charactersIgnoringModifiers, let n = Int(text), (1...9).contains(n) else {
                return false
            }
            model.openIndex(n - 1)
        }
        return true
    }

    private func installDismissMonitors() {
        if outsideClickMonitor == nil {
            // Клик в любом другом приложении сворачивает панель. Разрешений для этого не нужно.
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                // Кто послал клик: 0 у настоящей мыши и трекпада, номер процесса у программного клика.
                let pid = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) ?? 0
                let state = event.cgEvent?.getIntegerValueField(.eventSourceStateID) ?? -99
                let at = NSEvent.mouseLocation
                Task { @MainActor in
                    guard let self else { return }
                    let name = pid > 0 ? (NSRunningApplication(processIdentifier: pid_t(pid))?.localizedName ?? "pid \(pid)") : "mouse"
                    self.lastOutsideClick = "\(name), source \(state), at \(Int(at.x)),\(Int(at.y))"
                    self.outsideClicks += 1
                    self.model.collapse("click-outside")
                }
            }
        }
        if insideClickMonitor == nil {
            // Клик по своему же обычному окну (карта по целям) тоже сворачивает панель.
            insideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
                if let w = event.window, w !== self?.panel, w.styleMask.contains(.titled) {
                    Task { @MainActor in self?.model.collapse("click-own-window") }
                }
                return event
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handleKey(event) ?? false }
                return handled ? nil : event
            }
        }
    }

    private func removeDismissMonitors() {
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        if let m = insideClickMonitor { NSEvent.removeMonitor(m); insideClickMonitor = nil }
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }
}
