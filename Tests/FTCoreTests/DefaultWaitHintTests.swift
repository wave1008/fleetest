// 操作系(tap 等)が既定の短い待ち(waitSeconds: 省略)で要素を見つけられなかったときの失敗文。
// 画面遷移の直後の tap が既定の待ちで落ちる形を、失敗文だけで直せるようにする(StepExecutor.defaultWaitHint)。

import XCTest
@testable import FTCore

final class DefaultWaitHintTests: XCTestCase {

    /// 対象の無い画面。要素は対象と無関係の1つだけ持たせる(要素0個の木は別の規則 = 既定の待ちの上限まで読み直し、
    /// 失敗文は「0 要素だった」事実を言う。`ModalScopeAttributionTests`)
    private func emptyScreenExecutor() -> StepExecutor {
        let other = ElementInfo(ref: 1, type: "button", identifier: "tab_home", label: "ホーム",
                                value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 0, y: 548, width: 134, height: 62), depth: 1)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[other]])
        return StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables(),
                            uiFramework: .uikit)
    }

    private func message(_ status: StepResult.Status) -> String {
        if case .failed(let text) = status { return text }
        return "\(status)"
    }

    func testDefaultWaitIsPinned() {
        XCTAssertEqual(LocatorRetry.defaultAttempts, 3)
        XCTAssertEqual(LocatorRetry.defaultSeconds, 0.7, accuracy: 1e-9)
    }

    func testTapWithoutWaitSecondsSaysHowToWaitLonger() async {
        let outcome = await emptyScreenExecutor().execute(
            FlowStep(action: "tap", locator: FlowLocator(id: "next_screen_button")))
        let text = message(outcome.status)
        XCTAssertTrue(text.contains("cannot resolve the locator"), text)
        XCTAssertTrue(text.contains("only about 0.7 s"), text)
        XCTAssertTrue(text.contains("add waitSeconds: to this step"), text)
        XCTAssertEqual(outcome.failureKind, .notFound)
    }

    /// 木にスクロール容器があるときは「画面に無ければ待っても送っても無駄」と言い切らない
    func testNotOnScreenClaimIsDroppedWhenTreeHasScrollContainer() {
        let step = FlowStep(action: "tap")
        XCTAssertTrue(StepExecutor.defaultWaitHint(step, hasScrollContainer: false, suggestScroll: false, treeUnderreports: false).contains("neither waiting nor scrolling helps"))
        let withContainer = StepExecutor.defaultWaitHint(step, hasScrollContainer: true, suggestScroll: false, treeUnderreports: false)
        XCTAssertFalse(withContainer.contains("neither waiting nor scrolling"), withContainer)
        XCTAssertTrue(withContainer.contains("add waitSeconds: to this step"), withContainer)
        XCTAssertTrue(withContainer.hasSuffix("the element list below shows what is on the screen"), withContainer)
    }

    /// 木に送れる容器があり scroll: を書いていない tap / type は、scroll: の案内を待ちの案内より先に出す
    func testScrollAdviceComesBeforeWaitAdviceWhenTheTreeHasAContainer() {
        for action in ["tap", "type"] {
            let text = StepExecutor.defaultWaitHint(FlowStep(action: action), hasScrollContainer: true, suggestScroll: true, treeUnderreports: false)
            let scroll = text.range(of: "add scroll: to this step")
            let wait = text.range(of: "Without waitSeconds:")
            XCTAssertNotNil(scroll, text)
            XCTAssertNotNil(wait, text)
            if let scroll, let wait { XCTAssertTrue(scroll.lowerBound < wait.lowerBound, text) }
            XCTAssertTrue(text.contains("scroll: .down, or .up"), text)
        }
        // 容器が無い・他の案内が既に送りを言う・scroll: を書いた・scroll: を持たない操作では足さない
        XCTAssertFalse(StepExecutor.defaultWaitHint(FlowStep(action: "tap"), hasScrollContainer: false, suggestScroll: true, treeUnderreports: false).contains("scroll: to this step"))
        XCTAssertFalse(StepExecutor.defaultWaitHint(FlowStep(action: "tap"), hasScrollContainer: true, suggestScroll: false, treeUnderreports: false).contains("scroll: to this step"))
        XCTAssertFalse(StepExecutor.defaultWaitHint(FlowStep(action: "swipe"), hasScrollContainer: true, suggestScroll: true, treeUnderreports: false).contains("scroll: to this step"))
    }

    /// webView は scrollable の印を持たないが中身は送れる= 容器に数える。webView も容器も無い木では数えない
    func testWebViewCountsAsScrollContainer() {
        func tree(_ type: String, scrollable: Bool?) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 800, height: 400),
                             elements: [ElementInfo(ref: 1, type: type, identifier: "x", label: nil, value: nil, placeholder: nil,
                                                    enabled: true, frame: FTRect(x: 0, y: 0, width: 800, height: 300), depth: 1,
                                                    scrollable: scrollable)], truncatedCount: 0)
        }
        XCTAssertTrue(SnapshotContent.hasScrollContainer(tree("webView", scrollable: nil)))
        XCTAssertTrue(SnapshotContent.hasScrollContainer(tree("scrollView", scrollable: true)))
        XCTAssertFalse(SnapshotContent.hasScrollContainer(tree("button", scrollable: nil)))
    }

    /// 自分で待ちを決めたステップには言わない(待ちの長さが原因とは言えない)
    func testTapWithExplicitWaitSecondsSaysNothingAboutWaiting() async {
        let outcome = await emptyScreenExecutor().execute(
            FlowStep(action: "tap", locator: FlowLocator(id: "next_screen_button"), timeout: 0.3))
        let text = message(outcome.status)
        XCTAssertTrue(text.contains("cannot resolve the locator"), text)
        XCTAssertFalse(text.contains("waitSeconds"), text)
    }

    /// Android で前面を離れた後(home() の後の tap)は、従えない `waitSeconds:` / `scroll:` でなく、前面に無いことを言う
    func testLeftForegroundHintOnlyWhenAndroidAndAppIsNotInFront() {
        let hint = StepExecutor.leftForegroundHint(isAndroid: true, mayHaveLeft: true, foreground: .value(false), processGone: false)
        XCTAssertTrue(hint?.contains("not in the foreground") == true, hint ?? "nil")
        XCTAssertTrue(hint?.contains("launchApp()") == true, hint ?? "nil")
        XCTAssertFalse(hint?.contains("add waitSeconds") == true)
        // 前面にいる・答えない・印が無い・iOS・プロセスが居ない(落ちた)は従来の文
        XCTAssertNil(StepExecutor.leftForegroundHint(isAndroid: true, mayHaveLeft: true, foreground: .value(true), processGone: false))
        XCTAssertNil(StepExecutor.leftForegroundHint(isAndroid: true, mayHaveLeft: true, foreground: .notAnswerable, processGone: false))
        XCTAssertNil(StepExecutor.leftForegroundHint(isAndroid: true, mayHaveLeft: false, foreground: .value(false), processGone: false))
        XCTAssertNil(StepExecutor.leftForegroundHint(isAndroid: false, mayHaveLeft: true, foreground: .value(false), processGone: false))
        XCTAssertNil(StepExecutor.leftForegroundHint(isAndroid: true, mayHaveLeft: true, foreground: .value(false), processGone: true))
    }

    /// 木が画面を代表していない疑いのとき、待ち・スクロールの案内より前に事実を言う。疑いが無ければ文は変わらない
    func testUnderreportedTreeNamesTheFrontCoverBeforeTheWaitAdvice() {
        let step = FlowStep(action: "tap")
        let with = StepExecutor.defaultWaitHint(step, hasScrollContainer: true, suggestScroll: true, treeUnderreports: true)
        let without = StepExecutor.defaultWaitHint(step, hasScrollContainer: true, suggestScroll: true, treeUnderreports: false)
        let fact = with.range(of: "does not appear to cover the whole screen")
        XCTAssertNotNil(fact, with)
        XCTAssertNotNil(with.range(of: "Without waitSeconds:"))
        XCTAssertTrue(fact!.lowerBound < with.range(of: "add scroll: to this step")!.lowerBound, with)
        XCTAssertFalse(without.contains("does not appear to cover"), without)
        XCTAssertTrue(with.hasSuffix(without), "既存の案内は変えず前に事実を足すだけ")
    }
}
