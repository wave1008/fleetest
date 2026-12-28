// 端送り(scrollToEdge)も、既定の払いが1度も動かさなかったら、画面で唯一のその軸の scroll 容器の中で払い直してから端を確定する
// (探索の container-redirect と同じ判定 = `ContainerRedirect`)。経路の無い払い(ブリッジ既定)は一覧に当たらず、容器の中の座標つきの払いだけが動く画面を模す。
// 破ると: 横向きの低い一覧で、既定の始点が固定の領域に乗り、署名が2回不変で端と確定して注記つきの ✅ のまま末尾へ着かない

import XCTest
@testable import FTCore

private final class LowEdgeListDriver: AppDriver {
    private(set) var containers: [FTRect]
    private(set) var defaultSwipes = 0
    private(set) var pathSwipes = 0
    private var offset = 0.0
    /// 容器の中の払いが動かせる本数(その後は端)
    var movableSwipes = 2
    /// 枠つきの払いを 501 で断る(in-app の noMatch)
    var refusesPaths = false
    /// 1本目で動いた後の一覧の枠(縮むヘッダ)。今の枠と違う枠の払いは 501 で断る(in-app の noMatch)
    var frameAfterFirstMove: FTRect?
    /// 1本目で動いた後は枠が合っていても断る
    var refusesAfterFirstMove = false
    /// 断る瞬間に一覧がこの並びへ変わる(読みと払いの間に枠が動いた形)
    var containersOnRefusal: [FTRect]?
    /// 容器の #id(nil の要素 = #id なし。指定が無ければ "list<番号>")
    var identifiers: [String?]?
    /// 断る瞬間に #id がこれへ変わる
    var identifiersOnRefusal: [String?]?
    /// 受けた枠つきの払いの経路
    private(set) var paths: [FTSwipePath] = []
    /// 枠つきの払いの後に「もう端」と申告する
    var claimsEdgeAfterPathSwipe = false
    /// 2つ目以降の容器を前の容器の子として並べる(false = 兄弟)
    var nestsContainers = false
    private var claim: Bool?
    var reachedEdgeOnLastSwipe: Bool? { claim }
    let declaresActions: Bool
    init(containers: [FTRect], declaresActions: Bool = true) {
        self.containers = containers
        self.declaresActions = declaresActions
    }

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
        claim = nil
        guard let path else { defaultSwipes += 1; return }
        if refusesPaths || (refusesAfterFirstMove && pathSwipes > 0)
            || (frameAfterFirstMove != nil && path.region != containers[0]) {
            if let next = containersOnRefusal { containers = next; containersOnRefusal = nil }
            if let next = identifiersOnRefusal { identifiers = next; identifiersOnRefusal = nil }
            throw DriverError.badResponse(status: 501, body: "no scrollable element")
        }
        pathSwipes += 1
        paths.append(path)
        if pathSwipes <= movableSwipes, containers.contains(where: { $0.x <= path.fromX && path.fromX <= $0.x + $0.width
            && $0.y <= path.fromY && path.fromY <= $0.y + $0.height }) {
            offset += 60
            if claimsEdgeAfterPathSwipe { claim = true }
            if pathSwipes == 1, let next = frameAfterFirstMove { containers = [next] }
        }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = containers.enumerated().map { index, frame in
            ElementInfo(ref: 10 + index, type: "other", identifier: identifiers.map { $0[index] } ?? "list\(index)", label: nil, value: nil,
                        placeholder: nil, enabled: true, frame: frame, depth: nestsContainers ? 1 + index : 1,
                        scrollable: true, scrollActions: declaresActions ? ["up", "down"] : nil)
        }
        elements.append(ElementInfo(ref: 1, type: "clickable", identifier: "anchor", label: "行", value: nil,
                                    placeholder: nil, enabled: true,
                                    frame: FTRect(x: 20, y: 800 - offset, width: 300, height: 56), depth: 2))
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2400, height: 1080),
                                elements: elements, truncatedCount: 0)
    }
}

// 枠つきの端送りを in-app が「受け付けない」で端と返した回は、末尾側だけ本物の指で確かめる。
// 破ると: Flutter の折りたたみヘッダの内側の一覧へ `scrollToBottom(scrollFrame:)` が途中で動かないまま ✅
private final class ListState { var offset = 0.0; var room: Double; init(room: Double) { self.room = room } }

private final class SharedListDriver: AppDriver {
    let list: ListState
    /// true = in-app(枠つきの送りを受け付けず「もう端」と返す)/ false = 本物の指(1本 60pt)
    let refuses: Bool
    private(set) var framed = 0
    private var claim: Bool?
    var reachedEdgeOnLastSwipe: Bool? { claim }
    init(_ list: ListState, refuses: Bool) { self.list = list; self.refuses = refuses }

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
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        guard path != nil else { return }
        framed += 1
        if refuses { claim = intent == .edge; return }
        list.offset = min(list.room, max(0, list.offset + (direction == .up ? 60 : -60)))
    }
    func snapshot() async throws -> SnapshotResponse {
        let frame = FTRect(x: 60, y: 236, width: 750, height: 166)
        let rows = (0..<12).map { n in
            ElementInfo(ref: 10 + n, type: "button", identifier: "post_\(n)", label: "投稿 \(n)", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 60, y: 236 + Double(n) * 56 - list.offset, width: 750, height: 56), depth: 2)
        }
        let list = ElementInfo(ref: 1, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: frame, depth: 1, scrollable: true)
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                                elements: [list] + rows, truncatedCount: 0)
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

    /// Android も払い直した後に一覧の枠が変わる(縮むヘッダ)。以降の払いは今の枠へ送る
    func testAndroidRedirectFollowsTheListFrameAfterItMoves() async {
        let driver = LowEdgeListDriver(containers: [low])
        let moved = FTRect(x: 0, y: 780, width: 2400, height: 300)
        driver.frameAfterFirstMove = moved
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.paths.last?.region, moved)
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

    /// 横向きの iOS: 見出しの帯が伸びて一覧の上端が既定の始点(高さの 0.25)より下がったら、動いた後でも一覧の中で払い直す
    func testAfterMovingOnIOSTheRedirectNeedsTheSearchStartOutsideTheList() {
        func target(top: Double, isAndroid: Bool = false) -> ElementInfo? {
            let list = ElementInfo(ref: 10, type: "collectionView", identifier: "grid", label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: top, width: 678, height: 466 - top), depth: 1, scrollable: true)
            let cells = (0..<9).map { n in
                ElementInfo(ref: 20 + n, type: "button", identifier: "cell_\(n)", label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 16 + Double(n % 3) * 220, y: top + Double(n / 3) * 100, width: 182, height: 96), depth: 2)
            }
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 678, height: 466),
                                            elements: [list] + cells, truncatedCount: 0)
            return ContainerRedirect.target(in: snapshot, step: step(), vertical: true, alreadyTried: false,
                                            contentEverMoved: true, finger: .down, liftedModal: false, isAndroid: isAndroid)
        }
        XCTAssertNotNil(target(top: 124.7))
        XCTAssertNil(target(top: 70), "始点が一覧の中")
        XCTAssertNil(target(top: 124.7, isAndroid: true), "申告を読める OS は申告で決める")
    }

    /// 払い直しの始点が浮いたボタンに乗るときだけ、広い方の脇へ平行にずらす(iPhone Duo の実測の枠)
    func testTheRedirectStartIsMovedOffAFloatingButton() {
        func el(_ ref: Int, _ type: String, _ frame: FTRect, depth: Int, scrollable: Bool = false) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: frame, depth: depth, scrollable: scrollable)
        }
        let list = el(1, "scrollView", FTRect(x: 0, y: 100, width: 466, height: 500), depth: 1, scrollable: true)
        let row = el(2, "button", FTRect(x: 0, y: 440, width: 466, height: 80), depth: 2)
        let path = FTSwipePath(fromX: 233, fromY: 475, toX: 233, toY: 225, region: list.frame)
        func moved(_ extra: [ElementInfo]) -> FTSwipePath {
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 466, height: 678),
                                            elements: [list, row] + extra, truncatedCount: 0)
            return ContainerRedirect.clearingFloatingPressable(path, container: list, in: snapshot, vertical: true, reach: 16)
        }
        XCTAssertEqual(moved([]), path, "一覧の行は避けない")
        XCTAssertEqual(moved([el(3, "button", FTRect(x: 226, y: 458, width: 56, height: 56), depth: 1)]),
                       FTSwipePath(fromX: 113, fromY: 475, toX: 113, toY: 225, region: list.frame))
        XCTAssertEqual(moved([el(3, "button", FTRect(x: 226, y: 458, width: 56, height: 56), depth: 2)]).fromX, 113,
                       "CMP の iOS: ボタンも行も同じ容器の子に平らに並ぶ")
        XCTAssertEqual(moved([el(3, "button", FTRect(x: 0, y: 458, width: 466, height: 56), depth: 1)]), path, "脇に余地が無い")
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

    /// inapp-boost の自前描画: 枠なしの払いが受理だけされて動かない一覧(iPad の CMP のページャの中)は、始点が一覧の中・
    /// scrollActions の申告なしでも枠つきで払い直す
    private func inAppExecutor(_ driver: AppDriver, framework: AppUIFramework?, omitsSystemUI: Bool = true,
                               gestures: Set<String> = []) -> StepExecutor {
        StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: omitsSystemUI, typeDriverGestures: gestures,
                     isAndroid: false, tunables: RunTunables(), uiFramework: framework)
    }
    private let whole = FTRect(x: 0, y: 100, width: 2400, height: 900)

    func testInAppSelfRenderedRedirectsEvenWhenTheStartIsInsideTheList() async {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let outcome = await inAppExecutor(driver, framework: .compose).execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThan(driver.pathSwipes, driver.movableSwipes, "端まで払い直していない")
        XCTAssertTrue(outcome.notes.contains(.scrollRedirectedToContainer), "\(outcome.notes)")
    }

    /// 反例: 枠つきの払いが本物の指になる構成(ネイティブ描画・xcuitest モード・swipe を XCUITest へ回す設定)では払わない
    /// (上端で引っ張って更新が走る)
    func testRealFingerConfigurationsAreNotRedirectedFromInsideTheList() async {
        let cases: [(String, (AppDriver) -> StepExecutor)] = [
            ("SwiftUI", { self.inAppExecutor($0, framework: .swiftUI) }),
            ("判定不明", { self.inAppExecutor($0, framework: nil) }),
            ("xcuitest モード", { self.inAppExecutor($0, framework: .compose, omitsSystemUI: false) }),
            ("swipe を XCUITest へ", { self.inAppExecutor($0, framework: .compose, gestures: ["swipe"]) }),
        ]
        for (name, make) in cases {
            let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
            _ = await make(driver).execute(step())
            XCTAssertEqual(driver.pathSwipes, 0, name)
        }
    }

    /// 反例: 既に端に居る外側の一覧への端送りで、中の別の枠の一覧を動かさない
    func testNestedListInAnotherFrameIsNotMoved() async {
        let driver = LowEdgeListDriver(containers: [whole, FTRect(x: 100, y: 300, width: 800, height: 300)], declaresActions: false)
        driver.nestsContainers = true
        _ = await inAppExecutor(driver, framework: .compose).execute(step())
        XCTAssertEqual(driver.pathSwipes, 0)
    }

    /// 反例: in-app が枠を断ったら(501)、本物の指(XCUITest)へ回さない = 上端で引っ張って更新を走らせない
    func testRedirectRefusedByTheInAppBridgeIsNotHandedToXCUITest() async {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        driver.refusesPaths = true
        let finger = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        let outcome = await executor.execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(finger.pathSwipes + finger.defaultSwipes, 0)
        XCTAssertFalse(outcome.notes.contains(.scrollRedirectedToContainer), "\(outcome.notes)")
    }

    /// 前のステップの枠つきの払いが 501 で XCUITest へ回っていても(ラッチ)、払い直しは in-app へ直接送る。
    /// 破ると: iPad で、直前の `tap(scroll:)` が古い枠で 501 になった後の scrollToTop が1pt も動かさずに ✅
    func testRedirectGoesToTheInAppBridgeEvenAfterAnEarlierFramedSwipeFellBack() async {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let finger = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        executor.pathSwipeFallbackLatched = true
        let outcome = await executor.execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThan(driver.pathSwipes, 0)
        XCTAssertEqual(finger.pathSwipes, 0)
        XCTAssertTrue(outcome.notes.contains(.scrollRedirectedToContainer), "\(outcome.notes)")
    }

    /// 払い直しで縮むヘッダが動いて一覧の枠が変わっても、今の枠で送り続ける(古い枠のままだと in-app が 501 で断り、途中を端と言う)
    func testRedirectFollowsTheListWhenItsFrameChanges() async {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        driver.movableSwipes = 4
        driver.frameAfterFirstMove = FTRect(x: 0, y: 200, width: 2400, height: 880)
        let outcome = await inAppExecutor(driver, framework: .compose).execute(step())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThan(driver.pathSwipes, 4, "枠が変わった後に送るのをやめた")
    }

    /// 動いた後に in-app が断ったら端と言わず、XCUITest へ回して送り続ける
    func testRefusalAfterMovingIsNotTakenAsTheEdge() async {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        driver.refusesAfterFirstMove = true
        let finger = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        _ = await executor.execute(step())
        XCTAssertEqual(driver.pathSwipes, 1)
        XCTAssertGreaterThan(finger.pathSwipes, 0)
    }

    /// ドライバが「もう端」と申告しても確認の読みで中身が変わっていたら、動いたと数える(次の断りを「まだ動いていない = 端」と読まない)
    func testMoveSeenOnlyByTheConfirmingReadCountsAsMoved() async {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        driver.refusesAfterFirstMove = true
        driver.claimsEdgeAfterPathSwipe = true
        let finger = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        let outcome = await executor.execute(step())
        XCTAssertEqual(driver.pathSwipes, 1)
        XCTAssertGreaterThan(finger.pathSwipes, 0, "一覧の途中を端と確定した")
        XCTAssertTrue(outcome.notes.contains(.scrollRedirectedToContainer), "\(outcome.notes)")
    }

    /// 払い直しが動いた後に in-app が断り、指へ回る形。断る瞬間に容器が `after` へ変わる
    private func refusedAfterMoving(after: [FTRect]?, identifiers: [String?]? = nil, identifiersAfter: [String?]? = nil)
        async -> (outcome: StepOutcome, finger: LowEdgeListDriver) {
        let driver = LowEdgeListDriver(containers: [whole], declaresActions: false)
        driver.refusesAfterFirstMove = true
        driver.containersOnRefusal = after
        driver.identifiers = identifiers
        driver.identifiersOnRefusal = identifiersAfter
        let finger = LowEdgeListDriver(containers: [whole], declaresActions: false)
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, typeDriver: finger, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        let outcome = await executor.execute(step())
        return (outcome, finger)
    }

    private func assertStarts(_ finger: LowEdgeListDriver, inside frame: FTRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(finger.paths.isEmpty, "指で払っていない", file: file, line: line)
        for path in finger.paths {
            XCTAssertEqual(path.region, frame, file: file, line: line)
            XCTAssertTrue(path.fromY >= frame.y && path.fromY <= frame.y + frame.height, "始点 y=\(path.fromY) が一覧の外",
                          file: file, line: line)
        }
    }

    private func assertEdge(_ outcome: StepOutcome, confirmed: Bool, file: StaticString = #filePath, line: UInt = #line) {
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)", file: file, line: line) }
        let note = outcome.driverFallback ?? ""
        XCTAssertEqual(!note.contains("is not confirmed"), confirmed, note, file: file, line: line)
    }

    private let shrunk = FTRect(x: 0, y: 100, width: 2400, height: 300)

    func testFingerSwipesAfterARefusalFollowTheNewFrame() async {
        let (outcome, finger) = await refusedAfterMoving(after: [shrunk])
        assertStarts(finger, inside: shrunk)
        assertEdge(outcome, confirmed: true)
    }

    /// 別の領域が見えて唯一でなくなっても、同じ #id の一覧を追う
    func testFingerSwipesFollowTheSameIdentifierWhenAnotherAreaAppears() async {
        let (outcome, finger) = await refusedAfterMoving(after: [shrunk, FTRect(x: 0, y: 500, width: 2400, height: 500)])
        assertStarts(finger, inside: shrunk)
        assertEdge(outcome, confirmed: true)
    }

    /// #id の無い一覧は、幅が同じで片方の縁が動いていないものが1つなら追う
    func testFingerSwipesFollowAnUnnamedListThatKeptOneEdge() async {
        let (outcome, finger) = await refusedAfterMoving(after: [shrunk, FTRect(x: 100, y: 500, width: 800, height: 500)],
                                                         identifiers: [nil, nil])
        assertStarts(finger, inside: shrunk)
        assertEdge(outcome, confirmed: true)
    }

    /// 反例: 別の #id の一覧だけが残っても乗り換えず、端と断定しない
    func testAnotherListIsNotTakenOverAndTheEdgeIsNotClaimed() async {
        let (outcome, finger) = await refusedAfterMoving(after: [shrunk], identifiersAfter: ["other"])
        assertStarts(finger, inside: whole)
        assertEdge(outcome, confirmed: false)
    }

    /// 反例: #id の無い一覧で対応が一意でない(同じ幅・片方の縁が同じものが2つ)なら乗り換えない
    func testAmbiguousUnnamedListsKeepTheOldFrameAndTheEdgeIsNotClaimed() async {
        let lower = FTRect(x: 0, y: 500, width: 2400, height: 500)
        let (outcome, finger) = await refusedAfterMoving(after: [shrunk, lower], identifiers: [nil, nil])
        assertStarts(finger, inside: whole)
        assertEdge(outcome, confirmed: false)
    }

    /// 枠が変わらなければ従来どおり端を確定する
    func testUnchangedFrameAfterARefusalStillClaimsTheEdge() async {
        let (outcome, finger) = await refusedAfterMoving(after: nil)
        assertStarts(finger, inside: whole)
        assertEdge(outcome, confirmed: true)
    }

    // MARK: in-app が受け付けない枠つきの端送り

    private func runRefusedInApp(_ finger: String, start: Double = 0, room: Double = 180, framework: AppUIFramework? = .flutter)
        async -> (list: ListState, inApp: SharedListDriver, touch: SharedListDriver, executor: StepExecutor, outcome: StepOutcome) {
        let list = ListState(room: room)
        list.offset = start
        let inApp = SharedListDriver(list, refuses: true), touch = SharedListDriver(list, refuses: false)
        let executor = StepExecutor(driver: inApp, primaryCaptureOmitsSystemUI: true, typeDriver: touch, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: framework)
        var step = FlowStep(action: "scrollToEdge", direction: finger, maxSwipes: 20)
        step.scrollFrame = FlowLocator(id: "list")
        let outcome = await executor.execute(step)
        return (list, inApp, touch, executor, outcome)
    }

    func testARefusalTowardsTheEndIsCheckedWithAFingerAndTheListReachesItsEnd() async {
        let r = await runRefusedInApp("up")
        guard case .passed = r.outcome.status else { return XCTFail("\(r.outcome.status)") }
        XCTAssertEqual(r.list.offset, 180, "一覧の途中を端と確定した")
        XCTAssertEqual(r.inApp.framed, 1, "受け付けない送りを繰り返した")
        XCTAssertFalse(r.executor.pathSwipeFallbackLatched, "この端送りの外の枠つきの払いまで XCUITest へ回る")
    }

    /// 反例: 本当に端に居るなら、動かない指の送り(猶予の後の1本を含めて2本)で終わる
    func testARealEndCostsOneFingerSwipe() async {
        let r = await runRefusedInApp("up", start: 180)
        guard case .passed = r.outcome.status else { return XCTFail("\(r.outcome.status)") }
        XCTAssertLessThanOrEqual(r.touch.framed, 2)
        XCTAssertGreaterThan(r.touch.framed, 0)
    }

    /// 反例: 先頭側は指で確かめない(引っ張って更新が走る)
    func testTheTopIsNotCheckedWithAFinger() async {
        let r = await runRefusedInApp("down")
        guard case .passed = r.outcome.status else { return XCTFail("\(r.outcome.status)") }
        XCTAssertEqual(r.touch.framed, 0)
    }

    /// 反例: ネイティブ描画の「もう端」は contentOffset の余地 = 事実なので、確かめない
    func testANativeListIsNotChecked() async {
        let r = await runRefusedInApp("up", start: 180, framework: .swiftUI)
        XCTAssertEqual(r.touch.framed, 0)
    }
}
