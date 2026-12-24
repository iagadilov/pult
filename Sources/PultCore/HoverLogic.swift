import Foundation

/// Решает, когда раскрыть островок по наведению и когда свернуть обратно.
/// Чистая логика без окон и мыши: ей дают факты, она отвечает, что делать и когда спросить снова.
public struct HoverLogic {
    public enum Action: Equatable { case none, expand, collapse }

    /// Сколько мышь должна простоять над островком. Мимоходом (по пути на верхний монитор) не раскроется.
    public var openDelay: TimeInterval
    /// Сколько ждать после ухода мыши, прежде чем свернуть.
    public var closeDelay: TimeInterval
    private var enteredAt: Date?
    private var leftAt: Date?
    private var armed = true

    public init(openDelay: TimeInterval = 0.28, closeDelay: TimeInterval = 0.45) {
        self.openDelay = openDelay
        self.closeDelay = closeDelay
    }

    /// Панель только что свернули (клик, Esc, клавиша). Если мышь при этом осталась над островком,
    /// наведение не должно тут же раскрыть её снова: ждём, пока мышь уйдёт и вернётся.
    public mutating func didCollapse() {
        armed = false
        enteredAt = nil
        leftAt = nil
    }

    /// - insideHot: мышь над свёрнутым островком.
    /// - insidePanel: мышь над раскрытой панелью (с небольшим запасом по краям).
    /// - hoverOpened: панель раскрыта наведением. Раскрытую кликом или клавишей не трогаем.
    /// - menuOpen: открыто меню строки: мышь законно ушла за край панели.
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
