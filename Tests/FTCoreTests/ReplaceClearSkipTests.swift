import XCTest
@testable import FTCore

/// 置き換え(replace)の消去を「欄が空」なら省く判定(`ReplaceClearSkip`)と、実行機の配線・安全網(DR-361)
final class ReplaceClearSkipTests: XCTestCase {

    /// `empty: true` = ブリッジが「文字が空」と申告した欄(`inputEmpty`。value は nil で来る)
    private func field(ref: Int = 1, type: String = "textField", value: String? = nil, placeholder: String? = nil,
                       focused: Bool? = nil, empty: Bool = false) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: "f", label: nil, value: value, placeholder: placeholder,
                    enabled: true, frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: focused,
                    inputEmpty: empty ? true : nil)
    }

    // MARK: - 判定の純粋関数

    func testEmptyOnlyWhenTheBridgeDeclaredItOnATextInput() {
        XCTAssertTrue(ReplaceClearSkip.fieldIsEmpty(field(empty: true)))
        XCTAssertTrue(ReplaceClearSkip.fieldIsEmpty(field(type: "textView", empty: true)))
        XCTAssertTrue(ReplaceClearSkip.fieldIsEmpty(field(type: "searchField", empty: true)))
    }

    /// value を出さない構成は中身があっても nil で来る(打った後も nil で安全網も効かない)ので、申告の無い nil は空と読まない。
    /// 旧来の「value が空文字」も申告ではない(どのブリッジも空の欄の value を nil で返す)
    func testUndeclaredFieldIsNotEmpty() {
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: nil)))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(type: "textView", value: nil)))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: nil, placeholder: "メールアドレス")))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: "")))
    }

    /// 改行(\n・\r)入りの文字列は省かない: 1行の欄は "\n" を値に残さず安全網の包含判定が外れ、打ち直しは Enter を二重に撃つ
    func testTextWithANewlineNeverSkipsTheClear() {
        let empty = field(empty: true)
        XCTAssertTrue(ReplaceClearSkip.skipsClear(profile: true, step: nil, text: "abc", field: empty))
        for text in ["abc\n", "a\nb", "abc\r", "abc\r\n", "\n"] {
            XCTAssertFalse(ReplaceClearSkip.skipsClear(profile: true, step: nil, text: text, field: empty), "\(text.debugDescription)")
            XCTAssertFalse(ReplaceClearSkip.allows(profile: true, step: nil, text: text), "\(text.debugDescription)")
        }
        XCTAssertFalse(ReplaceClearSkip.skipsClear(profile: true, step: nil, text: "", field: empty))
        XCTAssertFalse(ReplaceClearSkip.skipsClear(profile: true, step: nil, text: "abc", field: nil))
        XCTAssertFalse(ReplaceClearSkip.skipsClear(profile: true, step: false, text: "abc", field: empty))
        XCTAssertFalse(ReplaceClearSkip.skipsClear(profile: false, step: nil, text: "abc", field: empty))
    }

    /// 申告があっても value に何か入っていれば(申告と値が食い違う木は)信じない
    func testNotEmptyWhenAnythingIsInTheValue() {
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: "old")))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: "old", empty: true)))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: " ", empty: true)), "空白だけでも消す側")
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(value: "\u{200B}", empty: true)), "不可視文字だけでも消す側")
    }

    /// value が placeholder と同じ(申告なし)は消す側。申告があれば placeholder が出ていても実物の文字は空なので省く
    func testPlaceholderValueIsNotEmptyUnlessDeclared() {
        let hinted = field(value: "メールアドレス", placeholder: "メールアドレス")
        XCTAssertEqual(TypeReadback.normalizedValue(of: hinted), "")
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(hinted))
        XCTAssertTrue(ReplaceClearSkip.fieldIsEmpty(field(placeholder: "メールアドレス", empty: true)))
    }

    func testNonInputAndMaskedTypesAreNeverEmpty() {
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(type: "other", empty: true)))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(type: "button", empty: true)))
        XCTAssertFalse(ReplaceClearSkip.fieldIsEmpty(field(type: "secureTextField", empty: true)),
                       "伏せ字は省いた後の読み返しが成立しない")
    }

    func testEffectiveIsProfileAndStep() {
        XCTAssertTrue(ReplaceClearSkip.effective(profile: true, step: nil))
        XCTAssertTrue(ReplaceClearSkip.effective(profile: true, step: true))
        XCTAssertFalse(ReplaceClearSkip.effective(profile: true, step: false))
        XCTAssertFalse(ReplaceClearSkip.effective(profile: false, step: nil))
        XCTAssertFalse(ReplaceClearSkip.effective(profile: false, step: true), "プロファイルが false なら手の true で上げられない")
    }

    func testHoldsExtraContent() {
        XCTAssertFalse(ReplaceClearSkip.holdsExtraContent(fieldValue: "new", typed: "new"))
        XCTAssertTrue(ReplaceClearSkip.holdsExtraContent(fieldValue: "oldnew", typed: "new"))
        XCTAssertTrue(ReplaceClearSkip.holdsExtraContent(fieldValue: "newold", typed: "new"))
        XCTAssertFalse(ReplaceClearSkip.holdsExtraContent(fieldValue: "ne", typed: "new"), "打鍵の落ちは既存の読み返しの領分")
        XCTAssertFalse(ReplaceClearSkip.holdsExtraContent(fieldValue: "NEW", typed: "new"), "書式付けは言わない")
        XCTAssertFalse(ReplaceClearSkip.holdsExtraContent(fieldValue: "abc", typed: ""))
        XCTAssertFalse(ReplaceClearSkip.holdsExtraContent(fieldValue: "n\u{200B}ew", typed: "new"), "不可視文字はそろえて比べる")
    }

    // MARK: - 実行機

    private func clearCalls(_ log: CallLog) -> [String] { log.entries.filter { $0.contains("clearInput") } }

    private func typeStep(fastReplace: Bool? = nil) -> FlowStep {
        var step = FlowStep(action: "type", locator: FlowLocator(id: "f"), text: "new", replace: true)
        step.fastReplace = fastReplace
        return step
    }

    func testEmptyFieldSkipsTheClear() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(clearCalls(log), [], "\(log.entries)")
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("primary.type(ref:1)") }, "\(log.entries)")
        XCTAssertFalse(outcome.notes.contains(.replaceClearSkipRetyped))
    }

    func testFilledFieldStillClears() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: "old")], [field(value: nil)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }

    func testStepFastReplaceFalseAlwaysClears() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep(fastReplace: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }

    func testProfileFastReplaceFalseAlwaysClears() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(), fastReplace: false)
        let outcome = await executor.execute(typeStep(fastReplace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(clearCalls(log).count, 1, "プロファイルが優先: \(log.entries)")
    }

    /// 空と読んで省いたが、打った後の読み返しに前の値が残っていた = 判定が誤っていた → 消して打ち直す(1回)
    func testSkippedClearThatLeftPriorContentIsClearedAndRetyped() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [
            [field(empty: true)],       // 打つ前(空に見える)
            [field(value: "oldnew")], // 打った後の読み返し: 余計な中身
            [field(value: nil)],      // 消した後
            [field(value: "new")],    // 打ち直した後
        ])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
        XCTAssertEqual(log.entries.filter { $0.hasPrefix("primary.type(ref:1)") }.count, 2, "\(log.entries)")
        XCTAssertTrue(outcome.notes.contains(.replaceClearSkipRetyped), "\(outcome.notes)")
    }

    /// 整形を足す欄(`100`→`$100`)は、消してから打った後にも中身が残る。アプリが足したものとして注記を付けて通す
    /// (`fastReplace: false` の回なら緑の手を既定で赤にしない)
    func testFormattingFieldPassesWithAnExtraKeptNoteAfterTheRetype() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [
            [field(empty: true)], [field(value: "$new")], [field(empty: true)], [field(value: "$new")],
        ])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(log.entries.filter { $0.hasPrefix("primary.type(ref:1)") }.count, 2, "\(log.entries)")
        XCTAssertTrue(outcome.notes.contains(.replaceClearSkipExtraKept), "\(outcome.notes)")
    }

    func testSecureFieldIsNeverSkipped() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(type: "secureTextField", empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }

    /// value が nil の欄は空と読まない(省くと中身を残したまま緑になる)
    func testNilValueFieldIsStillCleared() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: nil)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(typeStep())
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }

    /// 改行入りは空の欄でも省かない(安全網の打ち直しが Enter を二重に撃つ)
    func testTextWithANewlineIsClearedEvenOnAnEmptyField() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        var step = typeStep()
        step.text = "new\n"
        _ = await executor.execute(step)
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }

    /// 安全網の消去は、打った後の読み返しで引いた欄の ref で撃つ(撃つ前の木の ref は読み返しの撮影でずれうる = MN-92.4)
    func testSafetyNetClearsByTheReadBackTreesRef() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(ref: 1, empty: true)]])
        driver.onMutatingCall = { [unowned driver] in
            switch log.entries.last ?? "" {
            case "primary.clearInput(ref:7)": driver.snapshotElements = [[self.field(ref: 7, empty: true)]]
            case "primary.type(ref:1)": driver.snapshotElements = [[self.field(ref: 7, value: "oldnew")]]
            case "primary.type(ref:7)": driver.snapshotElements = [[self.field(ref: 7, value: "new")]]
            default: break
            }
        }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log), ["primary.clearInput(ref:7)"], "読み返した木の ref で消す: \(log.entries)")
        XCTAssertTrue(outcome.notes.contains(.replaceClearSkipRetyped), "\(outcome.notes)")
    }

    /// 読み返しで欄を引けなかったら、確かめていない事実を注記に残す(合否は変えない)
    func testUnreadableFieldAfterSkippingIsNotedAsUnverified() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(empty: true)]])
        driver.onMutatingCall = { [unowned driver] in
            if log.entries.last == "primary.type(ref:1)" { driver.snapshotElements = [[]] }
        }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertTrue(outcome.notes.contains(.replaceClearSkipUnverified), "\(outcome.notes)")
    }

    // MARK: - ロケータ無し(焦点の欄)

    func testUnfocusedTypeSkipsTheClearWhenTheFocusedFieldIsEmpty() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(focused: true, empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", text: "new", replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log), [], "\(log.entries)")
    }

    func testUnfocusedTypeClearsWhenTheFocusedFieldCannotBeFoundInTheTree() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", text: "new", replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log), ["primary.clearInput(ref:nil)"], "\(log.entries)")
    }

    /// 改行入りはロケータ無しでも省かない(1行の欄は "\n" を値に残さない)
    func testUnfocusedTypeWithANewlineClearsEvenWhenTheFocusedFieldIsEmpty() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(focused: true, empty: true)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", text: "new\n", replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log), ["primary.clearInput(ref:nil)"], "\(log.entries)")
    }

    /// 読み返しで焦点の欄を引けなかったら、確かめていない事実を注記に残す
    func testUnfocusedTypeNotesAnUnverifiedSkipWhenTheFocusedFieldCannotBeReadBack() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(focused: true, empty: true)]])
        driver.onMutatingCall = { [unowned driver] in
            if log.entries.last == "primary.type(ref:nil)" { driver.snapshotElements = [[]] }
        }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", text: "new", replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertTrue(outcome.notes.contains(.replaceClearSkipUnverified), "\(outcome.notes)")
    }

    /// 読み返しの木に同じ id の欄が複数あるときは、取り違えて読まず(一意でなければ引かない)、確かめていない注記を残す
    func testUnfocusedTypeDoesNotReadAnotherFieldWithTheSameId() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(focused: true, empty: true)]])
        driver.onMutatingCall = { [unowned driver] in
            if log.entries.last == "primary.type(ref:nil)" {
                driver.snapshotElements = [[self.field(ref: 1, value: "oldnew", focused: true), self.field(ref: 2, value: "other")]]
            }
        }
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", text: "new", replace: true))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log), [], "同じ id の別の欄を読んで消した: \(log.entries)")
        XCTAssertTrue(outcome.notes.contains(.replaceClearSkipUnverified), "\(outcome.notes)")
    }

    // MARK: - キャッシュの木の申告は迂回して撮り直した木で確かめる(Android。DR-361)

    /// キャッシュの木では空と申告・迂回の木では中身がある → 省かず消す
    func testStaleCacheTreeEmptyClaimIsOverruledByTheBypassRead() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [
            [field(ref: 1, empty: true)],  // 解決の木(キャッシュ。古い)
            [field(ref: 5, value: "old")], // 迂回して撮り直した木(実物)
            [field(ref: 5)],               // 消した後
        ])
        driver.bypassSupported = true
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertGreaterThanOrEqual(driver.bypassedSnapshotCount, 1)
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }

    /// 迂回の木でも空 → 省く。撃つ ref は迂回の木から引き直した欄(撮る前の ref 1 でなく 5)
    func testBypassReadConfirmingEmptySkipsAndTypesByTheReReadRef() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [
            [field(ref: 1, empty: true)],
            [field(ref: 5, empty: true)],
        ])
        driver.bypassSupported = true
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let outcome = await executor.execute(typeStep())
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(clearCalls(log), [], "\(log.entries)")
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("primary.type(ref:5)") }, "迂回の木の ref で撃つ: \(log.entries)")
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.type(ref:1)") }, "\(log.entries)")
    }

    /// 迂回の木で欄を引けなければ省かず従来の消去へ
    func testBypassReadThatLosesTheFieldFallsBackToClearing() async {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [
            [field(ref: 1, empty: true)],
            [],
            [field(ref: 1)],
        ])
        driver.bypassSupported = true
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        _ = await executor.execute(typeStep())
        XCTAssertEqual(clearCalls(log).count, 1, "\(log.entries)")
    }
}
