import XCTest
@testable import PultCore

final class TerminalJumpTests: XCTestCase {
    override class func setUp() { Lang.chosen = .ru }

    func testWarpLinkIsAcceptedOnlyInExpectedShape() {
        let good = "warp://session/0123456789abcdef0123456789abcdef"
        XCTAssertEqual(TerminalJump.warpURL(environment: ["WARP_FOCUS_URL": good])?.absoluteString, good)
        for bad in ["warp://action/new_tab?path=/", "https://example.com", "warp://session/xyz", good + "?a=1", ""] {
            XCTAssertNil(TerminalJump.warpURL(environment: ["WARP_FOCUS_URL": bad]), bad)
        }
        XCTAssertNil(TerminalJump.warpURL(environment: [:]))
    }

    func testEnvironmentGivesOnlyRequestedNames() {
        func block(_ argc: UInt8, _ parts: [String]) -> [UInt8] {
            [argc, 0, 0, 0] + parts.flatMap { Array($0.utf8) + [0] }
        }
        // Путь, выравнивание, два аргумента (один похож на переменную), окружение, пустая строка.
        let data = block(2, ["/bin/claude", "", "", "claude", "WARP_FOCUS_URL=из-аргумента",
                             "SECRET_KEY=x", "WARP_FOCUS_URL=warp://session/1", "", "WARP_FOCUS_URL=после-конца"])
        let env = TerminalJump.environment(fromProcArgs: data, names: ["WARP_FOCUS_URL"])
        XCTAssertEqual(env, ["WARP_FOCUS_URL": "warp://session/1"])
        XCTAssertEqual(TerminalJump.environment(fromProcArgs: [], names: ["A"]), [:])
        XCTAssertEqual(TerminalJump.environment(fromProcArgs: [9, 0, 0, 0, 65], names: ["A"]), [:])
    }

    func testAttachScriptQuotesFolderAndRejectsOddIds() throws {
        let s = try XCTUnwrap(TerminalJump.attachScript(bgId: "ab12cd34", cwd: "/tmp/it's here", claudePath: "/opt/claude"))
        XCTAssertTrue(s.contains(#"cd '/tmp/it'\''s here'"#))
        XCTAssertTrue(s.hasSuffix("exec '/opt/claude' attach ab12cd34\n"))
        XCTAssertNil(TerminalJump.attachScript(bgId: "a; rm -rf ~", cwd: "", claudePath: "/opt/claude"))
    }

    func testTabScriptOnlyForKnownTerminals() {
        XCTAssertNotNil(TerminalJump.tabScript(bundleId: "com.apple.Terminal", tty: "/dev/ttys010"))
        XCTAssertNotNil(TerminalJump.tabScript(bundleId: "com.googlecode.iterm2", tty: "/dev/ttys001"))
        XCTAssertNil(TerminalJump.tabScript(bundleId: "dev.warp.Warp-Stable", tty: "/dev/ttys001"))
        XCTAssertNil(TerminalJump.tabScript(bundleId: "com.apple.Terminal", tty: "/dev/ttys1\" & quit"))
    }

    func testQuestionAtTheEnd() {
        XCTAssertTrue(TextTools.endsWithQuestion("Сделал три варианта.\n\nКакой берём?"))
        XCTAssertTrue(TextTools.endsWithQuestion("Какой берём: **светлый или тёмный?**\n\nФайлы в папке out."))
        XCTAssertFalse(TextTools.endsWithQuestion("Почему так вышло? Поменялся формат.\n\nИсправил.\nТесты прошли."))
        XCTAssertFalse(TextTools.endsWithQuestion("```\nready?\n```\nГотово."))
        XCTAssertFalse(TextTools.endsWithQuestion(""))
    }
}
