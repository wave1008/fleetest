// 塗り順の無い Android の木で、アプリの VM サービスが手前と答えた覆いが中心に残る対象は撃たずに断る(DR-262)。
// 破ると: 横向きの Flutter で畳んだシートの裏の行への tap(scroll:) が、シートの題名を押して注記付きの ✅(E2EY-Flutter・DSL 2/2・MCP 6/6)

import XCTest
@testable import FTCore

final class SemanticsConfirmedCoverTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func el(_ ref: Int, _ id: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: 100), depth: 1)
    }

    /// `between` = 奥と手前の間に描かれる要素(手前の要素を包むシートの本体)
    private func executor(front: ElementInfo, back: ElementInfo, between: [ElementInfo] = [], framework: AppUIFramework) -> StepExecutor {
        let driver = FakeAppDriver(name: "p", log: CallLog())
        let order = [back] + between + [front]
        driver.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: "SemanticsNode#0\n" + order.map { " ├─SemanticsNode#\($0.ref + 10)\n" }.joined(),
            nodes: order.map { .init(ref: $0.ref, semanticsId: $0.ref + 10, cx: $0.frame.centerX, cy: $0.frame.centerY) },
            reason: nil)
        return StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: framework)
    }

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                         keyboardShown: false, keyboardFrame: nil)
    }

    private var row: ElementInfo { el(1, "row_main_12", y: 300) }
    private var sheet: ElementInfo { el(2, "txt_mini_title", y: 320) }

    /// 対象が覆いより木で後ろに並ぶ形(横向きの下のタブの裏のボタン)でも、押せる覆いが中心にあればアプリに聞いて断る
    func testAPressableListedBeforeTheTargetIsConfirmedWhenTheAppDrawsItInFront() async {
        let tab = el(1, "tab_home", y: 320), button = el(2, "btn_change", y: 300)
        let sut = executor(front: tab, back: button, framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(button, in: snapshot([tab, button]))
        XCTAssertEqual(cover?.identifier, "tab_home")
        guard case .refuse = await sut.coveredTouchPlan(button, in: snapshot([tab, button]), step: FlowStep(action: "tap")) else {
            return XCTFail("手前のタブを押してしまう")
        }
    }

    /// 下のタブの裏の入力欄も同じ(欄は押せる部品として数える)
    func testATextFieldUnderAnotherPartIsRefusedToo() async {
        let tab = el(1, "tab_home", y: 320)
        let field = ElementInfo(ref: 2, type: "textField", identifier: "field_password", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 300, width: 400, height: 100), depth: 1)
        let sut = executor(front: tab, back: field, framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(field, in: snapshot([tab, field]))
        XCTAssertEqual(cover?.identifier, "tab_home")
    }

    func testAPressableListedBeforeTheTargetButDrawnBehindIsNotACover() async {
        let background = el(1, "card", y: 320), button = el(2, "btn_change", y: 300)
        let sut = executor(front: button, back: background, framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(button, in: snapshot([background, button]))
        XCTAssertNil(cover)
    }

    /// 画像・文字の上の透明な押せる層、同じ枠に重ねた受け手、無効なボタンは断る根拠にしない(注記に止める)
    func testALayerThatIsNotASeparatePartIsNotedNotRefused() async {
        func element(_ ref: Int, _ type: String, _ id: String?, x: Double = 0, y: Double, width: Double = 400,
                     enabled: Bool = true) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                        enabled: enabled, frame: FTRect(x: x, y: y, width: width, height: 100), depth: 1)
        }
        let layer = element(1, "button", "ink_layer", y: 280)
        let cases: [(String, ElementInfo, ElementInfo)] = [
            ("文字の上の層", layer, element(2, "staticText", "title_a", x: 40, y: 300, width: 100)),
            ("同じ枠の受け手", element(1, "button", "ink_layer", x: 0.4, y: 300), element(2, "textField", "date_field", y: 300)),
            ("余白つきの欄を丸ごと含む名前の無い受け手", ElementInfo(ref: 1, type: "button", identifier: nil, label: nil, value: nil, placeholder: nil,
                enabled: true, frame: FTRect(x: 0, y: 290, width: 400, height: 120), depth: 1), element(2, "textField", "date_field", y: 300)),
            ("無効なボタン", element(1, "button", "ink_layer", y: 280, enabled: false), element(2, "button", "buy", y: 300)),
        ]
        for (name, cover, target) in cases {
            let sut = executor(front: cover, back: target, framework: .flutter)
            let snap = snapshot([cover, target])
            guard case .none = await sut.coveredTouchPlan(target, in: snap, step: FlowStep(action: "tap")) else {
                XCTFail("\(name): 断った"); continue
            }
            XCTAssertTrue(sut.noteCodesThisStep.contains(.frontPressableNotRefused), name)
            let note = sut.readerNotesText() ?? ""
            guard cover.identifier != nil else { continue }
            XCTAssertTrue(note.contains("#ink_layer is drawn in front of the center of"), "\(name): \(note)")
        }
    }

    func testCoverTheAppDrawsInFrontIsConfirmed() async {
        let sut = executor(front: sheet, back: row, framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(row, in: snapshot([row, sheet]))
        XCTAssertEqual(cover?.identifier, "txt_mini_title")
    }

    func testCoverBehindIsNotConfirmed() async {
        let sut = executor(front: row, back: sheet, framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(row, in: snapshot([row, sheet]))
        XCTAssertNil(cover)
    }

    func testTouchUnderAConfirmedCoverIsRefused() async {
        let sut = executor(front: sheet, back: row, framework: .flutter)
        guard case .refuse(let message) = await sut.coveredTouchPlan(row, in: snapshot([row, sheet]), step: FlowStep(action: "tap")) else {
            return XCTFail("覆いが手前と答えられたのに撃つ")
        }
        XCTAssertTrue(message.contains("#txt_mini_title"), message)
        XCTAssertTrue(message.contains("nothing was touched"), message)
    }

    /// 押せるシートの中の文字は覆い(実測: 畳んだシートの題名 #txt_mini_title は clickable の子 = 上を押して奥の行が選ばれなかった)。
    /// 木の形は横向きの E2EY-Flutter の畳んだシート(list_queue > scroll > mini_player > clickable > 題名)で、行は丸ごとシートの下
    /// (枠の包含ではシートが行の祖先に見える形)
    func testATextCoverInsideAClickableSheetIsACover() async {
        func box(_ ref: Int, _ type: String, _ id: String?, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 300, width: 400, height: 140), depth: depth)
        }
        let underRow = ElementInfo(ref: 1, type: "button", identifier: "row_main_12", label: "row", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 320, width: 400, height: 100), depth: 1)
        let sheetTitle = ElementInfo(ref: 7, type: "staticText", identifier: "txt_mini_title", label: "title", value: nil, placeholder: nil,
                                     enabled: true, frame: FTRect(x: 20, y: 350, width: 300, height: 40), depth: 5)
        var scroll = box(4, "scrollView", nil, depth: 2); scroll.scrollable = true
        var body = box(6, "other", nil, depth: 4); body.clickable = true
        let sheetTree = [box(3, "other", "list_queue", depth: 1), scroll, box(5, "other", "mini_player", depth: 3), body, sheetTitle]
        let sut = executor(front: sheetTitle, back: underRow, between: Array(sheetTree.dropLast()), framework: .flutter)
        let elements = [underRow] + sheetTree
        let cover = await sut.semanticsConfirmedCover(underRow, in: snapshot(elements))
        XCTAssertEqual(cover?.identifier, "txt_mini_title")
    }

    /// 名指しを抑えた組の答えが押せない文字を手前と言ったときも、その下の手前のスクロール容器は覆いに数える
    func testBareTextCoverFallsBackToTheFrontScroll() async {
        let title = ElementInfo(ref: 2, type: "staticText", identifier: "txt_mini_title", label: "title", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 320, width: 400, height: 100), depth: 1)
        let sut = executor(front: frontScroll, back: row, between: [title], framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(row, in: snapshot([row, title, frontScroll]))
        XCTAssertEqual(cover?.identifier, "sheet_scroll")
    }

    /// 名指しを抑えた組の答えが候補を奥と言った(覆いなし)ときも、手前のスクロール容器は覆いに数える
    func testCandidateFoundBehindFallsBackToTheFrontScroll() async {
        let sut = executor(front: frontScroll, back: sheet, between: [row], framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(row, in: snapshot([row, sheet, frontScroll]))
        XCTAssertEqual(cover?.identifier, "sheet_scroll")
    }

    private var frontScroll: ElementInfo {
        var e = ElementInfo(ref: 4, type: "scrollView", identifier: "sheet_scroll", label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 0, y: 250, width: 400, height: 500), depth: 1)
        e.scrollable = true
        return e
    }

    /// 押せる要素に包まれていない手前の文字は覆いに数えない(IgnorePointer の文字はタッチを奥へ通しうる = 塗り順は当たり判定ではない)
    func testABareTextInFrontIsNotACover() async {
        let title = ElementInfo(ref: 2, type: "staticText", identifier: "txt_mini_title", label: "title", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 320, width: 400, height: 100), depth: 1)
        let sut = executor(front: title, back: row, framework: .flutter)
        let cover = await sut.semanticsConfirmedCover(row, in: snapshot([row, title]))
        XCTAssertNil(cover)
        guard case .none = await sut.coveredTouchPlan(row, in: snapshot([row, title]), step: FlowStep(action: "tap")) else {
            return XCTFail("素通しでありうる文字で断った")
        }
    }

    /// depth では直前の押せる行の子に見えても、木に出した祖先の数(keptDepth)で子でない素の文字は覆いに数えない
    /// (depth は出さなかった入れ物も数える = シートの入れ物を木に出さない画面)
    func testABareTextAfterAnUnrelatedPressableRowIsNotACover() async {
        var otherRow = ElementInfo(ref: 3, type: "button", identifier: "row_main_11", label: "row11", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 200, width: 400, height: 100), depth: 5)
        otherRow.keptDepth = 2
        var target = row; target.depth = 5; target.keptDepth = 2
        var badge = ElementInfo(ref: 2, type: "staticText", identifier: "txt_badge", label: "badge", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 320, width: 400, height: 100), depth: 7)
        badge.keptDepth = 1
        let elements = [target, otherRow, badge]
        XCTAssertFalse(TapTargetGeometry.receivesTouchesItself(badge, in: elements, target: target))
        XCTAssertTrue(TapTargetGeometry.ancestors(of: badge, in: elements).contains { $0.ref == otherRow.ref },
                      "前提: depth では直前の行が祖先に見える形")
    }

    /// 欄の操作(消去・打鍵)の断りはこの段では掛けない(`coveredFieldRefusal` が焦点を見て掛ける)
    func testClearingUnderAConfirmedCoverIsNotRefused() async {
        let sut = executor(front: sheet, back: row, framework: .flutter)
        for action in ["clearInput", "type"] {
            guard case .none = await sut.coveredTouchPlan(row, in: snapshot([row, sheet]), step: FlowStep(action: action)) else {
                return XCTFail("\(action) を座標のタッチとして断った")
            }
        }
    }

    /// 半分のシートの裏から送り出した行の中心が、シートの行の無い帯(題名とその下)に残った形(縦向きの E2EY-Flutter の Android・
    /// MCP で採った実物の木)。中心の上はシートの一覧の入れ物(押せない)・その中のスクロール容器・題名(押せない文字)だけで、
    /// 帯でも題名の上でも、押すとタッチはシートのスクロール容器が受けて裏の行は選ばれなかった(デバイスで3点を押して確かめた)。
    /// 破ると: 送った後の確かめが「外れた」と言い、シートの空きを押して ✅
    /// `orderRefs` = 答えの前順(奥 → 手前)を ref で与える(省くと `sheetInFront` の並び)。載せない ref は答えに順位が無い
    private func halfSheetBand(sheetInFront: Bool, targetY: Double = 1736, framework: AppUIFramework = .flutter,
                               orderRefs: [Int]? = nil, innerWrappers: Bool = false)
        -> (StepExecutor, SnapshotResponse, ElementInfo, FakeAppDriver) {
        // depth / keptDepth / z / clickable / scrollable は `fleetest snapshot --json` で採った実物の値
        func node(_ ref: Int, _ type: String, _ id: String?, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                  depth: Int, kept: Int, z: Int, clickable: Bool = false, scrollable: Bool = false) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: depth)
            e.keptDepth = kept; e.z = z
            if clickable { e.clickable = true }
            if scrollable { e.scrollable = true }
            return e
        }
        let mainScroll = node(5, "scrollView", nil, 0, 492, 1280, 2364, depth: 10, kept: 0, z: 14, scrollable: true)
        let otherRow = node(13, "button", "row_main_09", 0, targetY - 168, 1280, 168, depth: 12, kept: 1, z: 42, clickable: true)
        let target = node(14, "button", "row_main_10", 0, targetY, 1280, 168, depth: 12, kept: 1, z: 43, clickable: true)
        // innerWrappers: 入れ物と容器の間に、枠の違う id つき(31)と同じ枠の id なし(32)を挟む(名指しは近い方からの同じ枠・id つき)
        let listQueue = node(21, "other", "list_queue", 0, 1674, 1280, 1182, depth: innerWrappers ? 8 : 9, kept: 0, z: 11)
        let wrappers = innerWrappers
            ? [node(31, "other", "sheet_body", 0, 1700, 1280, 1156, depth: 9, kept: 1, z: 12), node(32, "other", nil, 0, 1674, 1280, 1182, depth: 10, kept: 1, z: 13)]
            : []
        let sheetScroll = node(22, "scrollView", nil, 0, 1674, 1280, 1182, depth: 11, kept: 1, z: 32, scrollable: true)
        let queueRows = (0..<3).map {
            node(23 + $0, "button", "queue_row_0\($0)", 0, 1866 + Double($0) * 168, 1280, 168, depth: 13, kept: 2, z: 56 + $0, clickable: true)
        }
        let title = node(29, "staticText", "txt_player_title", 48, 1739, 1088, 63, depth: 11, kept: 1, z: 33)
        let collapse = node(30, "button", "btn_player_collapse", 1136, 1698, 144, 144, depth: 11, kept: 1, z: 34, clickable: true)
        let back = [mainScroll, otherRow, target]
        let front = [listQueue] + wrappers + [sheetScroll] + queueRows + [title, collapse]
        let elements = back + front
        let byRef = Dictionary(uniqueKeysWithValues: elements.map { ($0.ref, $0) })
        let order = orderRefs.map { $0.compactMap { byRef[$0] } } ?? (sheetInFront ? back + front : front + back)
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: "SemanticsNode#0\n" + order.map { " ├─SemanticsNode#\($0.ref + 100)\n" }.joined(),
            nodes: order.map { .init(ref: $0.ref, semanticsId: $0.ref + 100, cx: $0.frame.centerX, cy: $0.frame.centerY) },
            reason: nil)
        let sut = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: framework)
        let snap = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856), elements: elements,
                                    truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
        return (sut, snap, target, driver)
    }

    func testCentreLeftUnderTheSheetsEmptyBandIsStillCovered() async {
        let (sut, snap, target, _) = halfSheetBand(sheetInFront: true)
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertEqual(cover?.identifier, "list_queue")
        XCTAssertTrue(sut.noteCodesThisStep.contains(.occluderOrderFromSemantics))
        guard case .refuse(let message) = await sut.coveredTouchPlan(target, in: snap, step: FlowStep(action: "tap")) else {
            return XCTFail("シートのスクロール容器が手前と答えられた帯の上で撃つ")
        }
        XCTAssertTrue(message.contains("#list_queue"), message)
        XCTAssertTrue(message.contains("nothing was touched"), message)
    }

    /// 答えがシートを奥と言うなら覆いに数えない(手前は答えだけで決める)
    func testSheetScrollBehindTheTargetIsNotACover() async {
        let (sut, snap, target, _) = halfSheetBand(sheetInFront: false)
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertNil(cover)
    }

    /// 中心がシートの上(スクロール容器の外)へ出れば覆いではなく、答えも聞かない(普通のタップに往復を足さない)
    func testCentreAboveTheSheetIsNotCovered() async {
        let (sut, snap, target, driver) = halfSheetBand(sheetInFront: true, targetY: 1400)
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertNil(cover)
        XCTAssertEqual(driver.semanticsOrderCalls, 0)
    }

    /// 中心が押せない題名の上(実物の木では題名は覆いの候補にならない = 帯と同じ経路)でも、その下の手前のスクロール容器が受ける
    func testCentreOnTheSheetsTitleIsStillCovered() async {
        let (sut, snap, target, _) = halfSheetBand(sheetInFront: true, targetY: 1686)  // 中心 1770 = 題名 1739..1802
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertEqual(cover?.identifier, "list_queue")
    }

    /// 名指しはスクロール容器と同じ枠で id のある一番近い入れ物(枠の違う id つき・同じ枠の id なしは飛ばす)
    func testCoverIsNamedByTheSameFrameIdentifiedWrapper() async {
        let (sut, snap, target, _) = halfSheetBand(sheetInFront: true, innerWrappers: true)
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertEqual(cover?.identifier, "list_queue")
    }

    /// 帯の経路で答えが無くても注記 `semantics-order-unavailable` は立てない(名指しを抑えた事実ではない)。聞いた足跡は残す
    func testUnavailableAnswerOnTheBandPathIsNotNoted() async {
        let (sut, snap, target, driver) = halfSheetBand(sheetInFront: true)
        driver.semanticsOrderAnswer = SemanticsOrderResponse(dump: nil, nodes: nil, reason: SemanticsOrderReason.noVMService)
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertNil(cover)
        XCTAssertEqual(driver.semanticsOrderCalls, 1)
        XCTAssertFalse(sut.noteCodesThisStep.contains(.semanticsOrderUnavailable))
    }

    /// 答えに順位の無いスクロール容器は手前と数えない(分からないを覆いに畳まない)
    func testScrollContainerWithoutARankIsNotACover() async {
        // シートのスクロール容器(22)だけ答えに載せない
        let (sut, snap, target, _) = halfSheetBand(sheetInFront: true, orderRefs: [5, 13, 14, 21, 23, 24, 25, 29, 30])
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertNil(cover)
    }

    /// Flutter でなければ(Compose・判定不明)帯の経路で答えを聞かない(VM サービスの答えは Flutter の debug だけ)
    func testNonFlutterAppIsNotAsked() async {
        let (sut, snap, target, driver) = halfSheetBand(sheetInFront: true, framework: .compose)
        let cover = await sut.semanticsConfirmedCover(target, in: snap)
        XCTAssertNil(cover)
        XCTAssertEqual(driver.semanticsOrderCalls, 0)
        XCTAssertFalse(sut.noteCodesThisStep.contains(.semanticsOrderUnavailable))
    }

    /// 対象の中身のスクロール容器(カードの中の横の棚)は、手前に描かれていても覆いではない(系譜の内)
    func testOwnInnerShelfIsNotACover() async {
        func node(_ ref: Int, _ type: String, _ id: String?, _ y: Double, _ h: Double, depth: Int, scrollable: Bool = false,
                  clickable: Bool = false) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: h), depth: depth)
            if scrollable { e.scrollable = true }
            if clickable { e.clickable = true }
            return e
        }
        let list = node(1, "scrollView", nil, 0, 800, depth: 1, scrollable: true)
        let card = node(2, "button", "card_01", 100, 300, depth: 2, clickable: true)
        let shelf = node(3, "scrollView", nil, 150, 200, depth: 3, scrollable: true)
        let chip = node(4, "button", "chip_01", 160, 100, depth: 4, clickable: true)
        let elements = [list, card, shelf, chip]
        let driver = FakeAppDriver(name: "p", log: CallLog())
        driver.semanticsOrderAnswer = SemanticsOrderResponse(
            dump: "SemanticsNode#0\n" + elements.map { " ├─SemanticsNode#\($0.ref + 100)\n" }.joined(),
            nodes: elements.map { .init(ref: $0.ref, semanticsId: $0.ref + 100, cx: $0.frame.centerX, cy: $0.frame.centerY) },
            reason: nil)
        let sut = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
        let snap = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements,
                                    truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
        let cover = await sut.semanticsConfirmedCover(card, in: snap)
        XCTAssertNil(cover)
        XCTAssertEqual(driver.semanticsOrderCalls, 0)  // 系譜の内の容器だけなら聞かない
    }

    func testTouchOverACoverBehindIsNotRefused() async {
        let sut = executor(front: row, back: sheet, framework: .flutter)
        guard case .none = await sut.coveredTouchPlan(row, in: snapshot([row, sheet]), step: FlowStep(action: "tap")) else {
            return XCTFail("奥の要素で断った")
        }
    }
}
