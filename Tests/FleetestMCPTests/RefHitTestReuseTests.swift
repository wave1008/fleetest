// 撃つ直前の素性+枠の問い(clippedRefTouchRefusal / coverHitPointTouch)と別の層の断り(otherLayerRefTouchRefusal)は、
// 同じ呼び出しの verifiedRef が同じ要素を ref で聞いた答えを使い回す(`MCPServer.refHitTestDetail`。Apple マップで同じ問いが続けて2回)

import XCTest
import FTCore
@testable import fleetest_mcp

final class RefHitTestReuseTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func e(_ ref: Int, _ type: String, _ id: String?, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable)
    }

    /// 別の層の行(queue_row_03)が対象(row_main_07)の中心を覆う形 = coverHitPointTouch が聞く
    private func sheetTree(targetID: String? = "row_main_07") -> [ElementInfo] {
        [e(1, "other", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
         e(2, "button", targetID, FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2),
         e(3, "other", "list_queue", FTRect(x: 0, y: 300, width: 402, height: 574), depth: 1, scrollable: true),
         e(4, "button", "queue_row_03", FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2)]
    }

    /// verifiedRef が残す控えを、同じ呼び出しの番号で直に置く
    private func primed(_ tree: [ElementInfo], target: Int, refAnswer: HitTestAnswer, refPoint: (Double, Double)?,
                        callID: Int = MCPServer.currentCallID, stashTarget: ElementInfo? = nil)
        async -> (MCPServer, FakeDriver, SnapshotResponse, ElementInfo) {
        let driver = FakeDriver()
        driver.hitTestAnswer = refAnswer
        driver.hitTestRefPoint = refPoint.map { (x: $0.0, y: $0.1) }
        driver.hitTestQueryAnswer = .hittable(true)
        driver.hitTestQueryPoint = (x: 200, y: 455)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0)
        let element = tree.first { $0.ref == target }!
        let memo = HitTestMemo(driver: driver)
        _ = await memo.answer(nativeRef: target)
        let key = MCPServer.sessionKey(["platform": "ios"])
        server.sessions[key, default: DeviceSession()].refHitTests = (callID, stashTarget ?? element, memo)
        return (server, driver, snapshot, element)
    }

    func testTheRefAnswerOfTheSameCallIsReused() async {
        let (server, driver, snapshot, element) = await primed(sheetTree(), target: 2, refAnswer: .hittable(true),
                                                               refPoint: (200, 450))
        let hit = await server.coverHitPointTouch(element, in: snapshot, driver: driver, args: ["platform": "ios"])
        XCTAssertEqual(driver.hitTestQueries.count, 0, "同じ呼び出しで聞いた答えがあるのに聞き直した")
        XCTAssertEqual(hit?.y, 450, "ref の問いの押す点を使う")
    }

    /// 名前の無い要素は ref の問いだけが型と枠で引く = 経路が違うので使い回さない
    func testAnUnnamedTargetIsAskedAgain() async {
        let (server, driver, snapshot, element) = await primed(sheetTree(targetID: nil), target: 2, refAnswer: .hittable(true),
                                                               refPoint: (200, 450))
        _ = await server.coverHitPointTouch(element, in: snapshot, driver: driver, args: ["platform": "ios"])
        XCTAssertEqual(driver.hitTestQueries.count, 1)
    }

    func testAnotherCallOrAnotherFrameIsAskedAgain() async {
        let (server, driver, snapshot, element) = await primed(sheetTree(), target: 2, refAnswer: .hittable(true),
                                                               refPoint: (200, 450), callID: MCPServer.currentCallID + 1)
        _ = await server.coverHitPointTouch(element, in: snapshot, driver: driver, args: ["platform": "ios"])
        XCTAssertEqual(driver.hitTestQueries.count, 1, "前の呼び出しの答えを使った")
        var moved = sheetTree()[1]
        moved.frame = FTRect(x: 0, y: 410, width: 402, height: 60)
        let (s2, d2, snap2, el2) = await primed(sheetTree(), target: 2, refAnswer: .hittable(true),
                                                refPoint: (200, 450), stashTarget: moved)
        _ = await s2.coverHitPointTouch(el2, in: snap2, driver: d2, args: ["platform": "ios"])
        XCTAssertEqual(d2.hitTestQueries.count, 1, "枠の違う木の答えを使った")
    }

    /// 引き当て不能・答えられないは使い回さない(使い回す前と同じく聞き直す)
    func testOnlyAHittableAnswerIsReused() async {
        for answer in [HitTestAnswer.unresolvable, .unavailable] {
            let (server, driver, snapshot, element) = await primed(sheetTree(), target: 2, refAnswer: answer, refPoint: nil)
            _ = await server.coverHitPointTouch(element, in: snapshot, driver: driver, args: ["platform": "ios"])
            XCTAssertEqual(driver.hitTestQueries.count, 1, "\(answer)")
        }
    }

    /// 別の層の断りも ref の答えを使い回す(押せないと聞いていれば聞き直さずに断る)
    func testOtherLayerRefusalReusesTheRefAnswer() async {
        let (server, driver, snapshot, element) = await primed(sheetTree(), target: 2, refAnswer: .hittable(false), refPoint: nil)
        let before = driver.calls.filter { $0 == "hitTest(2)" }.count
        let message = await server.otherLayerRefTouchRefusal(element, in: snapshot, ref: 2, operation: "tap",
                                                             driver: driver, args: ["platform": "ios"])
        XCTAssertNotNil(message)
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(2)" }.count, before, "\(driver.calls)")
    }

    /// **配線**: ft_tap の1回で、撃つ前の確かめ(クロムの下の確認)が ref で聞いた答えを、覆いの押す点の問いが使い回す
    /// (画面の上の縁に接する対象 = クロムの下の確認が開く形に、別の層の行が中心を覆う形を重ねる)
    func testOneTapAsksTheBridgeOnce() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let tree = [e(1, "other", "list_queue", FTRect(x: 0, y: 300, width: 402, height: 574), depth: 1, scrollable: true),
                    e(2, "button", "queue_row_03", FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2),
                    e(3, "other", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    e(4, "button", "row_main_07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2)]
        driver.snapshotResponse = SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: tree,
                                                   truncatedCount: 0)
        driver.systemUICoveringResponse = SystemUICoveringResponse(covering: false)
        driver.hitTestAnswer = .hittable(true)
        driver.hitTestRefPoint = (x: 200, y: 450)
        driver.hitTestQueryAnswer = .hittable(true)
        driver.hitTestQueryPoint = (x: 200, y: 451)
        XCTAssertTrue(TapTargetGeometry.suspectedHiddenUnderChrome(tree[3], in: tree, screen: screen),
                      "前提: クロムの下の確認が開く形であること")
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let before = driver.calls.filter { $0 == "hitTest(4)" }.count
        _ = try await server.call(tool: "ft_tap", args: ["ref": 4])
        XCTAssertEqual(driver.calls.filter { $0 == "hitTest(4)" }.count - before, 1, "\(driver.calls)")
        XCTAssertEqual(driver.hitTestQueries.count, 0, "同じ呼び出しで聞いた答えがあるのに素性+枠で聞き直した")
        XCTAssertTrue(driver.calls.contains("tap(x:200.0,y:450.0)"), "ref の問いの押す点で押す: \(driver.calls)")
    }
}
