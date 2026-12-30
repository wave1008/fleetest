// 探索の枠つきの送りを in-app の容器が断っても、端と言う前に本物の指で1回確かめる(`StepExecutor+RefusedSearchSend`)。
// 破ると: Flutter の縮むヘッダの下の一覧(横向き)で、途中の行に居るのに「端に着いた」と言って赤になる
import XCTest
@testable import FTCore

/// 40 行の一覧。in-app は送りを全部断り(`claims` = 断りを申告するか)、指は `fingerLimit` まで動かす
private final class RefusingList {
    let frame = FTRect(x: 0, y: 100, width: 400, height: 300)
    var offset = 0.0
    var fingerLimit = 2100.0
    var claims = true

    func snapshot() -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: frame, depth: 0, scrollable: true)]
        for index in 0..<40 {
            let y = frame.y + Double(index) * 60 - offset
            guard y >= frame.y, y + 60 <= frame.y + frame.height else { continue }
            elements.append(ElementInfo(ref: 10 + index, type: "button", identifier: "row_\(index)", label: "行 \(index)", value: nil,
                                        placeholder: nil, enabled: true, frame: FTRect(x: 16, y: y, width: 368, height: 60), depth: 1))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: elements, truncatedCount: 0)
    }
}

private final class RefusingListDriver: AppDriver {
    private let list: RefusingList
    private let finger: Bool
    private(set) var paths: [FTSwipePath?] = []
    var reachedEdgeOnLastSwipe: Bool? { finger || paths.isEmpty || !list.claims ? nil : true }

    init(_ list: RefusingList, finger: Bool) { self.list = list; self.finger = finger }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .gesture, path: nil) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        paths.append(path)
        guard finger, let path else { return }
        list.offset = min(max(list.offset + path.fromY - path.toY, 0), list.fingerLimit)
    }
    func snapshot() async throws -> SnapshotResponse { list.snapshot() }
}

final class RefusedSearchSendTests: XCTestCase {
    private func search(_ list: RefusingList, target: String = "row_15", direction: String = "up", framework: AppUIFramework = .flutter)
        async throws -> (result: ScrollSearchResult, inApp: RefusingListDriver, finger: RefusingListDriver, executor: StepExecutor) {
        let inApp = RefusingListDriver(list, finger: false), finger = RefusingListDriver(list, finger: true)
        let executor = StepExecutor(driver: inApp, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: framework)
        var phase = StepExecutor.PhaseAccumulator()
        let result = try await executor.runScrollSearch(
            step: FlowStep(action: "scrollTo", locator: FlowLocator(id: target), direction: direction, maxSwipes: 12,
                           scrollFrame: FlowLocator(id: "list")), phase: &phase)
        return (result, inApp, finger, executor)
    }

    func testARefusedListIsSearchedOnByFinger() async throws {
        let (result, inApp, finger, executor) = try await search(RefusingList())
        XCTAssertTrue(result.found, "途中の行で端と言った")
        XCTAssertFalse(inApp.paths.isEmpty, "前提: 先に in-app で送る")
        XCTAssertFalse(finger.paths.isEmpty)
        XCTAssertTrue(finger.paths.allSatisfy { $0?.region != nil }, "指でも枠の中を払う")
        XCTAssertFalse(executor.pathSwipeFallbackLatched, "替えた経路を以後のステップへ残さない")
    }

    func testTheRealEndCostsOneFingerSwipe() async throws {
        let list = RefusingList()
        list.fingerLimit = 0
        let (result, _, finger, executor) = try await search(list)
        XCTAssertFalse(result.found)
        XCTAssertTrue(result.stoppedUnmoving)
        XCTAssertEqual(finger.paths.count, 1)
        XCTAssertFalse(executor.pathSwipeFallbackLatched)
    }

    /// 先頭側の端を指で引くと、引っ張って更新が走る
    func testTheTopIsNotPulledByFinger() async throws {
        let (result, inApp, finger, _) = try await search(RefusingList(), target: "missing", direction: "down")
        XCTAssertFalse(result.found)
        XCTAssertFalse(inApp.paths.isEmpty)
        XCTAssertEqual(finger.paths.count, 0)
    }

    /// 断りの申告が無い(受理したが動かない)送りは、従来どおり端と読む
    func testAnAcceptedButUnmovedSendIsNotConfirmed() async throws {
        let list = RefusingList()
        list.claims = false
        let (result, _, finger, _) = try await search(list, framework: .compose)
        XCTAssertFalse(result.found)
        XCTAssertEqual(finger.paths.count, 0)
    }

    /// 配線: in-app は断った送りを、端送りでない回も申告する
    func testTheBridgeReportsARefusalForSearchSends() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let refused = try XCTUnwrap(source.range(of: "case .refused:\n"))
        let end = try XCTUnwrap(source.range(of: "case .noMatch:", range: refused.upperBound..<source.endIndex))
        XCTAssertTrue(source[refused.upperBound..<end.lowerBound].contains("return ok(atEdge: true)"))
    }
}
