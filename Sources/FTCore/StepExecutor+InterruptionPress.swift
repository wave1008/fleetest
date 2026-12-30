// 宣言された割り込みの閉じるボタンを押す(`dismissInterruption` が使う)。押す点は普通の tap と同じ部品を同じ順で通して決める

import Foundation

extension StepExecutor {
    enum InterruptionPress {
        /// 押した。`note` = 中心以外を押した等、押し方の事実(普通に ref で押した回は nil)
        case pressed(note: String?)
        /// XCUITest の木で引き直したら割り込みがもう無い(押していない)。値は主のブリッジが断ったエラー
        case goneOnOtherTree(Error)
        /// 人が触れる部分が無い(何も送っていない)。値は事実の文
        case noTouchablePart(String)
    }

    private enum InterruptionAim {
        /// `coverSuspect` = 中心の覆いの疑い(「当たったかも」)。活性化で押した回は座標を撃っていないので言わない
        case ref(note: String?, coverSuspect: String?)
        case point(x: Double, y: Double, note: String?)
        case refuse(String)
        /// 丸ごとキーボードの下だが、in-app ならキーを打たずに要素へ届く。`refusal` = 届かなかったときの断り
        case elementUnderKeyboard(refusal: String)
    }

    /// 閉じるボタンの押し。このブリッジでは押せないと断られた相手(何も送っていない)は、XCUITest の木で引き直して押す(ref はドライバごとに別)。
    /// 引き直した木に割り込みがもう無ければ押さない(背面の同じ名前のボタンを押す)。
    /// `sentNothing` = 何も送っていないまま投げた(木を読めなかった。投げるのは読みのエラー = 不達・クラッシュの種別を保つ)
    func pressInterruptionDismiss(_ target: ElementInfo, handler: InterruptHandler, in snapshot: SnapshotResponse,
                                  phase: inout PhaseAccumulator, sentNothing: inout Bool) async throws -> InterruptionPress {
        let aim = await aimAtInterruptionDismiss(target, handler: handler, in: snapshot, phase: &phase)
        var note: String?
        var coverSuspect: String?
        if case .ref(let aimNote, let suspect) = aim { note = aimNote; coverSuspect = suspect }
        if case .point(_, _, let aimNote) = aim { note = aimNote }
        do {
            switch aim {
            case .refuse(let fact): return .noTouchablePart(fact)
            case .ref:
                try await driver.tap(ref: target.ref)
                if driver.lastTapDelivery == .activate { coverSuspect = nil }
            case .point(let x, let y, _): try await driver.tap(x: x, y: y)
            case .elementUnderKeyboard(let refusal):
                do {
                    try await driver.tap(ref: target.ref)
                } catch where DriverError.isBridgeIncapable(error) {
                    // 何も送っていない。XCUITest へ回さない(座標のタッチはキーを打つ)
                    interruptDirectPressRefused.insert(handler.key)
                    return .noTouchablePart(refusal)
                }
                let how: String
                switch driver.lastTapDelivery {
                case .activate?: how = "activating the element itself, not a touch on the screen"
                case .syntheticTouch?: how = "a synthetic touch sent straight to the app's window, not to the keyboard"
                case nil: how = "the in-app bridge, not a touch on the keyboard"
                }
                return .pressed(note: "its close button was under the software keyboard, so it was pressed by \(how)")
            }
            return .pressed(note: Self.joinNotes(coverSuspect, note))
        } catch where DriverError.isBridgeIncapable(error) {
            guard let td = typeDriver else { throw error }
            sentNothing = true
            let tree = try await td.snapshot()
            guard handler.matchDetect(in: tree) != nil else { return .goneOnOtherTree(error) }
            guard let again = ElementCorrespondence.sameElement(target, in: tree.elements) ?? handler.matchDismiss(in: tree)
            else { throw error }
            sentNothing = false
            if case .point(let x, let y, _) = aim, target.frame.width > 0, target.frame.height > 0 {
                // 避けた覆い・帯の上へ戻さない: 引き直した枠の、元の枠と同じ割合の点を押す
                try await td.tap(x: again.frame.x + again.frame.width * (x - target.frame.x) / target.frame.width,
                                 y: again.frame.y + again.frame.height * (y - target.frame.y) / target.frame.height)
            } else {
                try await td.tap(ref: again.ref)
            }
            return .pressed(note: Self.joinNotes(coverSuspect, note))
        }
    }

    /// 閉じるボタンのどこを押すか。判定は普通の tap(`executeTapCase`)と同じ部品・同じ順。
    /// **画面を動かす手(送り・探索・キーボードを閉じる)と木の撮り直しはしない**: 割り込みの後始末はステップの途中のどこからでも呼ばれ、
    /// 送りの中の読みが再びここへ来る。撮り直すと呼び手が持つ木の ref も無効になる
    private func aimAtInterruptionDismiss(_ target: ElementInfo, handler: InterruptHandler, in snapshot: SnapshotResponse,
                                          phase: inout PhaseAccumulator) async -> InterruptionAim {
        var step = FlowStep(action: "tap", locator: handler.dismiss)
        step.containerInference = ContainerGeometry.containerInferenceEnabled && containerInference
        let inferring = step.containerInference ?? true
        let scale = driver.pointScale
        // 覆いの判定は疑い・注記・当たり判定の控えをこのステップの操作のものとして残す。閉じるボタンの分を混ぜない
        // (ref の番号が偶然同じだと、ステップの相手の失敗が閉じるボタンの覆いを名指す)
        let interaction = lastInteraction
        let codes = noteCodesThisStep
        lastInteraction = nil
        defer {
            lastInteraction = interaction
            touchLandsAskedThisStep = nil
            for code in [StepNote.touchReachesTargetDespiteHitTest, .axHitOtherElementAtCentre, .occluderNamingSuppressed,
                         .tapTargetDrawnOver] where !codes.contains(code) {
                noteCodesThisStep.remove(code)
            }
        }
        func fact(_ message: String) -> InterruptionAim { .refuse(FailureTextLayout.splitRemedy(message).fact) }
        func point(_ rect: FTRect, note: String?) async -> InterruptionAim {
            let band = await bandClearedTap(for: rect, snapshot: snapshot)
            var whole: String?
            if band == nil { whole = await bottomBandWholeAdvisory(for: rect, screen: snapshot.screen) }
            return .point(x: rect.centerX, y: band?.y ?? rect.centerY, note: Self.joinNotes(note, band?.note, whole))
        }

        if let refusal = Self.originPinnedRefusal(action: "tap", step: step, element: target, screen: snapshot.screen) {
            return fact(refusal)
        }
        // `coveredTouchPlan` の中の同じ断りは木を撮り直して足跡を残すので、先にここで断る
        if let refusal = buriedOutsideContainerRefusal(target, in: snapshot, step: step) { return fact(refusal) }
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
        if keyboard.covers(target) {
            guard let part = keyboard.visibleAboveKeyboard(target, scale: scale) else {
                let refusal = "did not touch \(step.locatorSummary): its centre is under the software keyboard (nothing was touched)"
                return pressReachesElementUnderKeyboard(target, handler: handler) ? .elementUnderKeyboard(refusal: refusal) : .refuse(refusal)
            }
            return await point(part, note: "touched the part of it above the software keyboard")
        }
        let visible = TapTargetGeometry.visibleTapRect(for: target, in: snapshot.elements, inferring: inferring, scale: scale)
        if visible == nil {
            switch await coveredTouchPlan(target, in: snapshot, step: step) {
            case .none: break
            case .part(let rect, let note): return await point(rect, note: note)
            case .refuse(let message): return fact(message)
            }
        }
        if let thin = TapTargetGeometry.thinVisibleSliver(for: target, in: snapshot.elements, inferring: inferring, scale: scale) {
            return fact(Self.thinVisibleSliverMessage(step, thin: thin))
        }
        if let visible {
            return await point(visible, note: "tapped the visible part (the reported frame's centre falls outside its container)")
        }
        if let band = await bandClearedTap(for: target.frame, snapshot: snapshot) {
            let suspect = await occlusionAdvisoryNoted(for: target, in: snapshot)
            return .point(x: target.frame.centerX, y: band.y, note: Self.joinNotes(suspect, band.note))
        }
        if !isAndroid, let drawn = await preTapDrawnCover(target, in: snapshot, phase: &phase) {
            if let clear = TapTargetGeometry.drawnCoverClearPart(of: target, cover: drawn.element, in: snapshot.elements,
                                                                 screen: snapshot.screen, inferring: inferring, scale: scale) {
                return await point(clear, note: "touched the part of it outside \(TapTargetGeometry.describe(drawn.element)),"
                    + " whose text (\"\(drawn.text)\") the screen shows over its centre")
            }
            if let refusal = drawnCoverRefusal(drawn, step: step) { return fact(refusal) }
        }
        if let part = DeclaredVisibleFrame.lastResortTapRect(for: target, scale: scale) {
            return await point(part, note: Self.declaredVisiblePartNote)
        }
        return .ref(note: await bottomBandWholeAdvisory(for: target.frame, screen: snapshot.screen),
                    coverSuspect: await occlusionAdvisoryNoted(for: target, in: snapshot))
    }

    /// `tap(ref:)` がキーを打たずに要素へ届く構成か: 主の in-app ブリッジは要素を活性化し、不発なら要素の窓へ直接合成タッチを送る
    /// (手前のキーボードの窓は受けない)。Web の要素は別の経路が座標で押しうるので除く。このスコープで 501 だった相手には撃ち直さない
    private func pressReachesElementUnderKeyboard(_ target: ElementInfo, handler: InterruptHandler) -> Bool {
        !isAndroid && primaryCaptureOmitsSystemUI && !actsOnFallbackTreeThisStep && target.web != true
            && !interruptDirectPressRefused.contains(handler.key)
    }
}
