// MCPServer+GesturesTools.swift
// ジェスチャ・画面遷移系ツール(swipe / rotate / navigate / double_tap / drag / pinch / gesture / long_press)。入口の振り分けは MCPServer+Dispatch.swift の dispatch

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    /// 申告の無い枠への ft_swipe を swipeBy で残すときの移動量(要素の幅/高さに対する割合。
    /// E2EY の swipe-row シナリオも ±0.4〜0.5 を使う)
    static let plainSwipeRecordedRatio = 0.5

    /// 下書きへ残す手。実行する手(`scrollStep`)とは別: 枠が `scrollable` を申告していないと分かっているときだけ
    /// 指の向きどおりの swipeBy にし、それ以外(申告あり・不明)は実行した scroll の手のまま
    static func swipeRecordedStep(direction: FTSwipeDirection, scrollFrameArg: ScrollFrameArg,
                                  locator: FlowLocator, scrollStep: FlowStep) -> FlowStep {
        guard scrollFrameArg.declaresScrollable == false else { return scrollStep }
        let r = plainSwipeRecordedRatio
        let (dx, dy): (Double, Double)
        switch direction {
        case .left: (dx, dy) = (-r, 0)
        case .right: (dx, dy) = (r, 0)
        case .up: (dx, dy) = (0, -r)
        case .down: (dx, dy) = (0, r)
        }
        return FlowStep(action: "swipeBy", locator: locator, dxRatio: dx, dyRatio: dy)
    }

    func ftSwipe(_ args: [String: Any]) async throws -> [[String: Any]] {
        guard let direction = FTSwipeDirection(rawValue: args["finger"] as? String ?? "") else {
            throw MCPError("finger must be one of up/down/left/right (the direction the finger moves)")
        }
        try Self.validateScrollFrameArg(args)
        let swipeDriver = try await driver(args)
        // **未指定は今までと1バイトも変えない**(全画面固定の既定経路)。
        // **例外はキーボード表示中**: キーボードが出ていれば、素の driver.swipe ではなく DSL の swipe と同じ StepExecutor の
        // "swipe" ステップへ回す(StepExecutor+Actions.swift 参照。座標の合成・fail-fast を MCP に2つ目実装しない)。
        // 控えの後に操作していればキーボードは出入りしうるので、座標の手と同じく読み直して決める(`coordinateKeyboardTree`)
        guard args["scrollFrame"] != nil else {
            let cached = lastSnapshots[Self.sessionKey(args)]
            let keyboardTree = await coordinateKeyboardTree(swipeDriver, args: args)
            let keyboardUp = keyboardTree.map(KeyboardWait.isShown) == true
            guard keyboardUp else {
                let key = Self.sessionKey(args)
                let modalBaseline = Self.modalWatchBaseline(cached, sessionActionCount: sessionActionCounts[key] ?? 0,
                                                            treeActionCount: refGenerations[key]?.last?.actionCount)
                let frontWarning = await coordinateFrontAppWarning(swipeDriver, args: args)
                try await sendingStep("swipe \(direction.rawValue)", args: args) { try await swipeDriver.swipe(direction) }
                recordInteraction(action: "swipe", resolvedRef: nil, args: args,
                                  direction: direction.rawValue)
                // 自前描画(Compose・Flutter)の iOS は、swipe が慣性の途中で返り、続く tap は慣性を止めるだけで押下にならない
                // (負荷テストの実測: 慣性の途中の ref の tap は CMP 7/8・Flutter 5/5 で `done` のまま未選択)。
                // 待つ・空打ちで吸うのは DSL の tap の仕事(StepExecutor の swipeInertiaPending)で、ここは言うだけ
                let coastingNote = await selfRenderedCoastingNote(swipeDriver, args: args,
                                                                 step: FlowStep(action: "swipe", direction: direction.rawValue))
                // **「動いた」と断言しない**(back と同じ理由)。スワイプは端に着いて
                // いれば1px も動かないし、スクロールできない画面では何も起きない
                // 前面のダイアログ・シートが消えたかは、直近の ft_snapshot(控え)と snapshotAfter の木だけで言う(読みを足さない・断らない。DR-311)
                let after = await snapshotAfterBodyWithStatus(args, outsideTheAppTree: false)
                let modalNote = after.succeeded
                    ? Self.modalGoneAfterSwipeNote(before: modalBaseline, after: lastSnapshots[Self.sessionKey(args)],
                                                   isAndroid: bridges[Self.sessionKey(args)] == "android" || swipeDriver is AndroidDriver)
                    : ""
                if after.succeeded, let before = modalBaseline, let now = lastSnapshots[key] {
                    sessions[key, default: DeviceSession()].declaredEdgeDeparture.record(
                        step: FlowStep(action: "swipe", direction: direction.rawValue), before: before, after: now, finger: direction)
                }
                return text("swipe \(direction.rawValue) sent." + frontWarning + coastingNote + modalNote
                    + Self.changedHint(args, otherwise: " If anything moved, the old refs are stale"
                        + " — take a fresh ft_snapshot before using any ref")
                    + waitForWithoutSnapshotAfterNote(args) + after.text)
            }
            let step = FlowStep(action: "swipe", direction: direction.rawValue)
            let (isAndroid, uiFrameworkHint) = await resolveExecutorHints(swipeDriver, args: args)
            let executor = StepExecutor(driver: swipeDriver, occlusionOCRMode: .off, releasesScrollTouch: !isAndroid, isAndroid: isAndroid, tunables: executionDefaults(args).tunables,
                                        uiFramework: uiFrameworkHint, containerInference: executionDefaults(args).containerInference,
                                        fastSwipe: executionDefaults(args).fastSwipe, fastReplace: executionDefaults(args).fastReplace)
            executor.notesLandscapeWithoutRotate = false
            executor.declaredEdgeDeparture = sessions[Self.sessionKey(args)]?.declaredEdgeDeparture ?? DeclaredEdgeDeparture()
            SlowCallWatchdog.mark("swiping")
            let outcome = await executor.execute(step)
            Self.splitSwipePhase(outcome)
            sessions[Self.sessionKey(args), default: DeviceSession()].declaredEdgeDeparture = executor.declaredEdgeDeparture
            guard outcome.status.isSuccess else {
                noteMayHaveArrived(outcome.thrownDriverError, "swipe \(direction.rawValue)", args: args)
                throw Self.executorFailure(outcome)
            }
            recordInteraction(action: "swipe", resolvedRef: nil, args: args,
                              direction: direction.rawValue)
            return text("swipe \(direction.rawValue) sent"
                + Self.keyboardSwipeAreaNote(keyboardTree)
                + Self.changedHint(args, otherwise: " If anything moved, the old refs are stale"
                    + " — take a fresh ft_snapshot before using any ref")
                + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false, firstRead: executor.settledTree)))
        }

        // **探索(ft_scroll_to)と同じ StepExecutor に委ねる**(DSL の
        // scrollDown/scrollUp/scrollLeft/scrollRight(scrollFrame:) と同じ FlowStep 形。
        // ScrollGeometry の呼び出し・マージン定数・容器解決・fail-fast は全部あちらに
        // 1本化されている — MCP に2つ目の実装を作らない。**実機で確認した実害**
        //: MCP から driver.swipe(_:intent:path:) を直に叩くと、in-app
        // ブリッジは領域指定つきスクロールを 501 で拒否する設計(Compose/Flutter。
        // InAppBridge/Sources/InAppBridge.swift:673-677「黙って別の領域を動かすより
        // 501 で XCUITest へ回す」)で、その 501→XCUITest フォールバックは
        // `StepExecutor.swipeWithFallback`(StepExecutor+Settle.swift:479
        // `DriverError.isBridgeIncapable(error), let td = typeDriver`)にしか無いため、
        // XCUITest ブリッジが無いときに ft_swipe が 501 のまま終わっていた
        SlowCallWatchdog.mark("checking the scrollFrame")
        let scrollFrameArg = try await resolveScrollFrameArg(args, driver: swipeDriver)
        let scrollFrameLabelNote = scrollFrameArg.note.isEmpty ? ""
            : "note: the scrollFrame ref was re-checked against the current tree\(scrollFrameArg.note).\n"
        let step = Self.swipeScrollFrameStep(direction: direction, scrollFrameArg: scrollFrameArg)
        let (isAndroid, uiFrameworkHint) = await resolveExecutorHints(swipeDriver, args: args)
        let executor = StepExecutor(driver: swipeDriver, occlusionOCRMode: .off, releasesScrollTouch: !isAndroid, isAndroid: isAndroid, tunables: executionDefaults(args).tunables,
                                    uiFramework: uiFrameworkHint, containerInference: executionDefaults(args).containerInference,
                                    fastSwipe: executionDefaults(args).fastSwipe, fastReplace: executionDefaults(args).fastReplace)
        executor.notesLandscapeWithoutRotate = false
        executor.declaredEdgeDeparture = sessions[Self.sessionKey(args)]?.declaredEdgeDeparture ?? DeclaredEdgeDeparture()
        SlowCallWatchdog.mark("swiping")
        let outcome = await executor.execute(step)
        Self.splitSwipePhase(outcome)
        sessions[Self.sessionKey(args), default: DeviceSession()].declaredEdgeDeparture = executor.declaredEdgeDeparture
        guard outcome.status.isSuccess else {
            // **容器なし/経路なしの文言は StepExecutor(FTCore)側の1本だけ**
            // (scrollFrameFailFastMessage)。MCP 側で二重に持たない
            noteMayHaveArrived(outcome.thrownDriverError, "swipe \(direction.rawValue) inside the scrollFrame", args: args)
            throw Self.executorFailure(outcome, prefix: scrollFrameLabelNote)
        }
        let containerName = scrollFrameArg.original.map(RefGuard.describe)
            ?? scrollFrameArg.locator?.summary ?? "the scrollFrame"
        // **下書きへは実行した step をそのまま渡す**: action "scroll" は
        // scrollDown/scrollUp/scrollLeft/scrollRight(scrollFrame:) として書き戻せる
        // (ScenarioCodeGen の "scroll" ケース)。**ref 形だけは書き戻せない** ——
        // rect は木の中の座標で、セレクタとして再現できないので正直に unresolved で残す
        // (セレクタの無い要素と同じ regime)
        if let locator = scrollFrameArg.locator {
            // 申告の無い枠は scroll の手へ書き戻すと in-app ブリッジで何も動かない。指の動きそのものの swipeBy で残す
            let recorded = Self.swipeRecordedStep(direction: direction, scrollFrameArg: scrollFrameArg,
                                                  locator: locator, scrollStep: step)
            let isPlainDrag = recorded.action == "swipeBy"
            recordAction(InteractionLog.Entry(
                step: recorded, unresolved: nil,
                summary: isPlainDrag ? "swipe \(direction.rawValue) across \(containerName)"
                    : "swipe \(direction.rawValue) inside \(containerName)"), args: args)
        } else {
            recordAction(InteractionLog.Entry(
                step: nil,
                unresolved: "swipe \(direction.rawValue) inside \(containerName) — the container"
                    + " was given as a ref, which no selector reproduces; name it with a"
                    + " selector to get a scrollDown/scrollUp/scrollLeft/scrollRight line",
                summary: "swipe \(direction.rawValue) inside \(containerName)"
                    + " [no stable DSL reproduction]"), args: args)
        }
        let fallbackNote = outcome.driverFallback.map { " (\($0))" } ?? ""
        // 容器指定の払いも慣性を残す(CMP の横カルーセル: 3.6 秒待った後でも続く ref の tap が 6/8 で押せていない)
        let coastingNote = await selfRenderedCoastingNote(swipeDriver, step: step, isAndroid: isAndroid, uiFramework: uiFrameworkHint)
        // 自前描画は上で読み直しているので、送りの直後の木は古いかもしれない
        let settledTree = uiFrameworkHint?.isSelfRendered == true ? nil : executor.settledTree
        return text(scrollFrameLabelNote + "swipe \(direction.rawValue) sent inside \(containerName)."
            + fallbackNote + coastingNote
            + Self.changedHint(args, otherwise: " If anything moved, the old refs are stale"
                + " — take a fresh ft_snapshot before using any ref")
            + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false, firstRead: settledTree)))
    }

    /// 送りの所要を「送信・読み・待ち」に分けて内訳へ載せる。送信にはランナーが慣性の止まりを見届ける時間を含む
    private static func splitSwipePhase(_ outcome: StepOutcome) {
        guard let timing = outcome.timing else { return }
        SlowCallWatchdog.splitCurrentPhase([("sending the swipe and waiting for it to come to rest", Double(timing.actionMs ?? 0) / 1000),
                                            ("reading the tree to confirm it settled", Double(timing.snapshotMs ?? 0) / 1000),
                                            ("waiting between those reads", Double(timing.waitMs ?? 0) / 1000)])
    }

    /// 自前描画(Compose・Flutter)の iOS は swipe が慣性の途中で返り、続く tap は慣性を止めるだけで押下にならない
    /// (`done` のまま未選択)。**払った容器の中の内容が2回続けて同じになるまで読み直して待つ**(容器の外の動き続ける表示は見ない =
    /// `SearchContentRegion.region`。木全体で比べると、止まっている一覧に永久に「まだ動いている」と言った)(DSL の tap が次の操作の前に吸う
    /// のと違い、MCP は呼び出しごとに実行器を作り捨てるので、持ち越せない分をここで払う)。ref ・セレクタ・scrollFrame
    /// のどの形の次の操作にも効く。収まらなかったときだけ注記を返す(収まったなら黙る)。
    /// 上限 `coastSettleMaxReads` 回: 実測で Flutter/CMP の慣性は 3 秒待てば収まる(間隔 `settleWaitSeconds` 0.4 秒 + 読みの
    /// 所要 ≒ 10 回で約 6〜10 秒)。尽きたら「まだ動いているかもしれない」と言う。
    /// **読みは adopt しない**(呼び手へ渡さない木 = `freshSnapshot` の doc の「捨てる木」。通すと snapshotAfter の操作前の木が
    /// 払った後の木にすり替わり、waitForChange が変化を見つけられず、世代も進んで手持ちの ref を押し出す)
    func selfRenderedCoastingNote(_ driver: AppDriver, args: [String: Any], step: FlowStep) async -> String {
        let hints = await resolveExecutorHints(driver, args: args)
        return await selfRenderedCoastingNote(driver, step: step, isAndroid: hints.isAndroid, uiFramework: hints.uiFrameworkHint)
    }

    func selfRenderedCoastingNote(_ driver: AppDriver, step: FlowStep, isAndroid: Bool, uiFramework: AppUIFramework?) async -> String {
        guard !isAndroid, uiFramework?.isSelfRendered == true else { return "" }
        var previous: SnapshotResponse?
        for _ in 0..<Self.coastSettleMaxReads {
            guard let tree = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass) else {
                return " Whether the list stopped coasting is unknown (reading the tree failed): a tap now can land on"
                    + " a moving row and only stop it. Take a fresh ft_snapshot until the frames stop changing, then tap."
            }
            if let previous, SearchContentRegion.sameContent(step, previous, tree) { return "" }
            previous = tree
            try? await Task.sleep(nanoseconds: UInt64(max(0, settleWaitSeconds) * 1_000_000_000))
        }
        return " The list may still be coasting (the tree kept changing for \(Self.coastSettleMaxReads) reads): a tap now can land on"
            + " a moving row and only stop it (the call returns `done` without pressing anything)."
            + " Take a fresh ft_snapshot until the frames stop changing, then tap."
    }

    static let coastSettleMaxReads = 10

    func ftRotate(_ args: [String: Any]) async throws -> [[String: Any]] {
        guard let raw = args["orientation"] as? String,
              let orientation = FTOrientation.parse(raw) else {
            throw MCPError("orientation must be \"portrait\" or \"landscape\"")
        }
        let rotateDriver = try await driver(args)
        forgetScreenSize(args: args)
        let settled = try await sendingStep("rotateTo .\(orientation.rawValue)", args: args, mayPrepareLaunch: true) { try await rotateDriver.rotate(to: orientation) }
        var rotateStep = FlowStep(action: "rotateTo")
        rotateStep.direction = settled.rawValue
        recordAction(InteractionLog.Entry(step: rotateStep, unresolved: nil,
                                          summary: "rotateTo .\(settled.rawValue)"), args: args)
        // **アプリの窓で確かめられなかった回し**(アプリが止まっている・前面にいない): 端末は回したが、アプリの UI が従ったかは
        // 言えない。背面・停止中のアプリの木は読みに行かない(DSL の rotateTo と同じ)。DSL と同じ事実(ランナーの理由)を言う
        if let unconfirmed = rotateDriver.consumeRotationUnconfirmed() {
            lastSnapshots[Self.sessionKey(args)] = nil  // 回転前の木を残さない
            return text("Rotated the device to \(settled.rawValue), but " + unconfirmed + ". No tree was read —"
                + " launch the app (ft_launch) and take an ft_snapshot to see how its screen looks in \(settled.rawValue)"
                + " (it stays that way until you ft_rotate it back)")
        }
        // **回転はツリーの座標系ごと変える**ので、覚えている木は必ず捨てる
        // (古い ref を残すと、次のタップが回転前の座標で撃たれる)
        //
        // **driver.rotate が返るのは「向きが一致した」時点で、レイアウトはまだ動いている
        // ことがある**(実機 iPhone 13 の witness: `RotationSettle.framesFitScreen` の doc)。
        // DSL の rotateTo()(StepExecutor+Actions.swift)と同じ規律で、木が2回続けて指紋一致
        // するまで撮り直す(BackEffect.treesAreIdentical = StaleFrameDetector.treeFingerprint の
        // 等号。2つ目の指紋実装を作らない)。
        // **予算は変化待ちの `changeSettleRereads`(3)×`settleWaitSeconds`(0.4s)=1.2秒を
        // 流用していたが、実機 iPhone では足りなかった**(レイアウトが収まる前に打ち切っていた)。
        // ブリッジ側 POST /rotate の整定ポーリングと同じ締め切り
        // (`FTCore.RotationSettle.deadlineSeconds`)まで、同じ間隔で回す。**cap
        // (`rotationSettleMaxRereads`)が無いと、一度も整定しないドライバでループが止まらない**
        // **回した後に木が読めなくても、回したことは言う**(ft_terminate の後はセッションが無く、読みが 409 になる。失敗と返すと
        // 端末は回ったまま次の ft_launch が横で起動する = 37周目 ilocal F2)。読めない理由はそのまま添える
        var rotated: SnapshotResponse
        do {
            rotated = try await freshSnapshot(rotateDriver, args: args)
        } catch {
            return text("Rotated the device to \(settled.rawValue), but the screen could not be read afterwards: "
                + error.localizedDescription + " — the device stays \(settled.rawValue), so the next app you launch starts"
                + " \(settled.rawValue) until you ft_rotate it back")
        }
        var settledFrames = false
        var rereadFailure: String?
        let rotationSettlePollInterval = max(RotationSettle.pollIntervalSeconds, settleWaitSeconds)
        let rotationSettleMaxRereads = Int(rotationSettleDeadlineSeconds / rotationSettlePollInterval)
        for _ in 0..<rotationSettleMaxRereads {
            try await Task.sleep(
                nanoseconds: UInt64(max(0, rotationSettlePollInterval) * 1_000_000_000))
            // **読み直しの失敗で呼び出し全体を失敗にしない**(回転は済んでいる。最初の読みと同じ理由)。
            // 読めた最後の木で打ち切り、整定は確認できなかったと言う(キャンセルは通す)
            let reread: SnapshotResponse
            do {
                reread = try await freshSnapshot(rotateDriver, args: args)
            } catch {
                try Task.checkCancellation()
                rereadFailure = error.localizedDescription
                break
            }
            let fits = RotationSettle.framesFitScreen(reread)
            let unchanged = BackEffect.treesAreIdentical(before: rotated.elements,
                                                         after: reread.elements)
            rotated = reread
            if fits, unchanged { settledFrames = true; break }
        }
        recordSnapshot(rotated, rotateDriver is AndroidDriver ? "android" : "ios", args)
        // **端末の本来の向きへ回したときだけ auto-rotate を復元する**(電話は portrait・多くのタブレットは landscape。
        // Android は rotate(to:) の初回呼び出しで user_rotation / accelerometer_rotation を控える。本来でない向きのままなら
        // 控えを保つ = 次に本来の向きへ戻すまで固定したまま)。
        // **戻すのは元が auto-rotate だったときだけ**(`restoreAutoRotateIfItWasOn`)—— 元から
        // 横に固定されていた端末で `restoreOrientationIfNeeded` を呼ぶと、明示された portrait を
        // 横へ取り消しながら縦の木を返していた(Pixel 3a)。
        // driver は `drivers[key]` にキャッシュされ同じインスタンスを使い続けるので控えは生きる ——
        // 接続が切れて再生成されたときだけ戻せない(その場合は次に立ち上げた側の責任)。
        //
        // **Android だけに限る**(再現): `restoreOrientationIfNeeded` は
        // ドライバによって意味が違う。Android(AndroidDriver)は OS の auto-rotate 設定を
        // 戻すだけ(表示は portrait のまま動かない)だが、iOS(FTBridgeClient.BridgeClient。
        // in-app / XCUITest 共通)はこのセッションで最初に rotate(to:) を呼ぶ前の向きへ
        // **実際に回転し直す**実装で、明示的に `ft_rotate portrait` した直後に呼ぶと
        // その場で(rotate 前の向きが landscape なら)横へ戻ってしまう ——
        // 利用者が明示した向きを、この経路が黙って取り消していた
        var autoRotateCaveat = ""
        if let android = rotateDriver as? AndroidDriver {
            switch try await android.restoreAutoRotateIfItWasOn(settled: settled) {
            case .restored:
                autoRotateCaveat = " Auto-rotate was restored to the device's own setting."
            case .keptExplicitLock:
                autoRotateCaveat = " The device had its orientation locked before this session,"
                    + " so the lock now holds \(settled.rawValue) (the earlier lock was not put back —"
                    + " it would have undone this rotation)."
            case .keptAwayFromNatural where settled == .portrait:
                autoRotateCaveat = " Auto-rotate stays off: this device is naturally landscape, so turning it back on would"
                    + " rotate it straight back (ft_rotate landscape restores it)."
            case .keptAwayFromNatural, .nothingToRestore:
                break
            }
        }
        // **未settleを「もう終わった」と嘘をつかない** —— waitForChange の
        // still-changing 注記と同じ立て付け(MCPServer+Snapshot.swift)
        let relayoutCaveat = settledFrames ? ""
            : rereadFailure.map { " note: a re-read to check the layout settled failed (\($0)) — these frames are the last"
                + " ones read and may be mid-relayout; take another ft_snapshot before relying on them." }
            ?? " note: the tree did not settle within the check budget — it may still be"
                + " mid-relayout; take another ft_snapshot before relying on these frames."
        // 木を返す口なので interactiveOnly / expandBulk の指定を覚え・引き継ぐ(`inheritingSnapshotFilters` の doc)
        let (treeArgs, inheritedNote) = inheritingSnapshotFilters(args)
        return text("Rotated to \(settled.rawValue). The frames below are in the new"
            + " coordinate system — prefer the refs below; a ref taken before the rotation is"
            + " re-matched to its element by fingerprint, not by its old position."
            + relayoutCaveat + autoRotateCaveat + "\n\n" + inheritedNote
            + (await snapshotBody(rotated, driver: rotateDriver, args: treeArgs, foldsSelectorTables: true)))
    }

    /// StepExecutor へ委ねた手の失敗の文
    static func failureReason(_ outcome: StepOutcome) -> String {
        switch outcome.status {
        case .failed(let message), .skipped(let message), .inconclusive(let message): return message
        case .passed, .passedViaFallback, .healed: return "could not confirm the result"
        }
    }

    /// StepExecutor へ委ねた手の失敗を投げる形へ。**投げられた `DriverError` は抱える**(`MCPError` に畳むと配達・覆い・a11y 停止の案内が消える)。
    /// **接続拒否だけ包まない**: 包むと接続の記憶が消え、次の呼び出しが起動し直せない。復帰の撃ち直しへ渡さないのは、手が途中まで届いていることがあるから
    static func executorFailure(_ outcome: StepOutcome, prefix: String = "", suffix: String = "") -> Error {
        let message = prefix + failureReason(outcome) + suffix
        guard let cause = outcome.thrownDriverError else { return MCPError(message) }
        if case .bridgeConnectionRefused = cause { return MCPError(message) }
        return MCPAnnotatedError(underlying: cause, suffix: "", fullMessage: message)
    }

    /// ft_hide_keyboard と replace の引き直しが共有する閉じ方の実行器。iOS はキーボードの上の空きを叩く・Android は戻るキー。
    /// **Enter へは進まない**(消したばかりの欄・入力中の欄で確定させない)
    func hideKeyboardExecutor(_ driver: AppDriver, args: [String: Any]) async -> (executor: StepExecutor, isAndroid: Bool) {
        let (isAndroid, uiFramework) = await resolveExecutorHints(driver, args: args)
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, releasesScrollTouch: !isAndroid,
                                    isAndroid: isAndroid, tunables: executionDefaults(args).tunables, uiFramework: uiFramework,
                                    containerInference: executionDefaults(args).containerInference,
                                    fastSwipe: executionDefaults(args).fastSwipe, fastReplace: executionDefaults(args).fastReplace)
        executor.hideKeyboardFallsBackToEnter = false
        executor.notesLandscapeWithoutRotate = false
        return (executor, isAndroid)
    }

    /// 別の操作の前に閉じようとした結果。`stranded` = 焦点の欄の無いまま残っている(Enter では閉じられない)
    enum KeyboardCloseAttempt: Equatable {
        case closed
        case notShown
        case failed(reason: String, stranded: Bool)
    }

    /// replace の引き直し・キーボードの下の対象への操作の前に閉じる。Android は木からキーボードが
    /// 消えるのを待ってから返す(dumpsys は閉じても木は数秒残す = 直後の読みで欄がまだ見えない)。
    /// アプリを背面へ出して閉じる手は使わない(閉じることを頼まれた ft_hide_keyboard だけ)
    func closeKeyboardWithoutEnter(_ driver: AppDriver, args: [String: Any]) async throws -> KeyboardCloseAttempt {
        let (executor, isAndroid) = await hideKeyboardExecutor(driver, args: args)
        executor.hideKeyboardLeavesAppWhenStranded = false
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard outcome.status.isSuccess else {
            // 接続断・届いたか不明・前面に居ないは「閉じなかった」ではない(別の手を勧めない)
            if let cause = outcome.thrownDriverError, Self.returnKeyAdviceIsPointless(cause) {
                throw Self.executorFailure(outcome, prefix: "closing the keyboard first failed: ")
            }
            return .failed(reason: FailureTextLayout.splitRemedy(Self.failureReason(outcome)).fact,
                           stranded: executor.hideKeyboardLeftStranded)
        }
        guard !executor.hideKeyboardFoundNoKeyboard else { return .notShown }
        if isAndroid { _ = await awaitKeyboardLeftTree(driver) }
        return .closed
    }

    /// キーボードの下の対象は、副作用なしで閉じて(Enter を送らない = ft_hide_keyboard と同じ)から引き直す(DR-195。DSL の tap と同じ)。
    /// 閉じても下のままなら nil = 呼び手が `refusal` で断る(DR-41)。閉じようとして閉じなかったら、**同じ手(ft_hide_keyboard)を勧めずに**
    /// 試した事実と残る手を言って断る
    func refAfterClosingKeyboard(_ ref: Int, driver: AppDriver, args: [String: Any], operation: String,
                                 closedAlready: Bool, refusal: KeyboardRefusal,
                                 declaredAlerts: [SystemAlertRule], staleAsGiven: Bool?,
                                 defersScreen: Bool) async throws -> (ref: Int, note: String)? {
        guard !closedAlready else { return nil }
        let attempt = try await closeKeyboardWithoutEnter(driver, args: args)
        if case .failed(let reason, let stranded) = attempt, Self.platformName(args) != "android" {
            throw MCPError(refusal.afterFailedClose(reason: reason, stranded: stranded))
        }
        guard attempt == .closed else { return nil }
        let reached: (ref: Int, note: String)
        do {
            reached = try await verifiedRef(ref, driver: driver, args: args, operation: operation, keyboardClosed: true,
                                            declaredAlerts: declaredAlerts, staleAsGiven: staleAsGiven, defersScreen: true)
        } catch {
            // 断るときも、キーボードを閉じたことを黙らない(閉じたせいで候補の一覧ごと消えることがある)
            let closed = "The target was under the soft keyboard, so the keyboard was closed first without sending Enter. Then: "
            if var gone = error as? RefRefusalWithScreen {
                gone.message = closed + gone.message
                if defersScreen { throw gone }
                throw await attachingScreen(gone, driver: driver, args: args)
            }
            if let refused = error as? MCPError { throw MCPError(closed + refused.message) }
            throw error
        }
        return (reached.ref, " (the target was under the soft keyboard, so the keyboard was closed first without sending Enter)" + reached.note)
    }

    /// DSL の `hideKeyboard()` と同じ StepExecutor のアクションを撃つ(ft_batch と同じ経路)。
    /// **executor の「次の解決でキーボードが木から消えるのを待つ」は1回の呼び出しで捨てられる**ので、
    /// Android ではここで待ってから返す(次の ft_tap が下端の要素を掴めるように)
    func ftHideKeyboard(_ args: [String: Any]) async throws -> [[String: Any]] {
        let hideDriver = try await driver(args)
        // **このセッションの直前の手が type なら、キーボードが上がるのを待ってから判定する**: type はキーボードの表示を待たずに返り、
        // 上がる前の木を読むと「出ていない」と答えて実際は出たまま(実機 3/3)。印は ft_type / ft_batch の type が立てる。
        // **iOS の木はキーボードが現れるまで枠を持たない**ので出現の判定(shouldAwaitAppearance)に頼らず上限まで見る。
        // 改行で終わる type(IME アクション = 閉じる側)の後は待たない。出ていれば1枚読むだけ
        let pendingType = pendingTypeKeyboardChecks[Self.sessionKey(args)]
        pendingTypeKeyboardChecks[Self.sessionKey(args)] = nil
        if let pending = pendingType, !pending.typedNewline {
            let deadline = Date().addingTimeInterval(KeyboardWait.appearSeconds)
            while let snapshot = try? await hideDriver.snapshot(bypassingCache: hideDriver.supportsCacheBypass),
                  !KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen),
                  Date() < deadline {
                try? await Task.sleep(for: .seconds(KeyboardWait.pollSeconds))
            }
        }
        let (executor, isAndroid) = await hideKeyboardExecutor(hideDriver, args: args)
        // **何も送らなかったときは OS に依らず同じ答えにし、下書きにも残さない**
        // 何も送っていないので操作前の木と比べない(比べると「操作が効かなかったかも」と矛盾する注記を出し、待ちも払う)
        // Android は送らなかった回も木からキーボードが消えるのを待つ(dumpsys は閉じても木は数秒残す = 次の ft_tap が下端を見失う)
        func notShownReply() async -> [[String: Any]] {
            let treeNote = isAndroid ? await awaitKeyboardLeftTree(hideDriver) : ""
            return text("The keyboard was not shown; nothing was sent.\(treeNote)" + waitForWithoutSnapshotAfterNote(args)
                + (await snapshotAfterBody(args, outsideTheAppTree: true)))
        }
        let outcome = await executor.execute(FlowStep(action: "hideKeyboard"))
        guard outcome.status.isSuccess else {
            // 届いたか分からない失敗では別の手を勧めない(閉じたかも分からない・Enter は送信や検索を走らせる)
            // 焦点の申告が無ければ Enter の行き先も無いことがある
            noteMayHaveArrived(outcome.thrownDriverError, "hideKeyboard", args: args, keepsTapMemory: true)
            throw Self.executorFailure(outcome, prefix: "hideKeyboard failed: ", suffix: isAndroid || executor.hideKeyboardLeftStranded
                || Self.returnKeyAdviceIsPointless(outcome.thrownDriverError) ? ""
                : " — ft_type pressEnter: true may close it, but Return also fires the field's action"
                    + " (submit, search or moving to the next field)")
        }
        if executor.hideKeyboardFoundNoKeyboard { return await notShownReply() }
        recordInteraction(action: "hideKeyboard", resolvedRef: nil, args: args)
        var note = outcome.driverFallback.map { " (\($0))" } ?? ""
        if isAndroid { note += await awaitKeyboardLeftTree(hideDriver) }
        return text("hideKeyboard sent.\(note)" + waitForWithoutSnapshotAfterNote(args)
            + (await snapshotAfterBody(args, outsideTheAppTree: false)))
    }

    /// hideKeyboard の失敗に「Return で閉じられるかも」を添えない形。届いたか分からない(閉じたかも分からない・Return は送信を走らせる)・
    /// アプリが前面に居ない(503)/ セッションが無い(409)・接続できない = 打てない相手への対処文になる。
    /// 構造化された case とステータスだけで決める(文言は見ない)
    static func returnKeyAdviceIsPointless(_ error: DriverError?) -> Bool {
        guard let error else { return false }
        if error.deliveryIsUnknown { return true }
        switch error {
        case .badResponse(let status, _): return status == 503 || status == 409
        case .appNotRunning: return true
        // returnKeyInsertsLine は in-app ブリッジだけが返す(MCP の画面操作では来ない)。網羅の switch のために置く
        case .bridgeConnectionRefused, .notDelivered, .bridgeIdentityMismatch, .returnKeyInsertsLine: return true
        case .bridgeUnreachable, .deliveryUnknown, .staleRef, .clippedOut, .systemAlertBlocked, .argumentRejected, .displayNotApplied, .realTouchElsewhere: return false
        }
    }

    /// 木がキーボードを申告しなくなるまで待つ(上限 `FlowStep.defaultWaitSeconds` = DSL の
    /// pendingHideKeyboardWait と同じ値)。**生読み**(世代を作らない = snapshotAfter の基準をずらさない)。
    /// 申告が無ければ1枚読むだけ。上限まで残ったら言う(下端の要素がまだ木に無い)
    func awaitKeyboardLeftTree(_ driver: AppDriver) async -> String {
        let cap = FlowStep.defaultWaitSeconds
        let deadline = Date().addingTimeInterval(cap)
        while true {
            guard let snapshot = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass),
                  KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen)
            else { return "" }
            guard Date() < deadline else {
                return " (warning: the element list still reports the keyboard after"
                    + " \(Self.secondsText(cap)) — elements it covered may still be missing from the tree)"
            }
            try? await Task.sleep(for: .seconds(KeyboardWait.goneRereadSeconds))
        }
    }

    func ftNavigate(_ args: [String: Any]) async throws -> [[String: Any]] {
        // **3つを1ツールに束ねる**: back/home/appSwitcher を個別ツールにすると定義が3倍になり、
        // 似た選択肢が並んでエージェントの選択が揺れる(docs/shirates-parity.md の
        // 「別名族を置かない」と同じ判断)
        let target = args["target"] as? String ?? ""
        let navigation = try await driver(args)
        // **back が無効だったかは木の指紋で見る**(home/appSwitcher は対象外)。
        // 覚えている木が無ければチェック自体をしない(照合の起点が無いのに撃つのは
        // 余計な往復を増やすだけ)。指紋は記憶から読むだけなので往復は増えない
        let wantsSnapshotAfter = args["snapshotAfter"] as? Bool == true
        var beforeBack = target == "back" ? beforeActionTree(args) : nil
        // Android の覚えている木はキーボードの状態を持たない(dumpsys は頼んだ回だけ = AndroidDriver)。持たないまま比べると、キーボードを
        // 閉じただけの back を「効かなかった」と言った(DSL の back() と同じく、撃つ前に状態付きで読み直す = BackEffect.closedKeyboardOnly)
        let isAndroidBack = target == "back" && navigation is AndroidDriver
        if isAndroidBack, beforeBack != nil {
            navigation.captureKeyboardStateOnNextSnapshot()
            beforeBack = try? await freshSnapshot(navigation, args: args)
        }
        // back はアラート・覆いが前面にあるとそちらへ届く(座標の経路と同じ「直近の木」の確認。撃つ前に読む)
        let backCoverWarning = target == "back" ? await verifiedTreeCoverWarning(navigation, args: args) : ""
        // 後の最初の読みにキーボードの状態を頼む(覆いの確かめが読み直すと頼みを使うので、その後・撃つ直前に立てる)
        if isAndroidBack, let before = beforeBack, KeyboardWait.isShown(before) {
            navigation.captureKeyboardStateOnNextSnapshot()
        }
        switch target {
        case "back": try await sendingStep(target, args: args) { try await navigation.back() }
        case "home": try await sendingStep(target, args: args) { try await navigation.home() }
        case "appSwitcher": try await sendingStep(target, args: args) { try await navigation.openAppSwitcher() }
        default: throw MCPError("target must be one of back/home/appSwitcher")
        }
        recordInteraction(action: target, resolvedRef: nil, args: args)
        // **背面へ送ったのはツール自身**という事実だけを覚える(照会に頼らない理由は
        // `backgroundedByNavigate` の doc)。back は画面内で戻るだけのことがあるので数えない
        // appSwitcher は開いたかを SpringBoard に聞く(iOS)。通知センターが降りていると、この手は通知センターを閉じてアプリへ戻るだけのことがある
        var switcherSeen: Bool?
        if target == "appSwitcher", !(navigation is AndroidDriver),
           case .value(let surface) = await ForegroundState.coveringProbe(navigation) {
            switcherSeen = surface == .appSwitcher
        }
        if target == "home" || (target == "appSwitcher" && switcherSeen != false) {
            backgroundedByNavigate.insert(Self.sessionKey(args))
        }
        if target == "appSwitcher", switcherSeen != false {
            switcherOpenedByNavigate.insert(Self.sessionKey(args))
        } else if target == "home" || target == "back" {
            switcherOpenedByNavigate.remove(Self.sessionKey(args))
        }
        // **snapshotAfter を渡されたら木はそちらが撮る**。ここで撮り直すと同じ木を2回
        // 取りに行くだけになるので、**先に本文を組み立ててから**その結果で無効を判定する
        // (`snapshotAfterBody` は adoptSnapshot 経由で `lastSnapshots` を更新するので、
        // 撮った木は指紋で読み返せる)。無効の注記自体は snapshotAfter の有無で消さない ——
        // 木が付いていても「前と同一」は読み手には分からない
        var afterBody = ""
        var snapshotAfterSucceeded = false
        if wantsSnapshotAfter {
            let result = await snapshotAfterBodyWithStatus(args, outsideTheAppTree: target != "back")
            afterBody = result.text
            snapshotAfterSucceeded = result.succeeded
        }
        var backIneffectiveNote = ""
        if let before = beforeBack {
            // 判定そのものは FTCore.BackEffect(DSL の back() と共有・2つ目の指紋実装を作らない)。
            // **1回の撮り直しでは判定しない**(ポーリング): アニメーション途中の木を
            // 「変わっていない」と誤読しないため。取得に失敗したら黙って諦める
            // (成功した観測が1つも無ければ「変わっていない」と断言する材料が無い =
            // BackEffect.shouldWarn は observations が空なら false を返す)
            var observations: [SnapshotResponse] = []
            if wantsSnapshotAfter {
                // **撮り直しに成功した回だけ判定する**: snapshotAfterBody が
                // 読みに失敗すると lastSnapshots は back 前の木のまま残り、succeeded を見ずに
                // 読むと指紋が自明に一致して「back は効かなかった」と誤読する(catch した回の
                // 謝罪文の横に、矛盾する偽の注記が並ぶ)
                if snapshotAfterSucceeded, let after = lastSnapshots[Self.sessionKey(args)] {
                    observations = [after]
                }
            } else {
                for _ in 0..<BackEffect.pollCount {
                    try? await Task.sleep(for: .seconds(BackEffect.pollIntervalSeconds))
                    guard let after = try? await freshSnapshot(navigation, args: args) else { continue }
                    observations.append(after)
                    if !BackEffect.hadNoEffect(before: before, after: after) { break }
                }
            }
            if isAndroidBack, let first = observations.first, BackEffect.closedKeyboardOnly(before: before, after: first) {
                backIneffectiveNote = ". note: back closed the soft keyboard; the screen did not go back"
                    + " (to go back as well, call ft_navigate back again)"
            } else if BackEffect.shouldWarn(before: before, afterObservations: observations) {
                backIneffectiveNote = ". note: " + BackEffect.note(advice: BackEffect.mcpAdvice)
                    + (FrontModalWatch.stillInFront(before: before, after: observations.last, isAndroid: isAndroidBack)
                        .map { " — \($0.describe) was in front when back was sent; close it first" } ?? "")
            }
        }
        // **「画面が変わった」と断言しない**: iOS の back は
        // 端の swipe なので、自前ナビの画面(`#btn_back` を持つ SwiftUI 等)では
        // **何も起きない**。back でアプリ自体を出てしまうこともあり、どちらも
        // 「変わった」と言い切ると誤操作の起点になる
        return text("\(target) sent"
            + Self.changedHint(args, otherwise: ". Take a fresh ft_snapshot to see the result")
            + Self.backNoOpNote(target: target, bridge: bridges[Self.sessionKey(args)])
            + backIneffectiveNote + backCoverWarning
            + Self.backgroundingNavigationNote(target: target, bridge: bridges[Self.sessionKey(args)],
                                                         switcherSeen: switcherSeen)
            + waitForWithoutSnapshotAfterNote(args) + afterBody)
    }

    func ftDoubleTap(_ args: [String: Any]) async throws -> [[String: Any]] {
        // **座標へ畳んでから撃つ**: ref はブリッジごとに別名前空間で、501 で別ドライバへ
        // 回るときに取り直しが要る(AppDriver.doubleTap が ref を取らない理由と同じ)
        let doubleTapDriver = try await driver(args)
        let doubleTapPoint: (x: Double, y: Double)
        // **答えは渡された形で返す**: ref を渡したのに座標で返すと、tap/press
        // (`[17]` と返す)と食い違って読み手が取り違える(棚卸しで発覚)
        var doubleTapWhat: String
        var doubleTapNote = ""
        var doubleTapWholeBandNote = ""
        var doubleTapSelector = ""
        var doubleTapResolvedRef: Int?
        var doubleTapTouchedRef: Int?
        if let ref = try Self.intArgument(args, "ref") {
            let (named, labelNote) = try await verifiedElement(ref, driver: doubleTapDriver, args: args)
            var bandPoint: (x: Double, y: Double, note: String)?
            var coverPart: (x: Double, y: Double, note: String)?
            let doubleTapTree = lastSnapshots[Self.sessionKey(args)]
            // ft_tap と同じ: 行の幅いっぱいのスイッチは中のスイッチを押す(`NestedSwitch`)。記録・再現は名指した ref のまま
            let element = doubleTapTree.flatMap {
                NestedSwitch.inner(of: named, in: $0.elements, isAndroid: Self.platformName(args) == "android")
            } ?? named
            switch Self.coveredRefTouch(element, in: doubleTapTree, scale: doubleTapDriver.pointScale, ref: ref,
                                        operation: "double tap",
                                        paintOrderIsReal: refTreePaintOrderIsReal(doubleTapTree, driver: doubleTapDriver, args: args),
                                        inferring: containerInferenceEnabled(args)) {
            case .none:
                if let clipped = try await clippedRefTouchRefusal(element, in: doubleTapTree, ref: ref, operation: "double tap",
                                                                  driver: doubleTapDriver, args: args, field: false) {
                    coverPart = clipped
                    break
                }
                if let doubleTapTree,
                   let point = await coverHitPointTouch(element, in: doubleTapTree, driver: doubleTapDriver, args: args) {
                    coverPart = point
                    break
                }
                if let message = await otherLayerRefTouchRefusal(element, in: doubleTapTree, ref: ref,
                                                                 operation: "double tap", driver: doubleTapDriver, args: args) {
                    throw MCPError(message)
                }
                bandPoint = await bottomBandPoint(frame: element.frame, driver: doubleTapDriver, args: args)
                if bandPoint == nil { doubleTapWholeBandNote = await bottomBandWholeNote(frame: element.frame, driver: doubleTapDriver, args: args) }
            case .refuse(let message): throw MCPError(message)
            case .part(let x, let y, let note): coverPart = (x, y, note)
            }
            doubleTapPoint = coverPart.map { ($0.x, $0.y) } ?? bandPoint.map { ($0.x, $0.y) } ?? (element.frame.centerX, element.frame.centerY)
            doubleTapWhat = "[\(ref)]"
            doubleTapResolvedRef = named.ref
            doubleTapTouchedRef = nativeRef(element.ref, args: args)
            doubleTapNote = try await refGestureGuard(element, driver: doubleTapDriver, isAndroid: doubleTapDriver is AndroidDriver,
                                                       operation: "double tap", args: args)
                + labelNote + (element.ref == named.ref ? "" : " (touched the switch control inside [\(ref)])") + (bandPoint?.note ?? "") + (coverPart?.note ?? "")
                + (coverPart != nil ? suppressedTopBandWarning(ref: named.ref, args: args) : "")
            doubleTapSelector = reproductionNote(resolvedRef: named.ref, args: args, innerTextOK: true)
        } else if let x = try Self.doubleArgument(args, "x"), let y = try Self.doubleArgument(args, "y") {
            if let offscreen = Self.offscreenCoordinateError(
                x: x, y: y, screen: await coordinateScreen(doubleTapDriver, args: args),
                bridge: bridges[Self.sessionKey(args)]) { throw offscreen }
            doubleTapPoint = (x, y)
            doubleTapWhat = "(\(x), \(y))"
            doubleTapNote = (await keyboardCoordinateWarning(doubleTapDriver, x: x, y: y, args: args))
                + (await coordinateFrontAppWarning(doubleTapDriver, args: args))
            doubleTapSelector = once("doubleTapCoordinateNote",
                                     full: Self.doubleTapCoordinateNote,
                                     short: Self.doubleTapCoordinateNoteShort)
        } else {
            throw MCPError("selector, ref or x/y is required")
        }
        try await sendingStep("double tap \(doubleTapResolvedRef.map { sentTargetName(ref: $0, args: args) } ?? doubleTapWhat)", args: args) {
            try await DoubleTapTargetScope.$ref.withValue(doubleTapTouchedRef) {
                try await doubleTapDriver.doubleTap(x: doubleTapPoint.x, y: doubleTapPoint.y)
            }
        }
        // ブリッジの注記(XCUITest の押す前の待ちが上限で切れた等)は撃った直後に読む。DSL は driverFallback へ運ぶ
        let doubleTapBridgeNote = Self.driverFallbackNote(doubleTapDriver)
        recordInteraction(action: "doubleTap", resolvedRef: doubleTapResolvedRef, args: args,
                          coordinate: doubleTapResolvedRef == nil ? doubleTapPoint : nil)
        return text("double tap \(doubleTapWhat) done.\(doubleTapNote)\(doubleTapWholeBandNote)\(doubleTapSelector)"
            + doubleTapBridgeNote
            + changedHintOnce(args)
            + iosModeHint("Compose Multiplatform", frameworkKey: .compose, "double tap", args: args)
            + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false)))
    }

    /// ピッカーのホイールを値で合わせる。**判定(合ったか・向き・止める条件)はドライバの `setPickerValue`(DSL と同じ経路)**。
    /// ここは宛先の検査(pickerWheel だけ)と被覆の門・応答の組み立てだけ
    func ftSetPickerValue(_ args: [String: Any]) async throws -> [[String: Any]] {
        guard let wanted = try Self.stringArgument(args, "value"), !TextNormalization.isBlank(wanted) else {
            throw MCPError("value is required and must not be empty")
        }
        guard let ref = try Self.intArgument(args, "ref") else { throw MCPError("selector or ref is required") }
        let pickerDriver = try await driver(args)
        let (element, labelNote) = try await verifiedElement(ref, driver: pickerDriver, args: args)
        guard element.type == "pickerWheel" else {
            throw MCPError("ft_set_picker_value turns a pickerWheel, but [\(ref)] is \(EnglishArticle.indefinite(element.type))"
                + " — nothing was sent. Pick the wheel inside the picker (ft_snapshot lists them as pickerWheel)")
        }
        let guardNote = try await refGestureGuard(element, driver: pickerDriver, isAndroid: pickerDriver is AndroidDriver,
                                                  operation: "set picker value", args: args)
        let outcome: PickerValueOutcome
        do {
            // ブリッジへはその木の番号で渡す(セッションの ref のままだと、2回目以降の撮影で別の要素を指す = 実測で Button を指した)
            outcome = try await sendingStep("set picker value \"\(wanted)\" on \(sentTargetName(ref: element.ref, args: args))", args: args) {
                try await pickerDriver.setPickerValue(ref: nativeRef(element.ref, args: args), frame: element.frame,
                                                      identifier: element.identifier,
                                                      currentValue: element.value, value: wanted)
            }
        } catch DriverError.badResponse(let status, let body) where status == 422 {
            throw MCPError("set picker value \"\(wanted)\" on [\(ref)] failed: \(body)")
        }
        // Android は打てずに1段ずつ送った回に隣の輪を繰ることがある(打つ回も 59 → 00 は繰りうる)。撃つ前の木と読み直した木で比べ、1行だけ動いた輪を戻す(判定と戻し方は
        // DSL と同じ `PickerCarryRepair`)。送っていない回(0 段)は読まない。iOS は値を直接置くので見ない(読み足さない)
        let beforeAction = lastSnapshots[Self.sessionKey(args)]
        var carryNote = ""
        do {
            if pickerDriver is AndroidDriver || args["platform"] as? String == "android", outcome.steps > 0,
               let before = beforeAction?.elements {
                let after = try await freshSnapshot(pickerDriver, args: args).elements
                if !PickerValueMatch.siblingWheelChanges(before: before, after: after, target: element.frame).isEmpty {
                    let report = try await PickerCarryRepair.run(
                        before: before, after: after, target: element.frame, targetCrossedEnd: outcome.crossedEnd,
                        read: { try await freshSnapshot(pickerDriver, args: args).elements },
                        set: { wheel, value in
                            _ = try await pickerDriver.setPickerValue(ref: nativeRef(wheel.ref, args: args), frame: wheel.frame,
                                                                      identifier: wheel.identifier, currentValue: wheel.value,
                                                                      value: value)
                        })
                    if !report.restored.isEmpty {
                        carryNote += " Turning it moved another picker wheel, set back: "
                            + report.restored.map { "\"\($0.after)\" → \"\($0.before)\"" }.joined(separator: ", ") + "."
                    }
                    if !report.remaining.isEmpty {
                        carryNote += " Another picker wheel changed while turning this one: "
                            + report.remaining.map { "\"\($0.before)\" → \"\($0.after)\"" }.joined(separator: ", ") + "."
                    }
                    if !report.unrestored.isEmpty {
                        throw MCPError("set picker value \"\(wanted)\" on [\(ref)]: turning it moved another picker wheel, and setting it"
                            + " back did not hold: "
                            + report.unrestored.map { "\"\($0.before)\" is now \"\($0.after)\"" }.joined(separator: ", ") + "."
                            + carryNote)
                    }
                    if !report.restored.isEmpty {
                        guard let now = report.targetValue else {
                            throw MCPError("set picker value \"\(wanted)\" on [\(ref)]: the wheel reached it, but after setting back the"
                                + " other wheel it moved, this wheel could not be read again, so whether it still reads \"\(wanted)\""
                                + " is not known." + carryNote)
                        }
                        if !PickerValueMatch.matches(current: now, wanted: wanted) {
                            throw MCPError("set picker value \"\(wanted)\" on [\(ref)]: the wheel reached it, but setting back the other"
                                + " wheel it moved changed it to \"\(now)\"." + carryNote)
                        }
                    }
                }
            }
        } catch {
            // 輪は既に回っている(値は届いた)。戻しの段の失敗でその手を下書きから落とさない
            recordInteraction(action: "setPickerValue", resolvedRef: element.ref, args: args, text: wanted, failure: ErrorText.user(error))
            throw error
        }
        // iOS で隣の行を押して合わせた回は、押した間に他の輪が変わった事実をドライバが持ち帰る(戻さない = iOS は押す経路の連動を戻す手段を持たない)
        if !outcome.tappedWheelChanges.isEmpty {
            carryNote += " Tapping this wheel to reach that row also changed other picker wheels: "
                + outcome.tappedWheelChanges.map { "\"\($0.before)\" → \"\($0.after)\"" }.joined(separator: ", ")
                + " — set them again if they matter."
        }
        return try await pickerReply(ref: ref, outcome: outcome, carryNote: carryNote, guardNote: guardNote, labelNote: labelNote,
                                     element: element, wanted: wanted, args: args, baseline: beforeAction)
    }

    /// ft_set_picker_value の応答。`baseline` = 撃つ前の木(戻しの判定で読み直した後は lastSnapshots が操作後の木になるので、
    /// snapshotAfter の前後比較に渡さないと後の木どうしを比べて「変わっていない」と言う)
    private func pickerReply(ref: Int, outcome: PickerValueOutcome, carryNote: String, guardNote: String, labelNote: String,
                             element: ElementInfo, wanted: String, args: [String: Any],
                             baseline: SnapshotResponse?) async throws -> [[String: Any]] {
        recordInteraction(action: "setPickerValue", resolvedRef: element.ref, args: args, text: wanted)
        return text("picker [\(ref)] now reads \"\(outcome.value)\"." + carryNote + guardNote + labelNote
            + reproductionNote(resolvedRef: element.ref, args: args)
            + changedHintOnce(args)
            + waitForWithoutSnapshotAfterNote(args)
            + (await snapshotAfterBody(args, outsideTheAppTree: false, baseline: baseline)))
    }

    /// スライダーを値で合わせる。**判定(どれを動かすか・合ったか・止める条件)は FTCore の `SliderTarget` とドライバの
    /// `setSliderValue`(DSL と同じ経路)**。ここは被覆の門と応答の組み立てだけ
    func ftSetSliderValue(_ args: [String: Any]) async throws -> [[String: Any]] {
        guard let wanted = try Self.doubleArgument(args, "value") else { throw MCPError("value is required") }
        guard let ref = try Self.intArgument(args, "ref") else { throw MCPError("selector or ref is required") }
        let sliderDriver = try await driver(args)
        let (element, labelNote) = try await verifiedElement(ref, driver: sliderDriver, args: args)
        let elements = lastSnapshots[Self.sessionKey(args)]?.elements ?? [element]
        let target: ElementInfo
        switch SliderTarget.resolve(element, in: elements) {
        case .target(let resolved): target = resolved
        case .ambiguous(let count, let sliders, let areDescendants):
            let named = SliderTarget.candidates(of: sliders, areDescendants: areDescendants).map { candidate in
                "[\(candidate.element.ref)]" + (candidate.label.map { " \"\($0)\"" } ?? "") + (candidate.value.map { " (now \($0))" } ?? "")
            }.joined(separator: ", ")
            throw MCPError("[\(ref)] holds \(count) sliders, so which one to move is ambiguous — nothing was sent."
                + " Pass the ref of one slider: \(named)")
        }
        // DSL と同じ: Android は木でスライダーか・範囲の外かを撃つ前に言える(SliderTarget)
        if !(sliderDriver is AndroidDriver), SliderTarget.iosHasNoSlider(target: target) {
            throw MCPError("[\(ref)] is a \(target.type), not a slider, so nothing was sent")
        }
        if sliderDriver is AndroidDriver {
            if SliderTarget.androidHasNoSlider(element: element, target: target, in: elements) {
                throw MCPError("[\(ref)] is not a slider in the tree — neither it nor anything at its position has the slider type or a"
                    + " range there, so nothing was sent")
            }
            if let refusal = SliderTarget.outOfRangeRefusal(target, wanted: wanted) {
                throw MCPError("set slider value \(SliderValueLoop.format(wanted)) on [\(ref)] failed: \(refusal)")
            }
        }
        let guardNote = try await refGestureGuard(target, driver: sliderDriver, isAndroid: sliderDriver is AndroidDriver,
                                                  operation: "set slider value", args: args)
        let wantedText = SliderValueLoop.format(wanted)
        let alreadyThere = SliderTarget.currentValue(target).map { SliderValueMatch.matches(current: $0, wanted: wanted) } == true
        let beforeAction = lastSnapshots[Self.sessionKey(args)]
        let outcome: SliderValueOutcome
        var tappedAlong: (identifier: String?, area: FTRect)?
        do {
            outcome = try await sendingStep("set slider value \(wantedText) on \(sentTargetName(ref: element.ref, args: args))", args: args) {
                try await sliderDriver.setSliderValue(ref: target.web == true ? nil : nativeRef(target.ref, args: args), frame: target.frame,
                                                      area: element.frame,
                                                      identifier: target.identifier,
                                                      currentValue: SliderTarget.currentValue(target), value: wanted)
            }
        } catch DriverError.badResponse(let status, let body) where status == 422 {
            throw MCPError("set slider value \(wantedText) on [\(ref)] failed: \(body)")
        } catch where DriverError.isBridgeIncapable(error) {
            // DSL と同じ: どのブリッジも動かせなければ帯の上のタップで合わせる(SliderTapPosition)
            do {
                outcome = try await sendingStep("set slider value \(wantedText) on \(sentTargetName(ref: element.ref, args: args))", args: args) {
                    try await SliderTapPosition.set(driver: sliderDriver, frame: target.frame, area: element.frame,
                                                    identifier: target.identifier ?? element.identifier,
                                                    current: SliderTarget.currentValue(target), wanted: wanted) { x, y in
                        try await sliderDriver.tap(x: x, y: y)
                    }
                }
                tappedAlong = (target.identifier ?? element.identifier, element.frame)
            } catch let failure as SliderValueLoop.Failure {
                throw MCPError("set slider value \(wantedText) on [\(ref)] failed: \(failure.description)"
                    + " (no bridge could adjust it through accessibility, so setting it by tapping along its track was tried)"
                    + (SliderTarget.isValueLessSemanticsNode(target)
                        ? ". XCUITest (which ft_* tools use on iOS) sees this slider only as an element with no value (a custom-drawn slider,"
                            + " as Flutter and Compose Multiplatform publish them); a run in inapp-boost mode (ft_start_run) reads the slider through"
                            + " the in-app bridge and can adjust it — a range slider then shows its two thumbs as separate sliders, to be named one at a time"
                        : ""))
            }
        }
        // 帯のタップの直後の値は一瞬のこともある(タップの間に中身がスクロールすると後で戻る)。DSL と同じ判定で、落ち着いた後の木でも保たれているか確かめる
        if let tappedAlong {
            let settled: SnapshotResponse
            do { settled = try await rereadAfterGrace(sliderDriver, args: args) } catch {
                // 値は動かした後 = 確かめの読みの失敗でその手を下書きから落とさない
                recordInteraction(action: "setSliderValue", resolvedRef: element.ref, args: args, text: wantedText, failure: ErrorText.user(error))
                throw error
            }
            if let failure = SliderTapPosition.heldFailure(reported: outcome, tappedFrame: target.frame, area: tappedAlong.area,
                                                           identifier: tappedAlong.identifier, wanted: wanted,
                                                           settled: settled.elements) {
                recordInteraction(action: "setSliderValue", resolvedRef: element.ref, args: args, text: wantedText, failure: failure)
                throw MCPError("set slider value \(wantedText) on [\(ref)] failed: \(failure)")
            }
        }
        recordInteraction(action: "setSliderValue", resolvedRef: element.ref, args: args, text: wantedText)
        return text("slider [\(target.ref)] now reads \"\(outcome.value)\"."
            + (alreadyThere ? " It already read that before this call, so the screen is not expected to change." : "") + guardNote + labelNote
            + reproductionNote(resolvedRef: element.ref, args: args)
            + changedHintOnce(args)
            + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false,
                                                                               unchangedIsExpected: alreadyThere,
                                                                               baseline: beforeAction)))
    }

    func ftDrag(_ args: [String: Any]) async throws -> [[String: Any]] {
        let dragDriver = try await driver(args)
        // **掴む側を ref で指せる**: 半開きのシートを広げる操作は
        // 「グラバーを上へ引く」だけなのに、座標しか受けないせいで
        // `#Card grabber` の frame を人が読んで手で計算する必要があった(実測)。
        // 終点は「そこまで運ぶ距離」なので dy/dx でも書ける
        var fromPoint: (x: Double, y: Double)?
        // **once() は実際に使う枝でだけ呼ぶ**: fromRef 側で上書きされる既定値として
        // 呼ぶと、座標形を一度も返していないのに「もう説明した」ことになってしまう
        var dragSelector = ""
        if let ref = try Self.intArgument(args, "fromRef") {
            // **撮り直した木の frame を使う**(verifiedElement)。覚えていた frame から
            // 座標を作ると、この修正が防ごうとしている「古い座標を撃つ」に自分で落ちる
            let (element, labelNote) = try await verifiedElement(ref, driver: dragDriver, args: args)
            var coverNote = ""
            let dragTree = lastSnapshots[Self.sessionKey(args)]
            switch Self.coveredRefTouch(element, in: dragTree, scale: dragDriver.pointScale, ref: ref, operation: "drag",
                                        paintOrderIsReal: refTreePaintOrderIsReal(dragTree, driver: dragDriver, args: args),
                                        inferring: containerInferenceEnabled(args)) {
            case .none:
                if let clipped = try await clippedRefTouchRefusal(element, in: dragTree, ref: ref, operation: "drag",
                                                                  driver: dragDriver, args: args, field: false) {
                    fromPoint = (clipped.x, clipped.y)
                    coverNote = clipped.note
                    break
                }
                if let dragTree, let point = await coverHitPointTouch(element, in: dragTree, driver: dragDriver, args: args) {
                    fromPoint = (point.x, point.y)
                    coverNote = point.note
                    break
                }
                if let message = await otherLayerRefTouchRefusal(element, in: dragTree, ref: ref,
                                                                 operation: "drag", driver: dragDriver, args: args) {
                    throw MCPError(message)
                }
                fromPoint = (element.frame.centerX, element.frame.centerY)
            case .refuse(let message): throw MCPError(message)
            case .part(let x, let y, let note):
                fromPoint = (x, y)
                coverNote = note
            }
            dragSelector = reproductionNote(resolvedRef: element.ref, args: args) + labelNote + coverNote
                + (try await refGestureGuard(element, driver: dragDriver, isAndroid: dragDriver is AndroidDriver,
                                                operation: "drag", args: args))
        } else if let x = try Self.doubleArgument(args, "fromX"), let y = try Self.doubleArgument(args, "fromY") {
            // 宛先の無い呼び出しは木を読む前に断る(引数の検査はデバイスに触らない)
            guard args["toX"] != nil || args["toY"] != nil || args["dx"] != nil || args["dy"] != nil else {
                throw MCPError("the drag does not move: pass toX/toY, or dx/dy")
            }
            if let offscreen = Self.offscreenCoordinateError(
                x: x, y: y, screen: await coordinateScreen(dragDriver, args: args),
                bridge: bridges[Self.sessionKey(args)]) { throw offscreen }
            fromPoint = (x, y)
            dragSelector = (await keyboardCoordinateWarning(dragDriver, x: x, y: y, args: args))
                + (await coordinateFrontAppWarning(dragDriver, args: args))
                + once("dragCoordinateNote",
                       full: Self.dragCoordinateNote,
                       short: Self.dragCoordinateNoteShort)
        }
        guard let from = fromPoint else {
            throw MCPError("fromRef or fromX/fromY is required")
        }
        // 終点は絶対座標か相対移動のどちらか(相対は「グラバーを 400 上へ」を素直に書ける)
        let toX = try Self.doubleArgument(args, "toX") ?? (from.x + (try Self.doubleArgument(args, "dx") ?? 0))
        let toY = try Self.doubleArgument(args, "toY") ?? (from.y + (try Self.doubleArgument(args, "dy") ?? 0))
        guard !CoordinateGuards.dragDoesNotMove(fromX: from.x, fromY: from.y, toX: toX, toY: toY) else {
            throw MCPError("the drag does not move: pass toX/toY, or dx/dy")
        }
        // **終点も門に通す**(ライブ操作の drag は始点・終点の両方を見る = 片方だけだと同じ座標が
        // 一方でだけ断られる)。fromRef で始めても終点は座標
        if let offscreen = Self.offscreenCoordinateError(
            x: toX, y: toY, screen: await coordinateScreen(dragDriver, args: args),
            bridge: bridges[Self.sessionKey(args)]) { throw offscreen }
        let fromX = from.x
        let fromY = from.y
        let durationSeconds = try Self.doubleArgument(args, "durationSeconds") ?? FlowStep.defaultSwipeDurationSeconds
        // Android のジェスチャナビ: 始点が戻る(左右)・ホーム/アプリ切替(下端)の帯の中だと OS に取られて前の画面へ戻る/
        // アプリが離脱する。DSL の swipePointToPoint(executeDirectPointToPoint)と同じく始点を帯の外へ寄せて言う
        // (終点は寄せない = 認識は押下位置で決まる)。下書きの行は元の座標のまま残す(再生側が同じ寄せをする)
        var sendFromX = fromX
        var sendFromY = fromY
        var bandNote = ""
        if dragDriver is AndroidDriver, let band = await dragDriver.backGestureEdgeWidths(),
           band.bottom > 0 || band.left > 0 || band.right > 0,
           let screen = await coordinateScreen(dragDriver, args: args) {
            let bottom = ScrollGeometry.clearingBottomGestureBand(y: fromY, viewport: screen, bottom: band.bottom)
            let side = ScrollGeometry.clearingSideGestureBand(x: fromX, viewport: screen, left: band.left, right: band.right)
            sendFromY = bottom.y
            sendFromX = side.x
            if bottom.moved || side.moved {
                bandNote = " The start point was moved clear of the Android gesture band at the screen edge"
                    + " (a touch there is taken as back / home / app switch): sent from (\(sendFromX), \(sendFromY))."
            }
        }
        try await sendingStep("drag (\(fromX), \(fromY)) → (\(toX), \(toY))", args: args) {
            try await dragDriver.drag(fromX: sendFromX, fromY: sendFromY, toX: toX, toY: toY,
                                      pressSeconds: FlowStep.defaultDragPressSeconds, durationSeconds: durationSeconds)
        }
        // 下書きには DSL の `swipePointToPoint` として残す(座標タップと同じ扱い = 実行できる行 +
        // セレクタへ置き換えるべきことを行末コメントに)。fromRef で始めても終点は座標なので同じ形
        lastTapTargets[Self.sessionKey(args)] = nil
        var dragStep = FlowStep(action: "swipePointToPoint",
                                duration: durationSeconds == FlowStep.defaultSwipeDurationSeconds
                                    ? nil : durationSeconds,
                                maxGestureSeconds: try Self.doubleArgument(args, "maxGestureSeconds"),
                                x: fromX, y: fromY, toX: toX, toY: toY)
        dragStep.note = DraftNotes.coordinates
        recordAction(InteractionLog.Entry(step: dragStep, unresolved: nil,
                                          summary: "drag (\(fromX), \(fromY)) → (\(toX), \(toY))"),
                     args: args)
        // **無検証であることを言う**(swipe / pinch は言っているのに drag / press だけ
        // 「done」で言い切っていた。同じ無検証なのに信頼度が違って見える)
        return text("drag (\(fromX), \(fromY)) → (\(toX), \(toY)) sent.\(bandNote)\(dragSelector)"
            + (args["snapshotAfter"] as? Bool == true
               ? " Nothing about the result is checked — read the tree below to confirm"
                 + " it moved what you meant."
               : " Nothing about the result is checked — if it should have moved something,"
                 + " confirm with ft_snapshot/ft_screenshot")
            + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false)))
    }

    func ftPinch(_ args: [String: Any]) async throws -> [[String: Any]] {
        let scale = try Self.doubleArgument(args, "scale") ?? FlowStep.defaultPinchOutScale
        guard scale > 0, scale != 1, scale.isFinite else {
            throw MCPError("scale must be positive and not 1 (>1 zooms in, <1 zooms out)")
        }
        // ref 指定時は frame と identifier の**両方**を渡す(対象の伝え方が経路で違う。
        // Android/in-app は frame の中心・XCUITest は identifier。FTCore/BridgeOperations の PinchRequest)
        let pinchDriver = try await driver(args)
        var frame: FTRect?
        var identifier: String?
        var whole = false
        var pinchSelector = ""
        var pinchResolvedRef: Int?
        var pinchCoordinate: (x: Double, y: Double)?
        if let ref = try Self.intArgument(args, "ref") {
            let (element, labelNote) = try await verifiedElement(ref, driver: pinchDriver, args: args)
            frame = element.frame
            identifier = element.identifier
            pinchResolvedRef = element.ref
            pinchSelector = reproductionNote(resolvedRef: element.ref, args: args) + labelNote
                + (args["radius"] != nil ? " (radius was ignored: ref pinches the element's own frame — use x and y with radius"
                    + " to pinch a region)" : "")
                + (try await refGestureGuard(element, driver: pinchDriver, isAndroid: pinchDriver is AndroidDriver,
                                                operation: "pinch", args: args))
                + (pinchDriver is AndroidDriver && PinchGesture.mayRegisterAsTapOnAndroid(element)
                    ? " (" + PinchGesture.androidTapRiskNote(element) + " — verify with ft_snapshot)" : "")
        } else if let x = try Self.doubleArgument(args, "x"), let y = try Self.doubleArgument(args, "y") {
            // **地図・キャンバスには ref が無い**(実測): Apple マップの場所カードを
            // 半分出したまま ref 無しで撃つと、指が画面全体に開くのでシートが掴まれ、
            // **地図は 1px も動かずシートが全画面に展開した**。逃げ道が無かったので、
            // ft_tap / ft_long_press / ft_drag と同じく座標を受ける
            // 画面外の中心は撃たない(ft_tap / ft_drag 等と同じ門。snapshot 前でも画面を読んで判定する)
            let pinchScreen = await coordinateScreen(pinchDriver, args: args)
            if let offscreen = Self.offscreenCoordinateError(
                x: x, y: y, screen: pinchScreen, bridge: bridges[Self.sessionKey(args)]) { throw offscreen }
            pinchCoordinate = (x, y)
            pinchSelector += (await keyboardCoordinateWarning(pinchDriver, x: x, y: y, args: args))
                + (await coordinateFrontAppWarning(pinchDriver, args: args))
            var pinchRadius = try Self.doubleArgument(args, "radius")
            // Android は最小スケール距離(27 mm)に届く半径まで既定を広げる(pinchRadiusHonouringMinimumSpan の doc)
            if pinchRadius == nil, let android = pinchDriver as? AndroidDriver,
               let minimumSpan = android.minimumScalingSpanPx() {
                let defaultRadius = pinchScreen.map { min($0.width, $0.height) * Self.pinchRadiusScreenRatio }
                    ?? Self.pinchRadiusFallback
                let widened = Self.pinchRadiusHonouringMinimumSpan(defaultRadius: defaultRadius,
                                                                  minimumSpan: minimumSpan)
                if widened > defaultRadius {
                    pinchRadius = widened
                }
            }
            // **どの経路も領域を受け取れる**(XCUITest は非公開 API の座標ピンチ
            // `CoordinatePinch` で撃つ)。**使えない Xcode だけ**要素ピンチへ縮退し、
            // そのことはブリッジが注記で返す —— ここで先回りして「無視した」と言わない
            let area = Self.pinchArea(x: x, y: y, radius: pinchRadius, screen: pinchScreen)
            frame = area
            // 広げた半径は画面の余白で詰め直されうる = 実際に撃つ半径で言う(広げたと言って縮めていた)
            if args["radius"] == nil, let android = pinchDriver as? AndroidDriver,
               let minimumSpan = android.minimumScalingSpanPx(), let widened = pinchRadius {
                pinchSelector += Self.androidPinchSpanNote(area: area, widened: widened, minimumSpan: minimumSpan) ?? ""
            }
        } else if !(pinchDriver is AndroidDriver),
                  let snapshot = lastSnapshots[Self.sessionKey(args)] {
            // **直近の木から、両方の指が同じものに載る位置を選ぶ**(画面全体だと指が端に着き、
            // 手前のシートに1本を取られてパンになる。実測と理由は PinchRegion)。
            // **絞れなくても画面矩形は渡す** —— 領域があれば座標で撃てる = DSL / ライブと同じ扱い
            // **キーボードが出ているときはその上だけ**(`PinchRegion.area(in:)`。キーの上の指は delete になって入力が消える)
            let picked = PinchRegion.area(in: snapshot)
            frame = picked.region
            if picked.narrowed {
                pinchSelector += " (no ref/x/y: pinched the middle of the screen,"
                    + " where both fingers stay on the same thing)"
            } else {
                whole = true
            }
            if picked.region != snapshot.screen {
                pinchSelector += " (the soft keyboard was up — the fingers stayed in the area above it)"
            }
        } else {
            whole = true
        }
        // 的の指定が無い(木から選んだ領域・画面全体)形も座標の経路と同じ前面の確認を通す(アラート・覆いの下を撃たない)
        if pinchResolvedRef == nil, pinchCoordinate == nil {
            pinchSelector += await coordinateFrontAppWarning(pinchDriver, args: args)
        }
        let pinchDuration = try Self.doubleArgument(args, "durationSeconds")
            ?? FlowStep.defaultPinchDurationSeconds
        do {
            try await sendingStep("pinch x\(scale)", args: args) {
                try await pinchDriver.pinch(frame: frame, identifier: identifier, scale: scale,
                                            durationSeconds: pinchDuration)
            }
        } catch let narrow as PinchGesture.FrameTooNarrow where pinchCoordinate != nil {
            // x/y の領域は radius と画面の縁までの距離の小さいほう(`pinchArea`)。どちらが理由かはここでは言えない
            throw MCPError((narrow.errorDescription ?? "")
                + " The region around x/y is limited by radius and by the distance to the screen edge: pass a larger"
                + " radius, or move x/y away from the edge.")
        }
        // 記録は DSL の語彙(pinchOut/pinchIn)で。既定の所要時間は落とす(DSL の pinchStep と同じ判定)
        recordInteraction(action: scale > 1 ? "pinchOut" : "pinchIn",
                          resolvedRef: pinchResolvedRef, args: args,
                          coordinate: pinchCoordinate,
                          duration: pinchDuration == FlowStep.defaultPinchDurationSeconds ? nil : pinchDuration,
                          maxGestureSeconds: try Self.doubleArgument(args, "maxGestureSeconds"), scale: scale)
        // ブリッジの注記(指定の要素が見つからず全体をピンチした等)
        let pinchBridgeNote = pinchDriver.lastActionNote.map { " Note: \($0)." } ?? ""
        return text("pinch x\(scale) done.\(pinchSelector)\(pinchBridgeNote)"
            // **「小さくなる」とだけ言わない**(実測): 指が対象の内側に収まる分だけ
            // 小さくなることもあれば、慣性で大きくもなる(scale 2.0 の要求で累積 3.9 倍)
            + " The actual zoom can differ from what you asked for in either direction"
            + " — verify with ft_snapshot/ft_screenshot."
            + (whole ? " The fingers spanned the whole screen, so anything on top of the area"
                + " you meant (a bottom sheet, a card) may have taken the gesture instead —"
                + " pass x/y to pinch a specific spot." : "")
            // ブリッジの助言(iosModeHint)は付けない —— ピンチは全フレームワークとも両ブリッジで
            // 届く(docs/commands.md の表。Flutter も ios-xcuitest で実測済み)
            + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false)))
    }

    /// 前面の覆いの比較に使える前の木。**控えを読んだ後にこのセッションが操作を撃っていたら使わない**(ref の ft_tap で閉じた
    /// ダイアログを、次の払いが閉じたと言ってしまう)。世代を作った時点の操作数と今の操作数が等しいときだけ(払いを数える前に呼ぶ)
    static func modalWatchBaseline(_ cached: SnapshotResponse?, sessionActionCount: Int, treeActionCount: Int?) -> SnapshotResponse? {
        guard let cached, let treeActionCount, treeActionCount == sessionActionCount else { return nil }
        return cached
    }

    /// 座標なしの ft_swipe の前面のダイアログ・シートが、スワイプの後(snapshotAfter の木)に消えていたときの注記(判定は `FrontModalWatch` = DSL と共有。
    /// 文言は MCP のもの)。前の木は直近の ft_snapshot の控えなので「控えの時点で」と言う。どちらかが無ければ言わない
    static func modalGoneAfterSwipeNote(before: SnapshotResponse?, after: SnapshotResponse?, isAndroid: Bool) -> String {
        guard let before, let after, let cover = FrontModalWatch.closed(before: before, after: after, isAndroid: isAndroid) else { return "" }
        return " Note: \(cover.describe) was in front in your last snapshot and is gone after this swipe (a swipe outside a dialog's content"
            + " or on a sheet's dimmed background can dismiss it, so the next action lands on what was behind it; this cannot be told apart"
            + " from it closing by itself). If you meant to scroll a list inside it, pass scrollFrame:."
    }

    /// キーボード表示中の座標なしスワイプの断り書き。**キーボードの上端が画面の上半分にある**(横向きの全画面 IME 等 = 上に残る帯が狭い)と、
    /// 「上の領域で払った」は言えない(払いがキー・抽出欄に乗って欄に文字が入った)。判定は `PinchRegion.usableScreen` と同じ向き(下半分に無ければ画面のまま)
    static func keyboardSwipeAreaNote(_ snapshot: SnapshotResponse?) -> String {
        guard let snapshot else { return " (the soft keyboard was up — swiped in the area above it)." }
        if let keyboard = KeyboardSwipeCoverage.coveringFrame(snapshot) {
            return " (" + KeyboardSwipeCoverage.note(keyboard) + ")."
        }
        return " (the soft keyboard was up — swiped in the area above it)."
    }

    func ftGesture(_ args: [String: Any]) async throws -> [[String: Any]] {
        // JSON の形だけの検査はドライバ取得より前に(ft_long_press と同じ理由 —
        // コールドスタートは分単位かかりうるので、引数だけで弾けるものは先に弾く)。
        // 秒数の妥当性・点の積み上げは resolve(下)へ委ねる(重複させない)
        let gestureFingers = try Self.gestureFingersArgument(args)
        let gestureDriver = try await driver(args)
        // 画面内かどうかの判定に screen が要る。既に撮った木があれば読みを増やさない
        // (coordinateScreen の doc)
        guard let gestureScreen = await coordinateScreen(gestureDriver, args: args) else {
            throw MCPError("could not read the screen size to check the gesture stays on it —"
                + " take a ft_snapshot first")
        }
        let gestureCap = try Self.doubleArgument(args, "maxGestureSeconds")
            ?? BridgeAPI.defaultMaxGestureSeconds
        // parse → resolve は一度だけ。unit rect(幅1・高さ1)を target にすると
        // TouchGesture.resolve の比率写像が恒等写像になり、絶対座標をそのまま検査に通せる
        let validatedGesture: GestureRequest
        switch TouchGesture.resolve(gestureFingers, in: FTRect(x: 0, y: 0, width: 1, height: 1),
                                    screen: gestureScreen, maxGestureSeconds: gestureCap) {
        case .failure(let rejection): throw MCPError(rejection.message)
        case .success(let ok): validatedGesture = ok
        }
        // 指の始点がキーボードの上なら言う(ft_tap / ft_drag の座標形と同じ警告。1指につき1回まで)
        let gestureKeyboardTree = await coordinateKeyboardTree(gestureDriver, args: args)
        let gestureKeyboardWarning = validatedGesture.fingers.compactMap(\.points.first)
            .map { Self.keyboardCoordinateWarning(x: $0.x, y: $0.y, tree: gestureKeyboardTree) }.first { !$0.isEmpty } ?? ""
        let gestureFrontWarning = gestureKeyboardWarning
            + (await coordinateFrontAppWarning(gestureDriver, args: args))
        try await sendingStep("gesture (\(validatedGesture.fingers.count) finger(s))", args: args) {
            try await gestureDriver.gesture(validatedGesture)
        }
        // 画面の端から始めた指は OS のジェスチャ(戻る・ホーム・シェード)として取られ、アプリを離れることがある
        // (DSL の swipePointToPoint は始点を帯の外へ寄せる)。撃った後に前面が替わっていたら事実として言う
        let gestureLeftAppNote = await leftAppAfterGestureNote(
            gestureDriver, args: args, alreadyWarned: !gestureFrontWarning.isEmpty)
        // **座標(絶対)→ 比率へ割り戻して記録する**(DSL の gesture は FTFinger の比率で書く。
        // FlowStep.gesture がその置き場)。対象は常に画面全体(ft_gesture にセレクタは無い)ので
        // locator は付けない
        var gestureDraftStep = FlowStep(action: "gesture")
        gestureDraftStep.gesture = Self.gestureFingersRatio(gestureFingers, screen: gestureScreen)
        gestureDraftStep.maxGestureSeconds = try Self.doubleArgument(args, "maxGestureSeconds")
        recordAction(InteractionLog.Entry(
            step: gestureDraftStep, unresolved: nil,
            summary: "gesture (\(validatedGesture.fingers.count) finger(s))"), args: args)
        let fingerWord = validatedGesture.fingers.count == 1 ? "finger" : "fingers"
        return text("gesture sent (\(validatedGesture.fingers.count) \(fingerWord),"
            + " \(FTSeconds.format((validatedGesture.totalSeconds * 100).rounded() / 100))s)."
            + " Nothing about the result is checked — if it should have moved something,"
            + " confirm with ft_snapshot/ft_screenshot." + gestureFrontWarning + gestureLeftAppNote
            + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false)))
    }

    func ftLongPress(_ args: [String: Any]) async throws -> [[String: Any]] {
        // 引数名は DSL の tap(holdSeconds:) と同語彙。旧名 duration は入口で断る(`MCPServer.renamedArguments`)
        let pressDriver = try await driver(args)
        let pressDuration = try Self.doubleArgument(args, "holdSeconds") ?? Self.defaultLongPressHoldSeconds
        let pressCap = try Self.doubleArgument(args, "maxGestureSeconds")
        if let ref = try Self.intArgument(args, "ref") {
            let pressTarget = try await verifiedRef(ref, driver: pressDriver, args: args, operation: "long press")
            // pressTarget.ref はセッション ref。ブリッジへ渡す直前にだけ native へ戻す。帯の中なら ft_tap と同じく座標で
            var bandPoint: (x: Double, y: Double, note: String)?
            var pressWholeBandNote = ""
            var coverPart: (x: Double, y: Double, note: String)?
            // ft_tap と同じ: 行の幅いっぱいのスイッチは中のスイッチを押す(`NestedSwitch`)
            let inner = lastSnapshots[Self.sessionKey(args)].flatMap { tree in
                tree.elements.first(where: { $0.ref == pressTarget.ref }).flatMap {
                    NestedSwitch.inner(of: $0, in: tree.elements, isAndroid: Self.platformName(args) == "android")
                }
            }
            let touchRef = inner?.ref ?? pressTarget.ref
            if let tree = lastSnapshots[Self.sessionKey(args)],
               let element = tree.elements.first(where: { $0.ref == touchRef }) {
                switch Self.coveredRefTouch(element, in: tree, scale: pressDriver.pointScale, ref: ref, operation: "long press",
                                            paintOrderIsReal: refTreePaintOrderIsReal(tree, driver: pressDriver, args: args),
                                        inferring: containerInferenceEnabled(args)) {
                case .none:
                    if let clipped = try await clippedRefTouchRefusal(element, in: tree, ref: ref, operation: "long press",
                                                                      driver: pressDriver, args: args, field: false) {
                        coverPart = clipped
                        break
                    }
                    if let point = await coverHitPointTouch(element, in: tree, driver: pressDriver, args: args) {
                        coverPart = point
                        break
                    }
                    if let message = await otherLayerRefTouchRefusal(element, in: tree, ref: ref, operation: "long press",
                                                                     driver: pressDriver, args: args) { throw MCPError(message) }
                    bandPoint = await bottomBandPoint(frame: element.frame, driver: pressDriver, args: args)
                    if bandPoint == nil { pressWholeBandNote = await bottomBandWholeNote(frame: element.frame, driver: pressDriver, args: args) }
                case .refuse(let message): throw MCPError(message)
                case .part(let x, let y, let note): coverPart = (x, y, note)
                }
            }
            try await sendingStep("long press \(sentTargetName(ref: pressTarget.ref, args: args))", args: args) {
                if let coverPart {
                    try await pressDriver.press(x: coverPart.x, y: coverPart.y, duration: pressDuration)
                } else if let bandPoint {
                    try await pressDriver.press(x: bandPoint.x, y: bandPoint.y, duration: pressDuration)
                } else {
                    try await pressDriver.press(ref: nativeRef(touchRef, args: args),
                                                duration: pressDuration)
                }
            }
            // ブリッジの注記は撃った直後に読む(下の前面の確かめより前)
            let pressBridgeNote = Self.driverFallbackNote(pressDriver)
            recordInteraction(action: "press", resolvedRef: pressTarget.ref, args: args,
                              duration: pressDuration,
                              maxGestureSeconds: pressCap)
            // 長押しも ft_gesture と同じく、操作の後に前面を確かめる(画面の端での長押しがシェード・ホームに取られうる)
            let pressLeftAppNote = await leftAppAfterGestureNote(pressDriver, args: args, alreadyWarned: false)
            return text("press [\(ref)] done.\(pressTarget.note)"
                + (inner == nil ? "" : " (touched the switch control inside [\(ref)])") + pressBridgeNote
                + (bandPoint?.note ?? "") + pressWholeBandNote + (coverPart?.note ?? "")
                + (coverPart != nil ? suppressedTopBandWarning(ref: pressTarget.ref, args: args) : "")
                + pressLeftAppNote
                + reproductionNote(resolvedRef: pressTarget.ref, args: args, innerTextOK: true)
                + changedHintOnce(args)
                + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false)))
        }
        // **座標形は ft_tap と揃える**: ドライバは press(x:y:duration:) を要件として持つのに
        // MCP からは ref でしか呼べなかった。地図・キャンバスのように a11y 要素が無い点を
        // 長押しする操作(ピンを落とす・住所を出す)が一切書けない状態だった
        if let x = try Self.doubleArgument(args, "x"), let y = try Self.doubleArgument(args, "y") {
            if let offscreen = Self.offscreenCoordinateError(
                x: x, y: y, screen: await coordinateScreen(pressDriver, args: args),
                bridge: bridges[Self.sessionKey(args)]) { throw offscreen }
            let keyboardWarning = await keyboardCoordinateWarning(pressDriver, x: x, y: y, args: args)
            let frontWarning = await coordinateFrontAppWarning(pressDriver, args: args)
            try await sendingStep("long press (\(x), \(y))", args: args) { try await pressDriver.press(x: x, y: y, duration: pressDuration) }
            let pressBridgeNote = Self.driverFallbackNote(pressDriver)  // 撃った直後に読む
            recordInteraction(action: "press", resolvedRef: nil, args: args, coordinate: (x, y),
                              duration: pressDuration,
                              maxGestureSeconds: pressCap)
            let pressLeftAppNote = await leftAppAfterGestureNote(
                pressDriver, args: args, alreadyWarned: !frontWarning.isEmpty)
            return text("press (\(x), \(y)) done." + pressBridgeNote + keyboardWarning
                + frontWarning + pressLeftAppNote
                + once("coordinateHoldReproductionNote",
                full: Self.coordinateHoldReproductionNote(
                    holdSeconds: pressDuration, maxGestureSeconds: pressCap),
                short: Self.coordinateHoldReproductionNoteShort(
                    holdSeconds: pressDuration, maxGestureSeconds: pressCap))
                + changedHintOnce(args)
                + waitForWithoutSnapshotAfterNote(args) + (await snapshotAfterBody(args, outsideTheAppTree: false)))
        }
        throw MCPError("selector, ref or x/y is required")
    }

    /// **ref で始点を指すジェスチャ(ft_double_tap / ft_drag の fromRef / ft_pinch の ref)は ft_tap と同じ被覆にする**
    /// (ft_tap は verifiedRef 経由で遮蔽・残像・中身外し・キーボード被覆も見ている)。ツールごとに見る範囲が違うと、
    /// 同じ要素に対して言うことが変わる。キーボード被覆だけは断り(keyboardRefusal の doc)、残りは警告して撃つ。
    /// 木は verifiedElement が撮り直したもの(lastSnapshots に反映済み)
    /// `operation` = 警告の文言の操作名("double tap" / "drag" / "pinch")
    func refGestureGuard(_ element: ElementInfo, driver: AppDriver, isAndroid: Bool, operation: String,
                         args: [String: Any]) async throws -> String {
        let snapshot = lastSnapshots[Self.sessionKey(args)]
        let keyboard = KeyboardOcclusion.resolve(
            reported: snapshot?.keyboardFrame, in: snapshot?.elements ?? [], screen: snapshot?.screen)
        if let refusal = Self.keyboardRefusal(element, keyboardOcclusion: keyboard,
                                                  tree: snapshot?.elements ?? [], isAndroid: isAndroid) {
            throw MCPError(refusal.message)
        }
        if let snapshot, let refusal = Self.keyboardCoverRefusal(element, in: snapshot, keyboardOcclusion: keyboard,
                                                                 label: "[\(element.ref)]") {
            throw MCPError(refusal)
        }
        if let snapshot, let refusal = Self.aboveScreenRefusal(element, screen: snapshot.screen, label: "[\(element.ref)]") {
            throw MCPError(refusal)
        }
        // 塗り順(DR-235)は木を撮った直後に聞く: ダンプは聞いた瞬間のもので、間の探針の往復の分だけ画面が先へ進みうる
        // (中心の照合は同じ木の ref かしか言えない)
        let naming = await refOccluderNaming(snapshot, driver: driver, args: args, askingFor: element).withOS(isAndroid: isAndroid)
        // 覆う面・木と画面の食い違い(ft_tap の verifiedRef と同じ探針・同じメモ。SpringBoard へ attach 中は言わない)
        var screenProbe = ""
        if let snapshot, !pointsAtSpringBoard(snapshot, args: args) {
            screenProbe = await memoizedScreenProbe(element, fresh: snapshot, driver: driver, hitTests: HitTestMemo(driver: driver),
                                                    args: args, operation: operation)
        }
        return refFrontAppNote(snapshot, args: args) + RefGuard.preTapWarnings(
            element, keyboardOcclusion: keyboard,
            suppressKeyboardWarning: Self.typesWithoutTouching(element, in: snapshot?.elements ?? []),
            clearsTopBand: Self.operationClearsTopBand(operation),
            overlayWindows: OverlayWindowOcclusion.forNote(snapshot),
            safeAreaTop: snapshot?.safeAreaTop ?? .unknown,
            screen: snapshot?.screen ?? FTRect(x: 0, y: 0, width: 0, height: 0))
            + RefGuard.overlapWarning(found: element, in: snapshot?.elements ?? [],
                                      screen: snapshot?.screen ?? FTRect(x: 0, y: 0, width: 0, height: 0),
                                      naming: naming, operation: operation)
            + (TapTargetGeometry.pinnedBandNote(for: element, in: snapshot?.elements ?? [], operation: "touch") ?? "")
            // 容器の縁にまたがる行は、ft_tap / ft_long_press と同じく ref を引く全ての操作で言う(判定は `straddleWarning` の1箇所)
            + Self.straddleWarning(element, in: snapshot?.elements ?? [], operation: operation)
            + screenProbe
    }
}
