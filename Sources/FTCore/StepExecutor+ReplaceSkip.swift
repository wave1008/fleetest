// StepExecutor+ReplaceSkip.swift
// replace の消去を省いた回(`ReplaceClearSkip`・DR-361)の安全網。判定は `ReplaceClearSkip.holdsExtraContent`。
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
            try await reader.type(ref: field.ref, text: text)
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
