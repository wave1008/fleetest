// 塗り順のある木で、覆いの外に残る部分が薄すぎて撃たずに断るとき、直し方(覆いを持つシートを閉じる・畳む / scroll: で外す)を言うこと。
// 何も撃たない(座標でも)

import XCTest
@testable import FTCore

final class ThinUncoveredRefusalRemedyTests: XCTestCase {
    func testRefusalSaysHowToUncoverTheTarget() async {
        var target = ElementInfo(ref: 3, type: "button", identifier: "row_main_10", label: "本文 10", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 0, y: 700, width: 402, height: 48), depth: 1)
        var list = ElementInfo(ref: 4, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 568, width: 402, height: 306), depth: 1, scrollable: true)
        var queueRow = ElementInfo(ref: 5, type: "button", identifier: "queue_row_02", label: "キュー 02", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 690, width: 402, height: 70), depth: 2)
        target.z = 10; list.z = 20; queueRow.z = 21
        let log = CallLog()
        let driver = FakeAppDriver(name: "d", log: log, snapshotElements: [[target, list, queueRow]])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_main_10"), timeout: 0))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("is left uncovered"), "この経路を通っていない: \(message)")
        XCTAssertTrue(message.contains("If #queue_row_02 is part of a sheet or panel, close or collapse it first;"
            + " otherwise add scroll:"), message)
        XCTAssertFalse(log.entries.contains { $0.contains(".tap(") }, "断ったのに撃った: \(log.entries)")
        XCTAssertTrue(driver.coordinateTaps.isEmpty, "断ったのに座標で撃った: \(driver.coordinateTaps)")
    }

    /// `scroll:` を書いた手には足せと言わない(探索が送っても出せなかった)。`scroll:` を受けないコマンドは先に送る手を言う
    func testRemedyFollowsWhatTheStepCanExpress() {
        let written = StepExecutor.uncoverRemedy(cover: "#bar", step: FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down"))
        XCTAssertFalse(written.contains("scroll the other way"), "位置が分からない形は向きを言わない: \(written)")
        XCTAssertFalse(written.contains("add scroll:"), written)
        let noArgument = StepExecutor.uncoverRemedy(cover: "#bar", step: FlowStep(action: "doubleTap", locator: FlowLocator(id: "x")))
        XCTAssertTrue(noArgument.contains("this command has no scroll: argument"), noArgument)
        // type・clearInput は `scroll:` を受ける。覆いの下では探索が止まるので足せとも言わない
        for action in ["type", "clearInput"] {
            let text = StepExecutor.uncoverRemedy(cover: "#bar", step: FlowStep(action: action, locator: FlowLocator(id: "x")))
            XCTAssertFalse(text.contains("no scroll: argument") || text.contains("add scroll:"), text)
            XCTAssertTrue(text.contains("scroll the list before this step"), text)
            XCTAssertTrue(StepActionTraits.acceptsScrollArgument(action))
            let clipped = StepExecutor.clippedOffTreeRefusal(FlowStep(action: action, locator: FlowLocator(id: "x")), verb: action)
            XCTAssertTrue(clipped.contains("add scroll:"), clipped)
        }
    }
}

/// 覆いが据え付けのバーのとき、閉じる案内(従えない)も `scroll:` の案内(探索が送らない)もせず、前の手で送る向きを言う
final class FixedBarRemedyTests: XCTestCase {
    private let step = FlowStep(action: "type", locator: FlowLocator(id: "x"), direction: "up")

    func testABarIsNotSomethingToClose() {
        for (type, scroll) in [("navigationBar", "scrollUp()"), ("tabBar", "scrollDown()"), ("toolbar", "scrollUp() / scrollDown()")] {
            for step in [nil, step] {
                let text = StepExecutor.uncoverRemedy(cover: "#bar", coverType: type, step: step)
                XCTAssertFalse(text.contains("sheet or panel") || text.contains("add scroll:"), text)
                XCTAssertTrue(text.contains("before this step (\(scroll))"), text)
            }
        }
    }

    func testTheFactAboutTheSearchStaysOnTheFactLine() {
        let sent = StepExecutor.uncoverRemedy(cover: "#bar", coverType: "navigationBar", step: step)
        XCTAssertTrue(FailureTextLayout.splitRemedy(sent).fact.contains("did not bring the target out."), sent)
        let notSent = StepExecutor.uncoverRemedy(cover: "#bar", coverType: "navigationBar", step: step, searchMovedContent: false)
        XCTAssertTrue(FailureTextLayout.splitRemedy(notSent).fact.contains("The search never moved the content"), notSent)
    }

    func testOtherCoversKeepTheSheetAdvice() {
        for type in ["button", "other", nil] {
            XCTAssertTrue(StepExecutor.uncoverRemedy(cover: "#bar", coverType: type, step: nil).contains("sheet or panel"))
        }
    }

    /// 名指した要素の型が案内まで届く(断りの経路を通す)
    func testTheHitTestRefusalPassesTheTypeOfTheNamedCover() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+PreTouch.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "coverType: named.type").count - 1, 2)
    }
}

final class HitTestRemedyStepTests: XCTestCase {
    func testOnlyAWrittenScrollDirectionIsPassedOn() {
        let plain = FlowStep(action: "tap", locator: FlowLocator(id: "x"))
        let scrolled = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        XCTAssertNil(StepActionTraits.hitTestRemedyStep(plain))
        XCTAssertNotNil(StepActionTraits.hitTestRemedyStep(scrolled))
    }
}

/// 覆いの下の対象への「どちらへ送るか」の案内(`CoverClearAdvice`・`uncoverRemedy` の placement)
final class CoverClearAdviceTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
    private let row = FTRect(x: 0, y: 500, width: 400, height: 50)

    func testSheetAtBottomMeansSendFurtherUp() {
        let sheet = FTRect(x: 0, y: 450, width: 400, height: 350)  // 下端に付く半分のシート
        XCTAssertEqual(CoverClearAdvice.advice(target: row, cover: sheet, screen: screen, finger: .up), .sameDirection)
        XCTAssertEqual(CoverClearAdvice.advice(target: row, cover: sheet, screen: screen, finger: .down), .oppositeDirection)
    }

    func testBarAtTopMeansSendDown() {
        let bar = FTRect(x: 0, y: 0, width: 400, height: 100)
        let under = FTRect(x: 0, y: 60, width: 400, height: 50)
        XCTAssertEqual(CoverClearAdvice.advice(target: under, cover: bar, screen: screen, finger: .down), .sameDirection)
        XCTAssertEqual(CoverClearAdvice.advice(target: under, cover: bar, screen: screen, finger: .up), .oppositeDirection)
    }

    func testRoomOnBothSidesOrNeitherIsUnknown() {
        XCTAssertEqual(CoverClearAdvice.advice(target: row, cover: FTRect(x: 0, y: 300, width: 400, height: 300), screen: screen, finger: .up), .unknown)
        XCTAssertEqual(CoverClearAdvice.advice(target: row, cover: screen, screen: screen, finger: .up), .unknown)
    }

    /// 覆いが送れる一覧の中の行なら、一覧の枠で向きを言う。対象を含む一覧・送れない入れ物は行の枠のまま
    func testCoveringFrameIsTheScrollAreaHoldingTheCoveringRow() {
        func el(_ ref: Int, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: frame, depth: depth)
            e.scrollable = scrollable
            return e
        }
        let target = el(1, FTRect(x: 0, y: 500, width: 400, height: 40), depth: 1)
        let sheet = FTRect(x: 0, y: 450, width: 400, height: 350)
        let cover = el(3, FTRect(x: 0, y: 500, width: 400, height: 44), depth: 2)
        let tree = [target, el(2, sheet, depth: 1, scrollable: true), cover]
        XCTAssertEqual(CoverClearAdvice.coveringFrame(of: cover, target: target, in: tree), sheet)
        XCTAssertEqual(CoverClearAdvice.advice(target: target.frame, cover: cover.frame, screen: screen, finger: .up), .unknown)
        XCTAssertEqual(CoverClearAdvice.advice(target: target.frame, cover: sheet, screen: screen, finger: .up), .sameDirection)
        XCTAssertEqual(CoverClearAdvice.coveringFrame(of: cover, target: target, in: [target, el(2, sheet, depth: 1), cover]), cover.frame)
        var inside = target; inside.depth = 2
        XCTAssertEqual(CoverClearAdvice.coveringFrame(of: cover, target: inside, in: [tree[1], inside, cover]), cover.frame,
                       "対象も同じ一覧の中なら一覧は覆いではない")
    }

    func testRemedyFollowsPlacement() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "up")
        let sheet = FTRect(x: 0, y: 450, width: 400, height: 350)
        let same = StepExecutor.uncoverRemedy(cover: "#sheet", step: step, placement: (row, sheet, screen))
        XCTAssertTrue(same.contains("scroll further in the step's scroll: direction, which moves it out"), same)
        XCTAssertFalse(same.contains("scroll the other way"), same)
        let down = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        XCTAssertTrue(StepExecutor.uncoverRemedy(cover: "#sheet", step: down, placement: (row, sheet, screen)).contains("scroll the other way"))
    }
}
