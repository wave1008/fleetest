// StepExecutor+KeyboardCover.swift
// キーボードの出現・消滅待ち(type / 欄の tap / hideKeyboard の後)と、縁の帯・キーボードに潜った対象を容器を送って外す
// liftCoveredTarget、キーボードの失敗文の節。本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {
    /// 起動し直し・アプリを離れる操作でキーボードは消える: 前の type / 欄 tap の「出るのを待つ」印を持ち越すと、次の操作が上限まで
    /// 待って事実と違う keyboard-not-shown-after-type を立てる(`noteAppLaunched` と、FTRuntime の home / appSwitcher / tapAppIcon /
    /// openURL / terminateApp / removeApp が呼ぶ。消費は `consumePendingTypeKeyboardCheck`)。
    /// **呼ばない**: back()(自分で消費する = `awaitKeyboardBeforeBack`)・setAppearance(キーボードは出たまま = 印は有効)。rotateTo は Android で回した後の木がキーボード無しなら
    /// `dropKeyboardMarksIfRotationRemovedKeyboard` が捨てる(iOS はキーボードが残る = 印は有効)
    public func clearTypeKeyboardMarks() {
        pendingTypeKeyboard = nil
    }

    /// Android で入力欄を叩く tap の後、次のロケータ操作の解決の前にキーボードが木に出るのを待たせる(`pendingTypeKeyboard` の
    /// 出現待ちをそのまま使う)。叩いた直後の木は上がる途中のキーボードを持たず、CMP の横向きでは欄が押し出されて木から消える
    /// 直前の位置で解決され、続く type がタップ点に欄を見つけず 500 で落ちる(Emulator の横向き CMP で 1/2)。
    /// 既にキーボードが出ている・この端末で出なかったと観測済み(`keyboardKnownAbsent`)なら立てない(毎回の上限待ちを避ける)
    func armKeyboardAppearanceWaitAfterFieldTap(_ element: ElementInfo, in snapshot: SnapshotResponse) {
        guard isAndroid, !keyboardKnownAbsent, TypeReadback.isTextInput(element),
              !KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) else { return }
        pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: snapshot.keyboardFrame, endedWithNewline: false, followsFieldTap: true)
    }

    /// `pendingTypeKeyboard` を消化する: 直前の type の前後でキーボードが動いた(出た・出る途中・出し直しで隠れた)なら、
    /// 出きるまで待って整定を見る。ロケータ操作の解決と、ロケータを持たない `back()`(`awaitKeyboardBeforeBack`)・`hideKeyboard` が呼ぶ
    /// —— back() が待たずに撃つと、上がってくる途中のキーボードの前に戻るが届き、横取りの確認ダイアログが出ない
    /// (E2EY-iOS の XCUITest の戻るの横取り S0040)
    func consumePendingTypeKeyboardCheck(_ snapshot: SnapshotResponse,
                                         phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        guard let mark = pendingTypeKeyboard else { return snapshot }
        let clock = ContinuousClock()
        var snapshot = snapshot
        pendingTypeKeyboard = nil
        keyboardWaitExhausted = false
        // 出し直しの途中で隠れているなら、戻るまで待ってから整定を見る(keyboardHiddenAfterType の doc)。
        // 上限は焦点待ちの共有値(戻らなければ正当に閉じたと見てそのまま進む)
        // 戻りを待った回は、戻った位置が打つ前と同じでも中身はこれから動くので必ず整定を見る
        let waitedForKeyboard = KeyboardWait.keyboardHiddenAfterType(
            before: mark.keyboardBefore, after: snapshot.keyboardFrame,
            screen: snapshot.screen, typedNewline: mark.endedWithNewline)
        if waitedForKeyboard {
            let deadline = clock.now + .milliseconds(Int(FocusWait.waitSeconds * 1000))
            while clock.now < deadline,
                  !KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) {
                let waitStart = clock.now
                try await Task.sleep(for: .milliseconds(Int(FocusWait.pollSeconds * 1000)))
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                let start = clock.now
                snapshot = try await freshSnapshot(.afterOwnMove)
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            }
        }
        // type はキーボードの表示を待たずに返る(Android・iOS は画面の外の申告のとき): 出るまで撮り直す(KeyboardWait の doc)。
        // 出れば下の KeyboardWait.keyboardShifted(nil → 矩形)が true になり整定へつながる
        keyboardKnownAbsent = KeyboardWait.knownAbsent(
            current: keyboardKnownAbsent, before: mark.keyboardBefore, after: snapshot.keyboardFrame,
            screen: snapshot.screen, waitExhausted: false)
        if KeyboardWait.shouldAwaitAppearance(
            isAndroid: isAndroid, before: mark.keyboardBefore, after: snapshot.keyboardFrame,
            screen: snapshot.screen, typedNewline: mark.endedWithNewline,
            keyboardKnownAbsent: keyboardKnownAbsent) {
            let deadline = clock.now + .milliseconds(Int(KeyboardWait.appearSeconds * 1000))
            while clock.now < deadline,
                  !KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) {
                let waitStart = clock.now
                try await Task.sleep(for: .milliseconds(Int(KeyboardWait.pollSeconds * 1000)))
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                let start = clock.now
                snapshot = try await freshSnapshot(.afterOwnMove)
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            }
            if !KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) {
                noteCodesThisStep.insert(mark.followsFieldTap ? .keyboardNotShownAfterTap : .keyboardNotShownAfterType)
                keyboardWaitExhausted = true
            }
            keyboardKnownAbsent = KeyboardWait.knownAbsent(
                current: keyboardKnownAbsent, before: mark.keyboardBefore, after: snapshot.keyboardFrame,
                screen: snapshot.screen, waitExhausted: true)
        }
        if waitedForKeyboard
            || KeyboardWait.keyboardShifted(before: mark.keyboardBefore, after: snapshot.keyboardFrame) {
            // **settledSignature が自分で phase へ計上する**ので、ここでは足さない
            // (足すと待ち時間を snapshotMs へ二重計上する)
            let settled = try await settledSignature(phase: &phase)
            snapshot = settled.snapshot
            // **待っている間に実際に木が変わった回だけ**数える(settledAfterKeyboard の doc)
            if settled.changed { noteCodesThisStep.insert(.settledAfterKeyboard) }
        }
        return snapshot
    }

    /// `pendingHideKeyboardWait` を消化する: 木がまだキーボードを申告していれば消えるまで待ち、消えたら整定を見る
    /// (下端の要素が戻り、中身が伸びる)。印が無ければ渡した木をそのまま返す。ロケータ操作の解決が呼ぶ
    func consumePendingHideKeyboardWait(_ snapshot: SnapshotResponse,
                                        phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        guard let cap = pendingHideKeyboardWait else { return snapshot }
        pendingHideKeyboardWait = nil
        guard KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) else { return snapshot }
        let clock = ContinuousClock()
        var snapshot = snapshot
        let deadline = clock.now + .milliseconds(Int(cap * 1000))
        while clock.now < deadline, KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) {
            let waitStart = clock.now
            try await Task.sleep(for: .milliseconds(Int(KeyboardWait.goneRereadSeconds * 1000)))
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            let start = clock.now
            snapshot = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        }
        // **settledSignature が自分で phase へ計上する**(ここでは足さない)
        return try await settledSignature(phase: &phase).snapshot
    }

    /// **ロケータを持たない `back()` の前に、直前の type のキーボードが出きるのを待つ**(consumePendingTypeKeyboardCheck)。
    /// iOS の XCUITest の /type はキーボードが出る前に返り、待たずに撃った戻るは上がってくる途中のキーボードの前に届いて
    /// 横取りの確認ダイアログが出なかった(E2EY-iOS の XCUITest の戻るの横取り S0040)。印が無ければ何も読まない(費用ゼロ)
    public func awaitKeyboardBeforeBack() async throws {
        guard pendingTypeKeyboard != nil else { return }
        var phase = PhaseAccumulator()
        _ = try await consumePendingTypeKeyboardCheck(try await freshSnapshot(.afterOwnMove), phase: &phase)
    }

    /// **縁の帯に潜っている対象を、容器を送って外す**(tap と type が共有する)。
    /// 覆いは2種類: 木に載る操作可能な帯(タブバー・固定フッタ = `overlayCoveringForUncover`)と、
    /// 木に要素として渡せないソフトキーボード(`KeyboardOcclusion.frame`)。
    /// 何も送らなかったら nil(呼び手は警告付きで撃つ。**拒否はしない**)。
    ///
    /// **1回でも送ったら、撃つ前の木の ref は使えない**: 撮り直しでブリッジの ref の表が振り直される
    /// (in-app は最後の `/snapshot` の表しか持たない)。外れきらなくても `.stillCovered` で撮り直した木の要素を
    /// 返す —— 古い ref で撃つと表に無ければ 404、**有れば別の要素を黙って押す**(E2EY-iOS の OTP で 404 が
    /// 3/3 再現)。撮り直しは**撃つドライバ**の木で行う(`snapshotSource`。既定値を置かない = 呼び手の渡し忘れを
    /// コンパイルで止める。主ドライバで撮ると、フォールバックへ切り替えた回で in-app の ref を XCUITest へ撃つ)。
    ///
    /// **1回では足りないことがあるので、動いている限り最大 `maxLifts` 回送る**
    /// (実測: 191pt 要求して実際の移動は 144pt で、中心がまだ覆いの内側だった)。
    /// 動かなくなったら諦める = 端まで来ている画面で無限に粘らない。
    /// キーボードの覆いだけは、1本目で動いた量から見積もった本数まで増やす(`keyboardLiftLimit`。iPad は3本で出し切れない)
    /// verb は注記の文言(touching / typing / clearing)。判定は共通で、言い回しだけ呼び手が持つ
    /// **private ではない**: StepExecutor+Hold.swift の executeHoldStart からも呼ぶ
    func liftCoveredTarget(_ element: ElementInfo, in snapshot: SnapshotResponse,
                           step: FlowStep, verb: String, snapshotSource: CoverLiftSnapshotSource,
                           maxLifts: Int = 3,
                           phase: inout PhaseAccumulator) async throws -> CoverLift? {
        var current = element
        var currentSnapshot = snapshot
        // 焦点を立てるタップを撃つ操作か(verb は呼び手の言い回し: typing / clearing / touching)
        let takesFocus = verb == "typing" || verb == "clearing"
        var coverName: String?
        var retook = false
        let clock = ContinuousClock()
        var keyboardLiftLimit = maxLifts
        for lifts in 0..<max(maxLifts, TapTargetGeometry.keyboardLiftCeiling) {
            if lifts >= keyboardLiftLimit { break }
            // 対象を含む容器が無い(隠れるバー等)なら、画面の主たる縦の容器を送り先にする
            // (`uncoverOutsideScrollJump`。覆いが名前つきで容器の縁に接しているときだけ jump が出る)
            let ownContainer = ContainerGeometry.clippingContainer(
                of: current, in: currentSnapshot.elements, inferring: step.containerInference ?? true)
            let outsideContainer = ownContainer == nil
                ? TapTargetGeometry.primaryScrollContainer(in: currentSnapshot.elements,
                                                           screen: currentSnapshot.screen)?.frame
                : nil
            guard var container = ownContainer ?? outsideContainer else {
                return retook ? .stillCovered(element: current, snapshot: currentSnapshot) : nil
            }
            let keyboard = KeyboardOcclusion.resolve(reported: currentSnapshot.keyboardFrame,
                                                     in: currentSnapshot.elements, screen: currentSnapshot.screen)
            var jump: Double?
            var coverRect: FTRect?
            var coverIsKeyboard = false
            // 足跡用(判定には使わない): どの経路が覆いと見たか・覆いの要素
            var coverKind = "none"
            var coverElement: ElementInfo?
            // 申告が無い木では chrome から推定する(意味は変えない。理由は keyboardBandFromChrome)。
            // **申告が画面の外(隠れた)なら推定しない** —— 申告がある以上「無い」ではない
            let keyboardBand = keyboard.frame
                ?? (currentSnapshot.keyboardFrame == nil
                    ? TapTargetGeometry.keyboardBandFromChrome(in: currentSnapshot.elements,
                                                               screen: currentSnapshot.screen) : nil)
            if let keyboardFrame = keyboardBand,
               TapTargetGeometry.keyboardCoveredAdvisory(current, keyboardFrame: keyboardFrame) != nil {
                jump = TapTargetGeometry.uncoverKeyboardScrollJump(target: current, keyboard: keyboardFrame,
                                                                   container: container)
                coverName = coverName ?? "the keyboard"
                coverRect = keyboardFrame
                coverIsKeyboard = jump != nil
                coverKind = keyboard.frame != nil ? "keyboard" : "keyboard-chrome-inferred"
                coverElement = nil  // 前の段で見た覆いを持ち越さない(足跡が別の覆いを名指す)
            }
            // 木に載る覆い・貼り付く見出しを外す送りは手前の判定に頼るので、塗り順のある木だけ(キーボード・下端の見切れは申告と枠で決まる)
            let paintOrderKnown = paintOrderIsReal(currentSnapshot.elements)
            if jump == nil, paintOrderKnown,
               let over = TapTargetGeometry.overlayCoveringForUncover(
                   current, in: currentSnapshot.elements, screen: currentSnapshot.screen, paintOrderIsReal: paintOrderKnown) {
                jump = outsideContainer == nil
                    ? TapTargetGeometry.uncoverScrollJump(target: current, coveredBy: over,
                                                          container: container)
                    : TapTargetGeometry.uncoverOutsideScrollJump(target: current, coveredBy: over,
                                                                 container: container)
                coverName = coverName ?? TapTargetGeometry.describe(over)
                coverRect = over.frame
                coverKind = outsideContainer == nil ? "overlay" : "overlay-outside-container"
                coverElement = over
            }
            // 塗り順の無い Android の木でも、アプリの VM サービスが手前と答えた覆い(DR-235)は送って外す(DR-262)。
            // 外せなければ撃つ前の段(`coveredTouchPlan`)が同じ答えで断る。消去・打鍵は座標に触れないので送らない
            if jump == nil, !paintOrderKnown, !takesFocus, ownContainer != nil,
               let over = await semanticsConfirmedCover(current, in: currentSnapshot) {
                jump = TapTargetGeometry.uncoverScrollJump(target: current, coveredBy: over.frame, container: container)
                coverName = coverName ?? TapTargetGeometry.describe(over)
                coverRect = over.frame
                coverKind = "semantics-confirmed"
                coverElement = over
            }
            // **容器の縁に貼り付いた見出しの下に潜った対象**(木の並びでは見出しが奥 = 上の判定は拾えない。pinnedBandCovering の doc)。
            // 送れると申告された枠の中だけ(MCP の `pinnedBandInDeclaredScroller` と同じ門)。申告の無い推定の容器(ドロワーの DrawerLayout)では
            // ドロワーの見出しを帯と読み、動かない容器の上で遅いドラッグを撃った
            if jump == nil, paintOrderKnown, ownContainer != nil,
               TapTargetGeometry.isDeclaredScrollerFrame(container, in: currentSnapshot.elements),
               let band = TapTargetGeometry.pinnedBandCovering(current, in: currentSnapshot.elements,
                                                               container: container) {
                jump = TapTargetGeometry.uncoverScrollJump(target: current, coveredBy: band, container: container)
                coverName = coverName ?? TapTargetGeometry.describe(band)
                coverRect = band.frame
                coverKind = "pinned-band"
                coverElement = band
            }
            // 塗り順の無い iOS の木(xcuitest・SwiftUI・Flutter)でも、貼り付く見出しの帯の文字が対象の枠に描かれていると画素で読めた
            // (撃つ前の確かめ `coverDrawnOver` = DR-233 と同じ読み)ときは送って外す。手前は木から推測せず絵で決める。読めなければ従来どおり
            // (撃つ段の確かめが断るか押す)。実測: 見出しの裏から出した行の中心が帯に残り、断る(E2EX-iOS)・見出しを押す(E2EX-Flutter)
            if jump == nil, !paintOrderKnown, !isAndroid, ownContainer != nil,
               let band = TapTargetGeometry.pinnedBandCovering(current, in: currentSnapshot.elements, container: container),
               await pinnedBandIsDrawnOver(current, band: band, in: currentSnapshot, phase: &phase) {
                jump = TapTargetGeometry.uncoverScrollJump(target: current, coveredBy: band, container: container)
                coverName = coverName ?? TapTargetGeometry.describe(band)
                coverRect = band.frame
                coverKind = "pinned-band-drawn"
                coverElement = band
            }
            // **容器の下端で見切れた対象**(覆いは無いが、iOS は中心が描かれていない・Android は見えている部分の中心が容器の
            // 送られない余白に落ちうる。bottomEdgeClipLift の doc・DR-231 の追補)。指は見切れた行より上に当てる(行そのものを覆いとして避ける)
            if jump == nil,
               let clip = TapTargetGeometry.bottomEdgeClip(current, in: currentSnapshot.elements) {
                jump = clip.jump
                // **送る容器は見切れの原因の容器**(判定と送り先を同じ容器にする。最も近い送れる祖先だと、入れ子の横の棚を選んで
                // 覆いの矩形が容器の全部になり `no-drag-area` で諦めた)
                container = clip.container
                coverName = coverName ?? "the bottom edge of its scroll container"
                coverKind = "bottom-edge-clip"
                coverElement = nil  // 前の段で見た覆いを持ち越さない(足跡が別の覆いを名指す)
                coverRect = FTRect(x: container.x, y: current.frame.y, width: container.width,
                                   height: max(0, container.y + container.height - current.frame.y))
            }
            // **焦点を立てる操作(type / clearInput)の前に、欄の中心が容器の上端の外なら、容器を逆向きに送って中へ戻す**
            // (直前の送りで上へ押し出された欄。中心を叩くと容器の外に当たり焦点が前の欄に残る。
            // topEdgeCentreLift の doc)。キーボードの下から出す送りと同じ手順(slowDrag・撮り直し・収まったか)を通す
            if jump == nil, takesFocus, ownContainer != nil,
               let lift = TapTargetGeometry.topEdgeCentreLift(current, container: container) {
                jump = lift
                coverName = coverName ?? "the top edge of its scroll container"
                coverKind = "top-edge-centre"
                coverElement = nil  // 前の段で見た覆いを持ち越さない(足跡が別の覆いを名指す)
                coverRect = FTRect(x: container.x, y: container.y, width: container.width,
                                   height: max(0, current.frame.y + current.frame.height - container.y))
            }
            // 下端版。送れると申告された枠の中だけ(推定の容器は送っても動かないことがある)。焦点が既にその欄にあれば中心を叩かずに打つので送らない。
            // 容器がキーボードの下まで伸びていれば送らない: 指を当てる領域がキーボードを避けておらず、キーの上から始めうる
            if jump == nil, takesFocus, ownContainer != nil,
               keyboardBand.map({ container.y + container.height <= $0.y + 1 }) ?? true,
               TapTargetGeometry.isDeclaredScrollerFrame(container, in: currentSnapshot.elements),
               !fieldFocusedWithKeyboardShown(current, in: currentSnapshot),
               let lift = TapTargetGeometry.bottomEdgeCentreLift(current, container: container) {
                jump = lift
                coverName = coverName ?? "the bottom edge of its scroll container"
                coverKind = "bottom-edge-centre"
                coverElement = nil  // 前の段で見た覆いを持ち越さない(足跡が別の覆いを名指す)
                coverRect = FTRect(x: container.x, y: current.frame.y, width: container.width,
                                   height: max(0, container.y + container.height - current.frame.y))
            }
            // 増やした本数はキーボードの覆いにだけ使う
            if lifts >= maxLifts, !coverIsKeyboard { break }
            // **指を当てるのは覆いを避けた領域**(理由は uncoverDragArea)
            // 足跡は覆いと見たとき(coverRect が立ったとき)だけ残す = 覆われていない大多数のタップは何も足さない
            func coverFacts(_ outcome: String, extra: [String: String] = [:]) -> [String: String] {
                var facts: [String: String] = [
                    "outcome": outcome, "pass": String(lifts),
                    "coverKind": coverKind, "coverIsKeyboard": StepTraceFormat.bool(coverIsKeyboard),
                    "coverFrame": StepTraceFormat.frame(coverRect),
                    "target": TapTargetGeometry.describe(current), "targetFrame": StepTraceFormat.frame(current.frame),
                    "container": StepTraceFormat.frame(container),
                    "containerIsOwn": StepTraceFormat.bool(ownContainer != nil),
                    "jump": jump.map(StepTraceFormat.number) ?? "none",
                ]
                if let coverElement {
                    facts["cover"] = TapTargetGeometry.describe(coverElement)
                    facts["coverType"] = coverElement.type
                }
                return facts.merging(extra) { _, new in new }
            }
            guard let jump, let coverRect else {
                if coverRect != nil { trace(.keyboardCoverLift, facts: coverFacts("no-jump")) }
                return retook ? .stillCovered(element: current, snapshot: currentSnapshot) : nil
            }
            guard let dragArea = coverIsKeyboard
                    ? TapTargetGeometry.keyboardUncoverDragArea(container: container, keyboard: coverRect)
                    : TapTargetGeometry.uncoverDragArea(
                        container: container,
                        cover: coverElement.map {
                            TapTargetGeometry.coverFootprint(of: $0, in: currentSnapshot.elements, excluding: container,
                                                             screen: currentSnapshot.screen, paintOrderIsReal: paintOrderKnown)
                        } ?? coverRect) else {
                trace(.keyboardCoverLift, facts: coverFacts("no-drag-area"))
                return retook ? .stillCovered(element: current, snapshot: currentSnapshot) : nil
            }
            let sent = coverIsKeyboard
                ? TapTargetGeometry.liftJumpStartingOffInputs(jump, area: dragArea, elements: currentSnapshot.elements) : jump
            guard await slowDrag(jump: sent, container: dragArea, screen: currentSnapshot.screen,
                                 avoidingInputsIn: currentSnapshot.elements, phase: &phase) else {
                trace(.keyboardCoverLift, facts: coverFacts("slow-drag-refused",
                                                            extra: ["dragArea": StepTraceFormat.frame(dragArea)]))
                return retook ? .stillCovered(element: current, snapshot: currentSnapshot) : nil
            }
            recordContainerNudge(step: step, container: container, finger: jump > 0 ? .up : .down, jump: sent, treeBefore: currentSnapshot.elements)
            let start = clock.now
            let after: SnapshotResponse
            switch snapshotSource {
            case .primary: after = try await freshSnapshot(.afterOwnMove)
            case .driver(let other): after = try await other.snapshot(bypassingCache: true)
            }
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            retook = true
            guard let (moved, _) = SameTargetResolution.resolve(step: step, original: current,
                                                                originalElements: currentSnapshot.elements, in: after) else {
                trace(.keyboardCoverLift, facts: coverFacts("lost-after-lift",
                                                            extra: ["dragArea": StepTraceFormat.frame(dragArea)]))
                return .lost(snapshot: after)
            }
            let semanticsCoverRemains = coverKind == "semantics-confirmed"
                ? await semanticsConfirmedCover(moved, in: after) != nil : false
            let afterBand = KeyboardOcclusion.resolve(reported: after.keyboardFrame,
                                                      in: after.elements, screen: after.screen).frame
                ?? (after.keyboardFrame == nil
                    ? TapTargetGeometry.keyboardBandFromChrome(in: after.elements, screen: after.screen) : nil)
            let stillCovered = semanticsCoverRemains || (afterBand.flatMap {
                    TapTargetGeometry.keyboardCoveredAdvisory(moved, keyboardFrame: $0)
                } != nil)
                || (paintOrderIsReal(after.elements) && TapTargetGeometry.overlayCoveringForUncover(
                       moved, in: after.elements, screen: after.screen, paintOrderIsReal: true) != nil)
                || TapTargetGeometry.bottomEdgeClipLift(moved, in: after.elements) != nil
                || (takesFocus && ownContainer != nil && TapTargetGeometry.topEdgeCentreLift(moved, container: container) != nil)
                || (coverKind == "bottom-edge-centre" && TapTargetGeometry.bottomEdgeCentreLift(moved, container: container) != nil)
                || ((paintOrderIsReal(after.elements) || coverKind == "pinned-band-drawn")
                    && TapTargetGeometry.pinnedBandCovering(moved, in: after.elements, container: container) != nil)
            trace(.keyboardCoverLift, facts: coverFacts(stillCovered ? "retaken-still-covered" : "retaken-clear", extra: [
                "dragArea": StepTraceFormat.frame(dragArea), "movedFrame": StepTraceFormat.frame(moved.frame),
                "stillCovered": StepTraceFormat.bool(stillCovered), "retakenElements": String(after.elements.count),
            ]))
            if lifts == 0, coverIsKeyboard, let afterBand {
                keyboardLiftLimit = max(maxLifts, TapTargetGeometry.keyboardLiftLimit(
                    before: current.frame, after: moved.frame, keyboard: afterBand))
            }
            if !stillCovered {
                return .lifted(element: moved, snapshot: after,
                               note: "scrolled the container to bring the target out from under"
                                   + " \(coverName ?? "the cover") before \(verb) it")
            }
            // 動かなくなったら諦める(端まで来ている・容器がスクロールしない画面)。
            // **y だけで比べない**: 容器の縁で切られた対象は、動いても y が縁のまま高さだけ変わる
            // (実測 RN Android: 行の上端が容器の上端 403 に張り付いたまま 109 へ伸びた)
            guard moved.frame.y != current.frame.y
                || moved.frame.height != current.frame.height else {
                return .stillCovered(element: moved, snapshot: after)
            }
            current = moved
            currentSnapshot = after
        }
        return retook ? .stillCovered(element: current, snapshot: currentSnapshot) : nil
    }

    /// 貼り付く見出しの帯(`pinnedBandCovering` の結果。Flutter は文字の枠を推定した帯へ広げた写し)の文字が、対象の枠に描かれているか(画素)。
    /// 読みは撃つ前の確かめと同じ `coverDrawnOver`。帯の写しで木の要素を置き換えて渡す(文字の枠だけでは対象の中心を含まず候補にならない)
    func pinnedBandIsDrawnOver(_ target: ElementInfo, band: ElementInfo, in snapshot: SnapshotResponse,
                               phase: inout PhaseAccumulator) async -> Bool {
        guard let own = VerificationCover.drawnText(of: target) else { return false }
        let elements = snapshot.elements.map { $0.ref == band.ref ? band : $0 }
        guard let drawn = await coverDrawnOver(target, ownText: own, elements: elements, screen: snapshot.screen,
                                               keyboardShown: KeyboardWait.isShown(snapshot), phase: &phase) else { return false }
        return drawn.element.ref == band.ref
    }

    /// 呼び手が撃つ ref を、送った後の木から取り直すための結果(`liftCoveredTarget` の doc)
    enum CoverLift {
        case lifted(element: ElementInfo, snapshot: SnapshotResponse, note: String)
        /// 送ったが外れきらなかった。**要素と木は撮り直した後のもの**(撃つ前の ref は無効)
        case stillCovered(element: ElementInfo, snapshot: SnapshotResponse)
        /// 送った後の木で対象を引き当てられない(撃つ前の ref で撃ってはいけない)
        case lost(snapshot: SnapshotResponse)

        var element: ElementInfo? {
            switch self {
            case .lifted(let element, _, _), .stillCovered(let element, _): return element
            case .lost: return nil
            }
        }
        var snapshot: SnapshotResponse {
            switch self {
            case .lifted(_, let snapshot, _), .stillCovered(_, let snapshot), .lost(let snapshot): return snapshot
            }
        }
        var note: String? {
            if case .lifted(_, _, let note) = self { return note }
            return nil
        }
    }

    /// `liftCoveredTarget` が撮り直す木の取得元 = **撃つドライバ**(ref の名前空間を合わせる)
    enum CoverLiftSnapshotSource {
        /// 主ドライバ(`freshSnapshot` の迂回の規則を通す)
        case primary
        /// フォールバック・typeDriver で撃つとき
        case driver(AppDriver)
    }

    /// キーボードを閉じた後の木にも対象が無かったときの節
    static func keyboardClosedNotFoundClause(_ closedNote: String) -> String {
        " (the soft keyboard was up: \(closedNote); the target is not on the screen after it closed either"
            + " — the keyboard is closed now, so closing it is not the fix)"
    }

    /// キーボードを閉じられなかったときの節。**対処は条件付き**: Done のような閉じる部品が無い画面(WebView 等)では従えない
    /// `suggestScroll` = `scroll:` を書けるのに書いていない手で、木に送れる容器がある(一覧の先に居るだけの対象は送れば出る)
    static func keyboardNotClosedClause(_ tried: String, suggestScroll: Bool) -> String {
        " (the soft keyboard is up and the target is not in the tree; closing it without side effects failed:"
            + " \(tried). While the keyboard is up the screen may be shifted or shrunk to make room for it, so an element"
            + " can leave the tree whether it sat above or below the keyboard; waiting does not bring it back while the"
            + " keyboard stays up)"
            + (suggestScroll ? FailureTextLayout.remedyLine("If it is in a list on this screen, add scroll: to this step (for example scroll: .down)"
                + " so the list is scrolled until it appears") : "")
            + FailureTextLayout.remedyLine("If the screen has a control that closes it (a Done button, for example), use that first")
    }

    /// `closeKeyboardHoldingMovingList` の結果
    enum HeldListKeyboardClose {
        case notApplicable
        /// 閉じた。探索は閉じた後の木から本数を数え直す
        case startedOver(SnapshotResponse)
        /// 閉じた後にキーボードの上の要素が消えた = 探索を止める(`keyboardCloseStoppedSearch`)
        case stopped(ScrollSearchResult)
        /// 閉じられなかった(一覧の高さ・試したこと)= 失敗文が「maxSwipes を上げろ」の代わりに言う
        case notClosed(extent: Double, tried: String)
    }

    /// **キーボードが縦の一覧の下端を押さえて1本の送りを短くしたまま、本数を使い切る間際でもまだ動いていたら、副作用の無い手段で閉じる**
    /// (Flutter の iOS の横向きで一覧がキーボードの上の 22pt に縮み、払いは毎回 13pt しか送れず本数を使い切った)。
    /// 人はキーボードを閉じて一覧を広げてから探す。呼び手(探索の最後の読み)は「1度も動かなかった」ときの救済と同じ
    /// `keyboardRetryTried` で1つの探索に1回だけ呼び、閉じたら本数を数え直す(縮んだ一覧の払いは本数の目安にならない)。
    /// 失敗経路(本数を使い切る間際)でだけ撃つ。**名指しの無い探索だけ**(名指しの枠は最初の読みで決めた矩形のまま = 閉じた後に合わない)。
    /// 容器は探索が動きを観測した容器(`swept`)→ キーボードの上の scrollable の順で、画面全体へは落とさない(押さえられた一覧の根拠にならない)。
    /// **閉じて一覧が伸びる高さが、今見えている一覧の高さより大きいときだけ**(= 閉じれば1本の送りが2倍を超える見込み)。
    /// 縦向きでキーボードの上に十分な高さが残る一覧(チャット・検索結果)は、閉じても届く距離がそれほど伸びないので閉じない
    /// (本数切れは従来どおり maxSwipes の案内)
    func closeKeyboardHoldingMovingList(step: FlowStep, snapshot: SnapshotResponse, keyboard: FTRect?,
                                        swept: FTRect?, viaXCUITest: Bool, hintJumps: Int, swipes: Int,
                                        phase: inout PhaseAccumulator) async throws -> HeldListKeyboardClose {
        guard step.scrollFrame == nil, step.scrollFrameRect == nil, liftedModalFramesThisStep == nil,
              KeyboardWait.isShown(snapshot), let keyboard,
              let held = swept ?? KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: true)?.frame,
              KeyboardGeometry.keyboardBoundsContainerBottom(keyboard, container: held) else { return .notApplicable }
        let (visibleHeight, gained) = KeyboardGeometry.heldAreaGain(keyboard: keyboard, held: held, screen: snapshot.screen)  // 言うのは見えている高さ
        guard gained > visibleHeight else { return .notApplicable }
        switch try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) {
        case .notShown: return .notApplicable
        case .notClosed(let tried): return .notClosed(extent: visibleHeight, tried: tried)
        case .closed(let closedNote, let after, _):
            if let stopped = keyboardCloseStoppedSearch(step: step, closedNote: closedNote, before: snapshot, keyboard: keyboard,
                                                        after: after, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes) {
                return .stopped(stopped)
            }
            if pendingScrollFrameNote == nil {
                pendingScrollFrameNote = "the soft keyboard held the scroll area to a height of \(Int(saturating: visibleHeight.rounded())),"
                    + " so the search \(closedNote) and restarted the swipe count from where the list was"
            }
            scrollSearchTrace.append("keyboard held the scroll area \(StepTraceFormat.rect(held)): closed it and restarted the swipe count")
            return .startedOver(after)
        }
    }

    /// **探索の「キーボードを閉じるタップ」の後にキーボードの上の要素が消えていたら、画面が変わったので探索を止める結果**(無ければ nil)。
    /// 閉じるタップが入力つきダイアログの幕を叩いて閉じると、続けた探索は裏の対象を押して ✅ になった(iOS の Flutter 7/7)。
    /// 判定は tap / type の閉じる経路と同じ1か所(`allElementsGoneAfterKeyboardClose`)。名前では決めない。Android は窓の縮みで要素が動くので見ない。
    /// `modalStopped` にしない。呼び手(tap)は `searchStoppedWithoutLooking` で XCUITest の木の救済より前に断りを返す = 押さない(救済へ進むのは `modalStopped` の回だけ)。
    /// 文頭は呼び手で変わる(notExist は `refusalHeadline(for:)` = 「element not found」と言わない)
    func keyboardCloseStoppedSearch(step: FlowStep, closedNote: String, before: SnapshotResponse, keyboard: FTRect,
                                    after: SnapshotResponse, viaXCUITest: Bool, hintJumps: Int, swipes: Int) -> ScrollSearchResult? {
        guard !isAndroid else { return nil }
        let gone = Self.allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: before, after: after)
        guard !gone.isEmpty else { return nil }
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — nothing moved while the soft keyboard covered the scroll area,"
            + " so the search \(closedNote); \(gone.count) element(s) that were above the keyboard"
            + " (\(gone.prefix(3).joined(separator: ", "))) are gone after that, so the screen the step was written for may have"
            + " been closed or replaced and the target was not touched"
            + FailureTextLayout.remedyLine("Close the keyboard from the app first and check the screen")
        stopped.keyboardCloseChangedScreen = true
        return stopped
    }
}
