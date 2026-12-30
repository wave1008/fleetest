// notExist(scroll:) は探索が「見ていない」と言える形だけ赤にし、払いの上限・読み飛ばしの疑いは緑 + 注記・その文頭・同じ軸の容器が複数のときの案内・
// 逆走査が上限で止まったときの文言・救済の注記の軸

import XCTest
@testable import FTCore

final class AbsenceUnverifiedTests: XCTestCase {
    private static var remedy: ScrollFrameRemedy { ScrollFrameRemedy(action: "notExist", finger: .up) }

    private typealias Result = ScrollSearchResult
    private func result(stopped: Bool = true, moved: Bool = true) -> Result {
        Result(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3,
               stoppedUnmoving: stopped, contentEverMoved: moved)
    }
    private func row(_ id: String, y: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 370, height: 56), depth: 0)
    }

    // MARK: 判定(純粋関数)

    func testOnlyShapesTheSearchDidNotLookAreRed() {
        // 動いた末に端まで着いた
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(result(), hasScrollFrame: false))
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(result(), hasScrollFrame: false), [])
        // 画面の大きさが変わった
        var resized = result(); resized.screenResized = true
        XCTAssertEqual(ScrollSearchVerdict.absenceUnverified(resized, hasScrollFrame: false), .screenResized)
        // 同じ軸の容器が申告されているのに1度も動かなかった: ページャの外を払った形と中身が収まる一覧を見分けられない = 緑 + 注記
        var pager = result(moved: false); pager.sameAxisAreas = 1
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(pager, hasScrollFrame: false))
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(pager, hasScrollFrame: false), [.neverMoved])
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(pager, hasScrollFrame: true), [], "名指しの容器が動かない = 端")
        // 申告の上端で払わずに止めた(引っ張って更新を避ける)= 払っていないので「動かなかった」と言わず、申告に拠ったと言う
        var declaredTop = pager; declaredTop.stoppedAtDeclaredTop = true
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(declaredTop, hasScrollFrame: false), [.declaredTop], "申告だけに拠ったと言う")
        let note = StepExecutor.absenceCaveatNote([.declaredTop], remedy: Self.remedy) ?? ""
        XCTAssertTrue(note.contains("no swipe was sent"), note)
        XCTAssertFalse(note.contains("maxSwipes"), "払っていない回に maxSwipes を上げろと言った: \(note)")
        // 送れる容器が0(中身が画面に収まる)は緑・注記なし
        let nothingToScroll = result(moved: false)
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(nothingToScroll, hasScrollFrame: false))
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(nothingToScroll, hasScrollFrame: false), [])
        // 別の容器だけを送り切った
        var many = result(); many.sameAxisAreas = 7
        XCTAssertEqual(ScrollSearchVerdict.absenceUnverified(many, hasScrollFrame: false), .otherScrollAreas)
    }

    /// 払いの上限を使い切った・読み飛ばしの疑いは赤にせず注記の材料にする
    func testSwipeLimitAndSkippedContentAreGreenWithCaveats() {
        let exhausted = result(stopped: false, moved: false)
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(exhausted, hasScrollFrame: false))
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(exhausted, hasScrollFrame: false), [.swipeLimit])
        var skipped = result(); skipped.contentSkipped = true
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(skipped, hasScrollFrame: false))
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(skipped, hasScrollFrame: false), [.contentSkipped])
        var both = result(stopped: false); both.contentSkipped = true
        XCTAssertEqual(ScrollSearchVerdict.absenceCaveats(both, hasScrollFrame: false), [.swipeLimit, .contentSkipped])
        // 容器が複数でも上限切れは「送り切った」ではない = 赤にしない
        var several = result(stopped: false); several.sameAxisAreas = 3
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(several, hasScrollFrame: false))
        let note = StepExecutor.absenceCaveatNote([.swipeLimit, .contentSkipped], remedy: Self.remedy) ?? ""
        XCTAssertTrue(note.contains("swipe limit"), note)
        XCTAssertTrue(note.contains("raise maxSwipes"), note)
        // notExist は scrollFrame: を取らない(書くとコンパイルエラー)= 包む書き方を言う
        XCTAssertTrue(note.contains("wrapping the step in withScrollDown(scrollFrame: …) { }"), note)
        XCTAssertNil(StepExecutor.absenceCaveatNote([], remedy: Self.remedy))
    }

    /// id の無い画面は量れない(入れ替わったとは言えない)= contentSkipped を立てない材料
    func testIdentifiedElementCheckSeesOnlyIdentifiers() {
        func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
        }
        XCTAssertTrue(ScrollTravel.hasIdentifiedElement(snap([row("row_01", y: 100)])))
        var plain = row("x", y: 100); plain.identifier = nil; plain.label = "A"
        XCTAssertFalse(ScrollTravel.hasIdentifiedElement(snap([plain])))
    }

    /// 名指しの探索は払いが名指しの容器の中に撃たれる = 動かない = 端。複数の容器の数え方も掛けない
    func testANamedScrollFrameKeepsTheEndReadingOfAnUnmovedSearch() {
        var named = result(moved: false); named.sameAxisAreas = 3
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(named, hasScrollFrame: true))
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(result(stopped: false, moved: false), hasScrollFrame: true))
    }

    func testSameAxisAreaCountIgnoresNestingAndCountsSiblings() {
        let outer = FTRect(x: 0, y: 0, width: 400, height: 800)
        let inner = FTRect(x: 0, y: 100, width: 400, height: 300)
        let shelf1 = FTRect(x: 0, y: 400, width: 400, height: 100)
        let shelf2 = FTRect(x: 0, y: 500, width: 400, height: 100)
        // 送った容器が分かる: 包む・包まれるは数えない
        XCTAssertEqual(ScrollSearchVerdict.sameAxisAreaCount(containers: [outer, inner], swept: inner), 1)
        // 手前の半分のシートの中の一覧は、枠では背面の一覧に入るが別の層(E2EY-iOS「引き伸ばせるシート」の枠)
        let back = FTRect(x: 0, y: 163, width: 402, height: 710), sheet = FTRect(x: 8, y: 415, width: 386, height: 451)
        let queue = FTRect(x: 8, y: 465, width: 386, height: 400)
        XCTAssertEqual(ScrollSearchVerdict.areasInFrontModal(containers: [back, queue], swept: back, modal: [sheet]), 1)
        XCTAssertEqual(ScrollSearchVerdict.areasInFrontModal(containers: [back, queue], swept: queue, modal: [sheet]), 0)
        XCTAssertEqual(ScrollSearchVerdict.areasInFrontModal(containers: [back, queue], swept: back, modal: []), 0)
        XCTAssertEqual(ScrollSearchVerdict.sameAxisAreaCount(containers: [shelf1, shelf2], swept: shelf1), 2)
        // 分からない: いちばん内側だけ数える
        XCTAssertEqual(ScrollSearchVerdict.sameAxisAreaCount(containers: [outer, inner], swept: nil), 1)
        XCTAssertEqual(ScrollSearchVerdict.sameAxisAreaCount(containers: [shelf1, shelf2], swept: nil), 2)
    }

    // MARK: 実行(notExists)

    private func executor(_ frames: [[ElementInfo]]) -> StepExecutor {
        StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: frames),
                     isAndroid: false, tunables: RunTunables())
    }

    private func failure(_ step: FlowStep, _ frames: [[ElementInfo]]) async -> String? {
        if case .failed(let message) = await executor(frames).execute(step).status { return message }
        return nil
    }

    /// 送れる容器の無い画面(中身が画面に収まる)で1度も動かなかった notExist(scroll:) は緑(送る物が無い = 画面に全部出ている)
    func testNotExistPassesWhenThereIsNothingToScroll() async {
        let still = [row("row_01", y: 100)]
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "row_99"), direction: "up", timeout: 0, maxSwipes: 2)
        let message = await failure(step, [still, still, still, still])
        XCTAssertNil(message, message ?? "")
    }

    /// 本数の上限まで動き続けた(端に着いていない)探索は緑 + 払った範囲だけで確かめた注記
    func testNotExistPassesWithANoteWhenTheSwipeLimitWasUsedWhileMoving() async {
        let frames = (0..<8).map { [row("row_01", y: 300 - Double($0) * 56)] }
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "row_99"), direction: "up", timeout: 0, maxSwipes: 2)
        let outcome = await executor(frames).execute(step)
        if case .failed(let message) = outcome.status { XCTFail("上限切れは緑のはず: \(message)") }
        XCTAssertTrue(outcome.driverFallback?.contains("swipe limit") == true, outcome.driverFallback ?? "nil")
        XCTAssertTrue(outcome.driverFallback?.contains("raise maxSwipes") == true, outcome.driverFallback ?? "nil")
    }

    /// id の無い行だけの一覧を端まで送り切った notExist は緑(量れない画面を入れ替わりと読まない)
    func testNotExistPassesOnAnIdlessListSweptToItsEnd() async {
        func plain(_ label: String, y: Double) -> ElementInfo {
            var e = row("x", y: y); e.identifier = nil; e.label = label; return e
        }
        let first = [plain("A", y: 100)], moved = [plain("A", y: 44)]
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "row_99"), direction: "up", timeout: 0, maxSwipes: 4)
        let outcome = await executor([first, first, first] + Array(repeating: moved, count: 8)).execute(step)
        if case .failed(let message) = outcome.status { XCTFail(message) }
        XCTAssertFalse(outcome.driverFallback?.contains("replaced") == true, outcome.driverFallback ?? "nil")
    }

    /// 動いた末に端へ着いた探索は従来どおり緑
    func testNotExistPassesAfterMovingToTheEnd() async {
        let first = [row("row_01", y: 100)], moved = [row("row_01", y: 44)]
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "row_99"), direction: "up", timeout: 0, maxSwipes: 4)
        let message = await failure(step, [first, first, first] + Array(repeating: moved, count: 8))
        XCTAssertNil(message, message ?? "")
    }

    /// 縦の一覧を端まで送り切った notExist は、横にしか動かないカルーセルが同じ画面にあっても緑(実測 E2E-iOS の SwiftUI・inapp-boost:
    /// タグがカルーセルの枠より縦にはみ出して直下の子と数えられず、並びでは軸が決まらない。中身の広さ content 2552x56 / visible 370x56 で決まる)
    func testNotExistPassesWhenTheOtherScrollAreaRunsOnlySideways() async {
        func screen(rowY: Double) -> [ElementInfo] {
            var list = row("list_rows", y: 270); list.type = "other"; list.depth = 4; list.scrollable = true
            list.frame = FTRect(x: 16, y: 270, width: 370, height: 395)
            list.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 370, contentHeight: 2240, visibleWidth: 370, visibleHeight: 395)
            var r = row("row_01", y: rowY); r.depth = 5
            var carousel = row("carousel_tags", y: 675); carousel.type = "other"; carousel.depth = 4; carousel.scrollable = true
            carousel.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 2552, contentHeight: 56, visibleWidth: 370, visibleHeight: 56)
            let tags = (0..<3).map { i -> ElementInfo in
                var t = row("tag_0\(i)", y: 672); t.depth = 6
                t.frame = FTRect(x: 37 + Double(i) * 127, y: 672, width: 78, height: 62); return t
            }
            return [list, r, carousel] + tags
        }
        let first = screen(rowY: 300), moved = screen(rowY: 244)
        let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "row_99"), direction: "up", timeout: 0, maxSwipes: 4)
        let message = await failure(step, [first, first, first] + Array(repeating: moved, count: 8))
        XCTAssertNil(message, message ?? "")
    }

    // MARK: 文言

    /// notExist の断りは「element not found」で始めない。tap などは従来どおり
    func testModalRefusalHeadlineDependsOnTheCaller() {
        let notExist = FlowStep(assert: "notExists", locator: FlowLocator(id: "x"), direction: "down")
        let tap = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        XCTAssertEqual(ScrollSearchVerdict.refusalHeadline(for: notExist), "absence not verified")
        XCTAssertEqual(ScrollSearchVerdict.refusalHeadline(for: tap), "element not found")
        let text = ScrollSearchVerdict.modalStartRefusal(headline: ScrollSearchVerdict.refusalHeadline(for: notExist), locator: "#x",
                                                         container: nil, scrollables: [], modalHint: "", remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up))
        XCTAssertTrue(text.hasPrefix("absence not verified: #x"), text)
    }

    /// 撃った本数が maxSwipes を超えた回は、なぜ超えたかを添える(実測: maxSwipes 2 で「after 3 scroll(s)」と言った)。超えない回は添えない
    func testSwipesBeyondMaxSwipesSayWhy() {
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "up")
        step.maxSwipes = 2
        var r = result()
        r.stoppedUnmoving = true; r.swipes = 3
        let over = StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8)
        XCTAssertTrue(over.contains("after 3 scroll(s) (more than maxSwipes 2:"), over)
        r.swipes = 2
        XCTAssertFalse(StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8).contains("more than maxSwipes"))
    }

    /// 逆走査が上限で止まり始点に届いたと言えないなら「back to where the search started」と言わない
    func testReverseSweepStoppedAtItsLimitDoesNotClaimItGotBack() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "left")
        var r = result()
        r.reverseSweepRan = true; r.reverseSweepDrags = 8; r.reverseSweepReachedStart = false
        let stopped = StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8)
        XCTAssertFalse(stopped.contains("back to where the search started"), stopped)
        XCTAssertTrue(stopped.contains("stopped at its limit before it returned to the position the search started from"), stopped)
        r.reverseSweepReachedStart = true
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8).contains("back to where the search started"))
    }

    /// 同じ軸に容器が複数あれば、動いた末に止まった回でも送った容器と候補を並べて案内する(先頭の決め打ちをしない)
    func testSeveralSameAxisAreasNameTheSweptOneAndTheCandidates() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "card"), direction: "left")
        var r = result()
        r.sameAxisAreas = 3
        r.sweptArea = FTRect(x: 0, y: 354, width: 402, height: 120)
        r.sameAxisCandidates = ["#shelf_0", "#shelf_1", "#shelf_2"]
        r.directionMatchedScrollFrameCandidate = "#shelf_0"
        let message = StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8)
        XCTAssertTrue(message.contains("3 scroll areas on screen move this way"), message)
        XCTAssertTrue(message.contains("(0,354 402x120)"), message)
        XCTAssertTrue(message.contains("\"#shelf_1\""), message)
        // 1つだけなら従来どおり(動いた末の止まりは案内しない)
        var single = result(); single.sameAxisAreas = 1; single.directionMatchedScrollFrameCandidate = "#shelf_0"
        XCTAssertFalse(StepExecutor.scrollNotFoundMessage(step, single, defaultMaxSwipes: 8).contains("scroll areas on screen"))
    }

    /// 救済の注記は軸を言う(横のカルーセルがある画面で「the only scroll area on screen」と言わない)
    func testRedirectNoteSaysTheAxis() {
        XCTAssertTrue(StepNote.scrollRedirectedToContainer.text.contains("moves along the search's axis"))
    }
}
