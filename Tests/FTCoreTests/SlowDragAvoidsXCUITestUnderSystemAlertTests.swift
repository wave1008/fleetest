// 登録の無いシステムアラートが前面と分かっているステップでは、探索の遅いドラッグを XCUITest へ回さない。
// 破ると: 遮られた XCUITest のドラッグが約 7 秒待って投げ、送り1本ごとに 6.5 秒余計にかかる(E2E-iOS の写真の権限アラート)

import XCTest
@testable import FTCore

private final class DragRecordingDriver: AppDriver {
    let incapable: Bool
    private(set) var drags = 0
    init(incapable: Bool) { self.incapable = incapable }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        if incapable { throw DriverError.badResponse(status: 501, body: "drag not supported") }
    }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [],
                         truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
    }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
}

final class SlowDragAvoidsXCUITestUnderSystemAlertTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let list = FTRect(x: 0, y: 100, width: 402, height: 700)

    func testAlertKnownToBeInFrontKeepsTheDragOffXCUITest() async {
        let inApp = DragRecordingDriver(incapable: true)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        sut.noteCodesThisStep.insert(.systemAlertPresent)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertEqual(xcuitest.drags, 0)
    }

    func testAlertKnownToBeInFrontKeepsALatchedDragOffXCUITest() async {
        let inApp = DragRecordingDriver(incapable: true)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        sut.dragFallbackLatched = true
        sut.noteCodesThisStep.insert(.systemAlertPresent)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertEqual(xcuitest.drags, 0)
    }

    func testWithoutTheAlertTheDragStillFallsBackToXCUITest() async {
        let inApp = DragRecordingDriver(incapable: true)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(xcuitest.drags, 1)
    }

    func testAnInAppDragThatWorksIsStillSentUnderTheAlert() async {
        let inApp = DragRecordingDriver(incapable: false)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        sut.noteCodesThisStep.insert(.systemAlertPresent)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(inApp.drags, 1)
        XCTAssertEqual(xcuitest.drags, 0)
    }

    // MARK: 押せる要素の脇の断り(再生ケース oi631)

    private func button(_ ref: Int, x: Double, y: Double, h: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: "b\(ref)", label: "b\(ref)", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: 313, height: h), depth: 2)
    }

    /// 始点が2列のボタンの隙間(置き場が無い配置)なら撃たずに false・断ったことを控える。控えが無いと呼び手が払いへ落とす
    func testRefusalBesidePressablesIsRecordedAndNothingIsSent() async {
        let inApp = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: inApp, isAndroid: false, tunables: RunTunables())
        let rows = [button(1, x: 16, y: 50, h: 60), button(2, x: 337, y: 50, h: 60),
                    button(3, x: 16, y: 114, h: 97), button(4, x: 337, y: 114, h: 97)]
        let area = FTRect(x: 0, y: 0, width: 667, height: 215)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 150, container: area, screen: FTRect(x: 0, y: 0, width: 667, height: 375),
                                      avoidingPressablesIn: rows, refusingStartBesidePressables: true, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertTrue(sut.slowDragRefusedBesidePressables)
        XCTAssertEqual(inApp.drags, 0)
        // 次の呼び出しで書き直す(押せる要素の無い木 = 撃てる)
        let again = await sut.slowDrag(jump: 150, container: area, screen: FTRect(x: 0, y: 0, width: 667, height: 375),
                                       avoidingPressablesIn: [], refusingStartBesidePressables: true, phase: &phase)
        XCTAssertTrue(again)
        XCTAssertFalse(sut.slowDragRefusedBesidePressables)
    }

    /// 同じ配置でも `refusingStartBesidePressables: false`(既定)なら断らず撃つ(動いている探索は脇を理由に止めない)
    func testWithoutTheRefusalFlagTheDragIsSentBesidePressables() async {
        let inApp = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: inApp, isAndroid: false, tunables: RunTunables())
        let rows = [button(1, x: 16, y: 50, h: 60), button(2, x: 337, y: 50, h: 60),
                    button(3, x: 16, y: 114, h: 97), button(4, x: 337, y: 114, h: 97)]
        let area = FTRect(x: 0, y: 0, width: 667, height: 215)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 150, container: area, screen: FTRect(x: 0, y: 0, width: 667, height: 375),
                                      avoidingPressablesIn: rows, refusingStartBesidePressables: false, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertFalse(sut.slowDragRefusedBesidePressables)
        XCTAssertEqual(inApp.drags, 1)
    }

    /// 配線: 寄せの払いへの落下は断りの控えで止める
    func testClipRecoveryDoesNotFallToASwipeAfterTheRefusal() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearch.swift"), encoding: .utf8)
        guard let r = source.range(of: "if slowDragRefusedBesidePressables {") else { return XCTFail("断りの分岐が無い") }
        // 分岐の終わりは字数でなく、次の段(寄せ切れなかった回の返し)の印で切る
        let end = try XCTUnwrap(source.range(of: "if pastBudgetGap != nil, !nothingToScroll", range: r.upperBound..<source.endIndex), "次の段の印が無い")
        let after = source[r.upperBound..<end.lowerBound]
        let elseBranch = try XCTUnwrap(after.range(of: "} else {"), "断った回の else が無い")
        let swipe = try XCTUnwrap(after.range(of: "swipeWithFallback("), "寄せの払いが無い")
        XCTAssertNotNil(after.range(of: "scrollTraceLastSend = \"clip-recovery-swipe\""), "寄せの払いの控えが無い")
        XCTAssertLessThan(elseBranch.lowerBound, swipe.lowerBound, "寄せの払いは断りの else の中だけ")
    }

    /// 寄せを断った探索は、見つかったにできなければ探索の払いへ進まずに止める(払いも始点を確かめない)。止めの文は1行目が事実・次の行が対処
    func testRefusedDragStopsTheSearchBeforeTheSearchSwipe() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearch.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "dragRefusedBesidePressables = true").count - 1, 2, "寄せ・前の縁の寄せの両方の断りで立てる")
        let found = try XCTUnwrap(source.range(of: "return found\n"), "見つかったの返しが無い")
        let stop = try XCTUnwrap(source.range(of: "if dragRefusedBesidePressables {"), "断った探索の止めが無い")
        let otherApp = try XCTUnwrap(source.range(of: "if firstRead, attempt < maxSwipes, let owner = startedOnOther"), "後段の目印が無い")
        XCTAssertLessThan(found.lowerBound, stop.lowerBound, "見つかったにできる回は先に返す")
        XCTAssertLessThan(stop.lowerBound, otherApp.lowerBound, "止めは探索の払いの段より前")
        XCTAssertTrue(source[stop.upperBound...].prefix(200).contains("return refusedDragStop("), "止めは払わずに返す")
        let absence = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearchAbsence.swift"), encoding: .utf8)
        let helper = try XCTUnwrap(absence.range(of: "func refusedDragStop("), "止めの文の組み立てが無い")
        XCTAssertTrue(absence[helper.upperBound...].prefix(900).contains("FailureTextLayout.remedyLine("), "対処は次の行")
    }

    /// 断りの控えは寄せの slowDrag を呼ぶ if の直前で消す(slowDrag を呼ばない周に前の true を持ち越さない)
    func testRefusalFlagIsClearedRightBeforeTheClipRecoveryDragChain() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearch.swift"), encoding: .utf8)
        let reset = try XCTUnwrap(source.range(of: "slowDragRefusedBesidePressables = false"), "寄せの前の消去が無い")
        let chain = try XCTUnwrap(source.range(of: "if liftedModalFramesThisStep == nil, path == nil || widened"), "寄せの slowDrag の連鎖が無い")
        let read = try XCTUnwrap(source.range(of: "if slowDragRefusedBesidePressables {"), "断りの分岐が無い")
        XCTAssertLessThan(reset.lowerBound, chain.lowerBound)
        XCTAssertLessThan(chain.lowerBound, read.lowerBound)
    }

    /// 断るのは中身が動いていない探索だけ: 動いた探索(高さの揃わないグリッド等)で脇を理由に止めると、動いている探索が赤になった(再生ケース oi631 の観測は動かない形)
    func testRefusalIsOnlyForSearchesWhoseContentNeverMoved() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearch.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "refusingStartBesidePressables: !(swipes > 0 && movedByThisRead(snapshot))").count - 1, 3, "寄せ・前の縁の寄せ・上端の帯の寄せ")
        XCTAssertFalse(source.contains("refusingStartBesidePressables: true"), "固定の true で断らない")
    }

    /// 寄せの門が読む「動いたか」: 前の周の印が立つ前でも、直前の読みと違えば動いた。直前の読みが無い・同じなら印のまま
    func testContentMovedReadsThePreviousReadBeforeTheFlagIsSet() {
        func tree(_ y: Double) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [button(1, x: 16, y: y, h: 60)], truncatedCount: 0)
        }
        func moved(_ everMoved: Bool, _ previous: SnapshotResponse?, _ current: SnapshotResponse) -> Bool {
            ScrollSearchVerdict.contentMoved(everMoved: everMoved, previous: previous, current: current, same: { $0.elements.map(\.frame.y) == $1.elements.map(\.frame.y) })
        }
        XCTAssertTrue(moved(false, tree(100), tree(50)))
        XCTAssertFalse(moved(false, tree(100), tree(100)))
        XCTAssertFalse(moved(false, nil, tree(100)))
        XCTAssertTrue(moved(true, tree(100), tree(100)))
    }

    /// 前の縁の寄せの slowDrag にも押せる要素の避けと断りを渡し、断ったら撃たない(再生ケース oi631)
    func testLeadingEdgeNudgeAvoidsAndRefusesBesidePressables() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+ScrollSearch.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "scrollTraceLastSend = \"leading-edge-nudge\""), "前の縁の寄せが無い")
        let head = source[..<start.lowerBound]
        let call = try XCTUnwrap(head.range(of: "vertical: alongVertical,", options: .backwards), "前の縁の slowDrag が無い")
        let args = head[call.lowerBound...]
        XCTAssertTrue(args.contains("avoidingPressablesIn: snapshot.elements, refusingStartBesidePressables: !(swipes > 0 && movedByThisRead(snapshot))"), String(args))
        XCTAssertTrue(args.contains("else if slowDragRefusedBesidePressables"), "断った回は撃たない分岐が無い")
    }
}
