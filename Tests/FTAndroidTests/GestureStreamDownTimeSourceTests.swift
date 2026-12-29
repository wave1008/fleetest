// 指を全部離した後に置く指は別のタッチ列。downTime が最初の指のままだと GestureDetector が長押しと読む
// (ブリッジの Java は単体で動かせないのでソース走査)

import Foundation
import XCTest

final class GestureStreamDownTimeSourceTests: XCTestCase {
    func testTheFirstFingerOfAStreamTakesANewDownTime() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AndroidRunner/src/com/example/ftbridge/InputInjector.java")
        let java = try String(contentsOf: url, encoding: .utf8)
        let branch = try XCTUnwrap(java.range(of: "if (ids.length == 1) {\n                        // 指が0本から置く DOWN"))
        let body = String(java[branch.upperBound...].prefix(500))
        let renew = try XCTUnwrap(body.range(of: "downTime = eventTime;"))
        let fire = try XCTUnwrap(body.range(of: "MotionEvent.ACTION_DOWN, ids"))
        XCTAssertLessThan(renew.lowerBound, fire.lowerBound)
    }
}
