// StepExecutor+FrontAlertTarget.swift
// 前面のシステムアラートと裏のアプリの両方に、ステップの対象に当たる要素が在るときの相手の決め方と、アラートの側の押し方

import Foundation

extension StepExecutor {
    /// アラートが前面だと分かった後にだけ呼ぶ(アプリの木を1枚撮る = 主ドライバの前の ref は古くなる)。
    /// アプリの木が撮れなければ `.alertOnly`(アプリに在るとは言えない)
    func frontAlertTarget(of step: FlowStep, alertTree: SnapshotResponse, probe: SystemAlertProbeResponse?,
                          phase: inout PhaseAccumulator) async -> FrontAlertTarget {
        guard let onAlert = LocatorResolver.resolveDetailed(step: step, in: alertTree) else { return .none }
        // 掴むだけの手はアプリの木から掴む(ドライバ切替も select を除く)
        guard step.action != "select" else { return .alertOnly }
        let start = ContinuousClock.now
        let appTree = try? await driver.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(ContinuousClock.now - start)
        // 主ドライバが SpringBoard を見ているセッション(MCP の ft_launch springboard)では、当たるのは裏のアプリでなくアラートのボタン自身。
        // 裏の要素と数えると、名指したボタンより先に登録のボタンを押す(権限の答えが逆になる)
        if appTree?.sessionBundleID == ForegroundState.springboard { return .alertOnly }
        guard let appTree, let inApp = LocatorResolver.resolveDetailed(step: step, in: appTree) else { return .alertOnly }
        func clause(_ used: FlowLocator?) -> Int { used.flatMap { step.fallbacks?.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 }
        guard step.action == "tap", (step.duration ?? 0) == 0, step.linkText == nil,
              clause(onAlert.usedFallback) <= clause(inApp.usedFallback),
              // 照会のボタンは最前面の1枚ぶんだけなので、重なったアラートのボタンも数えられる木の型で見る
              onAlert.element.type == "button" else { return .none }
        return .buttonOverTwin(button: onAlert.element, title: probe?.title)
    }

    /// アラートのボタンを押す。探索・容器の外の救済・有効待ちはアプリの木で動く(裏のアプリを払う)ので通さない
    func tapAlertButtonOverTwin(_ button: ElementInfo, title: String?, via fallback: AppDriver,
                                phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let start = ContinuousClock.now
        actsOnFallbackTreeThisStep = true
        try await fallback.tap(ref: button.ref)
        phase.actionMs += DurationConversion.milliseconds(ContinuousClock.now - start)
        // 続く手が、閉じる途中の同じアラートをもう一度押さないための控え(`waitOutSystemUI` の①)
        if let title { lastPressedAlert = (title, ContinuousClock.now) }
        return StepOutcome(status: .passed, driverFallback: "pressed the button of the system alert in front — the app behind it also has an element that matches")
    }
}
