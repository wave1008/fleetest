import Foundation

// iPad のテンキーの吹き出しを閉じる(hideKeyboard の iOS の枝。判定と叩く点は `KeypadPopover`)
extension StepExecutor {

    /// 「キーボードは出ていない」と答えた木が吹き出しだけの木でないかを見る。吹き出しなら外を1回叩き、閉じたかを測る。
    /// 閉じなくても Enter へ進まない(テンキーに Return は無い)。吹き出しでなければ nil(何も送っていない)。
    /// in-app の木には吹き出しが出ないので、inapp-boost モード(`typeDriver` あり)では見ない
    func closeKeypadPopoverIfShown(phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        guard typeDriver == nil, let before = lastTreeThisStep, let popover = KeypadPopover.frame(before) else { return nil }
        hideKeyboardLeftStranded = true  // 失敗のとき Enter を勧めない(テンキーに Return は無い)。閉じたら下で戻す
        guard let point = KeypadPopover.dismissPoint(popover: popover, screen: before.screen) else {
            return StepOutcome(status: .failed("the number-pad popover is still shown: there is no room beside it to tap"))
        }
        let clock = ContinuousClock()
        var start = clock.now
        try await driver.tap(x: point.x, y: point.y)
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        let spot = "(\(Int(saturating: point.x)), \(Int(saturating: point.y)))"
        let deadline = clock.now + .seconds(Self.keyboardCloseAfterTapWaitSeconds)
        while true {
            start = clock.now
            let after = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            if !EmptyTreeAbsence.isEmpty(after) {  // 0 要素の木は「閉じてアプリが読めた」と言えない
                hideKeyboardLeftStranded = false
                return StepOutcome(status: .passed, driverFallback: "closed the number-pad popover by tapping outside it at \(spot)")
            }
            guard clock.now < deadline else {
                return StepOutcome(status: .failed(KeypadPopover.hidesApp(after)
                    ? "the number-pad popover is still shown: tapped outside it at \(spot)"
                    : "tapped outside the number-pad popover at \(spot), but the screen tree had 0 elements afterwards"))
            }
            try await Task.sleep(for: .seconds(KeyboardWait.pollSeconds))
        }
    }
}
