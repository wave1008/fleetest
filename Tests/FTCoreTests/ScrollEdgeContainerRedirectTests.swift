// 端送り(scrollToEdge)も、既定の払いが1度も動かさなかったら、画面で唯一のその軸の scroll 容器の中で払い直してから端を確定する
// (探索の container-redirect と同じ判定 = `ContainerRedirect`)。経路の無い払い(ブリッジ既定)は一覧に当たらず、容器の中の座標つきの払いだけが動く画面を模す。
// 破ると: 横向きの低い一覧で、既定の始点が固定の領域に乗り、署名が2回不変で端と確定して注記つきの ✅ のまま末尾へ着かない

import XCTest
@testable import FTCore

private final class LowEdgeListDriver: AppDriver {
    let containers: [FTRect]
    private(set) var defaultSwipes = 0
    private(set) var pathSwipes = 0
    private var offset = 0.0
    /// 容器の中の払いが動かせる本数(その後は端)
    var movableSwipes = 2
    init(containers: [FTRect]) { self.containers = containers }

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
    func swipe(_ direction: FTSwipeDirection) async throws { defaultSwipes += 1 }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        guard let path else { defaultSwipes += 1; return }
        pathSwipes += 1
        if pathSwipes <= movableSwipes, containers.contains(where: { $0.x <= path.fromX && path.fromX <= $0.x + $0.width
            && $0.y <= path.fromY && path.fromY <= $0.y + $0.height }) {
            offset += 60
        }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = containers.enumerated().map { index, frame in
            ElementInfo(ref: 10 + index, type: "other", identifier: "list\(index)", label: nil, value: nil,
                        placeholder: nil, enabled: true, frame: frame, depth: 1,
                        scrollable: true, scrollActions: ["up", "down"])
        }
        elements.append(ElementInfo(ref: 1, type: "clickable", identifier: "anchor", label: "行", value: nil,
                                    placeholder: nil, enabled: true,
                                    frame: FTRect(x: 20, y: 800 - offset, width: 300, height: 56), depth: 2))
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2400, height: 1080),
                                elements: elements, truncatedCount: 0)
    }
}

final class ScrollEdgeContainerRedirectTests: XCTestCase {
    private let low = FTRect(x: 0, y: 680, width: 2400, height: 400)
    private func step() -> FlowStep { FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 20) }

    func testRedirectsIntoTheOnlyContainerAndSendsOnToTheEdge() async {
        let driver = LowEdgeListDriver(containers: [low])
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThan(driver.pathSwipes, 0, "容器の中で払い直していない")
        XCTAssertTrue(outcome.notes.contains(.scrollRedirectedToContainer), "\(outcome.notes)")
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains(ContainerRedirect.note(vertical: true)), note)
        XCTAssertFalse(note.contains("did not move"), note)
    }

    /// 反例: 容器が2つ(どちらを動かすか決まらない)なら当てずっぽうに払わず、従来どおり端と確定する
    func testDoesNotRedirectWhenSeveralContainers() async {
        let driver = LowEdgeListDriver(containers: [low, FTRect(x: 0, y: 0, width: 2400, height: 300)])
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        XCTAssertEqual(driver.pathSwipes, 0)
        XCTAssertFalse(outcome.notes.contains(.scrollRedirectedToContainer))
    }

    /// 反例: 払い直しも動かない(本当に端にある一覧)なら、払い直しは1回だけで端と確定する
    func testRedirectIsTriedOnceWhenTheListIsReallyAtTheEdge() async {
        let driver = LowEdgeListDriver(containers: [low])
        driver.movableSwipes = 0
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(outcome.notes.contains(.scrollRedirectedToContainer), "動いていないのに払い直しの注記を付けた")
        XCTAssertGreaterThan(driver.pathSwipes, 0)
    }

    /// 反例: 枠を指定した端送りは払い直さない
    /// 既定の払いの始点(画面の中心)が既に唯一の容器の中なら払い直さない(同じ所を払うだけ。iOS の in-app では枠つきの払いがドラッグに回る)
    func testEdgeStartInsideTheContainerIsNotRedirected() {
        let screen = FTRect(x: 0, y: 0, width: 2400, height: 1080)
        XCTAssertFalse(ContainerRedirect.edgeStartMissed(FTRect(x: 0, y: 0, width: 2400, height: 1080), screen: screen))
        XCTAssertTrue(ContainerRedirect.edgeStartMissed(low, screen: screen))
    }

    func testExplicitScrollFrameIsNotRedirected() {
        var named = step()
        named.scrollFrameRect = low
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2400, height: 1080),
                                        elements: [ElementInfo(ref: 10, type: "other", identifier: "list0", label: nil, value: nil,
                                                               placeholder: nil, enabled: true, frame: low, depth: 1,
                                                               scrollable: true, scrollActions: ["up", "down"])], truncatedCount: 0)
        XCTAssertNil(ContainerRedirect.target(in: snapshot, step: named, vertical: true, alreadyTried: false, contentEverMoved: false, finger: .up, liftedModal: false))
        XCTAssertNotNil(ContainerRedirect.target(in: snapshot, step: step(), vertical: true, alreadyTried: false, contentEverMoved: false, finger: .up, liftedModal: false))
        XCTAssertNil(ContainerRedirect.target(in: snapshot, step: step(), vertical: true, alreadyTried: true, contentEverMoved: false, finger: .up, liftedModal: false))
        XCTAssertNotNil(ContainerRedirect.target(in: snapshot, step: step(), vertical: true, alreadyTried: false, contentEverMoved: true, finger: .up, liftedModal: false),
                        "動いた後でも、始点が一覧の外で一覧がまだ送れると申告していれば払い直す")
        XCTAssertNil(ContainerRedirect.target(in: snapshot, step: step(), vertical: true, alreadyTried: false, contentEverMoved: false, finger: .up, liftedModal: true))
    }

    /// 動いた後の払い直しは、始点が容器の中・端と申告した容器・申告の無い容器では掛けない
    func testAfterMovingTheRedirectNeedsAMissedStartAndADeclaration() {
        func target(_ frame: FTRect, _ actions: [String]?, outer: Bool = false) -> ElementInfo? {
            let list = ElementInfo(ref: 10, type: "other", identifier: "list0", label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: frame, depth: 1, scrollable: true, scrollActions: actions)
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2400, height: 1080),
                                            elements: (outer ? [ElementInfo(ref: 9, type: "scrollView", identifier: nil, label: nil, value: nil,
                                                                            placeholder: nil, enabled: true,
                                                                            frame: FTRect(x: 0, y: 0, width: 2400, height: 1080), depth: 0,
                                                                            scrollable: true, scrollActions: ["forward", "down"])] : []) + [list],
                                            truncatedCount: 0)
            return ContainerRedirect.target(in: snapshot, step: step(), vertical: true, alreadyTried: false,
                                            contentEverMoved: true, finger: .down, liftedModal: false)
        }
        XCTAssertNotNil(target(low, ["backward", "up"]))
        XCTAssertNil(target(low, ["forward", "down"]), "上端と申告した一覧")
        XCTAssertNil(target(low, nil), "申告の無い一覧(iOS)")
        XCTAssertNil(target(low, ["backward"]), "軸の証拠の無い容器(頁が1つのページャ)の中を縦に払った")
        XCTAssertNil(target(low, ["backward", "up"], outer: true), "外側が動いた後に、中の別の一覧を続けて送った")
        XCTAssertNil(target(FTRect(x: 0, y: 0, width: 2400, height: 1080), ["backward", "up"]), "始点が一覧の中")
    }

    /// 端送りの払い直しは、その向きへまだ送れると申告している容器だけ(端と申告した・申告の無い容器は払わない = 上端で引っ張って更新を走らせない)
    func testRedirectNeedsADeclarationThatTheContainerCanStillMove() {
        func list(_ actions: [String]?) -> ElementInfo {
            ElementInfo(ref: 1, type: "list", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 100, width: 400, height: 700), depth: 0, scrollable: true, scrollActions: actions)
        }
        XCTAssertTrue(ContainerRedirect.declaresItCanMove(list(["backward", "up"]), finger: .down))
        XCTAssertFalse(ContainerRedirect.declaresItCanMove(list(["forward", "down"]), finger: .down), "上端と申告した一覧を払い直した")
        XCTAssertFalse(ContainerRedirect.declaresItCanMove(list(nil), finger: .down))
    }
}
