import XCTest
@testable import PultCore

final class NotchLayoutTests: XCTestCase {
    override class func setUp() { Lang.chosen = .ru }

    // Числа встроенного экрана MacBook Pro 14": 1512×982, чёлка 663...848, высота 32.
    private let builtIn = NotchGeometry.make(
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeTop: 32,
        leftAuxWidth: 663,
        rightAuxWidth: 664
    )

    func testNotchIsComputedFromAuxWidths() {
        XCTAssertTrue(builtIn.hasNotch)
        XCTAssertEqual(builtIn.notch, CGRect(x: 663, y: 950, width: 185, height: 32))
    }

    func testScreenWithoutNotchGetsCenteredFallback() {
        let ext = NotchGeometry.make(
            screenFrame: CGRect(x: -522, y: 982, width: 2560, height: 1440),
            safeTop: 0,
            leftAuxWidth: nil,
            rightAuxWidth: nil
        )
        XCTAssertFalse(ext.hasNotch)
        XCTAssertEqual(ext.notch.midX, ext.screenFrame.midX, accuracy: 0.5)
        XCTAssertEqual(ext.notch.maxY, ext.screenFrame.maxY)
    }

    func testNothingIsDrawnUnderTheNotchInAnyMode() {
        for mode in IslandMode.allCases {
            let layout = islandLayout(geometry: builtIn, mode: mode)
            for rect in layout.contentRects {
                XCTAssertFalse(
                    rect.intersects(layout.notchLocal.insetBy(dx: 0.5, dy: 0.5)),
                    "\(mode): \(rect) заходит под чёлку \(layout.notchLocal)"
                )
            }
        }
    }

    func testPanelHugsTopEdgeAndIsCenteredOnNotch() {
        for mode in IslandMode.allCases {
            let layout = islandLayout(geometry: builtIn, mode: mode)
            XCTAssertEqual(layout.panel.maxY, builtIn.screenFrame.maxY, "\(mode)")
            XCTAssertEqual(layout.panel.midX, builtIn.notch.midX, accuracy: 0.5, "\(mode)")
            XCTAssertTrue(builtIn.screenFrame.contains(layout.panel), "\(mode)")
        }
    }

    func testCollapsedIsOnlyAsTallAsTheNotch() {
        let layout = islandLayout(geometry: builtIn, mode: .collapsed)
        XCTAssertEqual(layout.panel.height, 32)
        XCTAssertEqual(layout.panel.width, 185 + 2 * IslandMetrics().earWidth)
        XCTAssertTrue(layout.body.isEmpty)
    }

    func testEarsSitRightNextToTheNotch() {
        let layout = islandLayout(geometry: builtIn, mode: .expanded)
        XCTAssertEqual(layout.leftEar.maxX, layout.notchLocal.minX)
        XCTAssertEqual(layout.rightEar.minX, layout.notchLocal.maxX)
    }

    func testPanelStaysOnScreenWhenNotchIsNearTheEdge() {
        // Выдуманный экран, где чёлка прижата к левому краю.
        let odd = NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 800, height: 600),
            notch: CGRect(x: 10, y: 568, width: 185, height: 32),
            hasNotch: true
        )
        let layout = islandLayout(geometry: odd, mode: .expanded)
        XCTAssertGreaterThanOrEqual(layout.panel.minX, 0)
        XCTAssertLessThanOrEqual(layout.panel.maxX, 800)
    }
}
