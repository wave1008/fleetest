import XCTest
@testable import FTCore

/// 送りの探索の後に XCUITest の木で見つけた要素の押す点が、属するスクロール容器に届かないなら押さない(`ScrollContainerTouch`)。
/// 材料は横向きの E2E-iOS のコントロール画面(一覧 0,52.3 874x267.7・スイッチの中心 y=52)
final class ScrollContainerTouchTests: XCTestCase {
    private static let list = ElementInfo(ref: 1, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                          frame: FTRect(x: 0, y: 52.3, width: 874, height: 267.7), depth: 1, scrollable: true)
    private static func toggle(y: Double) -> ElementInfo {
        ElementInfo(ref: 2, type: "switch", identifier: "sw_notify", label: nil, value: "0", placeholder: nil, enabled: true,
                    frame: FTRect(x: 118, y: y, width: 61, height: 28), depth: 2)
    }

    private static let page = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                                               elements: [list], truncatedCount: 0)

    /// `lands`: 一覧の中央・押す点で、一覧にタッチが届くか(nil = 答えない)
    private func miss(y: Double, scrollable: Bool? = true, centre: Bool? = nil, atPoint: Bool? = nil) async -> ScrollContainerTouch.Miss? {
        var list = Self.list
        list.scrollable = scrollable
        let target = Self.toggle(y: y)
        return await ScrollContainerTouch.miss(target, point: (target.frame.centerX, target.frame.centerY), in: [list, target], page: Self.page) { _, askedY, refs in
            (askedY == Self.list.frame.centerY ? centre : atPoint).map {
                TouchLandsResponse(receiver: $0 ? "HostingScrollView" : "UINavigationBar", lands: $0 ? refs : [], unresolved: [])
            }
        }
    }

    func testAPointJustAboveTheListIsOutside() async {
        let result = await miss(y: 38)
        XCTAssertEqual(result, .outside(container: Self.list.frame))
    }

    func testAPointInsideTheListIsPressed() async {
        let silent = await miss(y: 60), lands = await miss(y: 60, centre: true, atPoint: true)
        XCTAssertNil(silent, "アプリが答えないなら従来どおり押す")
        XCTAssertNil(lands)
    }

    func testAPointInsideTheListTakenByAnotherViewIsReported() async {
        let taken = await miss(y: 60, centre: true, atPoint: false)
        XCTAssertEqual(taken, .takenByAnother(container: Self.list.frame, receiver: "UINavigationBar"))
        let unusable = await miss(y: 60, centre: false, atPoint: false)
        XCTAssertNil(unusable, "中央でも自分が受けない容器の答えからは言えない")
    }

    func testAContainerThatIsNotDeclaredScrollableSaysNothing() async {
        let result = await miss(y: 38, scrollable: nil)
        XCTAssertNil(result)
    }

    private func tapAfterSearch(y: Double) async -> (StepOutcome, FakeAppDriver) {
        let log = CallLog()
        let row = ElementInfo(ref: 3, type: "staticText", identifier: "txt_sw_notify", label: "notify=off", value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 78, y: 200, width: 74, height: 20), depth: 2)
        let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[Self.list, row]])
        let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [[Self.list, Self.toggle(y: y), row]])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = .hittable(true)
        xcuitest.acceptsCoordinatePress = true
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.app"
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "sw_notify"), direction: "up", maxSwipes: 1, occlusionGuard: false)
        return (await executor.execute(step), xcuitest)
    }

    func testTheTapAfterTheSearchRefusesThePointOutsideTheList() async {
        let (refused, untouched) = await tapAfterSearch(y: 38)
        guard case .failed(let message) = refused.status else { return XCTFail("\(refused.status)") }
        XCTAssertTrue(untouched.coordinateTaps.isEmpty)
        XCTAssertTrue(message.description.contains("is outside its scroll container (0,52 874x268)"), message.description)
        XCTAssertTrue(message.description.contains("scroll: .up searches toward it"), message.description)
        // 陽性対照: 中心が一覧の中なら押す
        let (pressed, touched) = await tapAfterSearch(y: 60)
        guard case .passed = pressed.status else { return XCTFail("\(pressed.status)") }
        XCTAssertEqual(touched.coordinateTaps.count, 1)
    }
}
