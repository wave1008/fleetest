// スコープの容器が木の上で中身を持たないときの「見つからない」の事実(LocatorResolver.childlessScopeContainer)。
// 木は sut-ec-mobile のカート(iOS・CMP 1.11)を in-app で採った形: testTag だけの Row `#cart_item_fashion_5` は
// 子の無い葉で、行の中身は同じ深さの兄弟として並ぶ(Android は同じ画面を入れ子で出す)

import XCTest
import FTTestSupport
@testable import FTCore

final class ChildlessScopeHintTests: XCTestCase {

    private func node(_ ref: Int, _ type: String, depth: Int, id: String? = nil, label: String? = nil,
                      _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: width, height: height), depth: depth)
    }

    /// iOS の CMP: 容器は葉・中身は兄弟
    private var flattened: [ElementInfo] {
        [
            node(1, "other", depth: 8, id: "screen_cart", 0, 62, 402, 698),
            node(2, "staticText", depth: 9, label: "カート", 16, 145, 57, 23),
            node(3, "other", depth: 10, id: "cart_item_fashion_5", 16, 212, 370, 94),
            node(4, "staticText", depth: 10, label: "ミニマルデザイン腕時計", 120, 212, 226, 16),
            node(5, "button", depth: 10, id: "btn_remove_fashion_5", label: "削除", 346, 204, 48, 48),
            node(6, "button", depth: 10, id: "btn_qty_decrement", label: "数量を減らす", 114, 264, 48, 48),
        ]
    }

    /// Android: 同じ画面の入れ子の木
    private var nested: [ElementInfo] {
        [
            node(1, "other", depth: 1, id: "screen_cart", 0, 62, 402, 698),
            node(3, "other", depth: 2, id: "cart_item_fashion_5", 16, 212, 370, 94),
            node(4, "staticText", depth: 3, label: "ミニマルデザイン腕時計", 120, 212, 226, 16),
            node(5, "button", depth: 3, id: "btn_remove_fashion_5", label: "削除", 346, 204, 48, 48),
        ]
    }

    private func scoped(_ target: FlowLocator, _ containers: String...) -> FlowLocator {
        var locator = target
        locator.scope = containers.map { FlowLocator(id: $0) }
        return locator
    }

    func testNamesTheContainerOnlyWhenItHasNothingUnderIt() {
        let locator = scoped(FlowLocator(id: "btn_remove_fashion_5"), "cart_item_fashion_5")
        XCTAssertEqual(LocatorResolver.childlessScopeContainer(of: locator, in: flattened)?.ref, 3)
        // 入れ子の木では言わない(本当に中に無いだけ)
        XCTAssertNil(LocatorResolver.childlessScopeContainer(of: scoped(FlowLocator(id: "missing"), "cart_item_fashion_5"),
                                                             in: nested))
        // 容器そのものが見つからないときも言わない(別の理由)
        XCTAssertNil(LocatorResolver.childlessScopeContainer(of: scoped(FlowLocator(id: "x"), "no_such_row"), in: flattened))
        // スコープが無ければ言わない
        XCTAssertNil(LocatorResolver.childlessScopeContainer(of: FlowLocator(id: "x"), in: flattened))
    }

    /// 連鎖は外側から辿り、中身の無い最初の段を名指す(外側の容器は中身を持つ)
    func testChainedScopeNamesTheFirstChildlessLevel() {
        let locator = scoped(FlowLocator(id: "btn_remove_fashion_5"), "screen_cart", "cart_item_fashion_5")
        XCTAssertEqual(LocatorResolver.childlessScopeContainer(of: locator, in: flattened)?.identifier, "cart_item_fashion_5")
    }

    private func executor(_ elements: [ElementInfo], isAndroid: Bool = false) -> StepExecutor {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
        return StepExecutor(driver: driver, typeDriver: nil, isAndroid: isAndroid, tunables: RunTunables(), uiFramework: .compose)
    }

    private func message(_ status: StepResult.Status) -> String {
        if case .failed(let text) = status { return text }
        return "\(status)"
    }

    /// 操作: 待ち・送りの案内の代わりに、容器が中身を持たない事実と書き方を言う(待っても出ない)
    func testTapFailureSaysTheContainerHasNothingUnderItInsteadOfWaitAdvice() async {
        let outcome = await executor(flattened).execute(
            FlowStep(action: "tap", locator: scoped(FlowLocator(id: "btn_remove_fashion_5"), "cart_item_fashion_5")))
        let text = message(outcome.status)
        XCTAssertTrue(text.contains("cannot resolve the locator"), text)
        XCTAssertTrue(text.contains("the scope's container #cart_item_fashion_5"), text)
        XCTAssertTrue(text.contains("has nothing under it"), text)
        XCTAssertFalse(text.contains("add waitSeconds"), text)
        XCTAssertEqual(outcome.failureKind, .notFound)
        // 対象そのものは木にある = 似た名前の候補(隣の行)を勧めない(57周目 alocal F1)。理由は容器に中身が無いことを先に言う
        XCTAssertFalse(text.contains("near matches"), text)
    }

    /// 中身のある容器の外に対象が居る: 「スコープの外」とだけ言い、待ち・送りの案内も近い候補も添えない。検証も同じ(58周目)
    func testTargetOutsideAContainerWithContentSaysSoAndNothingElse() async {
        let locator = scoped(FlowLocator(id: "btn_qty_decrement"), "cart_item_fashion_5")
        for step in [FlowStep(action: "tap", locator: locator), FlowStep(assert: "exists", locator: locator, timeout: 0.2)] {
            let text = message(await executor(nested + [node(6, "button", depth: 1, id: "btn_qty_decrement", label: "数量を減らす",
                                                          114, 400, 48, 48)]).execute(step).status)
            XCTAssertTrue(text.contains("the target itself is in the tree (button #btn_qty_decrement"), text)
            XCTAssertTrue(text.contains("but not inside the scope"), text)
            XCTAssertFalse(text.contains("add waitSeconds"), text)
            XCTAssertFalse(text.contains("add scroll:"), text)
            XCTAssertFalse(text.contains("near matches"), text)
        }
    }

    /// 容器が木に無く、対象は居る: 容器が無いと言い、理由を断定しない(セレクタの誤り / 画面の外 = 送れば出うる)。
    /// 「待っても送っても無駄」と言わない(容器が画面の外なら送れば出る)
    func testScopeContainerMissingButTargetPresent() async {
        let locator = scoped(FlowLocator(id: "btn_remove_fashion_5"), "no_such_row")
        let text = message(await executor(nested).execute(FlowStep(assert: "exists", locator: locator, timeout: 0.2)).status)
        XCTAssertTrue(text.contains("but the scope's container is not"), text)
        XCTAssertTrue(text.contains("the container's selector is wrong"), text)
        XCTAssertTrue(text.contains("off screen and scrolling may bring it into view"), text)
        XCTAssertFalse(text.contains("will not help"), text)
        XCTAssertFalse(text.contains("closing anything"), text)
    }

    /// 操作(tap)の解決失敗でも同じ文(`scopeReasonHint` を直接)。送りの案内を潰す側の文なので、送れば出うる可能性を言い残す
    func testScopeReasonHintKeepsTheOffScreenPossibilityForTap() {
        let step = FlowStep(action: "tap", locator: scoped(FlowLocator(id: "btn_remove_fashion_5"), "no_such_row"))
        let reason = StepExecutor.scopeReasonHint(step, nested, isAndroid: true)
        XCTAssertTrue(reason.contains("off screen and scrolling may bring it into view"), reason)
        XCTAssertFalse(reason.contains("will not help"), reason)
    }

    /// 送りの探索の後に容器も対象も木に無ければ、容器が無いと言う(59周目 iultra F2)。送りの無い操作の理由には含めない(待てば出うる)
    func testSearchSaysTheContainerIsMissingWhenNeitherIsInTheTree() {
        let locator = scoped(FlowLocator(id: "row_sheet_18"), "list_sheet")
        let step = FlowStep(action: "tap", locator: locator)
        let search = StepExecutor.searchScopeHint(step, nested, isAndroid: false)
        XCTAssertTrue(search.contains("the scope's container is not in the tree after the search either"), search)
        XCTAssertEqual(StepExecutor.scopeReasonHint(step, nested, isAndroid: false), "", "送りの無い経路では言わない")
        // 容器が木にあれば言わない(従来の案内のまま)
        XCTAssertEqual(StepExecutor.searchScopeHint(FlowStep(action: "tap", locator: scoped(FlowLocator(id: "missing"), "cart_item_fashion_5")),
                                                    nested, isAndroid: false), "")
        // スコープの無いロケータでは言わない
        XCTAssertEqual(StepExecutor.searchScopeHint(FlowStep(action: "tap", locator: FlowLocator(id: "missing")), nested, isAndroid: false), "")
    }

    /// 送りの探索の失敗も、スコープの理由があればそれだけを言う(58周目 im4 F3: withScrollRight の中で「withScrollRight で包め」と循環した)
    func testScrollSearchFailureSaysOnlyTheScopeReason() {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3)
        result.stoppedUnmoving = true
        result.directionMatchedScrollFrameCandidate = "#stab_row"
        result.scopeHint = " (the scope's container #stab_row is in the tree but has nothing under it)"
        var step = FlowStep(action: "tap", locator: scoped(FlowLocator(id: "stab_10"), "stab_row"))
        step.direction = "left"
        let text = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertTrue(text.contains("has nothing under it"), text)
        XCTAssertFalse(text.contains("withScroll"), text)
        XCTAssertFalse(text.contains("waitSeconds"), text)
        // 理由が無ければ従来どおり
        result.scopeHint = ""
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("withScroll"))
    }

    /// スコープの外にも対象が無ければ、従来どおり似た名前の候補を挙げる
    func testNearMatchesStayWhenTheTargetIsNowhere() async {
        let outcome = await executor(flattened).execute(
            FlowStep(action: "tap", locator: scoped(FlowLocator(id: "btn_remove"), "cart_item_fashion_5")))
        let text = message(outcome.status)
        XCTAssertTrue(text.contains("near matches"), text)
        XCTAssertFalse(text.contains("the target itself is in the tree"), text)
    }

    /// 検証(exist)の失敗にも添える
    func testExistFailureSaysTheContainerHasNothingUnderIt() async {
        let outcome = await executor(flattened).execute(
            FlowStep(assert: "exists", locator: scoped(FlowLocator(id: "btn_remove_fashion_5"), "cart_item_fashion_5"),
                     timeout: 0.2))
        let text = message(outcome.status)
        XCTAssertTrue(text.contains("element not found"), text)
        XCTAssertTrue(text.contains("has nothing under it"), text)
    }

    /// 中身を持つ容器のスコープで外れたときは言わず、従来の待ちの案内のまま
    func testOrdinaryScopeMissKeepsTheWaitAdvice() async {
        let outcome = await executor(nested).execute(
            FlowStep(action: "tap", locator: scoped(FlowLocator(id: "missing"), "cart_item_fashion_5")))
        let text = message(outcome.status)
        XCTAssertFalse(text.contains("has nothing under it"), text)
        XCTAssertTrue(text.contains("add waitSeconds"), text)
    }

    /// 理由は木の形と OS から言えるものだけ: iOS の入れ物の型だけ CMP の平坦化を言い、葉の型は「中身を持たない型」と言う。
    /// Android では CMP を持ち出さない。例は特定のアプリの id を出さない(56周目 im4 F1・amax F1 = SwiftUI / View のアプリで CMP の説明が出た)
    func testReasonFollowsTheContainerTypeAndPlatform() async {
        let leaf = [
            node(1, "staticText", depth: 5, id: "txt_row_selected", 0, 100, 200, 20),
            node(2, "staticText", depth: 5, id: "row_02", 0, 200, 200, 20),
        ]
        let leafScope = scoped(FlowLocator(id: "row_02"), "txt_row_selected")
        for isAndroid in [false, true] {
            let text = message(await executor(leaf, isAndroid: isAndroid).execute(FlowStep(action: "tap", locator: leafScope)).status)
            XCTAssertTrue(text.contains("has nothing under it"), text)
            XCTAssertTrue(text.contains("it is a staticText, which holds no other elements"), text)
            XCTAssertFalse(text.contains("Compose Multiplatform"), text)
            XCTAssertFalse(text.contains("btn_qty_decrement"), text)
        }
        let groupScope = scoped(FlowLocator(id: "btn_remove_fashion_5"), "cart_item_fashion_5")
        let groupStep = FlowStep(action: "tap", locator: groupScope)
        let ios = StepExecutor.childlessScopeHint(groupStep, flattened, isAndroid: false, framework: .compose)
        XCTAssertTrue(ios.contains("Compose Multiplatform"), ios)
        XCTAssertFalse(ios.contains("btn_qty_decrement"), ios)
        // CMP の事情はアプリが Compose と分かっているときだけ(RN の iOS のスコープの失敗に CMP を挙げていた)。それ以外は事実だけ
        for other: AppUIFramework? in [.reactNative, .swiftUI, .flutter, nil] {
            let text = StepExecutor.childlessScopeHint(groupStep, flattened, isAndroid: false, framework: other)
            XCTAssertTrue(text.contains("has nothing under it"), text)
            XCTAssertFalse(text.contains("Compose Multiplatform"), text)
        }
        let android = message(await executor(flattened, isAndroid: true).execute(FlowStep(action: "tap", locator: groupScope)).status)
        XCTAssertTrue(android.contains("has nothing under it"), android)
        XCTAssertFalse(android.contains("Compose Multiplatform"), android)
    }

    /// scopeReasonHint / searchScopeHint の呼び手は executor の uiFramework を渡す(渡し忘れ = iOS で無条件に CMP の文を避ける側へ倒れるのでなく、
    /// 常に「Compose と分からない」扱いで CMP の文が出ない)
    func testScopeHintCallersPassTheExecutorsFramework() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var calls = 0
        for file in ["Actions", "Assert", "ScrollSearch", "ScrollSearchMessages"] {
            let text = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+\(file).swift"), encoding: .utf8)
            for line in text.split(separator: "\n") where (line.contains("Self.scopeReasonHint(") || line.contains("Self.searchScopeHint("))
                && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                calls += 1
                XCTAssertTrue(line.contains("framework: uiFramework"), "\(file): \(line)")
            }
        }
        XCTAssertEqual(calls, 5)
    }

    /// 始点が幕の上だった探索の失敗文は、始点の注記(`pendingScrollFrameNote`)を括弧書きでもう1回足さない
    /// (`scrimStartStopped` が同じ事実を言う。`ScrollSearchVerdict.scrimStartStopped` の1行目は事実だけ・対処は次の行)
    func testScrimStartNoteIsNotAppendedAgainToTheFailureText() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
        XCTAssertTrue(text.contains(#"let why = result.startedOnScrim != nil ? "" : (pendingScrollFrameNote.map"#))
        for stillOnScreen in [false, true] {
            let split = FailureTextLayout.splitRemedy(ScrollSearchVerdict.scrimStartStopped(name: "#scrim", stillOnScreen: stillOnScreen, hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)))
            XCTAssertFalse(split.fact.contains("scrollFrame:"), "対処は次の行: \(split.fact)")
            XCTAssertFalse(split.remedyLines.isEmpty)
        }
    }

    /// 探索の始めの木に送れる一覧が無い(一覧の無いシート・メニュー・ダイアログ)なら、幕・覆いの文は scrollFrame: を勧めない
    /// (名指す相手が無い。E2EX-Android のアクションシート・E2EX-RN のメニュー・Flutter の AlertDialog の Dismiss)。一覧があれば勧める
    func testScrimAndCoverTextsOfferScrollFrameOnlyWhenTheTreeHasAList() {
        for stillOnScreen in [false, true] {
            XCTAssertTrue(ScrollSearchVerdict.scrimStartStopped(name: "#scrim", stillOnScreen: stillOnScreen, hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
            let none = ScrollSearchVerdict.scrimStartStopped(name: "#scrim", stillOnScreen: stillOnScreen, hasList: false, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up))
            XCTAssertFalse(none.contains("scrollFrame:"), none)
            XCTAssertTrue(none.contains("close"), none)
        }
        XCTAssertTrue(ScrollStartCover.startNote(name: "#touch_outside", hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
        XCTAssertFalse(ScrollStartCover.startNote(name: "#touch_outside", hasList: false, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
        XCTAssertTrue(ScrollStartCover.outsideWindowNote(hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
        XCTAssertFalse(ScrollStartCover.outsideWindowNote(hasList: false, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("scrollFrame:"))
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
        }
        let row = ElementInfo(ref: 1, type: "button", identifier: "action_sheet_camera", label: "Camera", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 600, width: 400, height: 60), depth: 1)
        let list = ElementInfo(ref: 2, type: "other", identifier: "rows", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 400, width: 400, height: 400), depth: 1, scrollable: true)
        // 払いが閉じていない幕に落ちた回は待ちも勧めない(待っても払いは幕に落ちる)。幕が閉じた回の文は待ちを残す(変異の検出に要る)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "zz"), direction: "up", maxSwipes: 2)
        var landed = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 2)
        landed.stoppedUnmoving = true; landed.startedOnScrim = "clickable \"Dismiss\""; landed.scrimStillOnScreen = true
        XCTAssertFalse(StepExecutor.scrollNotFoundMessage(step, landed, defaultMaxSwipes: 8).contains("waitSeconds:"))
        landed.scrimStillOnScreen = false
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, landed, defaultMaxSwipes: 8).contains("waitSeconds:"))
        XCTAssertFalse(ScrollStartCover.treeHasList(tree([row])))
        XCTAssertTrue(ScrollStartCover.treeHasList(tree([row, list])))
    }
}
