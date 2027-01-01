import XCTest
@testable import PultCore

final class LangTests: XCTestCase {
    func testExplicitEnglishOverridesSavedRussian() {
        XCTAssertEqual(Lang.resolve(arguments: ["--summary", "--lang", "en"], saved: .ru), .en)
    }

    func testExplicitRussianOverridesSavedEnglishInAnyOrder() {
        XCTAssertEqual(Lang.resolve(arguments: ["--summary", "--lang", "ru"], saved: .en), .ru)
        XCTAssertEqual(Lang.resolve(arguments: ["--lang", "ru", "--summary"], saved: .en), .ru)
    }

    func testMissingOptionPreservesSaved() {
        for saved in [Lang.en, .ru, .auto] {
            XCTAssertEqual(Lang.resolve(arguments: ["--summary"], saved: saved), saved)
        }
    }

    func testMissingValuePreservesSaved() {
        for saved in [Lang.en, .ru, .auto] {
            XCTAssertEqual(Lang.resolve(arguments: ["--summary", "--lang"], saved: saved), saved)
            XCTAssertEqual(Lang.resolve(arguments: ["--lang", "--summary"], saved: saved), saved)
        }
    }

    func testInvalidValuePreservesSaved() {
        for value in ["de", "EN", "", "auto"] {
            for saved in [Lang.en, .ru, .auto] {
                XCTAssertEqual(Lang.resolve(arguments: ["--summary", "--lang", value], saved: saved), saved)
            }
        }
    }
}
