import CoreGraphics

/// Где на экране чёлка. Все прямоугольники в глобальных координатах AppKit
/// (начало слева внизу, ось Y вверх).
public struct NotchGeometry: Equatable {
    public var screenFrame: CGRect
    public var notch: CGRect
    public var hasNotch: Bool

    public init(screenFrame: CGRect, notch: CGRect, hasNotch: Bool) {
        self.screenFrame = screenFrame
        self.notch = notch
        self.hasNotch = hasNotch
    }

    /// Считает чёлку по размерам свободных зон слева и справа от неё.
    /// Берём только ширины и высоту безопасной полосы: так расчёт не зависит
    /// от того, в каких координатах система отдаёт сами зоны.
    /// У экрана без чёлки рисуем «ложную» чёлку по центру под строку меню.
    public static func make(
        screenFrame: CGRect,
        safeTop: CGFloat,
        leftAuxWidth: CGFloat?,
        rightAuxWidth: CGFloat?,
        fallbackHeight: CGFloat = 24,
        fallbackWidth: CGFloat = 185
    ) -> NotchGeometry {
        if safeTop > 0, let l = leftAuxWidth, let r = rightAuxWidth {
            let width = screenFrame.width - l - r
            if width > 20 {
                let rect = CGRect(
                    x: screenFrame.minX + l,
                    y: screenFrame.maxY - safeTop,
                    width: width,
                    height: safeTop
                )
                return NotchGeometry(screenFrame: screenFrame, notch: rect, hasNotch: true)
            }
        }
        let rect = CGRect(
            x: screenFrame.midX - fallbackWidth / 2,
            y: screenFrame.maxY - fallbackHeight,
            width: fallbackWidth,
            height: fallbackHeight
        )
        return NotchGeometry(screenFrame: screenFrame, notch: rect, hasNotch: false)
    }
}

public enum IslandMode: String, Codable, CaseIterable {
    case collapsed   // чёлка и два «ушка» со счётчиками
    case peek        // на несколько секунд выезжает одна строка события
    case expanded    // раскрытая панель
}

/// Размеры островка, которые можно менять в одном месте.
public struct IslandMetrics: Equatable {
    public var earWidth: CGFloat = 46
    public var peekWidth: CGFloat = 520
    public var peekExtraHeight: CGFloat = 30
    public var expandedWidth: CGFloat = 560
    public var expandedExtraHeight: CGFloat = 440

    public init() {}
}

/// Рамка окна и места содержимого внутри него.
/// Локальные прямоугольники даны от левого верхнего угла окна, ось Y вниз
/// (так раскладывает SwiftUI).
public struct IslandLayout: Equatable {
    public var panel: CGRect        // глобальная рамка окна
    public var notchLocal: CGRect   // под этим местом физическая чёлка, тут пусто
    public var leftEar: CGRect      // счётчик «ждут»
    public var rightEar: CGRect     // счётчик «работают»
    public var body: CGRect         // всё, что ниже чёлки (строка события или панель)

    /// Все места, где что-то рисуется. Ни одно не должно заходить под чёлку.
    public var contentRects: [CGRect] { [leftEar, rightEar, body].filter { !$0.isEmpty } }
}

public func islandLayout(
    geometry g: NotchGeometry,
    mode: IslandMode,
    metrics m: IslandMetrics = IslandMetrics()
) -> IslandLayout {
    let notchW = g.notch.width
    let notchH = g.notch.height
    let collapsedW = notchW + 2 * m.earWidth

    let width: CGFloat
    let extra: CGFloat
    switch mode {
    case .collapsed:
        width = collapsedW
        extra = 0
    case .peek:
        width = max(collapsedW, m.peekWidth)
        extra = m.peekExtraHeight
    case .expanded:
        width = max(collapsedW, m.expandedWidth)
        extra = m.expandedExtraHeight
    }

    // Окно держим по центру чёлки, но не даём уйти за края экрана.
    var x = g.notch.midX - width / 2
    x = max(g.screenFrame.minX, min(x, g.screenFrame.maxX - width))
    let height = notchH + extra
    let panel = CGRect(x: x, y: g.screenFrame.maxY - height, width: width, height: height)

    let notchLocalX = g.notch.minX - panel.minX
    let notchLocal = CGRect(x: notchLocalX, y: 0, width: notchW, height: notchH)
    let leftEar = CGRect(x: notchLocalX - m.earWidth, y: 0, width: m.earWidth, height: notchH)
    let rightEar = CGRect(x: notchLocalX + notchW, y: 0, width: m.earWidth, height: notchH)
    let body = extra > 0
        ? CGRect(x: 0, y: notchH, width: width, height: extra)
        : .zero

    return IslandLayout(panel: panel, notchLocal: notchLocal, leftEar: leftEar, rightEar: rightEar, body: body)
}
