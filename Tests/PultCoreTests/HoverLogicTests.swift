import XCTest
@testable import PultCore

final class HoverLogicTests: XCTestCase {
    override class func setUp() { Lang.chosen = .ru }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    private func collapsed(_ logic: inout HoverLogic, _ s: Double, inside: Bool) -> HoverLogic.Action {
        logic.step(now: at(s), expanded: false, hoverOpened: false, insideHot: inside, insidePanel: false, menuOpen: false).action
    }

    private func open(_ logic: inout HoverLogic, _ s: Double, inside: Bool, hover: Bool = true, menu: Bool = false) -> HoverLogic.Action {
        logic.step(now: at(s), expanded: true, hoverOpened: hover, insideHot: false, insidePanel: inside, menuOpen: menu).action
    }

    func testDwellOpens() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        let first = l.step(now: at(0), expanded: false, hoverOpened: false, insideHot: true, insidePanel: false, menuOpen: false)
        XCTAssertEqual(first.action, .none)
        XCTAssertEqual(first.recheckAfter ?? 0, 0.3, accuracy: 0.001)
        XCTAssertEqual(collapsed(&l, 0.15, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 0.3, inside: true), .expand)
    }

    func testPassingThroughDoesNotOpen() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        XCTAssertEqual(collapsed(&l, 0, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 0.08, inside: false), .none)   // went to the display above
        // Came back later: the countdown starts over, the old time does not count.
        XCTAssertEqual(collapsed(&l, 1.0, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 1.1, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 1.31, inside: true), .expand)
    }

    func testLeavingClosesAfterDelayAndReturningCancels() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        XCTAssertEqual(open(&l, 0, inside: true), .none)
        XCTAssertEqual(open(&l, 1.0, inside: false), .none)
        XCTAssertEqual(open(&l, 1.2, inside: true), .none)    // came back: cancelled
        XCTAssertEqual(open(&l, 2.0, inside: false), .none)
        XCTAssertEqual(open(&l, 2.3, inside: false), .none)
        XCTAssertEqual(open(&l, 2.46, inside: false), .collapse)
    }

    func testOpenMenuKeepsPanel() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        XCTAssertEqual(open(&l, 0, inside: false, menu: true), .none)
        XCTAssertEqual(open(&l, 5, inside: false, menu: true), .none)
        // The menu closed, the mouse is still outside: the countdown only starts now.
        XCTAssertEqual(open(&l, 5.1, inside: false), .none)
        XCTAssertEqual(open(&l, 5.6, inside: false), .collapse)
    }

    func testClickOpenedPanelNeverAutoCloses() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        XCTAssertEqual(open(&l, 0, inside: false, hover: false), .none)
        XCTAssertEqual(open(&l, 10, inside: false, hover: false), .none)
    }

    func testClosingUnderTheCursorDoesNotReopen() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        // Closed with a click on the island itself: the mouse is still on it.
        l.didCollapse()
        XCTAssertEqual(collapsed(&l, 0, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 2, inside: true), .none)
        // The mouse left and came back: hover works again.
        XCTAssertEqual(collapsed(&l, 3, inside: false), .none)
        XCTAssertEqual(collapsed(&l, 4, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 4.3, inside: true), .expand)
    }

    func testDwellBeforeCollapseDoesNotLeakIntoNextOpen() {
        var l = HoverLogic(openDelay: 0.3, closeDelay: 0.45)
        XCTAssertEqual(collapsed(&l, 0, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 0.3, inside: true), .expand)
        XCTAssertEqual(open(&l, 0.4, inside: false), .none)
        XCTAssertEqual(open(&l, 0.9, inside: false), .collapse)
        // Right after closing, the mouse is over the island again: a new delay is needed.
        XCTAssertEqual(collapsed(&l, 1.0, inside: true), .none)
        XCTAssertEqual(collapsed(&l, 1.31, inside: true), .expand)
    }
}
