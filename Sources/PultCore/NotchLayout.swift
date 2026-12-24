import CoreGraphics

/// Where the notch is on the screen. All rectangles are in global AppKit coordinates
/// (origin at the bottom left, Y axis up).
public struct NotchGeometry: Equatable {
    public var screenFrame: CGRect
    public var notch: CGRect
    public var hasNotch: Bool

    public init(screenFrame: CGRect, notch: CGRect, hasNotch: Bool) {
        self.screenFrame = screenFrame
        self.notch = notch
        self.hasNotch = hasNotch
    }

    /// Computes the notch from the free areas to the left and right of it.
    /// Only widths and the height of the safe area are used, so the result does not depend
    /// on the coordinate system in which the areas themselves are reported.
    /// On a screen without a notch, draw a fake one in the middle, as tall as the menu bar.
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
    case collapsed   // the notch and two "ears" with counters
    case peek        // one event line slides out for a few seconds
    case expanded    // the open panel
}

/// Island sizes, all in one place.
public struct IslandMetrics: Equatable {
    public var earWidth: CGFloat = 46
    public var peekWidth: CGFloat = 520
    public var peekExtraHeight: CGFloat = 30
    public var expandedWidth: CGFloat = 560
    public var expandedExtraHeight: CGFloat = 440

    public init() {}
}

/// The window frame and the places for content inside it.
/// Local rectangles start at the top left corner of the window, Y axis down
/// (the way SwiftUI lays things out).
public struct IslandLayout: Equatable {
    public var panel: CGRect        // global window frame
    public var notchLocal: CGRect   // the physical notch covers this place, nothing is drawn here
    public var leftEar: CGRect      // the "waiting" counter
    public var rightEar: CGRect     // the "running" counter
    public var body: CGRect         // everything below the notch (the event line or the panel)

    /// All places where something is drawn. None of them may go under the notch.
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

    // The window stays centered on the notch but never leaves the screen.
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
