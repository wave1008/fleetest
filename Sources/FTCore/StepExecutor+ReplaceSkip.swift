// StepExecutor+ReplaceSkip.swift
// 打った後の読み返しで失敗にする2つ: 追記が置き換えになった回(`AppendOverwrite`)と、replace の消去を省いた回(`ReplaceClearSkip`・DR-361)の安全網。判定は `ReplaceClearSkip.holdsExtraContent`。
// 呼び口は executeTypeCase(ロケータ有り)と executeDirectUnfocusedType(ロケータ無し)。失敗経路だけで動き、緑の回は読み返し1枚の追加だけ。

import Foundation

extension StepExecutor {

    /// 省いた回の打った後の読み返しの結果。`.extra` は**読み返した木とそこで引いた欄**を運ぶ —— 消す手はその木の ref で撃つ
    /// (ブリッジの ref は撮るたびに表が変わる。撃つ前の古い木の ref で消すと別の欄を消す = MN-92.4)
    enum SkippedClearReading {
        case clean
        case unverified
        case extra(snapshot: SnapshotResponse, field: ElementInfo)
    }

    /// 打った後に `reader` で欄を読み返し、打った文字列のほかの中身を持っているか(= 省いた判定が誤っていた)を返す。
    /// 読めない・欄を引けない・値が読めないときは `.unverified`(通すが、確かめていない事実を注記に残す = `replaceClearSkipUnverified`)
    func readSkippedClear(reader: AppDriver, locate: (SnapshotResponse) -> ElementInfo?, text: String,
                          phase: inout PhaseAccumulator) async -> SkippedClearReading {
        let clock = ContinuousClock()
        let start = clock.now
        guard let snap = try? await reader.snapshot(bypassingCache: reader.supportsCacheBypass) else {
            noteCodesThisStep.insert(.replaceClearSkipUnverified)
            return .unverified
        }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let field = locate(snap), !TypeReadback.isMaskedInput(field) else {
            noteCodesThisStep.insert(.replaceClearSkipUnverified)
            return .unverified
        }
        return ReplaceClearSkip.holdsExtraContent(fieldValue: TypeReadback.normalizedValue(of: field), typed: text)
            ? .extra(snapshot: snap, field: field) : .clean
    }

    /// 読み返した木の欄を名指して消す(`tracked` の ref は読み返しの撮影でずれうる)。nil = 消えた
    func emptyReadField(_ readField: ElementInfo, trackedFrom tracked: ElementInfo, reader: AppDriver) async throws -> String? {
        do { try await reader.clearInput(ref: readField.ref) } catch let error as DriverError {
            return Self.readbackRefusal(error, action: "emptying the field") ?? "\(error)"
        }
        // **消えたかを確かめる**(残ったまま打ち直すと連結が緑で通る)。残っていれば打ち直さず失敗にする
        if let after = try? await reader.snapshot(bypassingCache: reader.supportsCacheBypass),
           let left = TypeReadback.match(of: tracked, in: after.elements),
           !TypeReadback.isMaskedInput(left), !TypeReadback.normalizedValue(of: left).isEmpty {
            return "replace read the field as empty and skipped clearing it, but it held other content after typing; emptying it"
                + " left \"\(SnapshotRenderer.truncate(TypeReadback.normalizedValue(of: left), 40))\" in the field — not retyped, so the text is not typed on top of it"
        }
        return nil
    }

    /// 追記が置き換えになった回の失敗文(`AppendOverwrite`)。読むのは該当しうる形だけ。読めない・欄を引けないときは言わない。
    /// 打った文字は届いているので打ち直さない
    func appendOverwriteFailure(reader: AppDriver, before: ElementInfo?, text: String,
                                phase: inout PhaseAccumulator) async -> String? {
        guard let before, AppendOverwrite.wantsCheck(before: before, typed: text) else { return nil }
        let clock = ContinuousClock()
        let start = clock.now
        guard let snap = try? await reader.snapshot(bypassingCache: reader.supportsCacheBypass) else { return nil }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let field = TypeReadback.match(of: before, in: snap.elements),
              AppendOverwrite.replaced(before: before, typed: text, after: field) else { return nil }
        // 「受理した」注記と失敗を並べない
        noteCodesThisStep.remove(.typeReplacedPriorValue)
        return "replace: false appends, but the field's earlier content is gone: it now reads only the typed text"
            + " (the app or the OS replaced it, e.g. the focusing tap selected a word). The text was already typed — not re-typed"
    }

    /// 消去が「値が残った」で終わった置き換えの type の救済(`UnemptiedFieldAppend`)。nil = 該当しない形(呼び手は元の失敗のまま。何も打っていない)。
    /// 打つのは1回だけ。`runnerRefused` = 消去が XCUITest ランナーの「空にできない」422 で終わった。そうでない回(「成功」と返ったのに値が残った)は、
    /// 中身が残った欄と案内文を value に返す欄を値から分けられないので、削除キーを実際に送る typeDriver に消させ、それも同じ断りのときだけ打つ
    func typeOnceIntoUnemptied(before: ElementInfo?, reader: AppDriver, runnerRefused: Bool, text: String,
                               clearFailure: String, phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        var before = before
        var reader = reader
        if !runnerRefused {
            switch await retryClearViaTypeDriver(before, phase: &phase) {
            case .refused(let driver, let field): (reader, before) = (driver, field)
            case .cleared:
                // 元の失敗文の「値が残った」は、もう今の欄の事実と言えない
                return StepOutcome(status: .failed("\(clearFailure). The XCUITest bridge then cleared the field without"
                    + " an error, so it may be empty now; nothing was typed"))
            case .unavailable: return nil
            }
        }
        let clock = ContinuousClock()
        var start = clock.now
        guard let snap = try? await reader.snapshot(bypassingCache: reader.supportsCacheBypass),
              var field = UnemptiedFieldAppend.target(before: before, in: snap.elements, typed: text) else { return nil }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        var typedVia = reader
        start = clock.now
        do {
            try await reader.type(ref: field.ref, text: text)
        } catch where typeDriver != nil && DriverError.isTextInputFallback(error) {
            // 409 = 打たずに断った。ref はドライバごとなので typeDriver の木で引き直す
            guard let td = typeDriver, let tdSnap = try? await td.snapshot(),
                  let tdField = TypeReadback.match(of: field, in: tdSnap.elements) else { throw error }
            try await td.type(ref: tdField.ref, text: text)
            typedVia = td
            field = tdField
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        var backoff = PollBackoff()
        for attempt in 0..<Self.residualClearAttempts {
            if attempt > 0 {
                let waitStart = clock.now
                try await Task.sleep(for: backoff.nextDelay())
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            }
            start = clock.now
            let after = try? await typedVia.snapshot(bypassingCache: typedVia.supportsCacheBypass)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            if let after, UnemptiedFieldAppend.holdsOnlyTyped(TypeReadback.match(of: field, in: after.elements), typed: text) {
                return StepOutcome(status: .passed, driverFallback: UnemptiedFieldAppend.typedNote)
            }
        }
        return StepOutcome(status: .failed("\(clearFailure). Then \(UnemptiedFieldAppend.typedButNotHeldFact)"))
    }

    private enum TypeDriverClear {
        /// 「空にできない」で断った(このドライバと消す前の欄)
        case refused(driver: AppDriver, field: ElementInfo)
        case cleared
        /// typeDriver が無い・欄を引けない・他の断り
        case unavailable
    }

    private func retryClearViaTypeDriver(_ before: ElementInfo?, phase: inout PhaseAccumulator) async -> TypeDriverClear {
        guard let td = typeDriver, let before, let snap = try? await td.snapshot(),
              let field = TypeReadback.match(of: before, in: snap.elements) else { return .unavailable }
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.actionMs += DurationConversion.milliseconds(clock.now - start) }
        do {
            try await td.clearInput(ref: field.ref)
            return .cleared
        } catch {
            return UnemptiedFieldAppend.isEmptyRefusal(error) ? .refused(driver: td, field: field) : .unavailable
        }
    }

    /// 消した後に全文を打ち直し、もう一度読む。**1回まで**(それでも残る中身はアプリの整形とみなし、注記 `replaceClearSkipExtraKept` を付けて通す = 重ねて打たない)。
    /// 打つのは読み返したドライバ(ref の体系がそのドライバの木の中でだけ有効)・消去は呼び手が済ませている
    func retypeAfterSkippedClear(reader: AppDriver, locate: (SnapshotResponse) -> ElementInfo?, text: String,
                                 phase: inout PhaseAccumulator) async throws -> String? {
        let clock = ContinuousClock()
        noteCodesThisStep.insert(.replaceClearSkipRetyped)
        var start = clock.now
        let snap = try await reader.snapshot(bypassingCache: reader.supportsCacheBypass)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard let field = locate(snap) else {
            return "replace read the field as empty and skipped clearing it, but it held other content after typing; after emptying it"
                + " the field could not be found again in the element tree — not retyped, so the text does not go to another element"
        }
        start = clock.now
        do {
            try await TypeClearFirstScope.typing(clearFirst: false, replacing: true, with: reader) {
                try await reader.type(ref: field.ref, text: text)
            }
        } catch let error as DriverError {
            if let refused = Self.readbackRefusal(error, action: "retyping the field") { return refused }
            throw error
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        // **2回目の読み返しに残る中身は、アプリが足したもの**(`100`→`$100`・`50`→`50%`・URL 補完など整形を足す欄)。消してから打った後は
        // `fastReplace: false` の回と同じ状態なので、そちらが緑の手をここで赤にしない。1回目の判定は「前の中身 + 打った文字列」と
        // 「整形の接頭辞 + 打った文字列」を区別できない(どちらも打った文字列が値の末尾に来る)ので、整形の欄は打ち直しの費用だけ払って通る
        if case .extra = await readSkippedClear(reader: reader, locate: locate, text: text, phase: &phase) {
            noteCodesThisStep.insert(.replaceClearSkipExtraKept)
        }
        return nil
    }
}
