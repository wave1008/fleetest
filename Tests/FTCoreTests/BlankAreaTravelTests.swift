// 払う枠の中が余白だけの間は、動いた送りも木に出ない。端末がまだ送れると申告している間は「動かなかった」と確定しない。
// 破ると: 末尾の長い余白から上へ探す `tap(…, scroll: .up)` が、1本手前で「nothing moved at all」と言って赤になる
// (E2EY-Android「下端の棚」・横向き)

import XCTest
@testable import FTCore

/// 画面の一部の一覧。既定の払いは一覧に当たらず、枠の中の払いだけが送れる。対象は余白を `blankSwipes` 本ぶん戻ると見える
private final class BlankTailDriver: AppDriver {
    static let list = FTRect(x: 156, y: 501, width: 2700, height: 707)
    let blankSwipes: Int
    let scrollActions: [String]?
    let showsStuckRow: Bool
    let web: Bool
    /// この秒数が過ぎると、払わなくても対象が出る(読み込み中の骨組み)
    let loadsAfter: Double?
    private let created = ContinuousClock.now
    private(set) var defaultSwipes = 0
    private(set) var pathSwipes = 0
    init(blankSwipes: Int, scrollActions: [String]? = ["backward", "up"], showsStuckRow: Bool = false,
         web: Bool = false, loadsAfter: Double? = nil) {
        self.web = web; self.loadsAfter = loadsAfter
        self.blankSwipes = blankSwipes; self.scrollActions = scrollActions; self.showsStuckRow = showsStuckRow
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
        if path == nil { defaultSwipes += 1 } else { pathSwipes += 1 }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: web ? "webView" : "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: Self.list, depth: 1, scrollable: true, scrollActions: scrollActions)]
        if showsStuckRow {
            elements.append(ElementInfo(ref: 2, type: "clickable", identifier: "row", label: "行", value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 200, y: 700, width: 600, height: 100), depth: 2))
        }
        if pathSwipes >= blankSwipes || loadsAfter.map({ ContinuousClock.now - created >= .seconds($0) }) == true {
            elements.append(ElementInfo(ref: 3, type: "clickable", identifier: "card", label: "カード", value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 200, y: 850, width: 600, height: 100), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                elements: elements, truncatedCount: 0)
    }
}

final class BlankAreaTravelTests: XCTestCase {
    private func search(_ driver: BlankTailDriver, frame: Bool = false, maxSwipes: Int = 8, action: String = "scrollTo",
                        waitSeconds: Double? = nil, defaultTimeout: Double? = nil) async -> StepOutcome {
        var step = FlowStep(action: action, locator: FlowLocator(id: "card"), direction: "down", maxSwipes: maxSwipes)
        if frame { step.scrollFrame = FlowLocator(id: "list") }
        step.timeout = waitSeconds
        var tunables = RunTunables()
        if let defaultTimeout { tunables.defaultTimeout = defaultTimeout }
        return await StepExecutor(driver: driver, isAndroid: true, tunables: tunables).execute(step)
    }

    /// 読み込み中の余白: 書かれた waitSeconds の間は払わずに読み直す(枠の名指し・唯一の一覧の中での払い直しの両方)。
    /// 払い続けると、中身が出たときには対象を通り過ぎている
    func testWrittenWaitIsSpentReadingBeforeSwipingThroughTheBlank() async {
        for frame in [true, false] {
            let driver = BlankTailDriver(blankSwipes: .max, loadsAfter: 2.5)
            let outcome = await search(driver, frame: frame, waitSeconds: 15)
            guard case .passed = outcome.status else { return XCTFail("frame=\(frame): \(outcome.status)") }
            XCTAssertLessThanOrEqual(driver.pathSwipes, 2, "待つ間に余白を払い続けた(frame=\(frame))")
        }
    }

    /// 待ちを使い切っても余白のままなら、従来どおり打ち切らずに払い続けて届く
    func testTheBlankIsSweptAfterTheWrittenWaitRunsOut() async {
        for frame in [true, false] {
            let driver = BlankTailDriver(blankSwipes: 5)
            let outcome = await search(driver, frame: frame, waitSeconds: 1.5)
            guard case .passed = outcome.status else { return XCTFail("frame=\(frame): \(outcome.status)") }
            XCTAssertEqual(driver.pathSwipes, 5)
        }
    }

    /// 書かれていない既定の待ちは Web の枠だけで先に使う(ネイティブの下端の余白から始める操作は待たない)
    func testTheDefaultWaitComesFirstOnlyInsideWeb() async throws {
        let web = BlankTailDriver(blankSwipes: .max, web: true, loadsAfter: 2.5)
        _ = await search(web, frame: true, action: "tap", defaultTimeout: 15)
        XCTAssertLessThanOrEqual(web.pathSwipes, 2)

        let native = BlankTailDriver(blankSwipes: 4)
        let started = ContinuousClock.now
        _ = await search(native, frame: true, action: "tap", defaultTimeout: 60)
        XCTAssertGreaterThanOrEqual(native.pathSwipes, 4)
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(30), "ネイティブの余白で既定の待ちを使った")

        let blank = try await BlankTailDriver(blankSwipes: .max).snapshot()
        var framed = FlowStep(action: "tap", direction: "down")
        framed.scrollFrameRect = BlankTailDriver.list
        XCTAssertFalse(BlankAreaTravel.waitsBeforeTravelling(contentSeen: true, waitWritten: true, step: framed, in: blank, finger: .down),
                       "中身を見た枠は余白へ送り込んだ側")
        let shown = try await BlankTailDriver(blankSwipes: .max, showsStuckRow: true).snapshot()
        XCTAssertTrue(BlankAreaTravel.showsContent(step: framed, in: shown, finger: .down))
        XCTAssertFalse(BlankAreaTravel.showsContent(step: framed, in: blank, finger: .down))
    }

    func testRedirectFromBlankToBlankKeepsSearchingInsideTheArea() async {
        let driver = BlankTailDriver(blankSwipes: 4)
        let outcome = await search(driver)
        guard case .passed = outcome.status else { return XCTFail("余白の先の対象に届くはず: \(outcome.status)") }
        XCTAssertGreaterThan(driver.defaultSwipes, 0, "払い直しの経路を通っていない")
        XCTAssertEqual(driver.pathSwipes, 4)
    }

    /// 枠を名指しした探索も、余白が2本ぶんより長いと同じ形で諦めていた
    func testNamedFrameKeepsSearchingThroughALongBlank() async {
        let driver = BlankTailDriver(blankSwipes: 4)
        let outcome = await search(driver, frame: true)
        guard case .passed = outcome.status else { return XCTFail("余白の先の対象に届くはず: \(outcome.status)") }
    }

    /// 申告が残ったまま何も出てこなくても、本数の上限で止まる
    func testStopsAtTheSwipeLimitWhenNothingEverAppears() async {
        let driver = BlankTailDriver(blankSwipes: .max)
        let outcome = await search(driver, frame: true, maxSwipes: 5)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertLessThanOrEqual(driver.pathSwipes, 6)
    }

    /// 反例: 申告が端・申告なし・中身が見えていて動かない回は、従来どおり動かなかったと数えて打ち切る
    func testAnAreaThatCannotMoveOrShowsContentStillStops() async {
        for driver in [BlankTailDriver(blankSwipes: .max, scrollActions: ["forward", "down"]),
                       BlankTailDriver(blankSwipes: .max, scrollActions: nil),
                       BlankTailDriver(blankSwipes: .max, showsStuckRow: true)] {
            guard case .failed = await search(driver, frame: true, maxSwipes: 12).status else { return XCTFail("見つかるはずがない") }
            XCTAssertLessThan(driver.pathSwipes, 8, "動かない枠を上限まで払った")
        }
    }

    func testUnframedSearchAndTruncatedTreesAreNotJudged() async throws {
        let blank = try await BlankTailDriver(blankSwipes: .max).snapshot()
        var framed = FlowStep(action: "scrollTo", direction: "down")
        XCTAssertFalse(BlankAreaTravel.cannotTellMovement(from: blank, to: blank, step: framed, finger: .down), "枠の無い払いは始点が外れうる")
        framed.scrollFrameRect = BlankTailDriver.list
        XCTAssertTrue(BlankAreaTravel.cannotTellMovement(from: blank, to: blank, step: framed, finger: .down))
        XCTAssertFalse(BlankAreaTravel.cannotTellMovement(from: blank, to: blank, step: framed, finger: .up))
        let truncated = SnapshotResponse(sessionBundleID: nil, screen: blank.screen, elements: blank.elements, truncatedCount: 3)
        XCTAssertFalse(BlankAreaTravel.cannotTellMovement(from: truncated, to: truncated, step: framed, finger: .down))
    }

    /// 中身を並べるだけの名前の無い箱(窓いっぱい)は中身に数えない。名前のある・押せる面は数える
    func testAnUnnamedWrapperFillingTheWindowIsNotContent() {
        func tree(label: String?, type: String) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2856, height: 1280), elements: [
                ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: BlankTailDriver.list, depth: 1, scrollable: true, scrollActions: ["backward"]),
                ElementInfo(ref: 2, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: BlankTailDriver.list, depth: 2)], truncatedCount: 0)
        }
        let plain = tree(label: nil, type: "other"), named = tree(label: "写真", type: "other"), pressable = tree(label: nil, type: "clickable")
        XCTAssertTrue(BlankAreaTravel.showsNothing(inside: plain.elements[0], of: plain))
        XCTAssertFalse(BlankAreaTravel.showsNothing(inside: named.elements[0], of: named))
        XCTAssertFalse(BlankAreaTravel.showsNothing(inside: pressable.elements[0], of: pressable))
    }
}
