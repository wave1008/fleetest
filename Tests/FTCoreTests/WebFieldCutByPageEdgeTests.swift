// Web の欄がページの縁で切れ、中心がページの外にあるときの焦点のタップ(in-app の type / clear)。中心を叩くとページの外の
// アプリの部品に当たって焦点が立たず、挿入だけが成功を返す。ブリッジの配線は走査で守る

import XCTest
@testable import FTCore

final class WebFieldCutByPageEdgeTests: XCTestCase {

    /// 横向きの小さい画面で観測した形: 欄 (16,71 571x44) の中心 y=93 が、ページ (0,94 667x219) の 1pt 上
    private let field = CGRect(x: 16, y: 71, width: 571, height: 44)
    private let page = CGRect(x: 0, y: 94, width: 667, height: 219)
    private func centre(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    func testTouchesThePartOfTheFieldThePageShows() {
        XCTAssertEqual(FocusLanding.focusTapPoint(centre: centre(field), field: field, page: page, keyboard: nil),
                       CGPoint(x: 301.5, y: 104.5), "見えている帯 94〜115 の中央")
        let below = CGRect(x: 16, y: 295, width: 571, height: 44)
        XCTAssertEqual(FocusLanding.focusTapPoint(centre: centre(below), field: below, page: page, keyboard: nil),
                       CGPoint(x: 301.5, y: 304), "下の縁でも同じ")
    }

    func testAFieldWhoseCentreIsOnThePageKeepsItsCentre() {
        let slightlyCut = field.offsetBy(dx: 0, dy: 10)
        XCTAssertEqual(FocusLanding.focusTapPoint(centre: centre(slightlyCut), field: slightlyCut, page: page, keyboard: nil), centre(slightlyCut))
        let gone = field.offsetBy(dx: 0, dy: -60)
        XCTAssertEqual(FocusLanding.focusTapPoint(centre: centre(gone), field: gone, page: page, keyboard: nil), centre(gone),
                       "ページに見えている部分が無い(ブリッジが送らずに断る)")
    }

    func testTheVisiblePartStillAvoidsTheKeyboard() {
        let tall = CGRect(x: 16, y: 0, width: 571, height: 180)
        let keyboard = CGRect(x: 0, y: 130, width: 667, height: 245)
        XCTAssertEqual(FocusLanding.focusTapPoint(centre: centre(tall), field: tall, page: page, keyboard: keyboard),
                       CGPoint(x: 301.5, y: 112), "ページの上端 94 とキーボードの上端 130 の間の中央")
    }

    /// type と clear のどちらも、点を同じ関数で決め、ページに当たらない点へは送らない
    func testTheBridgeSendsTheFocusTouchOnlyOntoThePage() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        func body(_ start: String) throws -> Substring {
            let from = try XCTUnwrap(source.range(of: start), start)
            let rest = source[from.upperBound...]
            return rest[..<(rest.range(of: "\n    }\n")?.lowerBound ?? rest.endIndex)]
        }
        for (handler, action) in [("func handleType(", "type"), ("func handleClear(", "clear")] {
            let text = try body(handler)
            XCTAssertTrue(text.contains("self.synthTap(try self.focusTapWindow(ref: ref, at: point, fallback: window, action: \"\(action)\"), point)"), handler)
            XCTAssertEqual(text.components(separatedBy: "synthTap(").count, 2, "\(handler) の焦点のタップは1か所")
        }
        XCTAssertTrue(try body("func focusTapPointOffKeyboard(").contains("page: Self.drawnClip(of: owner)"))
        XCTAssertTrue(try body("func focusTapWindow(").contains("throw InAppError(409"))
    }
}
