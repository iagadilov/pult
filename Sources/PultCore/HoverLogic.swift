import Foundation

/// Decides when hovering opens the island and when it closes again.
/// Pure logic without windows or a mouse: it gets facts and answers what to do and when to ask again.
public struct HoverLogic {
    public enum Action: Equatable { case none, expand, collapse }

    /// How long the mouse must rest on the island. Passing by (on the way to a display above) does not open it.
    public var openDelay: TimeInterval
    /// How long to wait after the mouse leaves before closing.
    public var closeDelay: TimeInterval
    private var enteredAt: Date?
    private var leftAt: Date?
    private var armed = true

    public init(openDelay: TimeInterval = 0.28, closeDelay: TimeInterval = 0.45) {
        self.openDelay = openDelay
        self.closeDelay = closeDelay
    }

    /// The panel was just closed (click, Esc, hotkey). If the mouse is still over the island,
    /// hovering must not open it again at once: wait until the mouse leaves and returns.
    public mutating func didCollapse() {
        armed = false
        enteredAt = nil
        leftAt = nil
    }

    /// - insideHot: the mouse is over the collapsed island.
    /// - insidePanel: the mouse is over the open panel (with a small margin around it).
    /// - hoverOpened: the panel was opened by hover. One opened by click or key is left alone.
    /// - menuOpen: a row menu is open, so the mouse may leave the panel.
    public mutating func step(
        now: Date, expanded: Bool, hoverOpened: Bool,
        insideHot: Bool, insidePanel: Bool, menuOpen: Bool
    ) -> (action: Action, recheckAfter: TimeInterval?) {
        let slack = 0.01
        if !expanded {
            leftAt = nil
            guard insideHot else { enteredAt = nil; armed = true; return (.none, nil) }
            guard armed else { return (.none, nil) }
            guard let since = enteredAt else { enteredAt = now; return (.none, openDelay) }
            let waited = now.timeIntervalSince(since)
            if waited + slack >= openDelay { enteredAt = nil; return (.expand, nil) }
            return (.none, openDelay - waited)
        }
        enteredAt = nil
        guard hoverOpened, !insidePanel, !menuOpen else { leftAt = nil; return (.none, nil) }
        guard let since = leftAt else { leftAt = now; return (.none, closeDelay) }
        let waited = now.timeIntervalSince(since)
        if waited + slack >= closeDelay { leftAt = nil; return (.collapse, nil) }
        return (.none, closeDelay - waited)
    }
}
