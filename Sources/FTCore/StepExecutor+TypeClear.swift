// StepExecutor+TypeClear.swift
// typeDriver 経由の type/tap/press/clear・入力の読み返し検証・キーボードの下の対象への到達・clearInput の残り値判定。
// 呼び口は +Actions の executeAction(verifyTypedText・performClearInputFocused は +DirectActions からも)

import Foundation

extension StepExecutor {
    /// typeDriver で type を試みる。ref はブリッジごとに別名前空間なので typeDriver 側 snapshot で
    /// 取り直す。解決できなければ false(呼び出し側で通常経路[inapp]へフォールバック/再スロー)。
    /// 戻り値の note は撃つ前に送ったときの注記(liftCoveredTarget)
    /// `keyboardWitness` は `clearViaTypeDriver` と同じ(`TapTargetGeometry.focusTapCentreUnderKeyboard`。覆われていれば回さずに false)
    func typeViaTypeDriver(_ td: AppDriver, step: FlowStep, keyboardWitness: FTRect?,
                                   phase: inout PhaseAccumulator) async throws -> (typed: Bool, note: String?) {
        let clock = ContinuousClock()
        var start = clock.now
        var snapshot = try await td.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard var resolved = LocatorResolver.resolveDetailed(step: step, in: snapshot) else { return (false, nil) }
        // **XCUITest へ回した打鍵も、キーボードの下・見切れた欄なら撃つ前に送る**(主経路と同じ liftCoveredTarget)。
        // XCUITest は欄を座標でタップしてから打つので、キーボードに当たると焦点が前の欄に残って打鍵が流れ込む
        // (実測: inapp-boost モードで改行を含む type が XCUITest へ回り、キーボードの下の複数行の欄の代わりにパスワードの欄へ入った)。
        // 送るかの判断は XCUITest の木で行い、送った後は XCUITest の木で引き当て直す(XCUITest の枠が画面の外で来る間は
        // 送らないので、下の in-app の枠との突き合わせが受ける)
        var note: String?
        if let lifted = try await liftCoveredTarget(resolved.element, in: snapshot, step: step,
                                                    verb: "typing", snapshotSource: .driver(td), phase: &phase) {
            note = lifted.note
            snapshot = lifted.snapshot
            guard let again = LocatorResolver.resolveDetailed(step: step, in: snapshot) else { return (false, note) }
            resolved = again
        }
        // 中心が(in-app の申告した)キーボードの下なら XCUITest へ回さない = 呼び手は in-app で撃つ
        if TapTargetGeometry.focusTapCentreUnderKeyboard(resolved.element, keyboardWitness: keyboardWitness, screen: snapshot.screen) {
            return (false, note)
        }
        let target = TapTargetGeometry.typeRefElement(resolved.element, in: snapshot.elements, isAndroid: isAndroid,
                                                      bridgeRetapsFocused: td.retapsFocusedFieldWithoutPriorTap)
        start = clock.now
        do {
            try await RefExpectationScope.firing(target) {
                try await td.type(ref: target.ref, text: step.text ?? "")
            }
        } catch {
            throw Self.clearFocusRefusalInDSLTerms(error, step: step, element: target)
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        return (true, note)
    }

    /// 消去の後に欄が丸ごとキーボードの下に戻り、主ドライバ(in-app)の叩き直しが断られる回の打鍵。**typeDriver がその欄そのものに
    /// 焦点があると言うときだけ** ref で打つ(ランナーは焦点の欄を叩かない)。焦点が次の欄へ移るフォームでは打たない = 呼び手は主経路へ
    func typeIntoFocusedViaTypeDriver(_ td: AppDriver, field: ElementInfo, step: FlowStep,
                                      phase: inout PhaseAccumulator) async throws -> (typed: Bool, note: String?) {
        let clock = ContinuousClock()
        var start = clock.now
        let snapshot = try await td.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let target = TypeReadback.focusedInput(matching: field, in: snapshot.elements) else { return (false, nil) }
        start = clock.now
        do {
            try await RefExpectationScope.firing(target) {
                try await td.type(ref: target.ref, text: step.text ?? "")
            }
        } catch {
            throw Self.clearFocusRefusalInDSLTerms(error, step: step, element: target)
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        return (true, "typed via XCUITest: after clearing, the field was under the soft keyboard where the in-app bridge cannot tap it")
    }

    /// in-app 経由の type 読み返し(AppDriver.verifiesTypedText == false のときだけ呼ばれる)。
    /// BridgeRouter.handleType/awaitCommit(Runner ターゲット。TypeReadback 以外を import できず
    /// 共有できないので独立実装。値は同期: 8s/4周/安定1.5s)と同じ規律 —— 期待値どおりになるまで
    /// 待ち、前方一致で止まっていれば追送、超過していれば削除して全文を打ち直す。
    /// expected は**撃つ前**の値から呼び出し側が組む(読み直した値から作り直すとマスク欄の
    /// 伏せ字を書き込む)。戻り値: nil = 検証済み(一致・検証不能とも受理)/ 非nil = 失敗理由
    /// (値そのものは含めない。パスワード欄も通る経路)
    ///
    /// **private ではない**: StepExecutor+DirectActions.swift の executeDirectUnfocusedType からも呼ぶ
    /// `consumptionBaseline`: 全文が欠けたときに「アプリが消費した」を見分ける打つ前の木(ランナーの `performTypeReadback` と同じ判定)。
    /// **既定値を置かない**(入力欄そのものへの type が渡し忘れ、消費した欄へ追送していた。空 = 木が無い = 判定しない)。
    /// 6 桁そろうと送信して欄を空にする欄へ追送すると、アプリへ二度目の入力になる
    /// **ここへ来た時点で本文は届いている** = 中(読み・追送・消去・打ち直し)の「届けずに断った」例外を外へ投げない。
    /// 投げると呼び手が「本文を送れなかった」と読み、XCUITest への回し直し・ステップのやり直しで全文をもう一度送る(二重入力 = DR-136)
    /// `baselineKeyboardShown`: 基準の木を撮った時点のキーボード(足跡 `type-outside-change` の材料だけ。判定には使わない。渡さなければ欄ごと省く)
    func verifyTypedText(_ driver: AppDriver, element: ElementInfo, expected: String,
                                 typedOnly: String, consumptionBaseline: [ElementInfo],
                                 baselineKeyboardShown: Bool? = nil,
                                 phase: inout PhaseAccumulator) async throws -> String? {
        do {
            return try await readBackTypedText(driver, element: element, expected: expected, typedOnly: typedOnly,
                                               consumptionBaseline: consumptionBaseline,
                                               baselineKeyboardShown: baselineKeyboardShown, phase: &phase)
        } catch let error as DriverError {
            guard let refused = Self.refusalAfterDelivery(error) else { throw error }
            return refused
        }
    }

    private func readBackTypedText(_ driver: AppDriver, element: ElementInfo, expected: String,
                                   typedOnly: String, consumptionBaseline: [ElementInfo],
                                   baselineKeyboardShown: Bool?,
                                   phase: inout PhaseAccumulator) async throws -> String? {
        // secure 欄は伏せ字しか読めず、`expected` の既存値も伏せ字。ここで比べると `•` を本文として打ち直す(isMaskedInput)
        let otherFieldBaseline = otherFieldWatch.beforeClear ?? consumptionBaseline
        guard !TypeReadback.isMaskedInput(element) else {
            await watchOtherFieldsAfterMaskedType(driver, element: element, before: otherFieldBaseline, phase: &phase)
            return nil
        }
        let clock = ContinuousClock()
        // var: OCR のコンパイルを待った分だけ後ろへずらす(アプリの応答ではない待ちを予算から引かない)
        var deadline = Date().addingTimeInterval(Self.typeVerifyBudgetSeconds)
        var rounds = 0
        var stagnantRounds = 0
        var previous: String?
        var retypes = 0
        var beforeRetype: String?
        // 直前の追送を撃った時点の値。追送の後も同じ値なら、それ以上撃っても重複するだけ
        var valueAtLastResend: String?
        var checkedScreenForTypedText = false
        // 画面を見たときに何が観測できたか(失敗の文言に事実として添える。読めなかった理由が
        // 「描かれていない」か「読みが成立しなかった」かで、読み手の次の一手が変わる)
        var screenCheckFact: String?
        // 不可視文字を正規化する: MCP の replaceVerificationNote/appendVerificationNote
        // と同じ規律。実データが混入させるゼロ幅文字(Flow.swift 参照)だけで、実質同じ文字列が
        // `TypeReadback.plan` の前方一致から外れる。**壊れ方は混入位置で2つに割れる**:
        //   途中(`Hel<ZWSP>lo`)= どちらの前方一致も成立せず `.unverifiable` で**黙って受理** ——
        //     ステップは緑のまま通り、読み返しの砦が丸ごと外れたことに気付けない
        //   末尾(`Hello<ZWSP>`)= `actual.hasPrefix(expected)` が成立して `.deleteExcess` へ落ち、
        //     clearInput + 全文打ち直しが走る。欄は同じ値を返すので停滞し、最大 8 秒で
        //     "did not settle" として**失敗する**(緑の run が赤になる)
        // TypeReadback.swift はブリッジ共有ファイルで編集不可(BridgeSourceSet)なので、正規化は
        // 呼び出し側(ここ・readbackTarget・awaitTypeCommit)に置く。expected.count は正規化後を
        // 使う —— 不可視文字は利用者の目に映らないので、見えている文字数で失敗を語るほうが親切
        let expected = FlowMatchMode.normalizeInvisibleCharacters(expected)
        let typedOnly = FlowMatchMode.normalizeInvisibleCharacters(typedOnly)

        while true {
            rounds += 1
            guard let (actual, liveRef, carried) = try await awaitTypeCommit(driver, element: element, expected: expected,
                                                                     typedOnly: typedOnly, otherFieldBaseline: otherFieldBaseline,
                                                                     deadline: deadline, phase: &phase) else {
                return nil   // 読めない/曖昧 = 検証不能なので受理する(TypeReadback.value 参照)
            }
            // 撃つ前から欄にあった値の範囲の欠落は打鍵の落ちではない(選択範囲の置き換え。TypeReadback.plan)
            let priorCount = expected.hasSuffix(typedOnly) ? expected.count - typedOnly.count : 0
            let target = Self.readbackTarget(expected: expected, typedOnly: typedOnly, actual: actual,
                                             protectedPrefixCount: priorCount)
            let plan = TypeReadback.plan(expected: target, actual: actual,
                                         protectedPrefixCount: target == expected ? priorCount : 0)
            switch plan {
            case .unverifiable where TypeReadback.retypeBrokeField(retypes: retypes, expected: target, actual: actual),
                 .retype where retypes >= TypeReadback.maxRetypes:
                switch TypeReadback.retypeEnd(actual: actual, previous: previous, beforeRetype: beforeRetype) {
                case .accept:
                    noteCodesThisStep.insert(.typeRetypeAbandoned)
                    return nil
                case .readAgain:
                    break
                case .fail:
                    return "the field does not hold the typed text after retyping"
                        + " (expected \(expected.count) character(s)); not retyped again"
                }
            case .done:
                // 撃つ前の値が読み返しから丸ごと消え、打った文字だけが残った = 追記でなく置換(選択範囲の置き換えは
                // 受理するが、type は追記の契約なので事実として注記する。失敗にはしない)
                if TypedInputVerdict.replacedPriorValue(priorCount: priorCount, typedOnly: typedOnly, actual: actual) {
                    noteCodesThisStep.insert(.typeReplacedPriorValue)
                }
                return nil
            case .unverifiable:
                let prior = String(expected.prefix(priorCount))
                return retypes == 0 && valueAtLastResend == nil
                    && TypeReadback.landedInsideLine(prior: prior, typed: TypeReadback.withoutReturnKey(typedOnly, in: element),
                                                     actual: actual) ? TypeReadback.landedInsideLineMessage : nil
            case .whitespaceAltered:
                noteCodesThisStep.insert(.typeWhitespaceAltered)
                return nil
            case .resend(let missing) where valueAtLastResend == actual:
                // **追送しても値が動かなければ2回目は撃たない**(撃つたびに重複しうる。実測
                // `ap` → `apapapapap`)。打った文字の一部は入り、欠けた分だけが追送しても残らない = アプリの加工
                // (英字を捨てる数字欄・桁の上限)。途中の欠け(打ち直しの経路)と同じく受理する。1文字も入っていなければ失敗
                if missing.count < typedOnly.count {
                    noteCodesThisStep.insert(.typeRetypeAbandoned)
                    return nil
                }
                return "type reported success but the value did not change after re-sending the"
                    + " missing text (expected \(expected.count) character(s))"
                    + (screenCheckFact.map { "; before re-sending, the screen was checked for the"
                        + " typed text: \($0)" } ?? "")
            case .resend(let missing):
                switch valueAtLastResend == nil && retypes == 0 ? carried : nil {
                case .whole?:
                    noteCodesThisStep.insert(.typeCarriedToNextFields)
                    return nil
                case .partly(let last)?:
                    return TypeReadback.carriedPartlyMessage(last)
                case nil: break
                }
                if !consumptionBaseline.isEmpty, valueAtLastResend == nil, missing == typedOnly || missing == target {
                    let start = clock.now
                    let afterSnapshot = try await driver.snapshot()
                    let after = afterSnapshot.elements
                    phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                    if TypeOutsideChange.placeholderTextLanded(typed: typedOnly, field: element, before: consumptionBaseline, after: after) {
                        return nil
                    }
                    if let other = TypeReadback.otherInputThatChanged(element, before: consumptionBaseline, after: after) {
                        return "the text did not go into the field — another input field (\(TypedInputVerdict.describe(other)))"
                            + " changed instead; not re-sent so that field does not receive it twice"
                    }
                    if TypeReadback.screenChangedOutsideField(element, before: consumptionBaseline, after: after) {
                        trace(.typeOutsideChange, facts: TypeOutsideChange.facts(
                            field: element, before: consumptionBaseline, after: after,
                            keyboardBefore: baselineKeyboardShown, keyboardAfter: KeyboardWait.shownState(afterSnapshot)))
                        if let other = TypeOutsideChange.otherFieldReceivingTypedText(
                            typed: typedOnly, field: element, before: consumptionBaseline, after: after) {
                            return TypeOutsideChange.misdeliveryMessage(other)
                        }
                        noteCodesThisStep.insert(.typeConsumedByApp)
                        return nil
                    }
                }
                // **1文字も動いていない**(足りない分が打った全文)なら、追送の前に画面を見る。
                // 届かなかったのか、欄の値が入力を映さない(M3 SearchBar の iOS は value に説明文を
                // 出す)のかは値からは区別できず、後者で追送すると入力が重複する。欄に打った文字が
                // 描かれていれば後者として受理する。読めなければ届かなかった側として追送する(1回まで)
                if !checkedScreenForTypedText, missing == typedOnly || missing == target {
                    checkedScreenForTypedText = true
                    let seen = await typedTextIsOnScreen(driver, element: element, text: typedOnly,
                                                         deadline: deadline)
                    deadline = deadline.addingTimeInterval(seen.compileWaitSeconds)
                    screenCheckFact = seen.fact
                    if seen.visible == true {
                        noteCodesThisStep.insert(.typeReadbackUnchanged)
                        return nil
                    }
                    // **確かめられないなら追送しない**: 届いていればアプリへ同じ文字列が二度入る
                    if seen.visible == nil {
                        return "type reported success but the field's value did not change, and whether the text"
                            + " reached the field could not be checked (\(seen.fact ?? OCRReaderFact.dead)) — not re-sent,"
                            + " so the field does not receive the same text twice"
                    }
                }
                valueAtLastResend = actual
                // target は正規化済み(readbackTarget)なので missing も正規化済み = 不可視文字を
                // 落とした形。**原文の不可視文字は再現できない**(expected は既存値+本文の連結で、
                // どちらの由来かここでは分からない)が、不可視文字は表示に現れないので、
                // 見える文字を送り損ねるより実害が小さい
                let start = clock.now
                // 読み返しで撮り直した後なので、その木の ref で撃つ(element.ref は別の要素を指しうる)
                // 主の type は届いた後。ここの断り(staleRef / systemAlertBlocked)を投げ直すと呼び手がステップごと
                // やり直して主の type を再送する(二重入力 = DR-136)。失敗にして閉じる
                do {
                    try await driver.type(ref: liveRef, text: missing)
                } catch let error as DriverError {
                    if let refused = Self.readbackRefusal(error, action: "re-sending the missing text") { return refused }
                    throw error
                }
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            case .deleteExcess where !checkedScreenForTypedText
                    && (TypedFieldEvidence.valueUnchangedByTyping(actual, element: element, baseline: consumptionBaseline) || actual == previous):
                // **値が打つ前から、または自分で撃った消去と打ち直しの後も1文字も動いていない**のに「余分がある」と読めた = 値は入力を
                // 映さない固定の文(M3 SearchBar の iOS は焦点が立つと案内文「検索候補は次のとおりです」を出し、打った「検索」がその先頭と
                // 一致して消去と打ち直しを繰り返し赤だった = OI-202 ①。打つ前の木では value が無く、打った後はずっと同じ文)。
                // それ以上消さずに画面を見る(下の resend の画面の確かめと同じ)。欄の中にプレースホルダとして
                // 同じ文字の staticText がまだあれば、描かれた文字が打った字か区別できない = 打ち直さずに言う
                checkedScreenForTypedText = true
                let start = clock.now
                let now = try await driver.snapshot()
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                if let field = TypeReadback.match(of: element, in: now.elements),
                   now.elements.contains(where: { $0.ref != field.ref && $0.type == "staticText"
                       && field.frame.contains($0.frame) && $0.label == typedOnly }) {
                    return "type reported success but the field's value does not show the input, and the field still"
                        + " shows \"\(typedOnly)\" as its placeholder, so whether the text arrived could not be told apart —"
                        + " not retyped, so the field does not receive the same text twice"
                }
                let seen = await typedTextIsOnScreen(driver, element: element, text: typedOnly, deadline: deadline)
                deadline = deadline.addingTimeInterval(seen.compileWaitSeconds)
                screenCheckFact = seen.fact
                if seen.visible == true {
                    noteCodesThisStep.insert(.typeReadbackUnchanged)
                    return nil
                }
                return "type reported success but the field's value did not change (it does not reflect the input),"
                    + " and the typed text was not found on the screen (\(seen.fact ?? "not read")) — not retyped,"
                    + " so the field does not receive the same text twice"
            case .deleteExcess, .retype:
                // in-app はバックスペースを送れないので、丸ごとクリアしてから全文を打ち直す
                // (handleClear と同じ 422 系の判断。clearInput のケースの既存実装と同じ API 形)。
                // target は正規化済み(上と同じ理由で受け入れる)。**.retype は数える**(緑の run で
                // 打ち直しが起きた回数 = 誤検知の監視。TypeReadback.Plan.retype)
                if case .retype = plan {
                    retypes += 1
                    beforeRetype = actual
                    noteCodesThisStep.insert(.typeRetyped)
                }
                var start = clock.now
                do {
                    // **消し切れたと確かめられなければ打たない**(in-app は Flutter の欄を消さず、全文を送り直すと二重に入る = DR-322)。
                    // 消去の所要は中で snapshotMs / actionMs に足すので、ここで数えるのは打ち直しの type だけ
                    let cleared = try await clearFieldBeforeRetype(driver, element: element, liveRef: liveRef, before: actual,
                                                                   phase: &phase)
                    if let failure = cleared.failure { return failure }
                    start = clock.now
                    try await driver.type(ref: cleared.ref, text: target)
                } catch let error as DriverError {
                    if let refused = Self.readbackRefusal(error, action: "retyping the field") { return refused }
                    throw error
                }
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            }
            stagnantRounds = (actual == previous) ? stagnantRounds + 1 : 0
            previous = actual
            if stagnantRounds >= Self.typeVerifyMaxStagnantRounds || Date() >= deadline {
                return "type reported success but the value did not settle after \(rounds) round(s)"
                    + " of readback (expected \(expected.count) character(s))"
            }
        }
    }

    /// 打ち直しの前の全消去。DSL の clearInput と同じ「in-app が消したか検証し、消えていなければ XCUITest へ回す」経路
    /// (`performClearInput`。ref の出どころが読み返しの木で step が無いので同じ検証の規則 `residualClearValue(before:after:placeholder:)` を使う)。
    /// 戻り値の `ref` = 次の type を撃つ in-app の ref。`failure` が非 nil なら**打たずに**失敗にする(消し切れていない欄へ全文を送ると二重入力)。
    /// 値を読めない(マスクされた欄)ときは検証不能なので撮った木の ref で撃つ。**撮り直した木で欄を引き直せなければ打たない**
    /// (前の木の ref は組み替わった表の別の要素を指しうる = executor.md「撮ったら ref を引き直す」・MN-92.4)。**消去は撃ち直さない**:
    /// in-app が断った/消さなかったときに XCUITest で1回消すだけ(届いたか分からない操作の再送ではない = 欄を空にするのは冪等)
    func clearFieldBeforeRetype(_ driver: AppDriver, element: ElementInfo, liveRef: Int, before: String,
                                phase: inout PhaseAccumulator) async throws -> (ref: Int, failure: String?) {
        let clock = ContinuousClock()
        /// nil = 撮った木で欄を引けない。`value` が nil = 欄はあるが値を読めない(マスク)
        func read(_ d: AppDriver) async throws -> (field: ElementInfo, value: String?, residual: String?)? {
            let start = clock.now
            let snap = try await d.snapshot(bypassingCache: d.supportsCacheBypass)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            guard let field = TypeReadback.match(of: element, in: snap.elements) else { return nil }
            if TypeReadback.isMaskedInput(field) { return (field, nil, nil) }
            let value = FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: field))
            return (field, value, Self.residualClearValue(before: before, after: value, placeholder: field.placeholder))
        }
        func shorten(_ v: String?) -> String { v.map { String($0.prefix(40)) } ?? "unread" }
        func left(_ afterClear: String?, via: String) -> (ref: Int, failure: String?) {
            trace(.typeRetypeClear, ["before": shorten(before), "afterClear": shorten(afterClear), "via": via, "outcome": "residual"])
            return (liveRef, "type reported success but the field's value did not match the typed text, and emptying the field"
                + " before retyping did not clear it — not retyped, so the field does not receive the text twice")
        }
        func lost(via: String) -> (ref: Int, failure: String?) {
            trace(.typeRetypeClear, ["before": shorten(before), "afterClear": "unread", "via": via, "outcome": "field-lost"])
            return (liveRef, "type reported success but the field's value did not match the typed text, and after emptying the field"
                + " it could not be found again in the element tree — not retyped, so the text does not go to another element")
        }
        var inAppRefused = false
        let start = clock.now
        do {
            try await driver.clearInput(ref: liveRef)
        } catch let error as DriverError {
            if let refused = Self.readbackRefusal(error, action: "emptying the field before retyping") { return (liveRef, refused) }
            guard DriverError.isClearInputFallback(error), typeDriver != nil else { throw error }
            inAppRefused = true
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        var afterInApp: (field: ElementInfo, value: String?, residual: String?)?
        if !inAppRefused {
            guard let seen = try await read(driver) else { return lost(via: "in-app") }
            afterInApp = seen
            // 読めない(マスク)= 検証不能(撃つ)。消えた = そのまま打つ
            if seen.residual == nil {
                trace(.typeRetypeClear, ["before": shorten(before), "afterClear": shorten(seen.value),
                                         "via": "in-app", "outcome": seen.value == nil ? "unverified" : "cleared"])
                return (seen.field.ref, nil)
            }
        }
        // XCUITest で消していない回は via = in-app(in-app が断った回は in-app の値も読んでいない = unread)
        guard let td = typeDriver else { return left(afterInApp?.value, via: "in-app") }
        let fallbackStart = clock.now
        let tdSnap = try await td.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - fallbackStart)
        guard let tdField = TypeReadback.match(of: element, in: tdSnap.elements) else {
            // in-app が断った回は何も消していない = 残りではなく欄を引けなかった事実
            return inAppRefused ? lost(via: "xcuitest") : left(afterInApp?.value, via: "in-app")
        }
        let clearStart = clock.now
        do {
            try await td.clearInput(ref: tdField.ref)
        } catch let error as DriverError {
            if let refused = Self.readbackRefusal(error, action: "emptying the field before retyping") { return (liveRef, refused) }
            throw error
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - clearStart)
        // 消し切れたかは XCUITest の木で見る
        let afterTD = try await read(td)
        if let afterTD, afterTD.residual != nil { return left(afterTD.value, via: "xcuitest") }
        // 打つのは in-app(読み返しの対象と同じブリッジ)。XCUITest の消去で in-app の表も作り直されるので撮り直した木の ref で撃つ
        guard let fresh = try await read(driver) else { return lost(via: "xcuitest") }
        // XCUITest の木で確かめられなかった(欄を引けない・マスク)ときは in-app の読みで確かめる = 確かめずに全文を送らない
        if afterTD?.value == nil, fresh.residual != nil { return left(fresh.value, via: "xcuitest") }
        trace(.typeRetypeClear, ["before": shorten(before), "afterClear": shorten(fresh.value), "via": "xcuitest",
                                 "outcome": fresh.value == nil ? "unverified" : "cleared"])
        return (fresh.field.ref, nil)
    }

    /// 読み返しの追送・打ち直しが「届けずに断られた」(staleRef / systemAlertBlocked / clippedOut)ときの失敗文。
    /// 主の type は届いているので、投げ直さず失敗にする(ステップの再実行は主の type を再送する)。それ以外は nil
    static func readbackRefusal(_ error: DriverError, action: String) -> String? {
        switch error {
        case .staleRef, .systemAlertBlocked, .clippedOut:
            return "type reported success but the field's value did not match the typed text, and \(action) was"
                + " refused before it was delivered — not re-sent, so the field does not receive the same text twice"
        default:
            return nil
        }
    }

    /// 読み返しの途中の断りで、呼び手が本文の送り直しに使うもの(in-app の 409 = `isTextInputFallback`・ステップのやり直しになる
    /// `readbackRefusal` の3種)の失敗文。それ以外(通信の切断等)は nil = そのまま投げる。
    /// ブリッジの文言は「ref を渡せ」(MCP の語彙)を含むので載せない
    static func refusalAfterDelivery(_ error: DriverError) -> String? {
        guard DriverError.isTextInputFallback(error) || readbackRefusal(error, action: "") != nil else { return nil }
        return "the text was typed, but the bridge refused a later request while the field's value was being checked or"
            + " corrected, so the field may not hold the expected text — not typed again,"
            + " so the field does not receive the same text twice"
    }

    /// type の事後の照合(secure 欄の文字数・改行入りの宛先)の**唯一の入口**。判定は `TypedInputCheck` / `TypedInputVerdict`
    /// (MCP の ft_type と共有)。**ロケータ有り・無しの全経路がここを通る**(経路の表は `TypedInputCheckRoutesTests`)。
    /// iOS は secure 欄が受けない文字(日本語・絵文字・タブ等)を黙って捨てるのに、ランナーも in-app も伏せ字は読み返しの
    /// 材料にしない(`isMaskedInput`)ので ok になっていた。**門は打った後の木で決める**(Flutter は焦点が入るまで textField・
    /// id が外側の other に付く)。読めなかった・門が閉じている = nil(通す)
    func typedInputFailure(_ driver: AppDriver, prior: TypedInputCheck.Prior, text: String,
                           phase: inout PhaseAccumulator) async -> String? {
        guard TypedInputCheck.needsAfterRead(prior: prior, text: text, isAndroid: isAndroid) else { return nil }
        let clock = ContinuousClock()
        let start = clock.now
        guard let snap = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass) else { return nil }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        return TypedInputCheck.failure(prior: prior, text: text, isAndroid: isAndroid, after: snap.elements)
    }

    /// ロケータ無しの type の「打つ前の値」。前の数が要る形(`needsPriorRead`)だけ打つ直前に木を1枚読む
    /// (replace の消去は反映済み)。要らない形・読めない形は前の値なし
    func focusedPriorForTyping(_ driver: AppDriver, text: String, phase: inout PhaseAccumulator) async -> TypedInputCheck.Prior {
        guard TypedInputCheck.needsPriorRead(text: text, isAndroid: isAndroid) else {
            return TypedInputCheck.Prior(focusedIn: nil)
        }
        let clock = ContinuousClock()
        let start = clock.now
        let snap = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        return TypedInputCheck.Prior(focusedIn: snap?.elements, previouslyTyped: typedFieldBeforeThisStep)
    }

    /// 打った文字が欄の領域に描かれているかを OCR で見る(`verifyTypedText` の「値が1文字も動かない」形の
    /// 判別だけに使う)。**認識器のコンパイルが終わるまで待ってから読む**(コンパイル前のまま読むと読み返しの予算を
    /// 使い切って届かなかった側へ倒れ、追送で重複した。実測 `apap`)。待った時間は `DeadlineExclusion` が
    /// ステップの締め切りから引き、呼び手は読み返しの締め切りをずらす。読みの予算は読み返しの締め切りの
    /// 残り(新しい定数を置かない)。**ocrTextVisibilityCheck を見ない**(可視性検証の OCR 段のスイッチ。
    /// 近い誤読の読み直しと同じく精度側の用途)。撮れない・読めない・予算切れは visible=false。
    /// **`fact` は visible=false の内訳**(描かれていない / 読みが成立しなかった を混ぜない。値は含めない)
    /// `visible` が nil = 分からない(OCR そのものが働いていない。RegionText.readerIsAlive)。呼び手は追送しない
    func typedTextIsOnScreen(_ driver: AppDriver, element: ElementInfo, text: String, deadline: Date) async
        -> (visible: Bool?, compileWaitSeconds: TimeInterval, fact: String?) {
        if let override = Self.typedTextOnScreenOverrideForTesting {
            let answer = override(text)
            return (answer.visible, 0, answer.fact)
        }
        guard !text.isEmpty else { return (false, 0, nil) }
        // 非対応(macOS 26)は「分からない」(nil)= 追送しない。読めなかった(false)に倒すと届いた入力を二重に打つ
        guard OCRSupport.isSupported else { return (nil, 0, OCRSupport.requirement) }
        guard let snapshot = try? await driver.snapshot(),
              let raw = try? await driver.screenshot() else {
            return (false, 0, "the screen could not be captured")
        }
        // 横向きの絵は画素が縦のまま向きだけを持つ。回さないと欄を切れず「描かれていない」側(追送)へ倒れる
        let png = ImageDownscale.displayOrientedPNG(png: raw) ?? raw
        // 黒い絵は読めなかったのと同じ扱い(追送する側)。事実だけ言い分ける
        if BlankFrameDetector.isBlackApartFromSystemBars(pngData: png) {
            return (false, 0, "the screenshot was black apart from the system bars")
        }
        let waited: TimeInterval
        switch await RegionText.awaitModelCompile(mode: .on) {
        case .alreadyReady: waited = 0
        case .compiled(let d), .finishedUnready(let d), .capped(let d):
            waited = DurationConversion.seconds(d)
        }
        let deadline = deadline.addingTimeInterval(waited)
        // この木は打つ前の木と別に撮ったもの = ref の番号がずれうるので ref では引かない(別の欄の枠を読むと「見えない」になり
        // 追送 = 二重入力)。撮り直した後の同じ欄の引き方は TypeReadback.match の1箇所。1つに決まらなければ打つ前の枠
        let frame = (TypeReadback.match(of: element, in: snapshot.elements) ?? element).frame
        let remaining = max(0, deadline.timeIntervalSinceNow)
        let result = await RegionText.resolveWithinBudget(
            expected: text, pngData: png, frame: frame, screen: snapshot.screen,
            budget: .milliseconds(Int(remaining * 1000)))
        let reading: RegionText.Reading
        switch result {
        case .read(true, _): return (true, waited, nil)
        case .read(false, let read): reading = read
        case .unreadable:
            if let unusable = await OCRReaderFact.unusable() { return (nil, waited, unusable) }
            return (false, waited, "the field's area could not be read (OCR returned no reading)")
        case .budgetExhausted: return (false, waited, "reading the field's area ran out of time")
        }
        if reading.lines.isEmpty, let unusable = await OCRReaderFact.unusable() { return (nil, waited, unusable) }
        let notFound = "OCR read \(reading.lines.count) line(s) in the field's area, none of them the typed text"
        // 英語モデルの同形異字(`ap` → `аpар`)は畳んでから見直す(OCRHomoglyphs)
        guard text.allSatisfy(\.isASCII) else { return (false, waited, notFound) }
        let folded = RegionText.readable(expected: text, lines: reading.lines.map(OCRHomoglyphs.foldToLatin))
        return (folded, waited, folded ? nil : notFound)
    }

    /// テスト用(本番では nil)。OCR を撃たずに「描かれていたか」を差し替える
    nonisolated(unsafe) static var typedTextOnScreenOverrideForTesting:
        ((String) -> (visible: Bool?, fact: String?))?

    /// 値が期待値になる/変わらなくなる(stableSeconds)/期限切れ、のいずれかまで snapshot を撮り直して
    /// 読む。awaitCommit(BridgeRouter)と同じ二重終了条件だが、取得手段がスナップショット1枚
    /// (0.3〜0.6s)なのでポーリング間隔は typePollSeconds(0.05s)より粗い typeVerifyPollSeconds を使う。
    /// 戻り値 nil = 読めない/複数候補(検証不能。TypeReadback.value 参照)。`carried` は返す値と同じ木で見た答え
    private func awaitTypeCommit(_ driver: AppDriver, element: ElementInfo, expected: String,
                                 typedOnly: String, otherFieldBaseline: [ElementInfo],
                                 deadline: Date, phase: inout PhaseAccumulator) async throws
        -> (value: String, liveRef: Int, carried: TypeReadback.CarriedText?)? {
        let clock = ContinuousClock()
        // 正規化(readbackTarget と同じ理由・同じ関数)。呼び出し側(verifyTypedText)は既に
        // 正規化済みを渡すが、ここでも掛け直す(冪等なので害はない) —— これが無いと下の早期終了
        // 条件だけ素通りし、実質一致していても stableSeconds ぶん待たされる
        let expected = FlowMatchMode.normalizeInvisibleCharacters(expected)
        let typedOnly = FlowMatchMode.normalizeInvisibleCharacters(typedOnly)
        /// 値と、最後に撮った木でのその欄の ref(追送・打ち直しはこの ref で撃つ)
        func read() async throws -> (value: String, liveRef: Int, carried: TypeReadback.CarriedText?)? {
            // one-shot なので毎回 arm し直す(elementLimitCeilingLatchedThisStep の doc)。
            // 無いと、上限で間引かれて撮り直した木で解決した対象を、この読み返しがまた
            // 既定上限で撮って見失う
            if elementLimitCeilingLatchedThisStep {
                driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
            }
            let start = clock.now
            let snap = try await driver.snapshot()
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            if TypeReadback.leftTheTree(element, in: snap.elements) { noteCodesThisStep.insert(.typeTargetLeftTree) }
            noteOtherFieldLoss(target: element, before: otherFieldBaseline, after: snap.elements, stage: "type")
            // 焦点で secure に変わった欄(Flutter)は読み返しの材料にしない(isMaskedInput)
            guard let field = TypeReadback.match(of: element, in: snap.elements),
                  !TypeReadback.isMaskedInput(field) else { return nil }
            return (FlowMatchMode.normalizeInvisibleCharacters(TypeReadback.normalizedValue(of: field)), field.ref,
                    TypeReadback.carriedIntoFollowingFields(element, expected: expected, typed: typedOnly,
                                                            before: otherFieldBaseline, after: snap.elements))
        }
        guard var (lastValue, liveRef, carried) = try await read() else { return nil }
        var lastChange = Date()
        while true {
            // **撃った文字だけになった形も「着いた」**(下の readbackTarget)。これが無いと
            // ヒントを value に載せる欄では毎回 stableSeconds ぶん待たされる
            if lastValue == expected || lastValue == typedOnly { return (lastValue, liveRef, carried) }
            if case .whole? = carried { return (lastValue, liveRef, carried) }
            if Date() >= deadline { return (lastValue, liveRef, carried) }
            if Date().timeIntervalSince(lastChange) >= Self.typeVerifyStableSeconds { return (lastValue, liveRef, carried) }
            let waitStart = clock.now
            try? await Task.sleep(for: .seconds(Self.typeVerifyPollSeconds))
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            guard let current = try await read() else { return nil }
            liveRef = current.liveRef
            carried = current.carried
            if current.value != lastValue { lastChange = Date(); lastValue = current.value }
        }
    }

    /// 読み返しが目標にする値(順序の規則と理由は `TypeReadback.readbackTarget`)。
    ///
    /// **この退化は再現していない**(現時点)。値にヒントが載る盤面として確かめられたのは
    /// **Android の E2E-CMP `#field_single`**(value="単一行" / placeholder なし。同じシナリオの
    /// `textIs "#txt_echo_length" == "len=8"` が通るので "単一行hello123" は偽)と
    /// **Google メッセージの宛先欄**の2つで、どちらも `verifiesTypedText == true` の
    /// ドライバなのでこの関数は通らない(ランナー側は同じ規則を自前で通す)。iOS の in-app(唯一の
    /// `false`)で当たる盤面はまだ無い —— `#field_single` は iOS では placeholder を**ラベル**として
    /// 出すので `priorValue` が空になる。**失敗モードが沈黙(検証を諦めたことを誰にも言わない)なので、
    /// witness が無くても塞ぐ**
    static func readbackTarget(expected: String, typedOnly: String, actual: String,
                               protectedPrefixCount: Int = 0) -> String {
        // 不可視文字を正規化してから比較する(MCP の
        // replaceVerificationNote/appendVerificationNote と同じ規律)。self-contained にする
        // (呼び出し側での正規化に依存しない) —— これが無いと、ゼロ幅文字が expected/typedOnly/actual
        // のどれか1つにだけ混じった時点で .unverifiable に落ち、追送も打ち直しも走らず受理される。
        // 順序の規則は TypeReadback.readbackTarget(ランナーと共有)
        TypeReadback.readbackTarget(expected: FlowMatchMode.normalizeInvisibleCharacters(expected),
                                    typedOnly: FlowMatchMode.normalizeInvisibleCharacters(typedOnly),
                                    actual: FlowMatchMode.normalizeInvisibleCharacters(actual),
                                    protectedPrefixCount: protectedPrefixCount)
    }

    /// 読み返しの打ち切り時間・停滞許容周回数・安定待ち。BridgeRouter.handleType の
    /// typeBudgetSeconds/typeMaxStagnantRounds/typeStableSeconds と値を揃える(Runner は
    /// SPM ターゲットではなく TypeReadback 以外を共有 import できないため定数は独立管理)
    private static let typeVerifyBudgetSeconds: TimeInterval = 8
    private static let typeVerifyMaxStagnantRounds = 4
    private static let typeVerifyStableSeconds: TimeInterval = 1.5
    /// ポーリング間隔。BridgeRouter の typePollSeconds(0.05s)より粗い(取得がスナップショット
    /// 1枚 0.3〜0.6s かかるため、それより細かく刻んでも意味がない)
    private static let typeVerifyPollSeconds: TimeInterval = 0.3

    /// in-app の木で決めた要素を XCUITest の木の中で引き直す(ref はブリッジごとに別名前空間)。セレクタでは引き直さない
    /// (先頭の一致は、撃つと決めた要素と限らない)。同じ要素と言い切れなければ nil = 呼び手は決めた枠の中心(座標)へ送る
    private func counterpartOnTypeDriver(_ td: AppDriver, of element: ElementInfo, in inApp: SnapshotResponse,
                                         phase: inout PhaseAccumulator) async throws -> ElementInfo? {
        let clock = ContinuousClock()
        let start = clock.now
        let xcTree = try await td.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        try yieldToDeclaredInterruption(in: xcTree)
        // id の一致は、in-app の側でも1つのときだけ(XCUITest の木に片方しか出ないと別の行になる)
        if !(element.identifier ?? "").isEmpty,
           !ElementCorrespondence.isTheOnlyOne(element, in: inApp.elements) { return nil }
        guard let same = ElementCorrespondence.sameElement(element, in: xcTree.elements) else { return nil }
        return NestedSwitch.inner(of: same, in: xcTree.elements, isAndroid: isAndroid) ?? same
    }

    /// 決めた要素を typeDriver で tap する
    func tapViaTypeDriver(_ td: AppDriver, element: ElementInfo, in snapshot: SnapshotResponse,
                          phase: inout PhaseAccumulator) async throws {
        let target = try await counterpartOnTypeDriver(td, of: element, in: snapshot, phase: &phase)
        let clock = ContinuousClock()
        let start = clock.now
        if let target {
            try await td.tap(ref: target.ref)
        } else {
            try await td.tap(x: element.frame.centerX, y: element.frame.centerY)
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
    }

    /// 決めた要素を typeDriver で長押しする
    func pressViaTypeDriver(_ td: AppDriver, element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                            phase: inout PhaseAccumulator) async throws {
        let target = try await counterpartOnTypeDriver(td, of: element, in: snapshot, phase: &phase)
        let duration = step.duration ?? FlowStep.defaultTapHoldSeconds
        let clock = ContinuousClock()
        let start = clock.now
        if let target {
            try await td.press(ref: target.ref, duration: duration)
        } else {
            try await td.press(x: element.frame.centerX, y: element.frame.centerY, duration: duration)
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
    }

    /// typeDriver で clearInput を試みる。ref はブリッジごとに別名前空間なので typeDriver 側 snapshot で
    /// 取り直す(typeViaTypeDriver と同じ理由)。解決できなければ false(呼び出し側で再スロー)。
    /// `keyboardWitness` = 主ドライバ(inapp-boost モードの in-app)が申告したキーボードの枠。撮り直した欄の中心がその下なら
    /// XCUITest で撃たずに false(呼び手は in-app で消す。`TapTargetGeometry.focusTapCentreUnderKeyboard`)
    func clearViaTypeDriver(_ td: AppDriver, step: FlowStep, keyboardWitness: FTRect?,
                                    phase: inout PhaseAccumulator) async throws -> Bool {
        let clock = ContinuousClock()
        var start = clock.now
        let snapshot = try await td.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let resolved = LocatorResolver.resolveDetailed(step: step, in: snapshot) else { return false }
        if TapTargetGeometry.focusTapCentreUnderKeyboard(resolved.element, keyboardWitness: keyboardWitness, screen: snapshot.screen) {
            return false
        }
        start = clock.now
        do {
            try await td.clearInput(ref: resolved.element.ref)
        } catch {
            throw Self.clearFocusRefusalInDSLTerms(error, step: step, element: resolved.element)
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        return true
    }

    /// XCUITest ランナーの消去の 422「tapping the ref did not move keyboard focus …」を DSL の言葉に直す(DSL の利用者は ref を
    /// 渡していない)。静的テキストなら入力欄でないことを添える(iOS は RN の OTP の箱も staticText で来るので撃つ前には断らない)。
    /// 文言の先頭は Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift の BridgeError(422, …) と同期
    static func clearFocusRefusalInDSLTerms(_ error: Error, step: FlowStep, element: ElementInfo) -> Error {
        guard case DriverError.badResponse(422, let body) = error else { return error }
        // 1行目は事実だけ(staticText だという事実を含める)・対処は remedyLine の1か所(DR-283)
        let isStatic = element.type == "staticText"
        let staticFact = isStatic ? " (the target is a staticText, display-only text)" : ""
        let pointAtField = "Point the selector at the input field itself"
        if body.hasPrefix(Self.runnerFocusRefusalPrefix) {
            let rest = body.dropFirst(Self.runnerFocusRefusalPrefix.count)
            return DriverError.badResponse(status: 422, body: "tapping \(step.locatorSummary) did not move keyboard focus to it" + rest + staticFact
                + FailureTextLayout.remedyLine(isStatic ? pointAtField
                    : "If the target is a text field, it may be under a bar at the edge of the screen or under the soft keyboard:"
                    + " close the keyboard first (hideKeyboard()), or scroll before this step until the whole field is in view."
                    + " Otherwise point the selector at the input field itself"))
        }
        // 「nothing has keyboard focus, so …. If you passed a ref, …」: 後半は ref を渡した呼び手向けで DSL では従えない(43周目 im4 F3)。
        // 最初の文の事実だけ残し、何を叩いたかをロケータで言う
        if body.hasPrefix(Self.runnerNoFocusPrefix) {
            let fact = body.prefix(while: { $0 != "." })
            return DriverError.badResponse(status: 422, body: "\(fact) after tapping \(step.locatorSummary)" + staticFact
                + FailureTextLayout.remedyLine(pointAtField))
        }
        // 「keyboard focus did not move when the target was tapped — … The ref is probably not a text input: pass the ref …」
        // ランナーの 422 の本文の後半は ref を渡した呼び手向けで DSL では従えない。欄がキーボードの下に数 pt しか出ていない形でも出る
        // (押した中心がキーボードの上端で、焦点が動かない)ので、ref の案内でなく従える対処(入力欄そのものを指す・キーボードを閉じる)を言う
        if body.hasPrefix(Self.runnerFocusDidNotMovePrefix) {
            var fact = body.components(separatedBy: " The ref is probably").first ?? body
            while fact.hasSuffix(".") { fact.removeLast() }
            return DriverError.badResponse(status: 422, body: "after tapping \(step.locatorSummary), " + fact + staticFact
                + FailureTextLayout.remedyLine(isStatic ? pointAtField
                    : "If the target is a text field, it may be mostly under the soft keyboard (only a sliver shows above it):"
                    + " close the keyboard first (hideKeyboard()) or scroll the field into view. Otherwise point the selector at the input field itself"))
        }
        return error
    }
    /// `/type` の 422 が投げられて抜ける回にも、消した事実を足す(status は保つ)
    static func notingClearedContent(_ error: Error) -> Error {
        guard case DriverError.badResponse(422, let body) = error else { return error }
        return DriverError.badResponse(status: 422, body: TypeReadback.notingClearedContent(body))
    }

    /// ロケータなしの `type` が焦点の欄の無さで断られた 422 を、打つ手の言葉にする。ランナーの本文は消去(replace の前段)の話や
    /// ref を渡した呼び手向けの案内で、DSL の `type("…")` では従えない
    static func unfocusedTypeRefusalInDSLTerms(_ error: Error) -> Error {
        guard case DriverError.badResponse(422, let body) = error else { return error }
        // 直前に叩いた欄へ打ち直す救済は ref を渡す = 叩いた後の焦点の断りが出うる。DSL に ref は無い
        if body.hasPrefix(Self.runnerFocusRefusalPrefix) {
            return DriverError.badResponse(status: 422, body: "tapping the input field did not move keyboard focus to it"
                + body.dropFirst(Self.runnerFocusRefusalPrefix.count))
        }
        guard body.hasPrefix(Self.runnerNoFocusPrefix) else { return error }
        return DriverError.badResponse(status: 422, body: "nothing has keyboard focus, so there is nothing to type into"
            + FailureTextLayout.remedyLine("Tap the input field first, or name it in the call: type(\"#field\", \"text\")"))
    }

    /// Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift の `requireFocusMoved` の 422 の先頭と同期
    static let runnerFocusDidNotMovePrefix = "keyboard focus did not move when the target was tapped"
    static let runnerFocusRefusalPrefix = "tapping the ref did not move keyboard focus to it"
    /// Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift の type / clear の 422 の先頭と同期
    static let runnerNoFocusPrefix = "nothing has keyboard focus, so there is"


    enum ClearOutcome {
        /// `actingDriverSnapshot` = 消去の中で**最後に撮った木が actingDriver のものだったとき**のその木(nil = 撮っていない・
        /// 最後の撮影が別のドライバ)。ブリッジは撮るたびに ref の表を作り直すので、消去の後に撃つ ref はこの木か
        /// 撮り直した木から引く(撮る前の ref は別の欄を指しうる = E2E-CMP S0040 で xyz がパスワード欄へ入った)
        case cleared(driverFallback: String?, actingDriverSnapshot: SnapshotResponse?)
        case failed(String)
        /// 消去は撃ったが値が残った(`residualClearOutcome`)。覆い・焦点などの撃たない断りは `.failed`。
        /// type の置き換えだけが `UnemptiedFieldAppend` を通せる(clearInput では `.failed` と同じ)
        case unemptied(String)
    }

    /// type/clearInput を**撃つ前に**断る文言(nil = 撃ってよい)。ドライバは打つ・消す前に対象をタップするので、
    /// 対象がボタン等なら押してしまう(送信・購入)。断るのは型が `positivelyNonTextInputTypes`(ボタン等)のとき。
    /// **自前描画でも断る**: 編集できる要素は全経路で入力型を名乗る(iOS in-app = テキスト入力の trait、XCUITest =
    /// elementType、Android = Compose/Flutter とも EditText)。自前描画の本物の欄が別の型に落ちるのは `clickable`
    /// で、この集合に無い。MCP の ft_type は入力型以外を全部断る(より厳しい)ので、判断はこれで揃う側へ寄る。
    /// 内側に入力欄がちょうど1つある容器(`nonInputTypeTargetNote` が non-nil)は従来どおり撃つ
    func nonTextInputPreflightRefusal(_ element: ElementInfo, in elements: [ElementInfo],
                                      action: String) -> String? {
        let verdict = TapTargetGeometry.typeTargetVerdict(element, in: elements)
        // staticText = 押せない TextView / 葉のテキスト(Android。押せる要素は "clickable" に写る = OTP の箱は断らない)・iOS の押せない Text /
        // UILabel。**iOS でも入力欄は staticText で来ない**(in-app = UITextField/UITextView のクラスとテキスト入力 trait を staticText の trait より先に
        // 見る = InAppSnapshot.elementType・XCUITest = elementType が textField / textView)ので、断ってよい。
        // 押して焦点の接続を探しても入力欄ではなく、4 秒待って「target node not found」と事実と違う理由で落ちていた
        // **Android だけ**: RN の iOS の木では押せる OTP の箱も staticText で来て、箱を押してから打てば入る(iOS へ広げた版が
        // RN の OTP を撃つ前に断った = 33周目 im4 F1)。Android は押せる要素を clickable の型で返すので見分けられる
        // **中心を入力欄がちょうど1つ含むなら断らない**: 押せば下の欄に焦点が移り、ブリッジは押した点の入力欄へ打つ(InputInjector の
        // findEditable)。View・RN の OTP の箱は隠れた欄 #field_otp の枠の中の staticText で来る(34周目 alocal F2・tap → type は otp=123456)
        if action == "type" || action == "clearInput", isAndroid, element.type == "staticText",
           verdict == .notATextField(positively: false), TypedFieldEvidence.textInputUnderCentre(of: element, in: elements) == nil {
            return action == "type"
                ? "the target is a staticText, not a text field — refusing before anything is typed"
                    + " (it is display-only text that cannot take input). Point the selector at the input field itself."
                : "the target is a staticText, not a text field — refusing before anything is cleared"
                    + " (it is display-only text with no input to clear). Point the selector at the input field itself."
        }
        guard verdict == .notATextField(positively: true) else {
            return nil
        }
        return "the target is \(EnglishArticle.indefinite(element.type)), not a text field — refusing before anything is"
            + " \(action == "type" ? "typed" : "cleared") (\(action) taps its target first, so the"
            + " \(element.type) would fire — a submit or a purchase). Point the selector at the input field itself."
    }

    /// **キーボードの下の対象へ届かせる**(tap・type・clearInput)。ユーザー決定「人が操作できないときだけ失敗にし、
    /// 人ができる操作はツールも最善を尽くす」—— 人はキーボードを閉じてから押す。送って外せる画面は呼び手が先に
    /// `liftCoveredTarget` で外している。残ったら**副作用の無い手段だけで**閉じ(`closeKeyboardWithoutSideEffects`)、
    /// 閉じた後の木で引き当て直す。閉じなければ失敗 —— 閉じられるのが Enter だけの画面(Compose の iOS の住所フォーム)で
    /// Enter を勝手に撃つと欄の確定操作(送信・検索)が走るので撃たない(ユーザー決定)。シナリオが pressEnter を書く。
    /// 覆われたまま撃たない理由: 焦点を当てるタップがキーボードに当たり、打鍵が前の欄へ流れ込む(受け手の 4.7 インチ実機で
    /// 市区町村の欄に住所が3回追記された)。in-app は座標を使わず焦点を当てるので、**人ができない操作が iOS だけ緑になっていた**。
    /// 判定は MCP の門(`MCPServer.keyboardRefusal`)と同じ `KeyboardOcclusion`。nil = 覆われていない
    func reachPastKeyboard(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, action: String,
                           allowsVisiblePart: Bool, focusesVisiblePart: Bool = false,
                           priorTap: ElementInfo?, retapsFocusedField: Bool, snapshotSource: CoverLiftSnapshotSource,
                           phase: inout PhaseAccumulator) async throws -> KeyboardReach? {
        let occlusion = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                  screen: snapshot.screen)
        guard occlusion.advisory(for: element) != nil else { return nil }
        // **いま焦点を持つ欄へ打つのに、キーボードの下かどうかは関係ない**: ドライバは焦点の欄にはタップせずに打つ
        // (XCUITest = alreadyFocusedInput・in-app = 直前の tap が焦点を立てた欄は叩き直さない = FocusLanding.skipsRetapBeforeText。
        // それ以外の in-app は欄の座標を合成タップで叩いてから打つ)。人も焦点の欄にはそのまま打てる。
        // 複数行の欄はキーボードを閉じる副作用の無い手段が無く(hideKeyboard は改行を入れる)、ここで断ると打てる場面を失敗にする
        // clearInput も同じ(XCUITest ランナーの clear も `alreadyFocusedInput` で焦点の欄を叩かない。mxa F10)
        // 焦点の印を木に出さない構成(Flutter の in-app)は、直前の tap がこの欄を叩いていて他に焦点が無いことで代える
        // **撃つドライバが焦点の欄でも叩き直す(in-app = `retapsFocusedField`)なら、叩き直しで断られない形だけ任せる**: in-app は直前の
        // tap のステップがその欄に焦点を立てたときだけ叩き直しを省き(`FocusLanding.skipsRetapBeforeText`。type / clear の焦点立ては
        // 数えない)、叩くなら欄のキーボードより上の帯を叩く(`FocusLanding.focusTapPoint`)= 帯が無ければ撃たずに断る。RN の iOS で
        // type の後の丸ごとキーボードの下の欄への clearInput / replace が断られ続けて赤だった(OI-202 ②)
        if action == "type" || action == "clearInput", KeyboardWait.isShown(snapshot),
           element.focused == true || InputFocusRescue.tapFocusedIt(element, priorTap: priorTap, in: snapshot.elements),
           !retapsFocusedField || inAppLeavesFocusedFieldReachable(element, keyboard: occlusion.frame, elements: snapshot.elements) {
            return nil
        }
        let nothing = "nothing was " + (action == "type" ? "typed" : action == "clearInput" ? "cleared" : "tapped")
        let note: String
        switch try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) {
        case .notClosed(let tried):
            // 押すだけの tap は、閉じられなくても上端がキーボードの上に見えていれば、人と同じくその部分を押す
            if allowsVisiblePart, let visible = occlusion.visibleAboveKeyboard(element, scale: driver.pointScale) {
                return .visiblePart(visible, note: "the target's centre is under the soft keyboard and the keyboard could not be"
                    + " closed without side effects (\(tried)) — tapped its visible part above the keyboard")
            }
            // 打つ・消すは、人と同じく見えている部分を押して焦点を立ててから撃つ。立ったと確かめられなければ撃たない
            if focusesVisiblePart, let visible = occlusion.visibleAboveKeyboard(element, scale: driver.pointScale) {
                return try await focusVisiblePart(visible, of: element, in: snapshot, step: step, nothing: nothing, tried: tried,
                                                  retapsFocusedField: retapsFocusedField, snapshotSource: snapshotSource,
                                                  phase: &phase)
            }
            return .refused("the target's centre (\(Int(saturating: element.frame.centerX)), \(Int(saturating: element.frame.centerY))) is under"
                + " the soft keyboard and the keyboard could not be closed without side effects (\(tried)) — \(nothing)"
                + (step.direction == nil && ContainerGeometry.clippingContainer(of: element, in: snapshot.elements,
                                                                               inferring: step.containerInference ?? true) != nil
                    ? FailureTextLayout.remedyLine("It is in a container that scrolls: add scroll: to this step (for example scroll: .down)"
                        + " to bring it above the keyboard") : "")
                + FailureTextLayout.remedyLine("The return key may close it, but it also fires the field's action (submit, search or moving to the"
                    + " next field), so it is not pressed automatically: call pressEnter() before this step if that is"
                    + " intended"))
        case .notShown: note = "the keyboard had closed by itself before reaching the target"
        case .closed(let closedNote, _, _): note = closedNote + " — the target was under it"
        }
        let clock = ContinuousClock()
        let start = clock.now
        let after: SnapshotResponse
        switch snapshotSource {
        case .primary: after = try await freshSnapshot(.afterOwnMove)
        case .driver(let other): after = try await other.snapshot(bypassingCache: true)
        }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let (found, _) = SameTargetResolution.resolve(step: step, original: element,
                                                            originalElements: snapshot.elements, in: after) else {
            return .refused("\(note), but the target is not on the screen afterwards: \(step.locatorSummary) (\(nothing))")
        }
        let still = KeyboardOcclusion.resolve(reported: after.keyboardFrame, in: after.elements, screen: after.screen)
        guard still.advisory(for: found) == nil else {
            return .refused("\(note), but the target is still under the soft keyboard afterwards (\(nothing))")
        }
        return .reached(element: found, snapshot: after, note: note)
    }

    /// キーボードを閉じられない欄の見えている部分を押して焦点を立て、撮り直した木でその欄の焦点を確かめる(type / clearInput 用)。
    /// 押すのは欄そのものなので、確かめに失敗しても撃ち直さない。焦点が立たなければ打鍵は前の欄へ流れ込むので断る。
    /// in-app が焦点の欄を叩き直す構成は、叩き直しがキーボードより上の帯に当たる形のときだけ通す(`inAppLeavesFocusedFieldReachable`)
    private func focusVisiblePart(_ visible: FTRect, of element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                                  nothing: String, tried: String, retapsFocusedField: Bool,
                                  snapshotSource: CoverLiftSnapshotSource, phase: inout PhaseAccumulator) async throws -> KeyboardReach {
        let head = "the target's centre is under the soft keyboard and the keyboard could not be closed without side effects (\(tried))"
        let tapper: AppDriver
        if case .driver(let other) = snapshotSource { tapper = other } else { tapper = driver }
        let clock = ContinuousClock()
        var start = clock.now
        // **焦点の印を1つも出さない木(Flutter の iOS の in-app)で、欄を叩き直すドライバ(in-app)なら、ホストは押さずにブリッジへ任せる**:
        // 木からは押した後に焦点が移ったかを言えない。in-app は ref の type / clear の前に欄のキーボードより上の帯を叩き
        // (`FocusLanding.focusTapPoint`)、叩く前の受け口と比べて欄へ移ったと確かめられなければ撃たずに 409 で断る(`requireFocusMoved`)。
        // 409 の後の XCUITest への回しも中心がキーボードの下なら撃たない(`focusTapCentreUnderKeyboard`)= 前の欄へは打たない。
        // ホストが先に押すと、叩き直しの前に焦点がもう移っていて受け口が動かず、ブリッジの確かめの材料(`movedSinceTap`)が消える
        if retapsFocusedField, KeyboardWait.isShown(snapshot), !snapshot.elements.contains(where: { $0.focused == true }) {
            let current: SnapshotResponse
            switch snapshotSource {
            case .primary: current = try await freshSnapshot(.afterOwnMove)   // 閉じる試みの読みで ref の表が作り直されている
            case .driver(let other): current = try await other.snapshot(bypassingCache: true)
            }
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            guard let (found, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                originalElements: snapshot.elements, in: current) else {
                return .refused("\(head), and the target is not on the screen afterwards: \(step.locatorSummary) (\(nothing))")
            }
            let keyboard = KeyboardOcclusion.resolve(reported: current.keyboardFrame, in: current.elements, screen: current.screen).frame
            guard KeyboardWait.isShown(current), !current.elements.contains(where: { $0.focused == true }),
                  inAppLeavesFocusedFieldReachable(found, keyboard: keyboard, elements: current.elements) else {
                return .refused("\(head) — no part of the target the bridge can tap is above the keyboard (\(nothing))")
            }
            return .focusedVisiblePart(element: found, snapshot: current, note: head + " — the tree marks no field as focused, so the bridge"
                + " taps the target's visible part above the keyboard and confirms focus moved to it before acting")
        }
        let fellBack = try await tapPoint(x: visible.centerX, y: visible.centerY, via: tapper).map { "; \($0)" } ?? ""
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        start = clock.now
        let after: SnapshotResponse
        switch snapshotSource {
        case .primary: after = try await freshSnapshot(.afterOwnMove)
        case .driver(let other): after = try await other.snapshot(bypassingCache: true)
        }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let (found, _) = SameTargetResolution.resolve(step: step, original: element,
                                                            originalElements: snapshot.elements, in: after) else {
            return .refused("\(head) — tapped its visible part above the keyboard, but the target is not on the screen afterwards: \(step.locatorSummary) (\(nothing))")
        }
        // 焦点の印を1つも出さない木では、押した後に移ったとも移らなかったとも言えない(叩き直すドライバは上で押す前にブリッジへ任せている)。
        // 木の印だけが材料なので断る(「移らなかった」とは言い切らない)。別の要素が焦点を申告していれば移っていない
        guard found.focused == true, KeyboardWait.isShown(after) else {
            if KeyboardWait.isShown(after), !after.elements.contains(where: { $0.focused == true }) {
                return .refused("\(head) — tapped its visible part above the keyboard, but the tree marks no field as focused, so it could not be confirmed that keyboard focus moved to it (\(nothing)). The tap was not repeated")
            }
            return .refused("\(head) — tapped its visible part above the keyboard, but keyboard focus did not move to it, so typing would go to another field (\(nothing)). The tap was not repeated")
        }
        let keyboard = KeyboardOcclusion.resolve(reported: after.keyboardFrame, in: after.elements, screen: after.screen).frame
        if retapsFocusedField, !inAppLeavesFocusedFieldReachable(found, keyboard: keyboard, elements: after.elements) {
            return .refused("\(head) — tapped its visible part above the keyboard and focus moved to it, but the bridge would tap the field again at a point under the keyboard (\(nothing))")
        }
        return .focusedVisiblePart(element: found, snapshot: after, note: head + " — tapped its visible part above the keyboard and confirmed focus moved to it" + fellBack)
    }

    /// **窓がキーボードの上へ縮んで、下の要素が木から消えている**(Android の adjustResize)ときの解決。Android は
    /// キーボードの矩形を申告せず `keyboardShown` だけ来ることがある(sut-ec-mobile の住所フォーム)ので、出ていれば対象にする。
    /// iOS も、キーボードが出ているのに対象が木に無ければ同じ(Compose の中身がキーボードの上へ縮んでも根は全画面のまま残り、
    /// 窓の縮みとは判定できない = 押し出された欄が見つからないで赤になっていた)。人はキーボードを
    /// 閉じれば押せるので、見つからないと言う前に副作用の無い手段で閉じて探し直す(`reachPastKeyboard` と同じ方針)。
    /// **待ち切った後だけ**撃つ(先に閉じると、キーボードと一緒に出る候補一覧などを待たずに消してしまう)。
    /// 対象を引く指の操作(`PreFireGuard.keyboardSensitiveActions`)。nil = 対象外・閉じても見つからない
    func resolveAfterClosingKeyboard(_ action: String, step: FlowStep, in snapshot: SnapshotResponse,
                                     phase: inout PhaseAccumulator) async throws -> KeyboardRetry {
        // in-app が「モーダルの view の外を木から外した」と申告した木は、対象が無い理由がモーダルと分かっている。
        // キーボードへ帰属せず、閉じる tap も撃たない(幕の上を叩く)。失敗文は `modalScopeHint`
        guard !ModalCoverGeometry.hasModalScope(snapshot),
              PreFireGuard.keyboardSensitiveActions.contains(action),
              KeyboardWait.isShown(snapshot) || (!isAndroid
                && KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                             screen: snapshot.screen).windowResizedAboveKeyboard) else {
            return .notAttempted
        }
        let closed = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
        // 閉じる試みの結果は捨てない: 失敗文が「閉じた・閉じられなかった」を事実で言う(閉じてから失敗したのに「閉じろ」と言わない)
        let note: String
        let touchedScreen: Bool
        switch closed {
        case .notShown: return .notAttempted
        case .notClosed(let tried): return .notClosed(tried)
        case .closed(let closedNote, _, let touched): note = closedNote; touchedScreen = touched
        }
        let clock = ContinuousClock()
        let start = clock.now
        let after = try await freshSnapshot(.afterOwnMove)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        // 閉じた後にキーボードの上の要素が消えていたら、画面が変わった(閉じる tap がダイアログの外の幕を叩いた・欄の焦点が外れて
        // アプリが自分で閉じた等)。対象が現れても、利用者が書いたのはその画面への操作ではないので撃たない。閉じ方(touchedScreen)は文言だけに使う
        let keyboardRect = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                     screen: snapshot.screen).frame ?? snapshot.keyboardFrame
        if !isAndroid, let keyboardRect {
            let gone = Self.elementsGoneAfterKeyboardClose(keyboard: keyboardRect, before: snapshot, after: after)
            if !gone.isEmpty { return .closedChangedScreen(note: note, gone: gone, touchedScreen: touchedScreen, snapshot: after) }
        }
        guard let (found, usedFallback) = LocatorResolver.resolve(step: step, in: after) else {
            return .closedButNotFound(note: note, snapshot: after)
        }
        return .reached(element: found, usedFallback: usedFallback, snapshot: after,
                        note: note + " — the target was not on the screen while the keyboard was up")
    }

    /// in-app が `accessibilityViewIsModal` の view の外を木から外したと申告した木で解決できなかったときの案内
    /// (`SnapshotResponse.modalScope`)。待っても閉じないので `waitSeconds:` は案内しない。申告が無い木は nil = 従来の案内
    /// `step` = 失敗したステップ。**id で指しているとき**だけ、モーダルの中の id の無い操作できる要素の可能性を添える(
    /// 型・ラベルの一致で候補を推さない = 「居るかもしれない」までで、選び方は利用者へ)
    /// `inFront`: in-app の木が空の間にアプリの XCUITest の木に要素があった(`xcuitestTreeInFrontOfEmptyTree`。照会しない呼び手は nil)
    static func modalScopeHint(_ snapshot: SnapshotResponse, step: FlowStep? = nil, systemUIWaited: Bool = false,
                               inFront: SnapshotResponse? = nil) -> String? {
        guard let scope = snapshot.modalScope, scope.droppedCount > 0 else { return nil }
        let frames = scope.frames.prefix(2).map { "(\(Int(saturating: $0.x)),\(Int(saturating: $0.y)) \(Int(saturating: $0.width))x\(Int(saturating: $0.height)))" }
            .joined(separator: ", ")
        let samples = scope.droppedSamples.isEmpty ? "" : " (" + scope.droppedSamples.joined(separator: "; ") + ")"
        // 木が 0 要素なら「待っても戻らない」と言わない: 実測(E2EX-iOS の SwiftUI の Menu)ではメニューを閉じる間の約 1.2 秒だけこの形で、その後は申告ごと消えた
        if snapshot.elements.isEmpty {
            // システムの UI を待った後の空の木は、閉じている途中のメニューでなくアプリの外の UI の下(待っても戻らない)
            if SystemUIOverEmptyTree.applies(snapshot, waitedForSystemUI: systemUIWaited) {
                return " — the screen tree had 0 elements at the last read: " + SystemUIOverEmptyTree.fact
                    + FailureTextLayout.remedyLine(SystemUIOverEmptyTree.remedy)
            }
            // XCUITest の木に要素がある = 閉じかけのメニューかは分からないので「閉じている途中」とも「待っても戻らない」とも言わない
            if let inFront, SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: snapshot, xcuitest: inFront) {
                return " — the screen tree had 0 elements at the last read: " + SystemUIOverEmptyTree.xcuitestFact(inFront)
                    + FailureTextLayout.remedyLine(SystemUIOverEmptyTree.xcuitestRemedy)
            }
            return " — the screen tree had 0 elements at the last read, while a modal view or popup layer\(frames.isEmpty ? "" : " at \(frames)")"
                + " was reported to leave \(scope.droppedCount) element group(s) out of the tree\(samples); a menu or transition that is"
                + " still closing reads this way, so nothing on the screen could be checked"
        }
        return " — a modal view or popup layer\(frames.isEmpty ? "" : " at \(frames)") is open and left \(scope.droppedCount) element group(s) out of"
            + " the tree\(samples)"
            + FailureTextLayout.remedyLine("If the target is behind it, close the modal (dismiss the dialog) first — waiting will not bring back"
                + " what is behind it") + (step.map { modalIdlessElementsClause($0, snapshot) + modalLabellessElementsClause($0, snapshot) } ?? "")
    }

    /// id で指して見つからず、モーダルの中(木に残った要素)に id の無い操作できる要素があるときだけ言う添え書き。無ければ空
    static func modalIdlessElementsClause(_ step: FlowStep, _ snapshot: SnapshotResponse) -> String {
        guard step.locator?.id != nil else { return "" }
        let hasIdless = snapshot.elements.contains {
            ($0.identifier ?? "").isEmpty && BridgeSnapshotThinning.operableTypes.contains($0.type)
        }
        guard hasIdless else { return "" }
        return "; or the target may be one of the elements inside the modal that have no id — select it by its label or type"
    }

    /// ラベルで指して見つからず、モーダルの枠の中に**ラベルも値も無い**押せる要素(書ける id だけ持つ)があるときだけ言う添え書き。
    /// id の添え書きと対。どれが対象かは推さない(合否は変えない)。要素の選びは `ModalScopeContents.labellessOperables`。無ければ空
    static func modalLabellessElementsClause(_ step: FlowStep, _ snapshot: SnapshotResponse) -> String {
        guard step.locator?.label != nil, step.locator?.id == nil else { return "" }
        let ids = ModalScopeContents.labellessOperables(in: snapshot).compactMap(\.identifier)
            .map { SelectorNaming.asWritten("#\($0)") }
        guard !ids.isEmpty else { return "" }
        let cap = ModalScopeContents.listedIdLimit
        let shown = ids.prefix(cap).joined(separator: ", ") + (ids.count > cap ? ", …" : "")
        return "; the modal has clickable element(s) the app reports no label for (\(shown)) — the target may be one of them: select it by id"
    }

    /// `resolveAfterClosingKeyboard` の結果。呼び手(`StepExecutor+Actions`)が失敗文を決める
    enum KeyboardRetry {
        /// キーボードが出ていない・種類が対象外・閉じる前に既に消えていた
        case notAttempted
        case reached(element: ElementInfo, usedFallback: FlowLocator?, snapshot: SnapshotResponse, note: String)
        /// 閉じられなかった(値は試したこと)
        case notClosed(String)
        /// 閉じた(= 画面を変えた)が、閉じた後の木にも対象が無い
        case closedButNotFound(note: String, snapshot: SnapshotResponse)
        /// 閉じる tap の後にキーボードの上の要素が消えた(`gone` = 消えた要素の名前)。対象は撃たない。
        /// 失敗文は呼び手(`StepExecutor+Actions`)の `default` ではなく専用の節で事実を言う
        case closedChangedScreen(note: String, gone: [String], touchedScreen: Bool, snapshot: SnapshotResponse)
    }

    /// `closedChangedScreen` の失敗文の節。**言うのは事実だけ**(叩いた点・消えた要素・対象は撃っていない)で、原因は推測しない
    /// `touchedScreen` が false(resign・戻るキー)なら「That tap」と言わない(画面を叩いていない)
    static func keyboardCloseChangedScreenClause(note: String, gone: [String], touchedScreen: Bool) -> String {
        " (the soft keyboard was up and the target was not on the screen; \(note). "
            + (touchedScreen ? "That tap was not side-effect free: " : "Closing the keyboard was not side-effect free: ")
            + "\(gone.joined(separator: ", ")) disappeared from the screen after it, so the target was not touched — "
            + "the screen the step was written for may have been closed or replaced)"
            + FailureTextLayout.remedyLine("Close the keyboard from the app first and check the screen")
    }

    /// 閉じる前にキーボードの上にあって、後の木に無い要素の名前(最大3件・並びは名前順。空 = 変化なし)。
    /// 比較の規則は `contentAbove` / `SnapshotContent.contents(of:)`(位置を見ない・増えた要素は数えない)
    /// **キーボードの上端に接した帯(入力補助のバー = inputAccessoryView 等。画面幅の半分以上)の中の要素は数えない** ——
    /// キーボードと一緒に消えるのが正当で、数えると「完了」バー付きの画面のキーボードの下の対象が全部赤になる。
    /// **帯はキーボードの上の領域の半分より低く、焦点の欄を含まないものだけ**(バーは帯であって中身ではない・入力補助のバーは
    /// 編集中の欄を持たない)—— キーボードを避けて上端まで縮んだ全幅の容器(SwiftUI の ScrollView 等)や、キーボードの上に
    /// 載ったボトムシート・ダイアログも下端が接するので、帯にすると中身が全部除外されて検出が効かなくなる
    /// **焦点の欄の枠の内側にある、ラベルも値も無い `other` / `image`(欄の飾り)は数えない** —— 焦点が外れると消えるのが正当
    /// (RN paper の欄の下線 `#text-input-underline` は欄 (50,392 302x56) の内側 (50,446.5 302x2)・木では欄の子ではない = 枠で決める)。
    /// 欄そのもの・ラベルを持つ要素は数える(ダイアログごと閉じれば欄もボタンも消える。大きな焦点の欄の中に描かれた覆いも数える)。
    /// 除くのは要素そのもの(同じ署名の別の要素は数える)
    static func elementsGoneAfterKeyboardClose(keyboard: FTRect, before: SnapshotResponse, after: SnapshotResponse) -> [String] {
        Array(allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: before, after: after).prefix(3))
    }

    /// `elementsGoneAfterKeyboardClose` の全件(名前順)。件数を言う呼び手(hideKeyboard の成功時の注記)が使う
    static func allElementsGoneAfterKeyboardClose(keyboard: FTRect, before: SnapshotResponse, after: SnapshotResponse) -> [String] {
        let focusedElements = before.elements.filter { $0.focused == true }
        let focused = focusedElements.map(\.frame)
        let decorationRefs = Set(before.elements.filter { e in
            e.focused != true && (e.type == "other" || e.type == "image")
                && (e.label ?? "").isEmpty && (e.value ?? "").isEmpty
                && focusedElements.contains { f in
                    e.frame.x >= f.frame.x - 1 && e.frame.x + e.frame.width <= f.frame.x + f.frame.width + 1
                        && e.frame.y >= f.frame.y - 1 && e.frame.y + e.frame.height <= f.frame.y + f.frame.height + 1
                }
        }.map(\.ref))
        let renamedRefs = TypedFieldEvidence.captionsRenamedInFocusedField(focused: focusedElements, before: before, after: after)
        var undecorated = before
        undecorated.elements = before.elements.filter { !decorationRefs.contains($0.ref) && !renamedRefs.contains($0.ref) }
        let bands = before.elements.filter { e in
            abs(e.frame.y + e.frame.height - keyboard.y) <= 1 && e.frame.width >= before.screen.width / 2
                && e.frame.height < keyboard.y / 2
                && !focused.contains { f in f.y >= e.frame.y - 1 && f.y + f.height <= e.frame.y + e.frame.height + 1 }
        }.map(\.frame)
            // OS の入力補助バー(キー面から浮いていても。判定は KeyboardAccessoryDone の1か所)
            + KeyboardAccessoryDone.toolbars(in: before.elements, keyboard: keyboard).map(\.frame)
        let attached = Set(before.elements.filter { e in
            bands.contains { b in e.frame.y >= b.y - 1 && e.frame.y + e.frame.height <= b.y + b.height + 1 }
        }.map { SnapshotContent.contents(of: SnapshotResponse(sessionBundleID: nil, screen: before.screen, elements: [$0], truncatedCount: 0)) }
            .flatMap { $0 })
        return SnapshotContent.contentAbove(keyboard, in: undecorated).subtracting(attached).subtracting(SnapshotContent.contents(of: after))
            .sorted()
            .map { $0.replacingOccurrences(of: "|", with: " ") }
    }

    enum KeyboardReach {
        /// 閉じた後の木で引き当て直した対象(撃つ前の ref は無効)
        case reached(element: ElementInfo, snapshot: SnapshotResponse, note: String)
        /// 閉じられなかったが上端が見えている(`allowsVisiblePart` の呼び手だけに返す)。撃つ先はこの矩形の中心
        case visiblePart(FTRect, note: String)
        /// 閉じられないので見えている部分を押し、焦点が立ったと撮り直した木で確かめた(type / clearInput だけに返す)
        case focusedVisiblePart(element: ElementInfo, snapshot: SnapshotResponse, note: String)
        case refused(String)
    }

    /// type/clearInput が `TypeReadback.isPositivelyNonTextInput` で撃ち直しを断ったときの文言。
    /// 内側にちょうど1つ入力欄があれば名指しする(`TapTargetGeometry.nonInputTypeTargetNote` と同じ規則)
    static func nonTextInputFallbackRefusal(_ element: ElementInfo, in elements: [ElementInfo],
                                                     action: String) -> String {
        var message = "the target is \(EnglishArticle.indefinite(element.type)), not a text field — \(action) cannot succeed on"
            + " either bridge. The tap that resolved this element may already have landed, so it was"
            + " not retried via XCUITest (a retry could trigger the \(element.type) a second time)."
        if let note = TapTargetGeometry.nonInputTypeTargetNote(element, in: elements) {
            message += " " + note
        }
        return message
    }

    /// clearInput(ref なし = フォーカス中要素)の本体。**ロケータ有り版(performClearInput)とは
    /// 別実装**: 対象を再解決できないので、クリア前に覚えたフォーカス要素を identifier/frame で
    /// 事後突き合わせる(residualClearValue(of:in:) 参照)。ロケータ無し `clearInput()` と
    /// `type(text, replace: true)` の両方がここを通る
    ///
    /// **private ではない**: StepExecutor+DirectActions.swift の executeDirectUnfocusedType /
    /// executeDirectUnfocusedClearInput からも呼ぶ
    /// `skipsWhenEmpty`: type の replace が焦点の欄を**木から特定でき、空と読めたとき**だけ消去を省く(`ReplaceClearSkip`。DR-361。
    /// 焦点を木に出さない構成・叩いた容器へ焦点救済が入る形では特定できないので消す = 従来どおり)。省いたら `replaceClearSkippedFocusedField` に欄を残す
    /// `joinsClear` = 焦点の欄の消去を、続く打鍵の要求に任せるか(`ReplaceClearSkip.joinsClear`)。true を返した欄はここでは消さない
    /// `onTarget` = 消す欄の、消す前の姿(木から特定できたときだけ呼ぶ)
    func performClearInputFocused(phase: inout PhaseAccumulator, skipsWhenEmpty: Bool = false,
                                  joinsClear: ((ElementInfo, SnapshotResponse) -> Bool)? = nil,
                                  onTarget: ((ElementInfo) -> Void)? = nil) async throws -> ClearOutcome {
        let clock = ContinuousClock()
        let snapStart = clock.now
        // **キャッシュを捨てて読む**(理由は valueBeforeClear。ロケータ有りの経路と同じ穴)
        let beforeSnapshot = try await driver.snapshot(bypassingCache: driver.supportsCacheBypass)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - snapStart)
        let focusedBefore = beforeSnapshot.elements.first { $0.focused == true }
        if let focusedBefore { onTarget?(focusedBefore) }
        let focusedMatch: (SnapshotResponse) -> ElementInfo? = { snap in focusedBefore.flatMap { ClearedFieldRelocation.matchFocused($0, in: snap) } }
        let tappedBefore = tapTargetBeforeThisStep
        var focusIsElsewhere = false
        if let tappedBefore, case .elsewhere = focusPlace(from: tappedBefore, in: beforeSnapshot) { focusIsElsewhere = true }
        if skipsWhenEmpty, let focusedBefore, ReplaceClearSkip.fieldIsEmpty(focusedBefore),
           !focusIsElsewhere {
            replaceClearSkippedFocusedField = focusedBefore
            return .cleared(driverFallback: nil, actingDriverSnapshot: nil)
        }

        // **`tap(容器の欄)` → ref 無しの clearInput**: ref 無しの type と同じ判定(`InputFocusRescue`)で、叩いた容器の中の唯一の入力欄を
        // 名指しして消す。素の clearInput(ref: nil) は焦点の欄 = 前の欄を空にして緑になった
        if let tapped = tappedBefore, focusIsElsewhere {
            if let field = InputFocusRescue.fieldToType(after: tapped, in: beforeSnapshot.elements, before: tapTreeForRescue),
               let outcome = try await clearRescuedField(field, tapped: tapped, focusKnownElsewhere: focusedBefore != nil,
                                                         phase: &phase, onRefused: { onTarget?(field) }) {
                if case .unemptied = outcome { onTarget?(field) }
                return outcome
            }
        }
        // 救済の後に置く: ボタンを押して焦点が自動で入った欄(叩いた要素とは別の欄)も、救済の行き先が無ければ焦点の欄へ打つ
        if let joinsClear, let focusedBefore, joinsClear(focusedBefore, beforeSnapshot) {
            return .cleared(driverFallback: nil, actingDriverSnapshot: nil)
        }

        let start = clock.now
        do {
            try await driver.clearInput(ref: nil)
        } catch {
            let refusal = await recoveredEmptyRefusal(error, driver, locate: focusedMatch, fallback: nil,
                                                      handsOverSnapshot: false)
            if let recovered = refusal.cleared { return recovered }
            let error = refusal.error
            guard DriverError.isClearInputFallback(error) else { throw error }
            guard let td = typeDriver else {
                // ブリッジの文言は ref を渡す前提の案内を含むので載せない(DSL に ref は無い)
                if DriverError.isTextInputFallback(error) {
                    return .failed(Self.focusedFieldRefusal("clear", isAndroid: isAndroid)
                                   + Self.androidRefusalDetail(error, isAndroid: isAndroid))
                }
                throw error
            }
            let fellBack = Self.joinNotes("fell back to XCUITest", Self.inAppClearRefusedNote(error, appIsFlutter: uiFramework == .flutter))!
            do {
                try await td.clearInput(ref: nil)
            } catch {
                let refusal = await recoveredEmptyRefusal(error, td, locate: focusedMatch, fallback: fellBack,
                                                          handsOverSnapshot: false)
                if let recovered = refusal.cleared { return recovered }
                throw refusal.error
            }
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            // 焦点のある欄が木に無ければ読み返す材料が無い。黙って緑にせず注記で言う
            guard let focusedBefore else { return .cleared(driverFallback: unverifiedClearNote(fellBack), actingDriverSnapshot: nil) }
            if let residual = try await residualClearValue(td, focusedBefore: focusedBefore,
                                                           phase: &phase) {
                return await residualClearOutcome(td, residual: residual, locate: focusedMatch, fallback: fellBack,
                                                  handsOverSnapshot: false)
            }
            return .cleared(driverFallback: fellBack, actingDriverSnapshot: nil)
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)

        guard let focusedBefore else { return .cleared(driverFallback: unverifiedClearNote(nil), actingDriverSnapshot: nil) }
        if let residual = try await residualClearValue(driver, focusedBefore: focusedBefore,
                                                       phase: &phase) {
            guard let td = typeDriver else {
                return await residualClearOutcome(driver, residual: residual, locate: focusedMatch, fallback: nil,
                                                  handsOverSnapshot: false)
            }
            let retryStart = clock.now
            let fellBack = Self.joinNotes("fell back to XCUITest", Self.inAppClearLeftNote(residual))!
            do {
                try await td.clearInput(ref: nil)
            } catch {
                let refusal = await recoveredEmptyRefusal(error, td, locate: focusedMatch, fallback: fellBack,
                                                          handsOverSnapshot: false)
                if let recovered = refusal.cleared { return recovered }
                throw refusal.error
            }
            phase.actionMs += DurationConversion.milliseconds(clock.now - retryStart)
            if let residual2 = try await residualClearValue(td, focusedBefore: focusedBefore,
                                                            phase: &phase) {
                return await residualClearOutcome(td, residual: residual2, locate: focusedMatch, fallback: fellBack,
                                                  handsOverSnapshot: false)
            }
            return .cleared(driverFallback: fellBack, actingDriverSnapshot: nil)
        }
        return .cleared(driverFallback: nil, actingDriverSnapshot: nil)
    }

    /// ref 無しの clearInput の救済: 焦点が叩いた要素の外にあるとき、叩いた容器の中の唯一の入力欄を ref で消す(type の `retypeTargetIfUnfocused` と同じ入れ先)。
    /// ref は `beforeSnapshot` の木のもの(この関数の直前に撮った木 = まだ有効)。XCUITest への打ち直しは ref の体系が別なので行わず、断る
    /// (撃ち直すと焦点の欄を消しうる)。ブリッジが 409 で断った = 撃つ前に断られたので届いていない
    /// nil = ref で消せず、焦点がどこにあるかも分からない = 従来どおり焦点の欄を消す(呼び手が続ける)。
    /// 焦点を木に出さない構成(Flutter の iOS の in-app)では「焦点の欄が見当たらない」も救済に入るが、in-app は秘密欄の ref の消去を
    /// 断る。そこで断ると焦点のある叩いた欄も消せずに赤だった(E2E-Flutter の iOS の回帰)。焦点が確かに別の欄にあるときだけ断る
    private func clearRescuedField(_ field: ElementInfo, tapped: ElementInfo, focusKnownElsewhere: Bool,
                                   phase: inout PhaseAccumulator, onRefused: () -> Void) async throws -> ClearOutcome? {
        let clock = ContinuousClock()
        let start = clock.now
        let described = "cleared \(TapTargetGeometry.describe(field)) (the tree showed no focused field inside \(TapTargetGeometry.describe(tapped)) after the tap)"
        do {
            try await driver.clearInput(ref: field.ref)
        } catch {
            let refusal = await recoveredEmptyRefusal(error, driver, locate: { ClearedFieldRelocation.matchFocused(field, in: $0) },
                                                      fallback: described, handsOverSnapshot: false)
            if let recovered = refusal.cleared { return recovered }
            // 「空にできない」の断りを投げる回は、呼び手の救済の行き先をこの欄にする(焦点の欄は別の欄)
            if UnemptiedFieldAppend.isEmptyRefusal(refusal.error) {
                onRefused()
                throw refusal.error
            }
            guard DriverError.isClearInputFallback(error) else { throw error }
            guard focusKnownElsewhere else { return nil }
            return .failed("cannot clear the field that was tapped (\(TapTargetGeometry.describe(field)); the bridge refused to"
                + " clear it by ref) — giving up rather than clearing the field that still has focus"
                + Self.androidRefusalDetail(error, isAndroid: isAndroid))
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        if let residual = try await residualClearValue(driver, focusedBefore: field, phase: &phase) {
            return await residualClearOutcome(driver, residual: residual, locate: { ClearedFieldRelocation.matchFocused(field, in: $0) },
                                              fallback: described, handsOverSnapshot: false)
        }
        return .cleared(driverFallback: described, actingDriverSnapshot: nil)
    }

    /// 焦点のある欄が木に無く読み返せなかったことを注記に立て、括弧書きの文言へ足す(`StepNote.clearInputUnverified`)
    private func unverifiedClearNote(_ fallback: String?) -> String? {
        noteCodesThisStep.insert(.clearInputUnverified)
        return Self.joinNotes(fallback, StepNote.clearInputUnverified.text)
    }

    /// clearInput の本体(driver.clearInput → 事後検証 → typeDriver フォールバック → 再検証)。
    /// **clearInput ケースと type の replace 前処理の両方がここを通る**(どのパスなら検証されるかに
    /// 例外を作らない、という既存の規律を replace 経路にも効かせるため)
    func performClearInput(element: ElementInfo, step: FlowStep, actingDriver: AppDriver,
                                   in elements: [ElementInfo], keyboardWitness: FTRect?,
                                   phase: inout PhaseAccumulator) async throws -> ClearOutcome {
        let clock = ContinuousClock()
        let (before, refreshed) = try await valueBeforeClear(element: element, step: step,
                                                             driver: actingDriver, phase: &phase)
        // 撮り直したなら、その木の番号で撃つ(撮る前の番号はブリッジの新しい表で別の要素を指しうる)
        var actingSnapshot = refreshed?.snapshot
        // 撃つ前の覆いの断り(tap と同じ `coveredTouchPlan`)。撮り直した木がある(キャッシュ迂回を持つ = Android)ときだけ判定できる
        if let refreshed,
           let refusal = await coveredFieldRefusal(refreshed.element, in: refreshed.snapshot, step: step, verb: "clear") {
            return .failed(refusal)
        }
        let stepLocate: (SnapshotResponse) -> ElementInfo? = { LocatorResolver.resolve(step: step, in: $0)?.0 }
        do {
            let start = clock.now
            let target = refreshed?.element ?? element
            do {
                try await RefExpectationScope.firing(target) { try await actingDriver.clearInput(ref: target.ref) }
            } catch {
                throw Self.clearFocusRefusalInDSLTerms(error, step: step, element: target)
            }
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            // 事後検証: ブリッジが 200 を返しても実際に消えていない(嘘の成功)場合の保険。
            // 同じ driver で snapshot を撮り直し、同じ locator を再解決して value を見る
            let check = try await residualClearValue(actingDriver, step: step, before: before, phase: &phase)
            actingSnapshot = check.snapshot ?? actingSnapshot
            if let residual = check.residual {
                // ここで投げた 422「could not empty the field」は外の catch が確かめる(ここでも確かめると OCR と失敗文の事実が二重になる)
                guard let td = typeDriver,
                      // 消去の後に撮り直していればその木の枠(「キーボードが無い」も新しい事実として使う)
                      try await clearViaTypeDriver(td, step: step,
                                                   keyboardWitness: actingSnapshot.map { $0.keyboardFrame } ?? keyboardWitness,
                                                   phase: &phase) else {
                    return await residualClearOutcome(actingDriver, residual: residual, locate: stepLocate, fallback: nil,
                                                      handsOverSnapshot: true)
                }
                let fellBack = Self.joinNotes("fell back to XCUITest", Self.inAppClearLeftNote(residual))!
                if let residual2 = try await residualClearValue(td, step: step,
                                                               before: before,
                                                               phase: &phase).residual {
                    return await residualClearOutcome(td, residual: residual2, locate: stepLocate, fallback: fellBack,
                                                      handsOverSnapshot: false)
                }
                // 最後に撮ったのは typeDriver(同じブリッジなら actingDriver の表も作り直されている)
                return .cleared(driverFallback: fellBack, actingDriverSnapshot: nil)
            }
            // 焦点が別の欄に残ったままだと、消す操作が焦点の欄まで空にする(対象は消えているので上の検証は通る)
            if let after = actingSnapshot,
               TypedInputVerdict.otherInputCleared(target: target, before: refreshed?.snapshot.elements ?? elements,
                                                   after: after.elements) != nil {
                // 警告止まり: 対象を消すと連動して別の欄が空になるアプリを赤にしない(新しい検知)
                noteCodesThisStep.insert(.otherInputCleared)
            }
            return .cleared(driverFallback: nil, actingDriverSnapshot: actingSnapshot)
        } catch {
            // 422 を撃ったのは XCUITest ブリッジ(typeDriver があればそちら。無ければ主ドライバ自身がそれ)
            let refusal = await recoveredEmptyRefusal(error, typeDriver ?? actingDriver, locate: stepLocate,
                                                      fallback: typeDriver == nil ? nil : "fell back to XCUITest",
                                                      handsOverSnapshot: typeDriver == nil)
            if let recovered = refusal.cleared { return recovered }
            let error = refusal.error
            guard DriverError.isClearInputFallback(error) else { throw error }
            guard let td = typeDriver else {
                if DriverError.isTextInputFallback(error) {
                    return .failed(Self.inputFocusMissMessage(step, verb: "clear", tried: false, isAndroid: isAndroid,
                                                               refusal: error))
                }
                throw error
            }
            // **対象が確実に入力欄でないなら撃ち直さない**(type ケースの catch と同じ理由・
            // TypeReadback.isPositivelyNonTextInput の doc)
            if TypeReadback.isPositivelyNonTextInput(element, selfRendered: uiFramework?.isSelfRendered) {
                return .failed(Self.nonTextInputFallbackRefusal(element, in: elements, action: "clearInput"))
            }
            // XCUITest の撃ち直しの「could not empty the field」も消え残りの確かめを通す(ref 無し版の performClearInputFocused と同じ)
            let fellBack = Self.joinNotes("fell back to XCUITest", Self.inAppClearRefusedNote(error, appIsFlutter: uiFramework == .flutter))!
            let viaTypeDriver: Bool
            do {
                viaTypeDriver = try await clearViaTypeDriver(td, step: step, keyboardWitness: keyboardWitness, phase: &phase)
            } catch {
                let refusal = await recoveredEmptyRefusal(error, td, locate: stepLocate, fallback: fellBack,
                                                          handsOverSnapshot: false)
                if let recovered = refusal.cleared { return recovered }
                throw refusal.error
            }
            guard viaTypeDriver else {
                if DriverError.isTextInputFallback(error) {
                    return .failed(Self.inputFocusMissMessage(step, verb: "clear", tried: true, isAndroid: isAndroid,
                                                               refusal: error) + (await inputGoneFromTreeHint(step)))
                }
                throw error
            }
            // フォールバック経路も同じ事後検証を通す(**どのパスなら検証されるかに例外を作らない**。
            // 規則が無いと将来の変更で無検証の穴が復活する)
            if let residual = try await residualClearValue(td, step: step,
                                                          before: before, phase: &phase).residual {
                return await residualClearOutcome(td, residual: residual, locate: stepLocate, fallback: fellBack,
                                                  handsOverSnapshot: false)
            }
            return .cleared(driverFallback: fellBack, actingDriverSnapshot: nil)
        }
    }

    /// XCUITest へ回した理由(注記に足す一次情報)。ブリッジの 409 の本文は断った理由と診断(受け口・枠)を含む。本文の長さの上限は注記を読める長さに収める
    static let inAppClearRefusalBodyLimit = 400

    /// `appIsFlutter`: in-app ブリッジは Flutter アプリの欄を設計で消さず 409 を返す(本文は「焦点のある欄が無い」= 事実と違う。
    /// InAppInput.m の FTClearTextInFirstResponder・docs/design/dsl-syntax.md「Flutter の縮退」)。そのときは本文を載せず設計の事実を言う
    static func inAppClearRefusedNote(_ error: Error, appIsFlutter: Bool) -> String {
        if appIsFlutter { return "the in-app bridge does not clear fields in Flutter apps" }
        guard case DriverError.badResponse(let status, let body) = error else {
            return "in-app clear refused: \(error)"
        }
        // 本文は「断りの文 — 対処の案内. Diagnostics: <診断>」(InAppBridge.swift の 409)。案内は長く固定なので、断りの最初の文と診断だけを残す
        // (全文を上限で切ると診断が落ちた = Flutter の iOS の実測)
        let parts = body.components(separatedBy: " Diagnostics: ")
        let reason = parts[0].components(separatedBy: " — ").first ?? parts[0]
        let kept = parts.count > 1 ? reason + " Diagnostics: " + parts.dropFirst().joined(separator: " Diagnostics: ") : body
        let text = kept.count > inAppClearRefusalBodyLimit ? String(kept.prefix(inAppClearRefusalBodyLimit)) + "…" : kept
        return text.isEmpty ? "in-app clear refused (HTTP \(status))" : "in-app clear refused (HTTP \(status)): \(text)"
    }

    /// 欄の値そのものは載せない(利用者の入力。文字数だけ)
    static func inAppClearLeftNote(_ residual: String) -> String {
        "in-app clear returned success but left \(residual.count) characters"
    }


    /// clearInput 事後検証のポーリング回数(両経路で共有。`CacheBypass.bypassOnLastAttempt` が最終周の判定に使う)
    static let residualClearAttempts = 3

    /// clearInput 事後検証が使う「クリア前の値」。**撃つ直前にキャッシュを捨てて採り直す**。
    ///
    /// 解決済みの `element.value` をそのまま使うと、Android の a11y キャッシュが古い値を返した
    /// とき `before == after` が成立し、**実際には消えているのに「消えていない」と報告する**。
    /// E2E-CMP/android の S0040 で並列負荷 10 周中 8 周再現:
    /// 空欄の `value` にヒント文字列が載る欄(CMP の `#field_single` は placeholder を送らない)では、
    /// 撃つ前の古い読みが「ヒント」・クリア後も「ヒント」で一致してしまう。
    /// ブリッジ側は撃つ前に `refresh()` してから読むので、**同じノードをブリッジは「入っている」・
    /// snapshot は「空」と読む**のが元の食い違い。
    ///
    /// **キャッシュ迂回でなければならない**(実測):
    /// ブリッジの木で editable ノードだけ `refresh()` する案は、step5 の誤検出を 12/28 → 0/4 に
    /// したが、**木が混世代になり ref の座標が別版のレイアウトを指す**ため、後段の clearInput が
    /// **別の入力欄を消す**退行(step12 が 0/17 → 2/4)を生んで棄却した。`bypassingCache` は
    /// 全ノードを取り直すので木の世代が揃い、この危険が無い。
    ///
    /// 迂回を持たないドライバ(iOS)は解決時の値を使う(費用ゼロ)。
    /// Android は 1 clearInput につき約 +65ms —— 沈黙する誤判定と引き換えなら安い
    /// `refreshed` = 撮り直した木とそこで引き直した要素(撮っていない・引けないときは nil)
    private func valueBeforeClear(element: ElementInfo, step: FlowStep, driver clearDriver: AppDriver,
                                  phase: inout PhaseAccumulator) async throws
        -> (value: String?, refreshed: (element: ElementInfo, snapshot: SnapshotResponse)?) {
        guard clearDriver.supportsCacheBypass else { return (element.value, nil) }
        let clock = ContinuousClock()
        // one-shot なので毎回 arm し直す(elementLimitCeilingLatchedThisStep の doc)
        if elementLimitCeilingLatchedThisStep {
            clearDriver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
        }
        let start = clock.now
        let snapshot = try await clearDriver.snapshot(bypassingCache: true)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        // 撃つ前に消えた/解決できないときは、判定を弱めるより解決時の値を残す
        guard let (found, _) = LocatorResolver.resolve(step: step, in: snapshot) else { return (element.value, nil) }
        return (found.value, (found, snapshot))
    }

    /// clearInput 事後検証: 残っている値(nil = 消えている/判定不能)。
    /// **`placeholder` フィールドとの一致では判定できない**ので「クリア前の値からの変化」で見る:
    /// 空欄の `value` に placeholder 文字列が入る実装があり(iOS 全般 / **Android の CMP は
    /// `placeholder` を送らないまま value に入れる** ―― 実測)、一致判定は素通りする。
    /// **層3は保険なので誤検出ゼロに倒す**(検出漏れは層2 = 受け口側の読み返しが拾う):
    /// 値が変わっていれば消えたと見なし、`before` が空/placeholder なら「消すものが無かった」
    /// として検証しない
    private static func residualClearValue(before: String?, after: String?,
                                          placeholder: String?) -> String? {
        guard let before, !before.isEmpty, before != placeholder else { return nil }
        guard let after, !after.isEmpty, after != placeholder else { return nil }
        return after == before ? after : nil
    }

    /// clearInput(ref あり)の事後検証。渡された snapshot 内で同じ step(locator)を解決し直して
    /// クリア前の値と比べる。解決できない(要素が消えた等)ときは検証不能なので nil
    /// (検証できないことを失敗にしない)
    private static func residualClearValue(step: FlowStep, before: String?,
                                          in snapshot: SnapshotResponse) -> String? {
        guard let (found, _) = LocatorResolver.resolve(step: step, in: snapshot) else { return nil }
        return Self.residualClearValue(before: before, after: found.value,
                                       placeholder: found.placeholder)
    }

    /// clearInput(ref あり)の事後検証: 同じ driver で snapshot を撮り直してから残存値を見る。
    /// **単発では判定しない**(ロケータ解決の再試行と同じ規律で最大3回・計約700ms):
    /// Android の `ACTION_SET_TEXT` は a11y ツリーへの反映が数十〜数百ms遅れ、1発勝負では
    /// 消えているのに古い値を読んで誤検出する(実測。textIs がポーリングで
    /// 吸収しているのと同じ事情)
    /// `snapshot` = 最後に撮った木(呼び手が次に撃つ ref をこの木から引くため)
    private func residualClearValue(_ driver: AppDriver, step: FlowStep, before: String?,
                                    phase: inout PhaseAccumulator) async throws
        -> (residual: String?, snapshot: SnapshotResponse?) {
        let clock = ContinuousClock()
        var backoff = PollBackoff()
        var residual: String?
        var last: SnapshotResponse?
        for attempt in 0..<Self.residualClearAttempts {
            if attempt > 0 {
                let waitStart = clock.now
                try await Task.sleep(for: backoff.nextDelay())
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            }
            // one-shot なので毎回 arm し直す(elementLimitCeilingLatchedThisStep の doc)
            if elementLimitCeilingLatchedThisStep {
                driver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
            }
            let start = clock.now
            let snapshot = try await driver.snapshot(bypassingCache: CacheBypass.bypassOnLastAttempt(
                attempt: attempt, attempts: Self.residualClearAttempts, driver: driver))
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            last = snapshot
            residual = Self.residualClearValue(step: step, before: before, in: snapshot)
            if residual == nil { return (nil, last) }
        }
        return (residual, last)
    }

    /// clearInput(ref なし)の事後検証: クリア前に覚えた要素を撮り直した snapshot で突き合わせる。
    /// ref あり版と同じ理由でポーリングする(単発では反映遅れを誤検出する)
    private func residualClearValue(_ driver: AppDriver, focusedBefore: ElementInfo,
                                    phase: inout PhaseAccumulator) async throws -> String? {
        let clock = ContinuousClock()
        var backoff = PollBackoff()
        var residual: String?
        for attempt in 0..<Self.residualClearAttempts {
            if attempt > 0 {
                let waitStart = clock.now
                try await Task.sleep(for: backoff.nextDelay())
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            }
            let start = clock.now
            let snapshot = try await driver.snapshot(bypassingCache: CacheBypass.bypassOnLastAttempt(
                attempt: attempt, attempts: Self.residualClearAttempts, driver: driver))
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            residual = Self.residualClearValue(of: focusedBefore, in: snapshot)
            if residual == nil { return nil }
        }
        return residual
    }

    /// clearInput(ref なし)の事後検証。クリア前に覚えた要素をクリア後の snapshot で同一要素として
    /// 突き合わせる。**identifier 優先、無ければ frame 一致**(ref はスナップショット毎に振り直され
    /// フォールバック後は driver も変わるため使えない)。見つからなければ検証不能なので nil
    private static func residualClearValue(of before: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        guard let match = ClearedFieldRelocation.matchFocused(before, in: snapshot) else { return nil }
        return Self.residualClearValue(before: before.value, after: match.value,
                                       placeholder: match.placeholder)
    }
}

extension StepExecutor {
    /// in-app ブリッジが焦点のある欄への type / clear を撃てるか(断らないか): 直前の tap のステップがその欄に焦点を立てていた
    /// (叩き直さない)か、欄の帯がキーボードより上に見えている(そこを叩く)。ブリッジの判定(`focusTapPointOffKeyboard`)と同じ材料
    func inAppLeavesFocusedFieldReachable(_ element: ElementInfo, keyboard: FTRect?, elements: [ElementInfo]) -> Bool {
        if InputFocusRescue.tapFocusedIt(element, priorTap: tapStepTargetBeforeThisStep, in: elements) { return true }
        let field = CGRect(x: element.frame.x, y: element.frame.y, width: element.frame.width, height: element.frame.height)
        let kb = keyboard.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        return FocusLanding.focusTapPoint(centre: CGPoint(x: field.midX, y: field.midY), field: field, keyboard: kb) != nil
    }
}

