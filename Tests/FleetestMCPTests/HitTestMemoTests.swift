// HitTestMemo: 1回の照合の中で同じ ref のヒットテストを2度聞かない(1回 170〜330ms。Simulator の設定の検索欄で
// クロムの下の確認と画面の確認が同じ要素を続けて聞いていた)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class HitTestMemoTests: XCTestCase {

    func testTheSameRefIsAskedOnlyOnce() async {
        let driver = FakeDriver()
        driver.hitTestAnswersByRef = [5: .hittable(false), 6: .unresolvable]
        let memo = HitTestMemo(driver: driver)
        let first = await memo.answer(nativeRef: 5)
        let second = await memo.answer(nativeRef: 5)
        XCTAssertEqual(first, .hittable(false))
        XCTAssertEqual(second, .hittable(false))
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(5)" }.count, 1, "\(driver.calls)")
        // 別の ref は別に聞く
        let other = await memo.answer(nativeRef: 6)
        XCTAssertEqual(other, .unresolvable)
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(6)" }.count, 1, "\(driver.calls)")
    }

    /// 照合ごとに新しく作る = 前の照合の答えは持ち越さない(画面が変わった後に古い答えを返さない)
    func testANewMemoAsksAgain() async {
        let driver = FakeDriver()
        driver.hitTestAnswer = .hittable(true)
        _ = await HitTestMemo(driver: driver).answer(nativeRef: 3)
        _ = await HitTestMemo(driver: driver).answer(nativeRef: 3)
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(3)" }.count, 2, "\(driver.calls)")
    }

    /// 失敗は覚えない(一時的な時間切れの後に続く確認が聞き直せる)
    func testAFailureIsAskedAgain() async {
        let driver = FakeDriver()
        driver.failing = ["hitTest"]
        let memo = HitTestMemo(driver: driver)
        let first = await memo.answer(nativeRef: 4)
        let second = await memo.answer(nativeRef: 4)
        XCTAssertNil(first)
        XCTAssertNil(second)
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(4)" }.count, 2, "\(driver.calls)")
    }

    /// **配線**: ft_tap の撃つ前の照合で、クロムの下の確認と画面の確認が同じ要素を聞いても1回で済む
    /// (画面の上の縁に接するボタンの中心がスクロール容器の上 = クロムの下の確認が開く形)
    func testOneTapAsksTheTargetOnlyOnce() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let scroller = ElementInfo(ref: 1, type: "ScrollView", identifier: "list", label: nil, value: nil,
                                   placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 390, height: 844), depth: 1, scrollable: true)
        let bar = ElementInfo(ref: 2, type: "Button", identifier: "btn_top", label: "Top", value: nil,
                              placeholder: nil, enabled: true,
                              frame: FTRect(x: 10, y: 0, width: 100, height: 40), depth: 1)
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.example.app",
                                                   screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                                   elements: [scroller, bar], truncatedCount: 0)
        driver.systemUICoveringResponse = SystemUICoveringResponse(covering: false)
        driver.hitTestAnswer = .hittable(true)
        XCTAssertTrue(TapTargetGeometry.suspectedHiddenUnderChrome(bar, in: [scroller, bar],
                                                                   screen: FTRect(x: 0, y: 0, width: 390, height: 844)),
                      "前提: クロムの下の確認が開く形であること")
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let before = driver.calls.filter { $0 == "hitTest(2)" }.count
        _ = try await server.call(tool: "ft_tap", args: ["ref": 2])
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(2)" }.count - before, 1, "\(driver.calls)")
    }
}
