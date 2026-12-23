// 読み返しが目標にする値の採り直し(`StepExecutor.readbackTarget`。2026-08-13)。
//
// witness: E2E-CMP の `#field_single` は空のとき value="単一行"(ヒント)を返し `placeholder` を
// 出さないので、`expected = 撃つ前の値 + 本文` が最初から偽になる。plan は必ず `.unverifiable` へ
// 落ち、**追送も打ち直しも走らないまま受理される**(読み返しの砦が丸ごと外れる)。
// 偽であることは自前の E2E が毎回証明していた —— 同じシナリオの次の行
// `textIs "#txt_echo_length" == "len=8"` が通るのに、注記は "単一行hello123"(11文字)を予告していた。

import XCTest
@testable import FTCore

final class TypeReadbackTargetTests: XCTestCase {

    private func node(_ type: String, id: String?, value: String? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: 287, width: 370, height: 56), depth: 1)
    }

    /// Flutter: 同じ枠に id 付きの other が重なっても、id の無い欄の値を読める(複数候補 = 検証不能に落ちない)
    func testIdlessFieldIsReadPastTheOverlappingOuterNode() {
        let field = node("textField", id: nil)
        let tree = [node("other", id: "field_number"), node("textField", id: nil, value: "123")]
        XCTAssertEqual(TypeReadback.value(of: field, in: tree), "123")
        XCTAssertEqual(TypeReadback.match(of: field, in: tree)?.value, "123")
    }

    func testIdlessFieldsSharingAFrameStayAmbiguous() {
        let tree = [node("textField", id: nil, value: "a"), node("textField", id: nil, value: "b")]
        XCTAssertNil(TypeReadback.value(of: tree[0], in: tree))
    }

    func testLeftTheTreeNeedsAnIdentifierThatIsGone() {
        XCTAssertTrue(TypeReadback.leftTheTree(node("textView", id: "field_fruit"), in: [node("other", id: "x")]))
        XCTAssertFalse(TypeReadback.leftTheTree(node("textView", id: "x"), in: [node("other", id: "x")]))
        XCTAssertFalse(TypeReadback.leftTheTree(node("other", id: nil), in: []), "id も型も手掛かりが無ければ言えない")
    }

    /// 包みの中の id の無い欄は枠が動くと引けない。入力欄が木に1つも残っていないときだけ居なくなったと言う
    func testLeftTheTreeForAnIdlessFieldNeedsNoInputLeftInTheTree() {
        XCTAssertTrue(TypeReadback.leftTheTree(node("textField", id: nil), in: [node("other", id: "inputView")]))
        XCTAssertFalse(TypeReadback.leftTheTree(node("textField", id: nil), in: [node("secureTextField", id: "x")]))
    }

    /// 注記は入力欄に従えない対処(textIs)・一覧へ切り替わった断定を言わず、事実と valueIs の確かめ方を言う
    func testTargetLeftTreeNoteStatesTheFactAndAFollowableNextStep() {
        let note = TypeReadback.targetLeftTreeNote
        XCTAssertFalse(note.contains("textIs"), note)
        XCTAssertFalse(note.contains("read-only"), note)
        XCTAssertTrue(note.contains("valueIs"), note)
        XCTAssertEqual(StepNote.typeTargetLeftTree.text, note)
    }

    /// **witness**: ヒントが value に載る欄。撃った文字だけが残っていたら目標を採り直す
    func testFallsBackToTypedTextWhenThePriorValueWasHintText() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "単一行hello123", typedOnly: "hello123",
                                        actual: "hello123"),
            "hello123")
    }

    /// 採り直した目標で**追送が復活する**(ここが本題 —— 受理されるかどうかではなく、修復が走るか)
    func testFallbackRestoresTheResendRepair() {
        let target = StepExecutor.readbackTarget(expected: "単一行hello123", typedOnly: "hello123",
                                                 actual: "hello")
        XCTAssertEqual(target, "hello123")
        XCTAssertEqual(TypeReadback.plan(expected: target, actual: "hello"), .resend("123"))
        // 採り直さないとどうなるか(v104 から `.retype` = **ヒント文字列ごと打ち込む**側に倒れる。
        // だから readbackTarget は前方一致の説明を部分列の説明より先に採る)
        XCTAssertEqual(TypeReadback.plan(expected: "単一行hello123", actual: "hello"), .retype)
    }

    /// **前方一致の説明は部分列(.retype)の説明に勝つ**: 撃った文字が丸ごと入っている
    /// (`typedOnly` で `.done`)のに、ヒント付きの `expected` の部分列でもある形
    func testPrefersThePrefixExplanationOverARetype() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "hinthello", typedOnly: "hello", actual: "hello"),
            "hello")
        XCTAssertEqual(TypeReadback.plan(expected: "hinthello", actual: "hello"), .retype,
                       "前提: expected 側は .retype になる(ならないならこのテストは何も判別していない)")
    }

    /// 両方が `.retype` なら既定の `expected`(撃つ前の値が実在で、追記の途中が落ちた形)
    func testKeepsExpectedWhenBothTargetsNeedARetype() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "zzabc", typedOnly: "abc", actual: "ac"),
            "zzabc")
    }

    /// `expected` では説明できず `typedOnly` の部分列にはなる形は `typedOnly` を打ち直す
    func testFallsBackToTypedOnlyRetypeWhenExpectedCannotExplainTheValue() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "単一行hello", typedOnly: "hello", actual: "hlloX"),
            "単一行hello", "どちらも説明できないなら expected のまま")
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "ab", typedOnly: "hello", actual: "hllo"),
            "hello")
    }

    // ---- 打ち直し(.retype)の実経路 ----

    /// **witness**: E2E-RN の `hello123` → `hllo123`。中央の欠落は clearInput + 全文打ち直しで
    /// 埋まり、ステップは緑・注記 `type-retyped` が立つ
    func testTypeStepRetypesAfterAMidStringDrop() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.typeRetyped), "\(outcome.notes)")
        XCTAssertEqual(driver.clears, 1)
        XCTAssertEqual(driver.typedTexts, ["hello123", "hello123"])
    }

    /// **上限(`TypeReadback.maxRetypes`)**: 打ち直しても同じ形で欠ける欄(英字を捨てる数字欄)は
    /// アプリ側の加工なので、1回打ち直したら v104 より前と同じく受理する(停滞 → 失敗にしない)
    func testTypeStepStopsRetypingWhenTheFieldKeepsDroppingTheSameCharacters() async {
        let driver = ReadbackSequenceDriver(values: ["", "12", "12", "12", "12", "12"])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "a1b2"))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.clears, TypeReadback.maxRetypes)
        XCTAssertEqual(driver.typedTexts.count, TypeReadback.maxRetypes + 1)
        // 諦めた事実は打ち直した事実と別の注記で残す(読む側が打鍵の落ちと誤帰属しない)
        XCTAssertTrue(outcome.notes.contains(.typeRetypeAbandoned), "\(outcome.notes)")
        XCTAssertTrue(outcome.notes.contains(.typeRetyped), "\(outcome.notes)")
    }

    /// 打ち直しても違う形で欠けたら、重ねずに失敗する(重ねるほど加工する欄の値が壊れる)
    func testTypeStepFailsInsteadOfRetypingAgainWhenTheShapeChanged() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "helo123", "helo123"])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.clears, TypeReadback.maxRetypes)
        XCTAssertFalse(outcome.notes.contains(.typeRetypeAbandoned), "\(outcome.notes)")
    }

    /// **DR-322**: in-app が消さない欄(Flutter)の打ち直しは、消えたと確かめられなければ全文を送り直さない(二重入力)
    func testRetypeDoesNotTypeWhenTheInAppClearLeftTheValue() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"], clearEmptiesField: false)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["hello123"], "打ち直しの type を撃たない")
        let entry = outcome.trace.first { $0.stage == StepTraceStage.typeRetypeClear.rawValue }
        XCTAssertEqual(entry?.facts["outcome"], "residual", "\(outcome.trace)")
        XCTAssertEqual(entry?.facts["before"], "hllo123", "\(outcome.trace)")
        XCTAssertEqual(entry?.facts["via"], "in-app", "XCUITest が無い回は XCUITest で消したと書かない \(outcome.trace)")
    }

    /// 消した後の木で欄を引き直せなければ、前の木の ref へ全文を送らない(組み替わった表の別の要素へ入る)
    func testRetypeDoesNotTypeWhenTheFieldCannotBeFoundAfterClearing() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"], fieldGoneAfterClear: true)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["hello123"], "打ち直しの type を撃たない")
        let entry = outcome.trace.first { $0.stage == StepTraceStage.typeRetypeClear.rawValue }
        XCTAssertEqual(entry?.facts["outcome"], "field-lost", "\(outcome.trace)")
    }

    /// 同じ形で XCUITest(typeDriver)があれば、そちらで消してから打ち直す(DSL の clearInput と同じ回し)
    func testRetypeFallsBackToTheTypeDriverToClear() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"], clearEmptiesField: false)
        let xcui = ReadbackSequenceDriver(values: ["hllo123"], clearEmptiesField: true)
        let outcome = await StepExecutor(driver: driver, typeDriver: xcui, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(xcui.clears, 1)
        XCTAssertEqual(driver.typedTexts, ["hello123", "hello123"])
        let entry = outcome.trace.first { $0.stage == StepTraceStage.typeRetypeClear.rawValue }
        XCTAssertEqual(entry?.facts["via"], "xcuitest", "\(outcome.trace)")
        XCTAssertEqual(entry?.facts["outcome"], "cleared", "\(outcome.trace)")
    }

    /// XCUITest で消しても残るなら打たない
    func testRetypeDoesNotTypeWhenTheTypeDriverClearAlsoLeftTheValue() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"], clearEmptiesField: false)
        let xcui = ReadbackSequenceDriver(values: ["hllo123"], clearEmptiesField: false)
        let outcome = await StepExecutor(driver: driver, typeDriver: xcui, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["hello123"])
    }

    /// XCUITest で消した後の XCUITest の木で欄を引けないときは、in-app の読みで確かめる(確かめずに全文を送らない)
    func testRetypeChecksTheInAppValueWhenTheTypeDriverTreeLosesTheFieldAfterClearing() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"], clearEmptiesField: false)
        let xcui = ReadbackSequenceDriver(values: ["hllo123"], clearEmptiesField: false, fieldGoneAfterClear: true)
        let outcome = await StepExecutor(driver: driver, typeDriver: xcui, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["hello123"], "消えたと確かめられないまま打ち直さない")
        let entry = outcome.trace.first { $0.stage == StepTraceStage.typeRetypeClear.rawValue }
        XCTAssertEqual(entry?.facts["outcome"], "residual", "\(outcome.trace)")
        XCTAssertEqual(entry?.facts["via"], "xcuitest", "\(outcome.trace)")
    }

    /// 打ち直しで欄が説明できない値になったら ok にしない(`123` → `1233` = 消し切れなかった)
    func testTypeStepFailsWhenRetypingBrokeTheField() async {
        let driver = ReadbackSequenceDriver(values: ["", "123", "1233", "1233"])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "1a2b3c"))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
    }

    /// 収束した打ち直しには「諦めた」注記が立たない(逆向き)
    func testConvergedRetypeIsNotMarkedAbandoned() async {
        let driver = ReadbackSequenceDriver(values: ["", "hllo123", "hello123"])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "hello123"))
        XCTAssertFalse(outcome.notes.contains(.typeRetypeAbandoned), "\(outcome.notes)")
    }

    // ---- id が外側の other に付く Flutter の欄・打った後に消える欄(2つの形) ----

    private func type(_ text: String, values: [String], shape: ReadbackSequenceDriver.Shape,
                      onScreen: Bool = false) async -> (StepOutcome, ReadbackSequenceDriver) {
        StepExecutor.typedTextOnScreenOverrideForTesting = { _ in (onScreen, nil) }
        defer { StepExecutor.typedTextOnScreenOverrideForTesting = nil }
        let driver = ReadbackSequenceDriver(values: values, shape: shape)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: text))
        return (outcome, driver)
    }

    /// **witness**: E2EX-CMP の iOS の M3 SearchBar(OI-202 ①)。焦点が立つと value が固定の案内文になり、打った「検索」がその先頭と
    /// 一致して「余分がある」と読まれ、消去と打ち直しを繰り返して赤だった。自分の消去と打ち直しでも値が動かなければ、それ以上
    /// 消さずに画面を見る: 描かれていれば受理(注記)・描かれていなければ打ち直さずに赤
    func testFixedDescriptionStartingWithTheTypedTextIsCheckedOnScreenInsteadOfRetypedForever() async {
        let description = "検索候補は次のとおりです"
        for onScreen in [true, false] {
            StepExecutor.typedTextOnScreenOverrideForTesting = { _ in (onScreen, onScreen ? nil : "not drawn") }
            defer { StepExecutor.typedTextOnScreenOverrideForTesting = nil }
            let driver = ReadbackSequenceDriver(values: ["", description, description, description, description, description])
            let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
                FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "検索"))
            XCTAssertLessThanOrEqual(driver.clears, 1, "onScreen=\(onScreen): 動かない値に消去を繰り返した")
            if onScreen {
                XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
                XCTAssertTrue(outcome.notes.contains(.typeReadbackUnchanged), "\(outcome.notes)")
            } else {
                guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
                XCTAssertTrue(message.contains("not retyped"), message)
            }
        }
    }

    /// 全部捨てられた入力を ok にしない
    func testOverlappingFieldThatDroppedEverythingFails() async {
        let (outcome, driver) = await type("abc", values: ["", "", "", ""], shape: .flutterOverlap(secureAfterTyping: false))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.typedTexts, ["abc", "abc"])
    }

    /// **witness**: E2EY-Flutter の OTP。6 桁そろうとアプリが消費して欄を空にする = 追送するとアプリへ二度目の入力になる
    func testOverlappingFieldConsumedByTheAppIsNotResent() async {
        StepExecutor.typedTextOnScreenOverrideForTesting = { _ in (false, nil) }
        defer { StepExecutor.typedTextOnScreenOverrideForTesting = nil }
        let driver = ReadbackSequenceDriver(values: ["", "", ""], shape: .flutterOverlap(secureAfterTyping: false), screenReactsToTyping: true)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "246810"))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["246810"], "二度打っている")
        XCTAssertTrue(outcome.notes.contains(.typeConsumedByApp), "\(outcome.notes)")
    }

    /// **入力欄そのものへの type も同じ**(E2EY-RN の iOS の OTP 欄: 6 桁で送信して欄を空にする。入力欄そのものの枝が打つ前の木を
    /// 渡し忘れ、足りない分を追送して二度目の入力にしていた)
    func testPlainFieldConsumedByTheAppIsNotResent() async {
        StepExecutor.typedTextOnScreenOverrideForTesting = { _ in (false, nil) }
        defer { StepExecutor.typedTextOnScreenOverrideForTesting = nil }
        let driver = ReadbackSequenceDriver(values: ["", "", ""], shape: .plain, screenReactsToTyping: true)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: "12345678"))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["12345678"], "二度打っている")
        XCTAssertTrue(outcome.notes.contains(.typeConsumedByApp), "\(outcome.notes)")
        // 外の変化の中身が足跡に載る(欄の外の差の件数は両方とも欄ごと載る・キーボードの前後は基準の木を撮った側の申告)
        let entry = outcome.trace.first { $0.stage == StepTraceStage.typeOutsideChange.rawValue }
        XCTAssertNotNil(entry?.facts["removedCount"], "\(outcome.trace)")
        XCTAssertNotNil(entry?.facts["addedCount"], "\(outcome.trace)")
        XCTAssertNotNil(entry?.facts["added"], "\(outcome.trace)")
    }

    /// 外側の要素の空の値を「撃つ前の値」にすると、`12` への `1` が二重入力に見えて消される
    func testOverlappingFieldKeepsItsPriorValue() async {
        let (outcome, driver) = await type("1", values: ["12", "121"], shape: .flutterOverlap(secureAfterTyping: false))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.clears, 0)
        XCTAssertEqual(driver.typedTexts, ["1"])
    }

    /// 焦点で secure に変わる欄は読み返さない(空や伏せ字を読んで追送すると、秘密欄へ二重に打つ)
    func testFieldTurningSecureIsNotResent() async {
        let (outcome, driver) = await type("pw", values: ["", "", ""], shape: .flutterOverlap(secureAfterTyping: true))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["pw"])
    }

    func testTargetLeavingTheTreeIsNotedButNotFailed() async {
        let (outcome, _) = await type("zzz", values: ["", ""], shape: .goneAfterTyping)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertTrue(outcome.notes.contains(.typeTargetLeftTree), "\(outcome.notes)")
    }

    func testFieldStayingInTheTreeIsNotNotedAsGone() async {
        let (outcome, _) = await type("ok", values: ["", "ok"], shape: .plain)
        XCTAssertFalse(outcome.notes.contains(.typeTargetLeftTree), "\(outcome.notes)")
    }

    // ---- 値が入力を映さない欄と、届かなかった入力の判別(E2EX-CMP の 15_検索バー。2026-09-28) ----

    /// `unknown: true` = 画面を見ても分からなかった(OCR そのものが働いていない)
    private func typeStep(values: [String], text: String, onScreen: Bool?, unknown: Bool = false,
                          fact: String? = nil) async -> (StepOutcome, ReadbackSequenceDriver) {
        StepExecutor.typedTextOnScreenOverrideForTesting = unknown ? { _ in (nil, fact) }
            : onScreen.map { visible in { _ in (visible, fact) } }
        defer { StepExecutor.typedTextOnScreenOverrideForTesting = nil }
        let driver = ReadbackSequenceDriver(values: values)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: text))
        return (outcome, driver)
    }

    /// **witness**: M3 SearchBar の iOS は入力欄の value に説明文を出し、打っても動かない。
    /// 追送すると周回ぶん入力が重複した(`ap` → `apapapapap`)。打った文字が欄に描かれていれば受理する
    func testAcceptsWithoutResendingWhenTheTypedTextIsOnScreen() async {
        let hint = "検索候補は次のとおりです"
        let (outcome, driver) = await typeStep(values: [hint, hint, hint, hint], text: "ap", onScreen: true)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["ap"])
        XCTAssertTrue(outcome.notes.contains(.typeReadbackUnchanged), "\(outcome.notes)")
    }

    /// 画面にも無ければ届かなかった側: 追送は1回だけ、それでも動かなければ失敗(緑にしない)
    func testResendsOnceAndFailsWhenNothingArrivedAndNothingIsOnScreen() async {
        let (outcome, driver) = await typeStep(values: ["", "", "", ""], text: "hello", onScreen: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.typedTexts, ["hello", "hello"])
        XCTAssertFalse(outcome.notes.contains(.typeReadbackUnchanged), "\(outcome.notes)")
    }

    /// **OCR そのものが働いていなくて分からないなら追送しない**(届いていれば二重入力)。理由を言って失敗する
    func testDoesNotResendWhenTheScreenCheckCannotTell() async {
        let (outcome, driver) = await typeStep(values: ["", "", "", ""], text: "hello", onScreen: nil, unknown: true,
                                               fact: OCRReaderFact.dead)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.typedTexts, ["hello"], "確かめられないまま追送してはいけない")
        XCTAssertTrue(message.contains("not re-sent"), message)
        XCTAssertTrue(message.contains("OCR read nothing from a built-in image with known text"), message)
    }

    /// 画面を見て読めなかった内訳は失敗の文言に出る(描かれていないのか、読みが成立しなかったのか)
    func testFailureCarriesWhatTheScreenCheckObserved() async {
        let (outcome, _) = await typeStep(values: ["", "", "", ""], text: "hello", onScreen: false,
                                          fact: "reading the field's area ran out of time")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the screen was checked for the typed text:"
            + " reading the field's area ran out of time"), message)
    }

    /// 逆向き: 画面を見ていない失敗(打ち直しても違う形で欠けた形)には画面の話を足さない
    func testFailureWithoutAScreenCheckSaysNothingAboutTheScreen() async {
        let (outcome, _) = await typeStep(values: ["", "hllo123", "helo123", "helo123"], text: "hello123", onScreen: true)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(message.contains("the screen was checked"), message)
    }

    /// **witness**: E2EX-Flutter の数字欄(digitsOnly)への `12a` は `12` で止まる。in-app の type は全文を1回で入れるので、
    /// 一部だけ入って追送しても動かない = アプリの加工。追送は1回だけ・途中の欠けと同じ注記で受理(DR-312)
    func testResendsOnlyOnceAndAcceptsAsTransformWhenPartOfTheTextLanded() async {
        let (outcome, driver) = await typeStep(values: ["", "12", "12", "12", "12"], text: "12a", onScreen: true)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["12a", "a"], "一部が届いた形では画面を見ずに追送し、2回目は撃たない")
        XCTAssertTrue(outcome.notes.contains(.typeRetypeAbandoned), "\(outcome.notes)")
    }

    /// 反例: 1文字も入らず追送しても動かない欄は受理しない(全部捨てられた・届かなかったを値で分けられない)
    func testNothingLandedStillFailsAfterTheResend() async {
        let (outcome, driver) = await typeStep(values: ["", "", "", "", ""], text: "abc", onScreen: false)
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.typedTexts, ["abc", "abc"])
        XCTAssertFalse(outcome.notes.contains(.typeRetypeAbandoned), "\(outcome.notes)")
    }

    /// 逆向き: 末尾の欠落は今までどおり追送で埋まり、注記は立たない
    func testTailDropIsStillRepairedByResending() async {
        let (outcome, driver) = await typeStep(values: ["", "he", "hello"], text: "hello", onScreen: nil)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.typedTexts, ["hello", "llo"])
        XCTAssertFalse(outcome.notes.contains(.typeReadbackUnchanged), "\(outcome.notes)")
    }

    /// **ランナーと共有する純粋関数**(正規化なし)の順序: ヒント欄では本文だけへ採り直し、
    /// 両方が .retype なら expected、どちらでもなければ expected
    func testSharedReadbackTargetOrdering() {
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "hinthello", typedOnly: "hello", actual: "hello"), "hello")
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "hinthello123", typedOnly: "hello123", actual: "hello"), "hello123")
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "abcabc", typedOnly: "abc", actual: "abc"), "abcabc")
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "zzabc", typedOnly: "abc", actual: "ac"), "zzabc")
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "ab", typedOnly: "hello", actual: "hllo"), "hello")
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "単一行12345", typedOnly: "12345", actual: "1-2345"), "単一行12345")
        XCTAssertEqual(TypeReadback.readbackTarget(expected: "abc", typedOnly: "abc", actual: "ab"), "abc")
    }

    /// ホスト側の包みは正規化だけを足す(共有関数を素通しする)—— ゼロ幅文字入りでも同じ答え
    func testHostWrapperOnlyAddsNormalization() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "hint\u{200B}hello", typedOnly: "hello", actual: "hel\u{200B}lo"),
            TypeReadback.readbackTarget(expected: "hinthello", typedOnly: "hello", actual: "hello"))
    }

    /// `maxRetypes` の既定をリテラルで固定する(他のテストが定数経由で書くと既定を1度も通らない)
    func testMaxRetypesIsPinned() {
        XCTAssertEqual(TypeReadback.maxRetypes, 1)
    }

    /// 本当に値が入っていた欄では `expected` のまま(連結は正しい)
    func testKeepsExpectedWhenThePriorValueWasReal() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "oldnew", typedOnly: "new", actual: "oldnew"),
            "oldnew")
    }

    /// **順序の砦**: 撃つ前の値と本文が同じ欄で、追記が届かなかった失敗を `.done` に見せない。
    /// `expected` の plan が修復可能(`.resend`)なので採り直さない
    func testDoesNotHideAFailedAppendWhenPriorEqualsTypedText() {
        let target = StepExecutor.readbackTarget(expected: "abcabc", typedOnly: "abc", actual: "abc")
        XCTAssertEqual(target, "abcabc")
        XCTAssertEqual(TypeReadback.plan(expected: target, actual: "abc"), .resend("abc"))
    }

    /// 撃つ前が空(expected == typedOnly)なら採り直す余地が無い
    func testNoAlternativeWhenTheFieldWasEmpty() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "abc", typedOnly: "abc", actual: "ab"), "abc")
    }

    /// どちらの目標でも説明できない値(自動整形など)は `expected` のまま = 今までどおり諦める
    func testKeepsExpectedWhenNeitherTargetExplainsTheValue() {
        XCTAssertEqual(
            StepExecutor.readbackTarget(expected: "単一行12345", typedOnly: "12345",
                                        actual: "1-2345"),
            "単一行12345")
    }

    // ---- 不可視文字の正規化 ----
    // MCP 側(replaceVerificationNote/appendVerificationNote)は既に
    // FlowMatchMode.normalizeInvisibleCharacters を両辺にかけているが、DSL のこの読み返し経路だけ
    // 素の比較のままだと、見た目が同じ文字列でも不一致になり 8 秒待った末にシナリオが失敗する
    // (MCP は緑・シナリオは赤という食い違い)。readbackTarget は expected/typedOnly/actual の
    // 三者を自前で正規化するので、呼び出し側の正規化有無に関わらずここで検証できる。

    /// ゼロ幅文字が**読み返し値だけ**に混じっていても正規化後は一致として扱う。
    ///
    /// **`actual` の正規化は readbackTarget 自身がやること**を確かめる形にしてある。
    /// アサーション側で `normalizeInvisibleCharacters` を掛けてから `plan` を呼ぶ書き方だと、
    /// テストが production の代わりに正規化してしまい、**production 側の正規化を外しても落ちない**
    /// (変異で実際に生き残った)。ここは正規化していない生の値だけを渡す。
    ///
    /// この組(expected ≠ typedOnly かつ actual が typedOnly と正規化後だけ一致)を選ぶのは、
    /// **戻り値が分岐する唯一の形**だから —— actual を正規化しないと両方の plan が
    /// `.unverifiable` になり `expected` が返る(= 追記が届いていないのに全文一致を期待し続ける)
    func testTreatsInvisibleCharactersInActualAsAMatch() {
        let target = StepExecutor.readbackTarget(expected: "priorhi", typedOnly: "hi",
                                                  actual: "h\u{200B}i")
        XCTAssertEqual(target, "hi", "actual を正規化していれば typedOnly 側へ寄る")
    }

    /// 実経路(type ステップ全体)で確かめる版。`readbackTarget` 単体では
    /// `awaitTypeCommit` が読み返した値を正規化しているかを確かめられない。
    ///
    /// **不可視文字が途中にある形**(`Hel\u{200B}lo`): 正規化しないと `plan` の前方一致が
    /// どちらにも成立せず `.unverifiable` = **黙って受理**になる。ステップは緑のまま通るので、
    /// **読み返しの砦が丸ごと外れたことに誰も気付かない**(このファイル冒頭の witness と同じ型)。
    /// ここは「通ること」ではなく**検証を諦めていないこと**を見たいので、下の末尾形と対で置く
    func testTypeStepAcceptsAValueThatOnlyDiffersByInvisibleCharacters() async {
        let outcome = await runTypeStep(fieldValue: "Hel\u{200B}lo", typing: "Hello")
        XCTAssertTrue(outcome.status.isSuccess,
                      "ゼロ幅文字だけの差で読み返しを失敗させてはいけない: \(outcome.status)")
    }

    /// **不可視文字が末尾にある形**(`Hello\u{200B}`): 正規化しないと `actual.hasPrefix(expected)`
    /// が成立して `.deleteExcess` へ落ち、**clearInput + 全文打ち直し**が走る。打ち直しても欄は
    /// 同じ値を返すので停滞し、最後は "did not settle" で**ステップが失敗する**(最大 8 秒)。
    /// 正規化していれば1周目で `.done`。**この形が正規化を外した変異を殺す唯一の入力**
    /// (途中形は `.unverifiable` で緑のまま通ってしまうため)
    func testTypeStepDoesNotRetypeOverATrailingInvisibleCharacter() async {
        let outcome = await runTypeStep(fieldValue: "Hello\u{200B}", typing: "Hello")
        XCTAssertTrue(outcome.status.isSuccess,
                      "末尾のゼロ幅文字を「余分な入力」と読んで打ち直してはいけない: \(outcome.status)")
    }

    /// **空の欄**へ1回 type し、以後は `fieldValue` を読み返す形。
    /// 撃つ前を空にするのが肝 —— 撃つ前から値が入っていると `expected = 既存値 + 本文` になり、
    /// 検証したい「打った文字がそのまま入ったか」ではなく追記の話になる
    private func runTypeStep(fieldValue: String, typing: String) async -> StepOutcome {
        let driver = ReadbackStubDriver(before: "", after: fieldValue)
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(
            FlowStep(action: "type", locator: FlowLocator(id: "field"), text: typing))
    }

    /// ゼロ幅文字が**期待値だけ**に混じっていても正規化後は一致として扱う
    func testTreatsInvisibleCharactersInExpectedAsAMatch() {
        let target = StepExecutor.readbackTarget(expected: "priorHel\u{200B}lo", typedOnly: "Hello",
                                                  actual: "priorHello")
        XCTAssertEqual(target, "priorHello")
        XCTAssertEqual(TypeReadback.plan(expected: target, actual: "priorHello"), .done)
    }

    /// ゼロ幅の雑音を落としても、見える文字の欠落(=本当の resend 対象)は隠さない
    func testStillResendsVisibleCharactersAfterNormalizingNoise() {
        let target = StepExecutor.readbackTarget(expected: "priorHello", typedOnly: "Hello",
                                                  actual: "prio\u{200B}r")
        XCTAssertEqual(target, "priorHello")
        XCTAssertEqual(
            TypeReadback.plan(expected: target,
                              actual: FlowMatchMode.normalizeInvisibleCharacters("prio\u{200B}r")),
            .resend("Hello"))
    }

    /// **逆方向の変異ガード**: 正規化しても消えない見える文字の差分(o と p)は依然として一致にならない
    /// (「常に正規化して常に一致させる」実装への退化をここで検出する)
    func testGenuinelyDifferentValuesStillDoNotMatchAfterNormalizing() {
        let target = StepExecutor.readbackTarget(expected: "hello", typedOnly: "hello",
                                                  actual: "hell\u{200B}p")
        XCTAssertEqual(target, "hello")
        XCTAssertEqual(
            TypeReadback.plan(expected: target,
                              actual: FlowMatchMode.normalizeInvisibleCharacters("hell\u{200B}p")),
            .unverifiable)
    }
}

/// 打鍵の前後で欄の値が変わるドライバ。`verifiesTypedText` は既定 false = in-app 相当なので
/// `StepExecutor` がホスト側で読み返す経路(検証したい経路)を通る。
/// `clearInput` は**わざと何もしない** —— `.deleteExcess` へ落ちた回に打ち直しても値が変わらず
/// 停滞することで、「正規化を外すと失敗する」を観測できるようにする
private final class ReadbackStubDriver: AppDriver {
    private let before: String
    private let after: String
    private var typed = false
    init(before: String, after: String) { self.before = before; self.after = after }

    private var response: SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil,
                         screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [ElementInfo(ref: 1, type: "textField", identifier: "field",
                                                label: nil, value: typed ? after : before,
                                                placeholder: nil, enabled: true,
                                                frame: FTRect(x: 1, y: 1, width: 100, height: 40),
                                                depth: 1)],
                         truncatedCount: 0)
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func snapshot() async throws -> SnapshotResponse { response }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws { typed = true }
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

/// `type` / `clearInput` のたびに次の値へ進む欄。`values[0]` は撃つ前、以後は type 1回ごとに1つ進む
/// (clearInput は進めない = in-app の clear が値を消しても読み返しは次の type の後にしか撮らない)
private final class ReadbackSequenceDriver: AppDriver {
    /// plain: id の付いた欄 / flutterOverlap: id は外側の other・同じ枠に id の無い欄(打つと secure になる形も) / goneAfterTyping: 打つと木から消える
    enum Shape { case plain, flutterOverlap(secureAfterTyping: Bool), goneAfterTyping }
    private let values: [String]
    private let shape: Shape
    private var index = 0
    private(set) var clears = 0
    private(set) var typedTexts: [String] = []
    private let screenReactsToTyping: Bool
    /// 真なら clearInput が欄を空にする(次の type まで空を返す)。偽 = Flutter の in-app のように消さない(DR-322)
    private let clearEmptiesField: Bool
    private var cleared = false
    /// 真なら clearInput の後の木に欄が無い(消去で表が組み替わり引き直せない形)
    private let fieldGoneAfterClear: Bool
    init(values: [String], shape: Shape = .plain, screenReactsToTyping: Bool = false, clearEmptiesField: Bool = true,
         fieldGoneAfterClear: Bool = false) {
        self.values = values; self.shape = shape; self.screenReactsToTyping = screenReactsToTyping
        self.clearEmptiesField = clearEmptiesField; self.fieldGoneAfterClear = fieldGoneAfterClear
    }

    private func node(_ ref: Int, _ type: String, id: String?, value: String?) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 1, y: 1, width: 100, height: 40), depth: 1)
    }

    private var response: SnapshotResponse {
        let value = cleared ? "" : values[min(index, values.count - 1)]
        var elements: [ElementInfo]
        switch shape {
        case _ where fieldGoneAfterClear && clears > 0:
            elements = [node(7, "button", id: "other", value: nil)]
        case .plain:
            elements = [node(1, "textField", id: "field", value: value)]
        case .flutterOverlap(let secure):
            elements = [node(1, "other", id: "field", value: nil),
                        node(2, secure && index > 0 ? "secureTextField" : "textField", id: nil, value: value)]
        case .goneAfterTyping:
            elements = index > 0 ? [node(1, "button", id: "other", value: nil)]
                : [node(1, "textView", id: "field", value: value)]
        }
        let reaction = screenReactsToTyping && index > 0 ? [ElementInfo(ref: 9, type: "staticText", identifier: "result", label: "sent",
            value: nil, placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 100, width: 100, height: 20), depth: 1)] : []
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: elements + reaction, truncatedCount: 0)
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func snapshot() async throws -> SnapshotResponse { response }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws { typedTexts.append(text); index += 1; cleared = false }
    func clearInput(ref: Int?) async throws { clears += 1; if clearEmptiesField { cleared = true } }
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}
