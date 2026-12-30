// StepExecutor+SystemUIPresence.swift
// 「無い」を答えにする手(notExist・countIs 0・select)が、答える前にシステム UI(別プロセスのアラート等)を1回見る照会

import Foundation

extension StepExecutor {
    /// 「無い」を待つ検証が、まだ在ると読んだ周に一致した候補を控える(`StepOutcome.absenceMatchedLocators`)
    func noteAbsenceMatch(_ locator: FlowLocator?) {
        guard let locator, !absenceMatchedLocatorsThisStep.contains(locator) else { return }
        absenceMatchedLocatorsThisStep.append(locator)
    }


    /// アプリの木に対象が無いと分かった後にだけ呼ぶ(1回 = `fallbackDriver.snapshot()` 1枚。セッションと ref は触らない =
    /// `SystemUIDriver` の doc)。見るだけで閉じない。nil = 無い・見る先が無い(Android)。
    /// typeOnlyInAlertsOnly: 型だけの節をアラート・シートの中に限る(`SystemUITreeMatch`)。notExist は従来の広い一致のまま
    func systemUIMatch(step: FlowStep, typeOnlyInAlertsOnly: Bool, phase: inout PhaseAccumulator) async throws
        -> (element: ElementInfo, usedFallback: FlowLocator?)? {
        guard let fallback = fallbackDriver else { return nil }
        let start = ContinuousClock.now
        let tree = try await fallback.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(ContinuousClock.now - start)
        let found = typeOnlyInAlertsOnly
            ? SystemUITreeMatch.resolve(step: step, in: tree)
            : LocatorResolver.resolve(step: step, in: tree, strictForAssert: true).map { (element: $0.0, usedFallback: $0.1) }
        guard let found else { return nil }
        // アラート自身を見ている手 = 門に閉じさせない(exists と同じ規律。閉じると「まだ在る」が正しい赤を、閉じた後の再判定で緑にすり替える)
        resolvedViaSystemUIThisStep = true
        return found
    }

    /// `select` が空要素を返す直前の照会。撃つ手と違い、部分一致の置き換え・アラートを閉じることはしない。
    /// 読めなければ空のまま(`select` は読みの失敗で落とさない)。`visibility: .hidden` は前面のアラートの部品を採らない
    func selectedFromSystemUI(step: FlowStep, phase: inout PhaseAccumulator) async -> StepOutcome? {
        // シナリオが止めたアプリの裏はホーム画面 = アイコンのラベルを「在る」と読まない
        guard step.requiresHidden != true, !appUnderTestStopped,
              let found = try? await systemUIMatch(step: step, typeOnlyInAlertsOnly: true, phase: &phase) else { return nil }
        // 可視性の検証(`chooseSelectTarget`)は通さない: 判定に使う絵(in-app)にシステム UI は写らない
        resolvedElementThisStep = found.element
        actsOnFallbackTreeThisStep = true
        return StepOutcome(status: found.usedFallback.map { .passedViaFallback($0) } ?? .passed)
    }
}
