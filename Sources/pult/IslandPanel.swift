import AppKit
import SwiftUI
import PultCore

/// The island window: borderless, above the menu bar, does not activate the app.
final class IslandPanel: NSPanel {
    /// Takes the keyboard only when open (Esc, input field).
    var allowKey = false

    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }

    /// By default the system moves windows below the menu bar. We need to be right in it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // The order matters: isFloatingPanel sets the floating window level itself (below the menu bar),
        // so our own level goes after it.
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
        // The panel is always dark: menus, the text cursor and tooltips use the dark look too.
        appearance = NSAppearance(named: .darkAqua)
        title = L("Пульт", "Pult")
    }
}

/// SwiftUI content that accepts the very first click even when the window is not focused.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    /// The screen with a notch or, if the laptop is closed, the main one.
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

/// Receives mouse moves over the island even when the window is not focused. A separate object,
/// so it does not interfere with SwiftUI's own hover tracking of rows.
final class HoverTracker: NSResponder {
    var onMove: (() -> Void)?
    override func mouseEntered(with event: NSEvent) { onMove?() }
    override func mouseExited(with event: NSEvent) { onMove?() }
    override func mouseMoved(with event: NSEvent) { onMove?() }
}

/// Keeps the window in place and switches its mode.
@MainActor
final class IslandController {
    let panel = IslandPanel()
    let model: IslandModel
    private var outsideClickMonitor: Any?
    private var insideClickMonitor: Any?
    private var keyMonitor: Any?
    private var peekTimer: Timer?
    private var shrinkTimer: Timer?
    /// The app the panel took the keyboard from: it goes back there.
    private var appBeforeKey: NSRunningApplication?

    // Hover.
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
        // While a row menu is open, the mouse may leave the panel.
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

    /// Recomputes the frame for the current mode and screen.
    func applyMode() {
        guard let screen = NSScreen.notchHome else { return }
        let geo = screen.notchGeometry
        let layout = islandLayout(geometry: geo, mode: model.mode, metrics: model.metrics)
        model.geometry = geo
        model.layout = layout
        resize(to: layout.panel)

        if model.mode == .expanded {
            if model.hoverOpened {
                // Opened by hover: do not take the keyboard, or we would intercept typing
                // in the window the person is working in. We also get here after an edit in the field:
                // then the keyboard goes back to whoever had it.
                releaseKey(handBack: true)
            } else {
                takeKey()
            }
            installDismissMonitors()
        } else {
            removeDismissMonitors()
            // Return the keyboard only if the person left with a key. After a click in another window,
            // or after opening a session or the map, what they chose is already in front: do not pull back the old app.
            releaseKey(handBack: model.handBackOnCollapse)
            if wasExpanded { hoverLogic.didCollapse() }
        }
        wasExpanded = model.mode == .expanded
        let keyboard = model.mode == .expanded && panel.allowKey
        if model.keyboardMode != keyboard { model.keyboardMode = keyboard }
        panel.orderFrontRegardless()
    }

    /// The window grows at once but shrinks only after the island finishes closing:
    /// otherwise the window edge would cut it halfway.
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
                // The mode may have changed again meanwhile: use the frame for what is on screen now.
                if let geo = self.model.geometry {
                    let now = islandLayout(geometry: geo, mode: self.model.mode, metrics: self.model.metrics).panel
                    self.panel.setFrame(now, display: true, animate: false)
                }
            }
        }
    }

    // MARK: keyboard: take and return

    private func takeKey() {
        if !panel.isKeyWindow {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { appBeforeKey = front }
        }
        panel.allowKey = true
        panel.makeKey()
    }

    /// The panel stops listening to the keyboard. `handBack`: return it to the app it was taken from.
    /// Without this, typing after Esc would go nowhere until the person clicks their window.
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

    // MARK: hover

    /// Turns mouse tracking on and off along with the setting.
    func syncHover() {
        let want = model.overlay.hoverExpand
        if want, hoverMonitors.isEmpty {
            // Mouse moves in other apps. This does not need the Accessibility permission.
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
            // Hover was turned off from the panel itself: pin it, otherwise it would stay up
            // without the keyboard and without the "mouse left, close" rule.
            if model.hoverOpened, model.mode == .expanded {
                model.hoverOpened = false
                applyMode()
            }
        }
    }

    /// One step: see where the mouse is and decide to open, close or ask again later.
    func hoverTick(fromEvent: Bool = false) {
        guard model.overlay.hoverExpand else { return }
        if fromEvent { hoverEvents += 1 }
        let mouse = NSEvent.mouseLocation
        let expanded = model.mode == .expanded
        let frame = panel.frame
        // Only the strip at the notch (the collapsed island) opens it, not the event line that popped up.
        let hot = model.geometry.map { islandLayout(geometry: $0, mode: .collapsed, metrics: model.metrics).panel } ?? frame
        // The top edge is included: at the very edge of the screen the mouse coordinate equals the screen height.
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
            // The mouse may have stopped: with no new events, check by timer.
            hoverTimer = Timer.scheduledTimer(withTimeInterval: after + 0.02, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.hoverTick() }
            }
        }
    }

    /// For testing: opens the panel the way hover does and holds it for a few seconds,
    /// even if the mouse is far away. Then the usual "mouse left, close" rule applies.
    func debugHoverOpen(hold: TimeInterval = 6) {
        if model.mode == .expanded { model.collapse("debug") }
        holdUntil = Date().addingTimeInterval(hold)
        model.hoverOpened = true
        model.mode = .expanded
        Timer.scheduledTimer(withTimeInterval: hold + 0.05, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.hoverTick() }
        }
    }

    /// Shows the event line for a few seconds. Leaves an open panel alone.
    func peek(seconds: TimeInterval = 6) {
        guard model.mode != .expanded else { return }
        model.mode = .peek
        peekTimer?.invalidate()
        peekTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.mode == .peek else { return }
                // The mouse is already on the event line: the person is reaching for a button, do not take it away.
                if self.panel.frame.contains(NSEvent.mouseLocation) { self.peek(seconds: 2); return }
                self.model.collapse("peek-end")
            }
        }
    }

    // MARK: keys and clicks outside

    /// Keys of the open panel. They work only while the panel holds the keyboard.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard model.mode == .expanded, panel.isKeyWindow else { return false }
        // Typing in the field: all keys belong to it, including digits, arrows, Backspace, Enter and Esc.
        if panel.firstResponder is NSText { return false }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if model.tab == .goals {
            switch event.keyCode {
            case 53: model.collapse("esc")                         // Esc
            case 125: model.moveSelection(1)
            case 126: model.moveSelection(-1)
            case 36, 76, 49: model.openSelected()                  // Enter, space: expand a goal
            case 124: model.cycleTab(1)
            case 123: model.cycleTab(-1)
            case 48: model.cycleTab(event.modifierFlags.contains(.shift) ? -1 : 1)
            case 45: model.beginEdit(.newGoal)                     // N: new goal
            case 1: model.toggleSummary()                          // S: status page
            default: return false
            }
            return true
        }
        switch event.keyCode {
        case 53: model.collapse("esc")                         // Esc
        case 125: model.moveSelection(1)                       // down
        case 126: model.moveSelection(-1)                      // up
        case 36, 76: model.openSelected()                      // Enter
        case 124: model.cycleTab(1)                            // right
        case 123: model.cycleTab(-1)                           // left
        case 48: model.cycleTab(event.modifierFlags.contains(.shift) ? -1 : 1)   // Tab
        case 1: model.toggleSummary()                          // S: status page
        case 51: model.closeSelected()                         // Backspace: mark the selected one done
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
            // A click in any other app closes the panel. No permission is needed for this.
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                // Who sent the click: 0 for a real mouse or trackpad, a process id for a synthetic click.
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
            // A click in our own regular window (the goal map) closes the panel too.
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
