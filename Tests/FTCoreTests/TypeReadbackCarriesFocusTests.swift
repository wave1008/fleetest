// /clear の直後にキーボードがまだ出ていない木を読んでも、同じ欄を押し直さずに打つこと(押し直すと iOS の編集メニューが出て残る)
import XCTest
@testable import FTCore

final class TypeReadbackCarriesFocusTests: XCTestCase {
    private func field(_ id: String?, type: String = "textView", y: Double = 300) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 358, height: 57), depth: 3)
    }

    func testAClearedFieldKeepsItsFocusBeforeTheKeyboardShows() {
        func carries(_ focused: ElementInfo, _ keyboard: Bool, _ cleared: ElementInfo?) -> Bool {
            TypeReadback.carriesFocusToTheNextType(focused: focused, keyboardOnScreen: keyboard, cleared: cleared)
        }
        XCTAssertTrue(carries(field("a"), true, nil))
        XCTAssertTrue(carries(field("a", y: 260), false, field("a")), "キーボードを避けて動いた同じ欄")
        XCTAssertTrue(carries(field(nil), false, field(nil)))
        XCTAssertFalse(carries(field("a"), false, nil), "/clear の後でない")
        XCTAssertFalse(carries(field("b"), false, field("a")), "焦点が別の欄へ移った")
        XCTAssertFalse(carries(field("a", type: "secureTextField"), false, field("a")))
        XCTAssertFalse(carries(field(nil, y: 400), false, field(nil)))
    }
}
