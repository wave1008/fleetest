// MCPServer+ScreenTools.swift
// 画面の観測と要素への入力系ツール(snapshot / tap / type / clear_input / screenshot / capture_element)。入口の振り分けは MCPServer+Dispatch.swift の dispatch

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {
    /// 中心が容器の外にある ref は見えている部分の座標で押す = ブリッジが送る直前に枠を取り直す守りが効かないので、枠が続けて同じに
    /// なるまで確かめ直してから押す(DSL の `StepExecutor.settledOutOfContainerTarget` と同じ。めくられる途中のカレンダーで隣の日を押した)。
    /// 居なくなれば `verifiedRef` が何も送らずに断る。iOS だけ
    func settledOutOfContainerRef(_ first: (ref: Int, note: String), driver: AppDriver, args: [String: Any]) async throws
        -> (ref: Int, note: String) {
        let key = Self.sessionKey(args)
        func partlyOutside(_ ref: Int) -> ElementInfo? {
            guard let tree = lastSnapshots[key]?.elements, let element = tree.first(where: { $0.ref == ref }),
                  TapTargetGeometry.isPartlyOutsideContainer(element, in: tree, inferring: containerInferenceEnabled(args),
                                                             scale: driver.pointScale) else { return nil }
            return element
        }
        guard Self.platformName(args) != "android", var last = partlyOutside(first.ref) else { return first }
        let retarget = sessions[key]?.refRetarget
        var ref = first.ref, still = false
        let clock = ContinuousClock()
        let start = clock.now
        while !still, clock.now - start < ElementCorrespondence.movingFrameLimit {
            try await ElementCorrespondence.pauseBeforeReread(driver)
            ref = try await verifiedRef(ref, driver: driver, args: args, operation: "tap").ref
            guard let now = lastSnapshots[key]?.elements.first(where: { $0.ref == ref }) else { return (ref, first.note) }
            still = ElementCorrespondence.near(now.frame, last.frame)
            last = now
        }
        // 容器の外へ出切った枠の中心は隣の物の上(DSL の `settledOutOfContainerTarget` と同じ)
        if containerInferenceEnabled(args), let tree = lastSnapshots[key],
           ContainerGeometry.isOutsideContainer(last, in: tree.elements, screen: tree.screen) {
            throw MCPError("refusing tap [\(first.ref)]: \(RefGuard.describe(last)) was partly outside its container, and when the screen"
                + " was read again it had moved completely out of it, so nothing was sent. Take a new ft_snapshot after the screen stops changing, or bring it back with ft_scroll_to")
        }
        if let retarget { sessions[key]?.refRetarget = (ref, retarget.note) }
        return (ref, still ? first.note : first.note + " (warning: \(ElementCorrespondence.stillMovingNote))")
    }

    func ftSnapshot(_ args: [String: Any]) async throws -> [[String: Any]] {
        // **木を返す他のツールと同じく継承する**(省略したキーは記憶の値・明示した値は記憶を上書き)。
        // 省略を「記憶を消す」にしていたら、継承を「以後は黙って引き継ぐ」と宣言した後の素の ft_snapshot が
        // 全行の木を返し、宣言が嘘になった(計測のエージェントが指摘)
        let (args, inheritedNote) = inheritingSnapshotFilters(args)
        let snapshotDriver = try await driver(args)
        let previousRead = lastSnapshots[Self.sessionKey(args)]
        let raised = try Self.intArgument(args, "maxElements").flatMap { $0 > BridgeAPI.maxSnapshotElements ? $0 : nil }
        if raised != nil || sessions[Self.sessionKey(args)] != nil {
            sessions[Self.sessionKey(args), default: DeviceSession()].snapshotElementLimit = raised
        }
        var snapshot: SnapshotResponse
        do {
            snapshot = try await freshSnapshot(snapshotDriver, args: args)
            // 上がる途中の木を「いまの画面」として渡すと、続く手が上がる前の配置で欄を撃つ(印が無ければ何も読まない)
            snapshot = try await consumePendingTypeKeyboardCheck(snapshot, driver: snapshotDriver, args: args)
        } catch {
            // ホーム画面/システム UI を読もうとして詰まった形なら、読む方法まで返す
            let hint = Self.springboardHint(error, bridge: bridges[Self.sessionKey(args)])
            guard !hint.isEmpty else { throw error }
            throw MCPError(error.localizedDescription + hint)
        }
        var waitNote = ""
        // **待つのはホスト側の仕事**: エージェントに snapshot を撃ち直させると、待った
        // 回数だけ画面一覧が文脈に積まれる(1回あたり数千トークン)
        if let waitFor = args["waitFor"] as? String {
            // 構文誤りはポーリングへ入る前に落とす(`waitFor "#"` は見つからないまま
            // waitSeconds いっぱい振り切る — ft_scroll_to の selector と同じ形の穴)
            _ = try Self.parseSelectorArgument(waitFor, argument: "waitFor")
            let seconds = try Self.doubleArgument(args, "waitSeconds") ?? Self.defaultWaitSeconds
            let waited = try await Self.waitFor(waitFor, driver: snapshotDriver, before: previousRead,
                                                first: snapshot, seconds: seconds,
                                                elementLimit: try pollElementLimit(args))
            // **撃ち直しが起きたときだけ adoptSnapshot を通す**: 撃ち直しが無ければ
            // `waited.snapshot` は `snapshot`(既にセッション ref)そのものなので、
            // native 前提の adoptSnapshot に通すと同じ木を「別世代」と誤認する
            // (base 込みの ref を native ref と取り違えて比較するため)
            snapshot = waited.refetched ? adoptSnapshot(waited.snapshot, args: args) : waited.snapshot
            if waited.found {
                waitNote = Self.waitForAppearedNote(waitFor, in: snapshot,
                                                    collapsingBulk: args["expandBulk"] as? Bool != true)
            } else {
                let framelessMiss = Self.framelessMiss(waitFor, in: snapshot, found: false, alertStopAfter: waited.alertStopAfter)
                let explain = framelessMiss ? false : firstTime("waitMissExplained")
                waitNote = Self.waitMissHeadline(waitFor, in: snapshot, seconds: seconds, quietStopAfter: waited.quietStopAfter,
                                                 alertStopAfter: waited.alertStopAfter,
                                                 framelessStopAfter: waited.framelessStopAfter, placeholderStopAfter: waited.placeholderStopAfter, before: nil,
                                                 explain: explain)
                    + Self.appearedPromptNote(before: previousRead, now: snapshot)
                    + " — this is the screen as it is now\(Self.truncationHint(snapshot))"
                    + (framelessMiss ? "" : (waited.partialSeenAfter.map { seenAfter in
                        // **完全一致でなく部分一致が先に出た形を名指しする**: 満額待った理由
                        // (早期打ち切りはしない)まで書かないと、待った時間が無駄に見える
                        " — a partial match was already on screen \(Int(seenAfter.rounded()))s"
                            + " into the wait:\(waited.partialHint) The exact form never"
                            + " appeared, so the wait ran to the deadline"
                    // **記法の助言はここにも要る**: 切り詰めラベルをそのまま渡した waitFor は
                    // 外れるのに、返す木には**同じ文字列が印字されている**ので照合のバグに見える
                    // (実測)。scrollTo だけに出していて届いていなかった
                    } ?? (Self.notationHint(waitFor, in: snapshot)
                          // **部分一致が出ていたときは出さない**: そちらのほうが具体的な
                          // ヒントなので、的の外れた推測を並べて紛らわせない
                          + Self.similarLabelsHint(waitFor, in: snapshot)))
                       + (waited.placeholderStopAfter == nil ? Self.waitForScrollHint(in: snapshot, explain: explain) : "")) + "\n"
            }
        }
        // **プラットフォームはドライバの実体から採る**(profile 指定時は args["platform"] が
        // 空でもプロファイル側で解決済みなので、args を見ると取り違える)
        recordSnapshot(snapshot, snapshotDriver is AndroidDriver ? "android" : "ios", args)
        markLastGenerationDelivered(args: args)
        return text(withPendingWarnings(
            await snapshotBody(snapshot, driver: snapshotDriver, args: args,
                               extraNote: inheritedNote + waitNote, foldsSelectorTables: false,
                               probesCovering: true),
            args: args))
    }

    /// ref の要素の中心が帯(Android の下端のジェスチャ帯 → 上端の安全領域の帯)の中なら、帯の外に出ている部分の中心(撃つ点)と注記。
    /// 下端は `BottomGestureBandTap`・上端は `TapTargetGeometry.topBandTapY`(どちらも DSL の `bandClearedTap` と共有)。
    /// 木は verifiedRef / verifiedElement が撮った直近のもの(セッション ref)
    func bottomBandPoint(sessionRef: Int, driver: AppDriver, args: [String: Any]) async -> (x: Double, y: Double, note: String)? {
        guard let element = lastSnapshots[Self.sessionKey(args)]?.elements.first(where: { $0.ref == sessionRef })
        else { return nil }
        return await bottomBandPoint(frame: element.frame, driver: driver, args: args)
    }

    /// 要素が丸ごと Android の下端の帯の中なら警告の文(寄せられない = 押し方は変えない。DSL の `bottomBandWholeAdvisory` と同じ判定)
    func bottomBandWholeNote(frame: FTRect, driver: AppDriver, args: [String: Any]) async -> String {
        guard let snapshot = lastSnapshots[Self.sessionKey(args)],
              case .entirelyInBand(let top)? = await BottomGestureBandTap.placement(
                  for: frame, screen: snapshot.screen, isAndroid: driver is AndroidDriver, driver: driver) else { return "" }
        return Self.bottomBandWholeTouchNote(bandTopY: top)
    }

    /// 枠を既に持っている呼び手(verifiedElement が位置を合わせ直した要素)用。画面の大きさ・上端の帯は直近の木から
    func bottomBandPoint(frame: FTRect, driver: AppDriver, args: [String: Any]) async -> (x: Double, y: Double, note: String)? {
        guard let snapshot = lastSnapshots[Self.sessionKey(args)] else { return nil }
        switch await BottomGestureBandTap.placement(for: frame, screen: snapshot.screen,
                                                    isAndroid: driver is AndroidDriver, driver: driver) {
        case .moved(let y)?: return (frame.centerX, y, Self.bottomBandTouchNote)
        // 丸ごと帯の中は寄せない = ref で押す経路(撃つ前の守り)を残す。注記は呼び手が `bottomBandWholeTouchNote` で足す
        case .entirelyInBand?, nil: break
        }
        if let y = TapTargetGeometry.topBandTapY(for: frame, safeAreaTop: snapshot.safeAreaTop, screen: snapshot.screen) {
            return (frame.centerX, y, Self.topBandTouchNote)
        }
        return nil
    }

    /// 帯の寄せ(`bottomBandPoint`)を通らずに撃った枝で、`verifiedRef` が消していた上端の帯の警告を言い直す(`RefGuard.suppressedTopBandWarning`)。
    /// 木は直近のもの(verifiedRef / verifiedElement が撮ったセッション ref)
    func suppressedTopBandWarning(ref sessionRef: Int, args: [String: Any]) -> String {
        guard let snapshot = lastSnapshots[Self.sessionKey(args)],
              let element = snapshot.elements.first(where: { $0.ref == sessionRef }) else { return "" }
        return RefGuard.suppressedTopBandWarning(element, safeAreaTop: snapshot.safeAreaTop, screen: snapshot.screen) ?? ""
    }

    /// 見えている部分の点を撃ったときの注記。**応答では警告(`target.note`)より前に置く**(打ち消す相手より先に読ませる。
    /// 後ろに置くと「may have hit …」が先頭に残り、読み手が中心を撃ったと誤読した = OI-163 ⑲)。frame の中心を前提にした遮蔽・縁またぎの警告は撃った点の話ではない
    /// `declared` = 点は XCUITest が申告した可視域から(容器の推測ではない = 木に容器が無いことがある)
    static func visiblePartTapNote(x: Double, y: Double, declared: Bool) -> String {
        (declared ? " XCUITest reports the element's frame centre as cut off by what contains it (only part of the element is visible;"
                + " a scenario run in inapp-boost mode does not get this report and presses the centre — run it in xcuitest mode or scroll it fully into view),"
            : " The element's reported frame has its centre outside its scroll container (a row cut in half at the edge),")
            + " so the visible part was tapped at (\(Int(saturating: x.rounded())), \(Int(saturating: y.rounded()))) instead of the centre —"
            + " nothing was scrolled and the ref is unchanged. Warnings below about the frame's centre do not describe this point."
    }

    /// 起動したアプリの UI フレームワーク(判定に成功した回しか埋まらない。起動したアプリと別のアプリの判定は不明として扱う)
    func knownUIFramework(args: [String: Any]) -> AppUIFramework? {
        let key = Self.sessionKey(args)
        guard let hint = uiFrameworkHints[key] else { return nil }
        return launchedBundleIDs[key].map { $0 == hint.bundleID } ?? true ? hint.framework : nil
    }

    /// 押した対象が `PreFireGuard.tapOnlyDismissesKeyboard`(DSL の `keyboardStayedUpNote` と同じ判定)に当たるときの注記。
    /// 文言は MCP 用: DSL は「閉じようとして閉じられなかった」と言うが、ft_ のタップは閉じる試みをしない。押されたかは言わない。空 = 当たらない
    static func keyboardMayOnlyDismissNote(ref: Int, element: ElementInfo, in tree: SnapshotResponse,
                                           framework: AppUIFramework?) -> String {
        guard PreFireGuard.tapOnlyDismissesKeyboard(element, in: tree, framework: framework) else { return "" }
        return " The keyboard was up when [\(ref)] was tapped, and inside a React Native scroll view the first tap may only dismiss the keyboard,"
            + " so the target may not have been pressed — check the result (snapshotAfter or ft_snapshot), or close the keyboard with ft_hide_keyboard first."
    }

    /// ft_tap の ref 経路の応答の頭。見えている部分を撃ったなら、その注記を中心についての警告(`targetNote`)より前に置く
    static func tapRefLead(ref: Int, targetNote: String, visiblePoint: (x: Double, y: Double)?, visibleFromDeclaration: Bool,
                           bandNote: String, visibleBandNote: String) -> String {
        "tap [\(ref)] done."
            + (visiblePoint.map { visiblePartTapNote(x: $0.x, y: $0.y, declared: visibleFromDeclaration) } ?? "") + targetNote
            + bandNote + visibleBandNote
    }

    /// 手前の覆いに中心を覆われた ref の指の操作(tap・長押し・doubleTap・drag の始点)の扱い。
    /// 判定は `TapTargetGeometry.coveredTouch`(DSL の `coveredTouchPlan` と同じ。文言だけ呼び手ごと)。nil = 従来どおり警告して中心を撃つ
    enum CoveredRefTouch {
        case none
        case refuse(String)
        /// 中心が手前の覆いの下なので、覆われていない見えている部分の点を撃つ(DSL の `coveredTouchPlan` の `.part`)
        case part(x: Double, y: Double, note: String)
    }

    /// この木の z を塗り順として読んでよいか(DSL と同じ `PaintOrder.isReal`)。iOS の MCP は XCUITest の木 = z 無しで常に false。
    /// Android は木のアプリ(前面・無ければ起動したアプリ)の UI フレームワークを DSL と同じ静的な材料で引き、自前描画でないと
    /// 分かったときだけ true(分からなければ推測しない側)
    func refTreePaintOrderIsReal(_ tree: SnapshotResponse?, driver: AppDriver, args: [String: Any]) -> Bool {
        guard let tree else { return false }
        let material = refTreeFrameworkMaterial(tree, driver: driver, args: args)
        return PaintOrder.isReal(in: tree.elements, isAndroid: material.isAndroid, framework: material.framework)
    }

    /// `refTreePaintOrderIsReal` と覆いの名指し(`OccluderNaming`)が共有する材料(OS と、木のアプリの UI フレームワーク。iOS は常に nil)
    func refTreeFrameworkMaterial(_ tree: SnapshotResponse, driver: AppDriver,
                                  args: [String: Any]) -> (isAndroid: Bool, framework: AppUIFramework?) {
        let key = Self.sessionKey(args)
        let isAndroid = bridges[key] == "android" || driver is AndroidDriver
        let framework = isAndroid
            ? (tree.sessionBundleID ?? launchedBundleIDs[key]).flatMap { androidUIFrameworkLookup($0, installedPackagePaths[key]) }
            : nil
        return (isAndroid, framework)
    }

    /// ref の操作の注記が名指しに使う材料。木が無ければ名指しを抑えない(`.alwaysName`)
    func refOccluderNaming(_ tree: SnapshotResponse?, driver: AppDriver, args: [String: Any]) -> OccluderNamingContext {
        guard let tree else { return .alwaysName }
        let material = refTreeFrameworkMaterial(tree, driver: driver, args: args)
        return OccluderNamingContext(isAndroid: material.isAndroid, framework: material.framework, paintRanks: nil)
    }

    /// `refOccluderNaming` に、アプリの VM サービスの塗り順(DR-235)を載せたもの。**聞くのは `target` に今の規則で名指せない覆いがある回だけ**
    /// (注記の覆い・残像の相手・見本の覆いのどれか。DSL の `StepExecutor.resolvingPaintOrder` と同じ門 = 普通の操作に往復を足さない)と、
    /// Flutter で `target` の中心に系譜の外の押せる要素が重なる回(DSL の `semanticsConfirmedCover` と同じ)。
    /// `tree` はブリッジが直近に撮った木であること(ref はその木の中でだけ有効。違えば `PaintRankAnswer.make` が答えごと捨てる)。
    /// 答えが無ければ塗り順なし = DR-230 のまま
    func refOccluderNaming(_ tree: SnapshotResponse?, driver: AppDriver, args: [String: Any],
                           askingFor target: ElementInfo) async -> OccluderNamingContext {
        let base = refOccluderNaming(tree, driver: driver, args: args)
        guard let tree, base.isAndroid,
              Self.namingSuppressed(for: target, in: tree, naming: base)
                || (base.framework == .flutter && !PaintOrder.isReal(in: tree.elements, isAndroid: true, framework: base.framework)
                    && !TapTargetGeometry.pressablesOverCentre(target, in: tree.elements).isEmpty)
        else { return base }
        let key = Self.sessionKey(args)
        // VM サービスが無いと答えたアプリへは聞き直さない(アプリが分からない木では控えを引かず、残さない)
        if let app = tree.sessionBundleID, semanticsOrderUnavailableApps[key] == app { return base }
        let response = await driver.semanticsOrder()
        if response?.reason == SemanticsOrderReason.noVMService, let app = tree.sessionBundleID {
            semanticsOrderUnavailableApps[key] = app
        }
        guard let answer = PaintRankAnswer.make(response: Self.inSessionRefs(response, base: refGenerations[key]?.last?.base ?? 0),
                                                elements: tree.elements) else { return base }
        return OccluderNamingContext(isAndroid: base.isAndroid, framework: base.framework, paintRanks: answer)
    }

    /// Android の Flutter の欄が打った文字を1文字も受け取らなかった回の判定(中身は DSL と共有 = `FlutterUntakenText`。MCP は OCR を使わないので
    /// アプリの VM サービスだけで決める)。木は生で撮る(検証の読み直しの木は ref が MCP の番号に替わっていて、答えの番号と合わない)
    func untakenTextVerdict(_ driver: AppDriver, text: String, args: [String: Any]) async -> FlutterUntakenText.Verdict {
        let skipped = FlutterUntakenText.Verdict.unknown(reason: "not-applicable")
        guard Self.platformName(args) == "android" else { return skipped }
        let hints = await resolveExecutorHints(driver, args: args)
        let key = Self.sessionKey(args)
        guard hints.uiFrameworkHint == .flutter, let before = lastSnapshots[key]?.elements,
              let tree = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass),
              let field = FlutterUntakenText.field(in: tree, value: text),
              TypedEchoOCRCheck.shouldJudgeNothingDrawn(framework: .flutter, isAndroid: true, text: text, element: field) else { return skipped }
        if let app = tree.sessionBundleID, semanticsOrderUnavailableApps[key] == app { return skipped }
        let verdict = await FlutterUntakenText.judge(driver: driver, before: before, after: tree, value: text)
        if verdict == .unknown(reason: SemanticsOrderReason.noVMService), let app = tree.sessionBundleID {
            semanticsOrderUnavailableApps[key] = app
        }
        return verdict
    }

    /// ブリッジの答えの ref(ブリッジの木の番号)を MCP の番号(`nativeRef` の逆 = 直近の世代の基点を足す)へ写す。
    /// 世代が違えば中心が合わず `PaintRankAnswer.make` が捨てる
    static func inSessionRefs(_ response: SemanticsOrderResponse?, base: Int) -> SemanticsOrderResponse? {
        guard let response, let nodes = response.nodes else { return response }
        return SemanticsOrderResponse(dump: response.dump, nodes: nodes.map {
            .init(ref: $0.ref + base, semanticsId: $0.semanticsId, cx: $0.cx, cy: $0.cy)
        }, reason: response.reason)
    }

    /// MCP の名指しの出口(`RefGuard.overlapWarning` / `ghostWarning` / `captureCoverRefusal`)のどれかが、`target` について相手を名指さない組か
    static func namingSuppressed(for target: ElementInfo, in tree: SnapshotResponse, naming: OccluderNamingContext) -> Bool {
        let paintOrderIsReal = PaintOrder.isReal(in: tree.elements, isAndroid: naming.isAndroid, framework: naming.framework)
        if TapTargetGeometry.advisoryKindResult(for: target, in: tree.elements, screen: tree.screen, naming: naming,
                                                paintOrderIsReal: paintOrderIsReal).namingSuppressed { return true }
        let covers = [RefGuard.occluder(of: target, in: tree.elements, screen: tree.screen, paintOrderIsReal: paintOrderIsReal),
                      OcclusionGeometry.overlayCovering(target, in: tree.elements, screen: tree.screen,
                                                        paintOrderIsReal: paintOrderIsReal)]
        return covers.contains { $0.map { !naming.mayName($0, target) } ?? false }
    }

    static func coveredRefTouch(_ element: ElementInfo, in snapshot: SnapshotResponse?, scale: Double,
                                ref: Int, operation: String, paintOrderIsReal: Bool,
                                inferring: Bool) -> CoveredRefTouch {
        guard let snapshot else { return .none }
        // 触れない形(覆いの下・外側の一覧に切り取られた)は DSL の撃つ前の断りと同じ判定(`TapTargetGeometry.touchBlock`)で断る。
        // MCP の ref は撃つと覆いや画面の上端に当たり、何も押さずに done だった(11周目の探索 ilocal F4)
        // 手前の推測で断る・見えている部分へずらすのは塗り順が本物の木だけ(`refTreePaintOrderIsReal` = DSL と同じ門)
        if let block = TapTargetGeometry.touchBlock(element, in: snapshot.elements, screen: snapshot.screen,
                                                    safeAreaTop: snapshot.safeAreaTop, scale: scale,
                                                    inferring: inferring, searchFinger: nil,
                                                    paintOrderIsReal: paintOrderIsReal) {
            return .refuse("[\(ref)] was not touched: its centre is under \(block.cover), so a \(operation) there would land on"
                + " something else. Scroll the list \(block.scroll.dropFirst()) first (ft_swipe, or ft_scroll_to with direction) until it"
                + " comes out, then take a new snapshot")
        }
        guard paintOrderIsReal else { return .none }
        switch TapTargetGeometry.coveredTouch(for: element, in: snapshot.elements, screen: snapshot.screen,
                                              inferring: inferring, scale: scale,
                                              zIsPaintOrder: true) {
        case nil:
            return .none
        case .visiblePart(let rect, let over)?:
            return .part(x: rect.centerX, y: rect.centerY,
                         note: " Its centre is covered by \(TapTargetGeometry.describe(over)), so the part not covered by anything in"
                            + " front was used at (\(Int(saturating: rect.centerX.rounded())), \(Int(saturating: rect.centerY.rounded()))) — the ref is unchanged."
                            + " Warnings about the frame's centre do not describe this point.")
        case .tooThin(let visible, let floor, let over)?:
            func n(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }
            let name = TapTargetGeometry.describe(over)
            return .refuse("[\(ref)] was not touched: its centre is covered by \(name), and only \(n(visible)) of it is left uncovered"
                + " (the minimum is \(n(floor)), in ft_snapshot units), so a \(operation) would land on \(name). If \(name) is part of"
                + " a sheet or panel, close or collapse it first; otherwise scroll the list until the target is clear of it, then take"
                + " a new snapshot")
        }
    }

    /// 対象の一覧の枠が画面の外へはみ出すとき(`TapTargetGeometry.screenOverrunningContainer` = DSL の `clippedByUndrawnAreaPlan` と同じ門)
    /// だけ XCTest に押せるか・押す点を聞く。押せないなら断る(throw)・押す点が中心から外れていれば、欄でなければその点と注記を返し
    /// (押せる子の上の点は使わない = DSL と同じ `hitPointAwayFromCentre`。DR-252)、欄なら断る(欄は中心で操作する)・それ以外は nil。
    /// MCP の iOS は XCUITest の木なので素性と枠でそのまま引ける。文言は DSL とは別に持つ(判定だけ共有)
    /// `field: true` は ft_type / ft_clear_input の欄(既定値を置かない = 呼び手に決めさせる)。除外は2つ: 焦点を持つ欄(内側のノードの
    /// 焦点も = MCP のキーボードの門 `typesWithoutTouching` と同じ `InputFocusRescue.holdsFocus`。ドライバは触らずに打つ)は聞かない・
    /// 中心がキーボードの下の欄の false はキーボードに覆われた false なので断らない(MCP では手前の `keyboardRefusal` がその欄を先に
    /// 断る = DSL と判定を揃えるため)。`note` は `verifiedRef` の注記(キーボードを閉じた等)= 断りでも落とさない
    @discardableResult
    func clippedRefTouchRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse?, ref: Int, operation: String,
                                driver: AppDriver, args: [String: Any], field: Bool,
                                note: String = "") async throws -> (x: Double, y: Double, note: String)? {
        guard let snapshot, Self.platformName(args) != "android",
              TapTargetGeometry.screenOverrunningContainer(of: element, in: snapshot.elements, screen: snapshot.screen) != nil
        else { return nil }
        if field, InputFocusRescue.holdsFocus(element, in: snapshot.elements) { return nil }
        let detail = await refHitTestDetail(element, args: args, driver: driver)
        if detail.answer == .hittable(false), !(field && KeyboardWait.centreUnderKeyboard(element, in: snapshot)) {
            throw MCPError("refusing \(operation) [\(ref)]: XCUITest reports that no part of \(RefGuard.describe(element)) can be"
                + " touched. Nothing was sent. Its list runs past the edge of the screen in the tree, so it may be cut off on screen by"
                + " an area the tree does not show (a menu panel shrunk to fit above the keyboard, for example), or something may be"
                + " drawn over it. If it is cut off, scroll that list until the target is shown (ft_scroll_to); if something covers it,"
                + " close that first. Then take a fresh ft_snapshot" + note)
        }
        guard let point = TapTargetGeometry.hitPointAwayFromCentre(detail, target: element, in: snapshot.elements) else { return nil }
        if field {
            throw MCPError("refusing \(operation) [\(ref)]: XCUITest reports that only part of \(RefGuard.describe(element)) away from"
                + " its centre can be touched, and the field is operated through its centre. Nothing was sent. Its list runs past the"
                + " edge of the screen in the tree, so it may be cut off on screen by an area the tree does not show; scroll that list"
                + " until the field is shown (ft_scroll_to), then take a fresh ft_snapshot" + note)
        }
        guard TapTargetGeometry.isPointOnScreen(x: point.x, y: point.y, screen: snapshot.screen) else {
            throw MCPError("refusing \(operation) [\(ref)]: the point XCUITest reports as touchable for \(RefGuard.describe(element))"
                + " (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded()))) is outside the screen. Nothing was sent."
                + " Bring it into view first (ft_scroll_to), then take a fresh ft_snapshot" + note)
        }
        return (point.x, point.y, " Its centre may be cut off on screen by an area that is not in the tree, so the point XCUITest reports"
            + " as touchable was used at (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded()))) — the ref is unchanged.")
    }

    /// 撃つ直前の素性+枠の問い。同じ呼び出しの `verifiedRef` が同じ木の同じ要素を ref で聞いて答えを得ていれば使い回す
    /// (Apple マップの出発時刻で同じ問いが続けて2回 = ランナーは候補ごとに枠を読む。0.9 秒ずつ)。
    /// **名前(identifier か label)のある要素だけ**: ランナーは ref の問いも素性+枠の問いも identifier → label の順に枠の一致で引くが、
    /// 名前の無い要素は ref の問いだけが型と枠で引く(素性+枠の問いは型を送らない)= 答えが別の経路になる。
    /// 使い回すのは押せる/押せないの答えだけ(引き当て不能・答えられないは聞き直す = 使い回す前と同じ)
    func refHitTestDetail(_ element: ElementInfo, args: [String: Any], driver: AppDriver) async -> HitTestDetail {
        if !(element.identifier ?? "").isEmpty || !(element.label ?? "").isEmpty,
           let detail = cachedRefHitTest(element, args: args) {
            return detail
        }
        return await driver.hitTestWithPoint(query: HitTestQuery(element))
    }

    /// 同じ呼び出しの `verifiedRef` が同じ木の同じ要素(ref・枠・素性が一致)を ref で聞いて得た押せる/押せないの答え。無ければ nil
    func cachedRefHitTest(_ element: ElementInfo, args: [String: Any]) -> HitTestDetail? {
        guard let stash = sessions[Self.sessionKey(args)]?.refHitTests, stash.callID == Self.currentCallID,
              stash.target.ref == element.ref, stash.target.frame == element.frame,
              stash.target.identifier == element.identifier, stash.target.label == element.label,
              let detail = stash.memo.cachedDetail(nativeRef: nativeRef(element.ref, args: args)),
              case .hittable = detail.answer else { return nil }
        return detail
    }

    /// 覆い(`TapTargetGeometry.hitPointAvoidedCovers`)に中心を覆われた対象で、XCTest が覆いの外に選んだ押す点(DSL の `coveredTouchPlan` と同じ
    /// `TapTargetGeometry.hitPointClearOfCovers`。OI-216)。聞くのは覆いの疑いがある回だけ・iOS だけ。nil = 従来どおり。
    /// 指の操作(ft_tap・ft_double_tap・ft_long_press・ft_drag の始点)だけが呼ぶ(欄は中心で操作する = DSL と同じ)
    func coverHitPointTouch(_ element: ElementInfo, in snapshot: SnapshotResponse, driver: AppDriver,
                            args: [String: Any]) async -> (x: Double, y: Double, note: String)? {
        guard Self.platformName(args) != "android" else { return nil }
        // 避ける枠は DSL の `hitPointPartPlan` と同じ1箇所
        let covers = TapTargetGeometry.hitPointAvoidedCovers(for: element, in: snapshot.elements, screen: snapshot.screen,
                                                             inferContainer: containerInferenceEnabled(args),
                                                             paintOrderIsReal: refTreePaintOrderIsReal(snapshot, driver: driver, args: args))
        guard !covers.isEmpty else { return nil }
        let detail = await refHitTestDetail(element, args: args, driver: driver)
        guard let point = TapTargetGeometry.hitPointClearOfCovers(detail, target: element, covers: covers.map(\.frame),
                                                                   in: snapshot.elements),
              TapTargetGeometry.isPointOnScreen(x: point.x, y: point.y, screen: snapshot.screen) else { return nil }
        let names = covers.map { RefGuard.describe($0) }.joined(separator: ", ")
        return (point.x, point.y, " Its centre is under \(names), so a point XCUITest chose away from it was used at"
            + " (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded()))) — the ref is unchanged."
            // 覆いの台は木に出ないことがあり、XCTest は台の中の点も押せると答える(DSL の `hitPointPartNote` と同じ事実)
            + " The tree may not show all of what covers it (a sheet's background, for example), so the touch may have landed on the"
            + " cover instead: check the result.")
    }

    /// 別の層の押せる要素が中心に重なる対象(`TapTargetGeometry.otherLayerCoverSuspect` = DSL の `coveredTouchPlan` と同じ3つの門)を、
    /// プラットフォームが「その位置では hittable でない」と答えたときだけ断る文(それ以外・Android は nil = 従来どおり)。
    /// true は誤ることがあるので使わない。MCP の iOS は XCUITest の木なので ref で聞ける(`nativeRef` = ブリッジの番号)。
    /// 文言は DSL とは別に持つ(判定だけ共有)
    func otherLayerRefTouchRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse?, ref: Int, operation: String,
                                   driver: AppDriver, args: [String: Any]) async -> String? {
        guard let snapshot, Self.platformName(args) != "android" else { return nil }
        let cover = TapTargetGeometry.otherLayerCoverSuspect(element, in: snapshot.elements, screen: snapshot.screen)
        // 候補が空でも、送り残しと読まれた行が中心に重なる形は聞く(手前とは言えないので名指さない)
        let outside = cover == nil
            ? TapTargetGeometry.outsideWindowOverlapProbe(element, in: snapshot.elements, screen: snapshot.screen) : nil
        // 木の容器で層を分けられない重なり(CMP の木)。DSL と同じ順で、上の2つが無いときだけ
        let sharedScroller = cover == nil && outside == nil
            ? TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(element, in: snapshot.elements, screen: snapshot.screen) : nil
        // 重なる相手が無くても、可視域の申告が大きさ 0 の対象は描かれていないことがある(判定は DSL と共有)
        let emptyVisible = DeclaredVisibleFrame.isEmptyDeclared(element)
        guard cover != nil || outside != nil || sharedScroller != nil || emptyVisible,
              await cachedOrFreshRefHitTest(element, args: args, driver: driver) == .hittable(false)
        else { return nil }
        if let sharedScroller {
            return "refusing \(operation) [\(ref)]: the platform reports \(RefGuard.describe(element)) cannot be hit at its position, where"
                + " \(RefGuard.describe(sharedScroller)) overlaps its centre — it is covered, or not drawn there at all. Nothing was sent."
                + " Dismiss or scroll away what covers it, or scroll the list until it is shown, then take a fresh ft_snapshot"
        }
        guard let cover else {
            if outside == nil {
                let pushedOut = PreFireGuard.belowShrunkContainer(element, in: snapshot, keyboard: KeyboardOcclusion.resolve(
                    reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen).frame)
                return "refusing \(operation) [\(ref)]: the platform reports \(RefGuard.describe(element)) cannot be hit at its position, and"
                    + " its visible area is reported as empty, so it may not be drawn there. Nothing was sent."
                    + (pushedOut == nil ? "" : " The on-screen keyboard is up and it is below its scroll view: close the keyboard (ft_hide_keyboard) first.")
                    + " Bring it into view (scroll the list, or open the sheet further), then take a fresh ft_snapshot"
            }
            return "refusing \(operation) [\(ref)]: the platform reports \(RefGuard.describe(element)) cannot be hit at its position"
                + " (something else is drawn over it). Nothing was sent."
                + " Dismiss or scroll away what covers it, then take a fresh ft_snapshot"
        }
        return "refusing \(operation) [\(ref)]: the platform reports \(RefGuard.describe(element)) cannot be hit at its position —"
            + " \(RefGuard.describe(cover)) is drawn over it, so a touch would land there. Nothing was sent."
            + " Dismiss or scroll away what covers it, then take a fresh ft_snapshot"
    }

    private func cachedOrFreshRefHitTest(_ element: ElementInfo, args: [String: Any], driver: AppDriver) async -> HitTestAnswer? {
        if let cached = cachedRefHitTest(element, args: args) { return cached.answer }
        return try? await driver.hitTest(ref: nativeRef(element.ref, args: args))
    }

    static let bottomBandTouchNote = " Its centre is inside the Android bottom gesture band (a touch there can go to"
        + " home / app switch), so the part of the element above the band was touched instead."

    /// 要素が丸ごと帯の中で、寄せずに中心を押した警告(DSL は `StepExecutor.bottomBandWholeTapNote` で同じ事実を言う)
    static func bottomBandWholeTouchNote(bandTopY: Double) -> String {
        " The element lies entirely inside the Android bottom gesture band (y >= \(Int(saturating: bandTopY.rounded())) px) and its centre"
            + " inside the band was touched: a touch there can be taken by the system back / home gesture."
            + " Check the result of the touch, or bring the element above the band before touching it."
    }

    /// 上端の帯(安全領域の上端 = ステータスバー・ノッチ)の寄せの注記。DSL は `StepExecutor.topBandTapNote` で同じ事実を言う
    static let topBandTouchNote = " Its centre is inside the top safe-area band (a touch there goes to the system status bar / notch,"
        + " not to the element), so the part of the element below the band was touched instead."

    /// 上端の帯へ寄せて撃つ操作(`bottomBandPoint` を通す tap・長押し・doubleTap)。この操作では寄せるので `topSafeAreaWarning` は言わない
    static func operationClearsTopBand(_ operation: String) -> Bool {
        operation == "tap" || operation == "long press" || operation == "double tap"
    }

    func ftTap(_ args: [String: Any]) async throws -> [[String: Any]] {
        let d = try await driver(args)
        if let button = try Self.stringArgument(args, "alertButton") {
            return try await tapSystemAlertButton(button, driver: d, args: args)
        }
        if let ref = try Self.intArgument(args, "ref") {
            let target = try await settledOutOfContainerRef(
                try await verifiedRef(ref, driver: d, args: args, operation: "tap"), driver: d, args: args)
            SlowCallWatchdog.mark(Self.choosingTapPointPhase)
            // **target.ref はセッション ref**。ブリッジは native の番号しか知らないので、
            // 撃つ直前にだけ nativeRef で戻す(応答・記録には引き続きセッション ref を使う)。
            // 中心が Android の下端のジェスチャ帯の中なら、帯より上の部分を座標で撃つ(ref はブリッジが中心へ解決する)
            // 中心が容器の外に落ちる(縁で半分切れた)行は、スクロールせず見えている部分の点を撃つ(ref は変えない。
            // 判定は `TapTargetGeometry.visibleTapRect` = DSL と共有。見えている部分が無ければ従来どおり ref)
            // 行の幅いっぱいのスイッチは中のスイッチを押す(`NestedSwitch` = DSL と共有)。記録・再現は名指した target.ref のまま
            let inner = lastSnapshots[Self.sessionKey(args)].flatMap { tree in
                tree.elements.first(where: { $0.ref == target.ref }).flatMap {
                    NestedSwitch.inner(of: $0, in: tree.elements, isAndroid: Self.platformName(args) == "android")
                }
            }
            let touchRef = inner?.ref ?? target.ref
            let switchNote = inner == nil ? "" : " (touched the switch control inside [\(ref)])"
            var visiblePoint: (x: Double, y: Double)?
            var visibleBandNote = ""
            if let tree = lastSnapshots[Self.sessionKey(args)]?.elements,
               let element = tree.first(where: { $0.ref == touchRef }),
               let visible = TapTargetGeometry.visibleTapRect(for: element, in: tree, inferring: containerInferenceEnabled(args),
                                                                 scale: d.pointScale) {
                if let band = await bottomBandPoint(frame: visible, driver: d, args: args) {
                    visiblePoint = (band.x, band.y)
                    visibleBandNote = band.note
                } else {
                    visiblePoint = (visible.centerX, visible.centerY)
                }
            }
            SlowCallWatchdog.mark(Self.askingCentreCoveredPhase)
            // 手前の覆いに中心を覆われた対象は、覆われていない見えている部分を押す(薄ければ撃たない)。DSL の tap と同じ判定
            var coverPart: (x: Double, y: Double, note: String)?
            if visiblePoint == nil,
               let tree = lastSnapshots[Self.sessionKey(args)],
               let element = tree.elements.first(where: { $0.ref == touchRef }) {
                switch Self.coveredRefTouch(element, in: tree, scale: d.pointScale, ref: ref, operation: "tap",
                                            paintOrderIsReal: refTreePaintOrderIsReal(tree, driver: d, args: args),
                                        inferring: containerInferenceEnabled(args)) {
                case .none:
                    if let clipped = try await clippedRefTouchRefusal(element, in: tree, ref: ref, operation: "tap", driver: d,
                                                                      args: args, field: false) {
                        coverPart = clipped
                    } else if let point = await coverHitPointTouch(element, in: tree, driver: d, args: args) {
                        coverPart = point
                    } else if let message = await otherLayerRefTouchRefusal(element, in: tree, ref: ref, operation: "tap",
                                                                            driver: d, args: args) { throw MCPError(message) }
                case .refuse(let message): throw MCPError(message)
                case .part(let x, let y, let note): coverPart = (x, y, note)
                }
            }
            SlowCallWatchdog.mark(Self.choosingTapPointPhase)
            // 中心を ref で押すしかないときだけ、ブリッジが申告した可視域を押す(覆いと当たり点の確かめの後 = DSL の tap と同じ順。理由は `lastResortTapRect`)
            var visibleFromDeclaration = false
            if visiblePoint == nil, coverPart == nil,
               let element = lastSnapshots[Self.sessionKey(args)]?.elements.first(where: { $0.ref == touchRef }),
               let declared = DeclaredVisibleFrame.lastResortTapRect(for: element, scale: d.pointScale) {
                if let band = await bottomBandPoint(frame: declared, driver: d, args: args) {
                    visiblePoint = (band.x, band.y); visibleBandNote = band.note
                } else { visiblePoint = (declared.centerX, declared.centerY) }
                visibleFromDeclaration = true
            }
            let bandPoint = visiblePoint == nil && coverPart == nil
                ? await bottomBandPoint(sessionRef: touchRef, driver: d, args: args) : nil
            // 丸ごと下端の帯の中: 寄せられないので ref で押し、警告だけ言う(DSL の `bottomBandWholeAdvisory` と同じ判定)
            var wholeBandNote = ""
            if coverPart == nil, bandPoint == nil, visibleBandNote.isEmpty,
               let element = lastSnapshots[Self.sessionKey(args)]?.elements.first(where: { $0.ref == touchRef }) {
                wholeBandNote = await bottomBandWholeNote(frame: element.frame, driver: d, args: args)
            }
            // キーボードが出たまま ScrollView の中を押すと React Native の既定では閉じるだけになりうる(判定は DSL と共有。MCP は閉じてから撃たない)
            let keyboardNote = lastSnapshots[Self.sessionKey(args)].flatMap { tree in
                tree.elements.first(where: { $0.ref == target.ref }).map {
                    Self.keyboardMayOnlyDismissNote(ref: ref, element: $0, in: tree, framework: knownUIFramework(args: args))
                }
            } ?? ""
            SlowCallWatchdog.mark(Self.sendingTapPhase)
            try await sendingStep("tap \(sentTargetName(ref: target.ref, args: args))", args: args) {
                if let visiblePoint {
                    try await d.tap(x: visiblePoint.x, y: visiblePoint.y)
                } else if let coverPart {
                    try await d.tap(x: coverPart.x, y: coverPart.y)
                } else if let bandPoint {
                    try await d.tap(x: bandPoint.x, y: bandPoint.y)
                } else {
                    try await d.tap(ref: nativeRef(touchRef, args: args))
                }
            }
            // 次の ref なし ft_type の救済材料(verifiedRef が撮り直した木 = 叩く前の木から引く)
            let treeBeforeTap = lastSnapshots[Self.sessionKey(args)]?.elements
            // 無効な要素を叩いた手は下書きで印なしの行にしない(シナリオの tap は有効になるまで待って押すので、探索で起きなかった遷移が起きる)
            recordInteraction(action: "tap", resolvedRef: target.ref, args: args,
                              noEffectWarning: treeBeforeTap?.first { $0.ref == target.ref }?.enabled == false
                                  ? "the target was disabled" : nil)
            lastTapTargets[Self.sessionKey(args)] = treeBeforeTap?.first { $0.ref == target.ref }
            treesBeforeLastTap[Self.sessionKey(args)] = treeBeforeTap
            focusedBeforeLastTaps[Self.sessionKey(args)] = treeBeforeTap?.first { $0.focused == true }
            sessions[Self.sessionKey(args)]?.typedSinceLastTap = false
            return text(Self.tapRefLead(ref: ref, targetNote: (coverPart?.note ?? "") + target.note + switchNote + keyboardNote + wholeBandNote
                                            + ((visiblePoint != nil && visibleBandNote.isEmpty) || coverPart != nil
                                               ? suppressedTopBandWarning(ref: target.ref, args: args) : ""),
                                        visiblePoint: visiblePoint, visibleFromDeclaration: visibleFromDeclaration,
                                        bandNote: bandPoint?.note ?? "", visibleBandNote: visibleBandNote)
                // ブリッジの /tap が返す note(例:
                // 「activate 不発 → 合成タッチ」— BridgeClient.tap(ref:) の lastActionNote)を
                // 捨てない。DSL は同じ note を StepExecutor+Actions.swift の driverFallback へ
                // 載せるので、MCP だけがこれを黙って捨てて撃った実体を見せていなかった
                + Self.driverFallbackNote(d)
                + Self.tapHitAreaMissNote(d)
                + reproductionNote(resolvedRef: target.ref, args: args, innerTextOK: true)
                + changedHintOnce(args) + waitForWithoutSnapshotAfterNote(args)
                + (await snapshotAfterBody(args, outsideTheAppTree: false)))
        }
        if let x = try Self.doubleArgument(args, "x"), let y = try Self.doubleArgument(args, "y") {
            if let offscreen = Self.offscreenCoordinateError(
                x: x, y: y, screen: await coordinateScreen(d, args: args),
                bridge: bridges[Self.sessionKey(args)]) { throw offscreen }
            let keyboardWarning = await keyboardCoordinateWarning(d, x: x, y: y, args: args)
            let frontWarning = await coordinateFrontAppWarning(d, args: args)
            // **座標でシステムアラートを押すのは正規の操作**(systemAlertGate の doc)。アラートはアプリの木の外なので、
            // 押す前に出ていたなら snapshotAfter は操作前の木と比べない(閉じてもアプリの木は変わらないのが正常)。
            // 聞くのは snapshotAfter のときだけ(照会は約 73ms。Android は既定の `.notAnswerable` = 往復しない)
            var alertWasInFront = false
            if args["snapshotAfter"] as? Bool == true {
                alertWasInFront = await d.systemAlert().value?.present == true
            }
            try await sendingStep("tap (\(x), \(y))", args: args) { try await d.tap(x: x, y: y) }
            let bridgeNote = Self.driverFallbackNote(d)  // 撃った直後に読む(後の照会が別の操作で消さないうちに)
            recordInteraction(action: "tap", resolvedRef: nil, args: args, coordinate: (x, y))
            lastTapTargets[Self.sessionKey(args)] = nil
            return text("tap (\(x), \(y)) done" + bridgeNote + keyboardWarning
                + frontWarning
                + once("coordinateReproductionNote",
                full: Self.coordinateReproductionNote,
                short: Self.coordinateReproductionNoteShort)
                + waitForWithoutSnapshotAfterNote(args)
                + (await snapshotAfterBody(args, outsideTheAppTree: alertWasInFront)))
        }
        throw MCPError("selector, ref or x/y is required")
    }

    /// タブ文字は欄によって空白に置き換わる・次の欄へ焦点が移るので、Typed と言っても入力どおりとは限らない。
    /// 読み返しは空白と区別できない場合があるため、撃つ前に事実だけ言う(断らない)
    static func tabCharacterNote(_ text: String?) -> String? {
        guard let text, text.contains("\t") else { return nil }
        return " (note: the text contains a tab character — a text field may turn it into a space or move focus"
            + " to the next field instead of inserting it; check the field's value with ft_snapshot)"
    }

    /// `joinsClear: false` = まとめて送る type が「何も送っていない」で断られた後のやり直し(消去を先に撃つ)
    func ftType(_ args: [String: Any], joinsClear: Bool = true) async throws -> [[String: Any]] {
        // **Enter は別ツールにしない**が、**入力を伴わない pressEnter も要る**:
        // iOS はソフトキーボードを閉じる手段が pressEnter しかない(hideKeyboard は Android 専用。
        // docs/commands.md)。そのため text は「pressEnter だけを撃つとき」は省略できる
        let wantsEnter = args["pressEnter"] as? Bool == true
        let content = args["text"] as? String
        // 既定は置き換え(DR-360)。text を省いた Enter だけの呼び出しは欄を消さない(明示の replace: true だけが消す)
        let wantsReplace = args["replace"] as? Bool ?? (content != nil)
        guard content != nil || wantsEnter else {
            throw MCPError("text is required (or pass pressEnter: true to fire Enter only)")
        }
        // 文字数の上限はデバイスに触る前に断る(DSL の type と同じ判定。ft_batch の type は DSL と同じ executeAction の入口を通る)
        if let content, let violation = ArgumentBounds.typedTextViolation(content) { throw MCPError(violation) }
        let typeDriver = try await driver(args)
        wireAndroidUIFramework(typeDriver, args: args)
        var targetRef = try Self.intArgument(args, "ref")
        var note = Self.tabCharacterNote(content) ?? ""
        // **replace: false の type は追記**(docs/commands.md)。既に入っている欄へ撃つと連結された文字列になり、
        // 戻り値が `Typed: "東京タワー"` だけだと気づけない —— 検索欄なら検索自体は成立するので
        // **沈黙した誤りになる**(Google マップで `レストラン東京タワー` を実測)。
        // 撃つ前の値は verifiedRef が撮り直した木から引く(追加の snapshot を払わない)
        var priorValue: String?
        var priorElement: ElementInfo?
        var wrappedField: ElementInfo?  // 包み(Flutter の other#id)を指したときの同じ枠の欄。値はこちらが持つ
        if targetRef == nil,
           let refusal = await refusalForRefLessInputOnOtherApp(
               typeDriver, args: args, what: content == nil ? "pressing Enter" : "typing") {
            throw MCPError(refusal)
        }
        // 前の中身が残った入力の後の Enter(判定と寿命は DSL の `pressEnter` と同じ)。欄を渡した Enter は、その欄を押してから送るので通す
        if targetRef == nil, !wantsReplace, wantsEnter || content?.contains("\n") == true,
           sessions[Self.sessionKey(args)]?.typedOverLeftover == true {
            throw MCPError((content == nil ? "Enter was not pressed: " : "nothing was typed: ") + TypeClearFirstScope.enterAfterLeftover
                + ". ft_snapshot to check the fields, then ft_type the text again with the field's ref; if Enter is meant for the field that"
                + " has focus now, pass that field's ref with pressEnter: true and no text")
        }
        // 記録(`recordAction`)が捨てた後に立てる。打った後の照合で失敗にした回も残す
        let leftLeftover = LockedValue(false)
        defer { if leftLeftover.value { sessions[Self.sessionKey(args), default: DeviceSession()].typedOverLeftover = true } }
        var treeBeforeType: [ElementInfo] = []
        if let ref = targetRef {
            let verified = try await verifiedRef(ref, driver: typeDriver, args: args, operation: "type")
            targetRef = verified.ref
            note = verified.note
            priorElement = lastSnapshots[Self.sessionKey(args)]?
                .elements.first { $0.ref == verified.ref }
            if let text = priorElement, let elements = lastSnapshots[Self.sessionKey(args)]?.elements,
               let field = TypedFieldEvidence.fieldUnderText(text, in: elements) {
                targetRef = field.ref
                priorElement = field
                note += Self.fieldUnderTextNote(field, text: verified.ref)
            }
            // **「入っている値」の判定は DSL と同じ**。素の `value` を見ていたので、
            // `placeholder` と同値の空欄(iOS 全般 / Android の CMP)でも MCP だけが
            // 追記警告を出していた —— StepExecutor は normalizedValue で黙る側
            priorValue = priorElement.map(TypeReadback.normalizedValue)
            treeBeforeType = lastSnapshots[Self.sessionKey(args)]?.elements ?? []
            // **入力欄でないものへ打とうとしていないか**。判定は DSL と共有
            // (TapTargetGeometry.nonInputTypeTargetNote。実測と理由はそちらの doc)。
            // MCP は StepExecutor を経由しない別経路なので、ここにも配線が要る。
            //
            // 容器(内側に入力欄がちょうど1つ)は警告して
            // 撃つ(nonInputTypeTargetNote が non-nil)。**そうでない非入力欄(入力欄が0個・
            // 2個以上)は撃つ前に拒否する** —— 警告のまま撃つと、送信ボタンを押してしまった
            // 後で読み返しが失敗し(「検索窓が本物の入力欄へ焦点を渡す形かも」という誤誘導)、
            // in-app ブリッジでは焦点のある**別の**欄へ入って黙って成功扱いになる。
            // 対象そのものが分かっているのだから、ここで一度に断る
            if let priorElement, let elements = lastSnapshots[Self.sessionKey(args)]?.elements {
                SlowCallWatchdog.mark(Self.askingFieldTouchablePhase)
                switch TapTargetGeometry.typeTargetVerdict(priorElement, in: elements) {
                case .textInput:
                    // XCUITest が押せないと答えた欄は撃たずに断る(DSL の type と同じ門。DR-252)。容器は欄ではないので聞かない
                    try await clippedRefTouchRefusal(priorElement, in: lastSnapshots[Self.sessionKey(args)], ref: priorElement.ref,
                                                     operation: "type", driver: typeDriver, args: args, field: true,
                                                     note: verified.note)
                case .containerWithOneField(nil):
                    wrappedField = TypeReadback.sameFrameInput(of: priorElement, in: elements)
                    priorValue = wrappedField.map(TypeReadback.normalizedValue)
                case .containerWithOneField(let warn?):
                    note = note.isEmpty ? " (warning: \(warn))"
                        : note + " (warning: \(warn))"
                case .notATextField:  // 型で言い切れない clickable 等も断る(DSL・ライブ操作より厳しい)
                    throw MCPError(Self.notATextFieldRefusal(priorElement, ref: verified.ref))
                }
            }
        }
        // **replace は文字が空でも clear する**: {replace:true, text:""} や
        // {replace:true, pressEnter:true} は「クリアだけ」「クリア+Enter」を成立させるための
        // 書き方で、スキーマも "Clear the field before typing" と約束している。下の入力分岐
        // (文字が非空のときだけ通る)の内側に置くと、空文字はそこへ一度も入らず黙って
        // 何もしない(スキーマの約束を破る)
        // 消去の後に撮り直した木で引き直した native ref(消去でキーボードが引っ込むと欄が動き、撃つ前の ref は
        // ブリッジに stale-ref で断られる。DSL の `relocateAfterClear` と同じ規律)
        var relocatedNativeRef: Int?
        var relocatedTree: [ElementInfo]?
        // **ref なしの type は、救済の行き先(叩いた容器の中の欄)を消去の前に決める**(DSL の `performClearInputFocused` と同じ順)。
        // 消去を先に撃つと `ref: nil` が焦点の欄 = 前の欄を空にし、その後の救済が別の欄へ打つ
        var rescuedNativeRef: Int?
        var rescuedField: ElementInfo?
        var rescuedFieldTree: [ElementInfo] = []
        // ref なしの手が打つ直前に読んだ木の焦点の欄(消去を打鍵の要求に任せるかの材料)
        var focusedForJoin: (field: ElementInfo, tree: SnapshotResponse)?
        // 打った(消した)直後の生読みの控え。clear-only + Enter は消去後の引き直しの読みをここへ入れ、後段の確かめと同じ木で ref を使う
        var verificationCache: SnapshotResponse??
        // **ref を渡さない手の失敗に前面の SpringBoard アラートを名指しする**(消去の失敗も打鍵の失敗も同じ添え書き = 判定と文言は1箇所)。
        // SystemUIGate の申告は木に載らないので、素の失敗は「焦点が無い」としか言えず、原因がアラートだと気づけないまま撃ち直しがちになる。
        // 元のエラーを抱えたまま返す(MCPError に畳むと、届いたか分からない注記と接続断の案内が出ない)
        func alertAnnotated(_ error: Error, afterClear: String = "") async -> Error? {
            guard let alert = await Self.frontSystemAlert(driver: typeDriver) else { return nil }
            return MCPAnnotatedError(underlying: error, suffix: " — \(alert) is in front of the"
                + " app, which likely explains the missing focus.\(afterClear) Handle it first:"
                + " \(Self.pressSystemAlertAdvice).")
        }
        let clearOnly = content?.isEmpty ?? true
        // 打つ前の木で、焦点が叩いた欄(かアプリが進めた先)にあると読めた回。木を読めなかった回は false のまま
        var focusWasOnTarget = false
        // clear-only の手の ref 無しも救済の判定を通す(DSL の `performClearInputFocused` は救済の欄を消す。素の clearInput(ref: nil) は
        // 焦点の欄 = 前の欄を空にする)
        if content.map({ !$0.isEmpty }) ?? false || (wantsReplace && targetRef == nil) {
            // **`ft_tap(容器)` → ref なし `ft_type` を成立させる**(DSL の `retypeTargetIfUnfocused` と
            // 同じ規律・判定は `InputFocusRescue` を共有)。Android は容器を叩いても前の欄の焦点を
            // 外さないので、ref なし type は**前の欄へ入って「Typed」とだけ返していた**
            // (Pixel 3a。DSL の同じ救済の MCP 版)。払うのは tap の直後の1枚だけ。
            // **生読み**(adoptSnapshot を通さない)= 返る ref は native なのでそのまま撃てる。
            // 入れ先が一意に決まらなければ焦点の欄へ送るが、**焦点が叩いた欄の外に
            // あることは警告に出す**(typedIntoNote の「どこへ入ったか」と対で読める)
            SlowCallWatchdog.mark(Self.checkingFocusPhase)
            // 改行入りも救済する: DSL が改行入りを外すのは、主ドライバ(in-app)の ref を別の typeDriver(XCUITest)へ渡せないため。
            // MCP は木の読みも撃つ手も同じドライバの ref 空間なので外す理由が無い(DSL の typeDriver が無い構成と同じ扱い)
            // 直前のタップが無い手(Enter で次の行へ焦点が移った後など)は、消去を任せられるときだけ読む
            let tapped = lastTapTargets[Self.sessionKey(args)]
            if targetRef == nil, tapped != nil || (wantsReplace && !clearOnly && typeDriver.clearsEmptyFieldWhileTyping),
               let fresh = try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass) {
              focusedForJoin = fresh.elements.first { $0.focused == true }.map { ($0, fresh) }
              let place = tapped.map {
                  InputFocusRescue.place(from: $0, in: fresh, before: treesBeforeLastTap[Self.sessionKey(args)],
                                         typedSinceTap: sessions[Self.sessionKey(args)]?.typedSinceLastTap ?? false)
              }
              switch place {
              case .onTapped?, .movedOn?, .unreported?: focusWasOnTarget = true
              case .elsewhere?, nil: break
              }
              if case .movedOn? = place { lastTapTargets[Self.sessionKey(args)] = nil }
              if let tapped, case .elsewhere(let focused)? = place {
                let focusedName = focused.map(RefGuard.describe)
                if let field = InputFocusRescue.fieldToType(after: tapped, in: fresh.elements, before: treesBeforeLastTap[Self.sessionKey(args)]) {
                    rescuedNativeRef = field.ref
                    rescuedField = field; rescuedFieldTree = fresh.elements
                    focusedForJoin = nil  // 打つ先は焦点の欄ではない
                    note += " (tapping \(RefGuard.describe(tapped)) left input focus"
                        + (focusedName.map { " on \($0)" } ?? " nowhere")
                        + (clearOnly ? ", so the field inside it was cleared instead," : ", so the text was sent to the input field inside it,")
                        + " \(RefGuard.describe(field)))"
                } else if let focused, !InputFocusRescue.focusWasAlreadyThere(
                              before: focusedBeforeLastTaps[Self.sessionKey(args)], after: focused) {
                    // 焦点は叩いた操作が動かした先(検索ボタンが開いた検索欄など)= 意図どおり。警告しない
                    // (入った先は下の typedIntoNote が言う。実測: 「目的地を入力」→ 検索欄で誤った警告が出ていた)
                } else if focused == nil, KeyboardWait.isShown(fresh) {
                    // 焦点が木に出ないがキーボードは出ている(隠し入力欄・OTP)= 届いたか確かめられない形。
                    // 下の noFocusNote が「確かめられない」と言うので、矛盾する警告は出さない
                } else {
                    note += " (warning: tapping \(RefGuard.describe(tapped)) left input focus"
                        + (focusedName.map { " on \($0)" } ?? " nowhere")
                        + ", and no single input field inside the tapped element could be chosen"
                        + (clearOnly ? " — the field that has focus was cleared; pass the field's ref)"
                                     : " — the text went to whichever field has focus; pass the field's ref)")
                }
              }
            }
        }
        // **欄が空と読めた回は消去を省く**(`ReplaceClearSkip`。DR-361。判定・無効スイッチ・安全網は DSL と同じ)。
        // 対象は ref で指した入力欄で、打つ文字があるときだけ(クリアだけの手・ref なしの手は読んだ木が無いので従来どおり消す)
        let skipsReplaceClear = wantsReplace
            && ReplaceClearSkip.skipsClear(profile: executionDefaults(args).fastReplace, step: args["fastReplace"] as? Bool,
                                           text: content ?? "", field: priorElement)
        // 消した欄が木から消えたまま、焦点のある欄へ打つ回(`ClearedFieldRelocation.keepsFocusOffTree`。DSL と同じ判定)
        var typesIntoFocusOffTree = false
        // 消去が「値が残った」で断られ、追記として1回打つ回(`UnemptiedFieldAppend`。DSL と同じ判定)
        var unemptied: (before: ElementInfo, failure: Error)?
        // 打つドライバが消去も引き受ける回は、消去の往復と消えたかの読み直しを撃たない(DSL と同じ判定)
        let joinsReplaceClear = joinsClear && wantsReplace && !skipsReplaceClear
            && ReplaceClearSkip.joinsClear(profile: executionDefaults(args).fastReplace, step: args["fastReplace"] as? Bool,
                                           text: content ?? "", field: priorElement ?? focusedForJoin?.field,
                                           in: priorElement == nil ? focusedForJoin?.tree : lastSnapshots[Self.sessionKey(args)],
                                           named: priorElement != nil, driver: typeDriver)
        if wantsReplace, !skipsReplaceClear, !joinsReplaceClear {
            // ref なしは直前に読んだ木の焦点の欄(古ければ値が一致せず断りのまま)
            let beforeClear = rescuedField ?? priorElement
                ?? lastSnapshots[Self.sessionKey(args)]?.elements.first { $0.focused == true }
            SlowCallWatchdog.mark(Self.clearingFieldPhase)
            // 対象なしの消去の断りは残さない(ft_clear_input と同じ)
            func noteClearMayHaveArrived(_ error: Error) {
                guard let targetRef else { return }
                noteMayHaveArrived(error, "clear \(sentTargetName(ref: targetRef, args: args)) before typing", args: args)
            }
            do {
                do {
                    try await typeDriver.clearInput(ref: rescuedNativeRef ?? targetRef.map { nativeRef($0, args: args) })
                } catch DriverError.staleRef(let detail) where rescuedNativeRef != nil {
                    // 直前のタップで上がるキーボードが欄を動かした。stale-ref は「撃つ前に断った」と確定した断りなので、読み直して1回だけやり直す
                    // (打鍵の側の下の枝と同じ)
                    let reread = try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass)
                    guard let field = rescuedField,
                          let moved = reread.flatMap({ Self.relocateAfterClear(field, in: $0.elements, before: rescuedFieldTree) }) else {
                        throw DriverError.staleRef(detail: detail)
                    }
                    rescuedNativeRef = moved.ref
                    try await typeDriver.clearInput(ref: moved.ref)
                }
            } catch {
                // ref 無しの消去が前面のアラートで断られた形(ランナーの 422「nothing has keyboard focus」)は、打鍵の失敗と同じにアラートを名指しする
                if (rescuedNativeRef ?? targetRef) == nil, let annotated = await alertAnnotated(error) { throw annotated }
                // 「消え残り」の 422 は ft_clear_input と同じ確かめを通す(`emptyRefusalResolution`。43周目 ilocal F1: CMP の
                // 検索バーで空にできていたのに断った)。OCR は fmAndVision: true のときだけ・使わなかった事実は文に添える
                var answer: ClearResidualCheck.Answer?
                if Self.isEmptyRefusal(error), args["fmAndVision"] as? Bool == true {
                    // 救済の欄を消したときは、その欄を読む(焦点の欄 = 前の欄を読むと取り違える)
                    let before = rescuedField ?? priorElement
                    answer = await ClearResidualCheck.read(typeDriver, residual: nil) { snap in
                        before.flatMap { ClearedFieldRelocation.matchFocused($0, in: snap) } ?? snap.elements.first { $0.focused == true }
                    }
                }
                switch Self.emptyRefusalResolution(error, answer: answer) {
                case .cleared(let clearedNote): note += clearedNote
                case .refused(let enriched):
                    guard let fresh = try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass),
                          let field = UnemptiedFieldAppend.target(before: beforeClear, in: fresh.elements,
                                                                  typed: content ?? "") else {
                        noteClearMayHaveArrived(error)
                        throw enriched
                    }
                    unemptied = (field, enriched)
                    if rescuedNativeRef == nil, priorElement != nil { relocatedNativeRef = field.ref }
                case .notEmptyRefusal:
                    noteClearMayHaveArrived(error)
                    throw error
                }
            }
            if unemptied == nil, let priorElement, !clearOnly || wantsEnter {
                // clear-only は Enter を撃つ前に欄へ焦点を合わせる手(tap)の ref が要るときだけ引き直す。Enter が無ければ消去で手は完了
                // (消えたかの確かめは下の `replaceVerificationNote`)で、読み・引き直しの失敗で消去済みの手を赤にしない。
                // 消去の後に断る形は、消した事実を下書きに残してから断る(`recordClearIfClearOnly`)
                func recordClearIfClearOnly() {
                    if clearOnly {
                        recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: "",
                                          replace: true, fastReplace: args["fastReplace"] as? Bool)
                    }
                }
                let notTyped = clearOnly ? "Enter was not pressed" : "nothing was typed"
                let nextStep = clearOnly ? "ft_snapshot, then ft_type with pressEnter: true and no text on the field" : "ft_snapshot and ft_type the new text"
                // 生読み(adoptSnapshot を通さない = 世代・settle-lite の基準を壊さない)。返る ref は native
                // **読みの失敗は「欄が見つからない」に化けさせない**: 消去は済んでいて、読めなかっただけ(接続断・503・422)。
                // 元のエラーを抱えたまま投げる = dispatcher が接続断の案内(届いたか分からない等)を足せる
                func readAfterClear() async throws -> SnapshotResponse {
                    do { return try await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass) }
                    catch {
                        recordClearIfClearOnly()
                        throw MCPAnnotatedError(underlying: error, suffix: " — replace: the field was cleared\(note), then reading the"
                            + " screen failed, so \(notTyped). Once the driver answers again, \(nextStep)")
                    }
                }
                SlowCallWatchdog.mark(Self.readingAfterClearPhase)
                var afterClear: SnapshotResponse? = try await readAfterClear()
                var refoundField = afterClear.flatMap { Self.relocateAfterClear(priorElement, in: $0.elements, before: treeBeforeType) }
                // キーボードが上がってページが欄まで送られる途中の読みは欄を持たない(Android の WebView)。引けなかった回だけ、間を置いて読み直す(DSL も同じ)
                for _ in 0..<Self.changeSettleRereads where refoundField == nil {
                    try await Task.sleep(nanoseconds: UInt64(max(0, settleWaitSeconds) * 1_000_000_000))
                    afterClear = try await readAfterClear()
                    refoundField = afterClear.flatMap { Self.relocateAfterClear(priorElement, in: $0.elements, before: treeBeforeType) }
                }
                if refoundField == nil, let shown = afterClear, KeyboardWait.isShown(shown),
                   (try? await closeKeyboardWithoutEnter(typeDriver, args: args)) == .closed {
                    // キーボードが欄を押し下げて木から消す形(横向き・全画面 IME・CMP)。DSL と同じく閉じて一度だけ引き直す
                    afterClear = try await readAfterClear()
                    refoundField = afterClear.flatMap { Self.relocateAfterClear(priorElement, in: $0.elements, before: treeBeforeType) }
                    if refoundField != nil {
                        note += " (closed the keyboard — the field was not on the screen while it was up)"
                    }
                }
                // 焦点の別の欄まで消えていないか(DSL の performClearInput と同じ判定)
                if let after = afterClear,
                   let other = TypedInputVerdict.otherInputCleared(target: priorElement, before: treeBeforeType, after: after.elements) {
                    note += " — warning: " + TypedInputVerdict.clearedOtherInputMessage(other)
                }
                if refoundField == nil, !clearOnly,
                   ClearedFieldRelocation.keepsFocusOffTree(try await readAfterClear(), driver: typeDriver) {
                    typesIntoFocusOffTree = true
                    note += " (\(ClearedFieldRelocation.typedOffTreeNote))"
                }
                if !typesIntoFocusOffTree {
                    guard let refound = refoundField else {
                        recordClearIfClearOnly()
                        throw MCPError("the field was cleared for replace:\(note), but it could not be found on the screen afterwards"
                            + " (\(notTyped)) — \(clearOnly ? nextStep : "ft_snapshot, then ft_type the new text")")
                    }
                    relocatedNativeRef = refound.ref
                    relocatedTree = afterClear?.elements
                    // この木を後段の確かめの控えにする(別の生読みを挟むとブリッジの ref の表が作り直され、`relocatedNativeRef` が古くなる)
                    if clearOnly { verificationCache = .some(afterClear) }
                }
            }
        }
        // 空にできなかった回(`unemptied`)は、後の失敗文で「消した」と言わない
        let clearedFact = unemptied == nil ? "the field was cleared" : "the field could not be emptied"
        let alreadyClearedFact = unemptied == nil ? "the field had already been cleared" : "the field could not be emptied"
        // 救済の行き先の欄を消したら、消去でキーボードが引っ込んで欄が動きうるので、撃つ前に生読みで引き直す。
        // **引けなければ撃たずに断る**(救済の木の ref のまま撃つと、番号のずれた別の要素へ打つ = MN-92.4。ref ありの置き換えと同じ)
        if wantsReplace, let rescuedField, rescuedNativeRef != nil, !clearOnly {
            let reread: SnapshotResponse
            do { reread = try await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass) }
            catch {
                throw MCPAnnotatedError(underlying: error, suffix: " — replace: \(clearedFact)\(note), then reading the"
                    + " screen failed, so nothing was typed. Once the driver answers again, ft_snapshot and ft_type the new text")
            }
            guard let moved = Self.relocateAfterClear(rescuedField, in: reread.elements, before: rescuedFieldTree) else {
                throw MCPError("replace: \(clearedFact)\(note), and it could not be found on the screen afterwards"
                    + " (nothing was typed) — ft_snapshot, then ft_type the new text")
            }
            rescuedNativeRef = moved.ref
        }
        // ref なしで救済先も決まらないまま置き換えた回は、焦点の欄を消した(どの欄かは打った後の読みで言う)
        if wantsReplace, unemptied == nil, !joinsReplaceClear, targetRef == nil, rescuedNativeRef == nil {
            note += " (replace: no field was named, so the field that has focus was cleared — pass the field's ref to name it)"
        }
        // 打った後の照合(secure の数・改行の宛先・replace / 追記の読み返し・ref なしの入った先)は打った直後の**生読み**を見る
        // (adoptSnapshot を通さない = 世代を進めない。照合で赤なら読み手へ返さない木なので採らない)。
        // snapshotAfter はこの読みから始める(`snapshotAfterBody(firstRead:)`。同じ木を2回読まない)—— 採るのは
        // `recordInteraction` の後 = 世代に「打った後」の操作回数が刻まれる(先に採ると、その木の ref が打つ前の木の ref に見え、
        // 次の ref 操作が自分の操作による変化を断る)。読んだ後に画面を触った回(Enter・欄へのタップ)は渡さない
        func verificationSnapshot() async -> SnapshotResponse? {
            try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass)
        }
        var touchedAfterVerificationRead = false
        // 同じ手の中で複数の判定(secure の数・改行の宛先・replace / 追記の読み返し)が読むので1回だけ読む(控えは上で宣言)
        func cachedVerification() async -> SnapshotResponse? {
            if let cached = verificationCache { return cached }
            let read = await verificationSnapshot()
            verificationCache = .some(read)
            return read
        }
        // **検証の読み直し(verificationSnapshot)が新しい世代を採る前に、ref の解決と再現セレクタを済ませる**:
        // 後で nativeRef / reproductionNote を呼ぶと新世代の base / 木で引くので、別の番号を撃ち、注記も消える
        let nativeTargetRef = targetRef.map { nativeRef($0, args: args) }
        let typedSelector = targetRef.map { reproductionNote(resolvedRef: $0, args: args) } ?? ""
        // 包み(id を載せた入れ物)を指した type は、中の欄の ref へ打つ(DSL と同じ `typeRefElement`)。`elements` = その ref を引いた木
        let bridgeRetaps = typeDriver.retapsFocusedFieldWithoutPriorTap
        let isAndroidDriver = Self.platformName(args) == "android"
        func typeFieldRef(_ element: ElementInfo, in elements: [ElementInfo]) -> Int {
            TapTargetGeometry.typeRefElement(element, in: elements, isAndroid: isAndroidDriver,
                                             bridgeRetapsFocused: bridgeRetaps).ref
        }
        let nativeTypeTargetRef = priorElement.map { prior in
            let ref = typeFieldRef(prior, in: treeBeforeType)
            return ref == prior.ref ? nativeTargetRef : nativeRef(ref, args: args)
        } ?? nativeTargetRef
        // 消去の後に引き直した欄(native の ref)に掛けた、実際に打つ ref
        var relocatedTypeRef = relocatedNativeRef
        if let relocated = relocatedNativeRef, priorElement != nil, let tree = relocatedTree,
           let element = tree.first(where: { $0.ref == relocated }) {
            relocatedTypeRef = typeFieldRef(element, in: tree)
        }
        if let content, !content.isEmpty {
            // targetRef はセッション ref。ブリッジへ渡す直前にだけ native へ戻す
            var resolvedTypeRef = typesIntoFocusOffTree ? nil : rescuedNativeRef ?? relocatedTypeRef ?? nativeTypeTargetRef
            let keyboardBeforeType = lastSnapshots[Self.sessionKey(args)]
            // 事後の照合の「打つ前」(`TypedInputCheck`。DSL と同じ入口)。ref なしは前の数が要る形だけ打つ直前に木を読む
            let typedPrior: TypedInputCheck.Prior
            // 追記が置き換えになったかの判定(`AppendOverwrite`)の「打つ前の欄」。対象なしの追記は、焦点の欄を打つ直前の木で控える(DSL と同じ)
            var appendBefore = wantsReplace ? nil : rescuedField ?? priorElement
            func soleFocused(_ tree: SnapshotResponse?) -> ElementInfo? {
                let focused = tree?.elements.filter { $0.focused == true } ?? []
                return focused.count == 1 ? focused[0] : nil
            }
            SlowCallWatchdog.mark(Self.readingBeforeTypingPhase)
            if let priorElement {
                typedPrior = TypedInputCheck.Prior(target: priorElement, priorValue: priorValue ?? "", replace: wantsReplace,
                                                   treeBefore: treeBeforeType)
            } else if TypedInputCheck.needsPriorRead(text: content, isAndroid: Self.platformName(args) == "android") {
                // 救済の欄へ打つ回は、この読みの失敗を「読めなかっただけ」として握りつぶさない(撃つ ref をこの木から引き直すため)
                let alreadyCleared = wantsReplace ? "replace: \(alreadyClearedFact), and " : ""
                var before: SnapshotResponse?
                if rescuedField != nil {
                    do { before = try await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass) }
                    catch {
                        throw MCPAnnotatedError(underlying: error, suffix: "\(note) — \(alreadyCleared)reading the screen again failed, so nothing was typed."
                            + " Once the driver answers again, ft_snapshot and ft_type the new text")
                    }
                } else {
                    before = try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass)
                }
                typedPrior = TypedInputCheck.Prior(focusedIn: before?.elements)
                if !wantsReplace, appendBefore == nil { appendBefore = soleFocused(before) }
                // この読みでブリッジの ref の表が作り直されるので、救済の ref はこの木から引き直す(古い木の ref で撃たない)
                if let rescuedField, rescuedNativeRef != nil {
                    guard let moved = before.flatMap({ Self.relocateAfterClear(rescuedField, in: $0.elements, before: rescuedFieldTree) }) else {
                        throw MCPError("the input field inside the tapped element could not be found on the screen after reading it again\(note)"
                            + " (\(wantsReplace ? "\(alreadyClearedFact), and " : "")nothing was typed) — ft_snapshot, then ft_type with the field's ref")
                    }
                    resolvedTypeRef = moved.ref
                }
            } else {
                typedPrior = TypedInputCheck.Prior(focusedIn: nil)
                if !wantsReplace, appendBefore == nil {
                    appendBefore = soleFocused(try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass))
                }
            }
            var bridgeReadTheFieldBack = false
            // 残りが続く欄へ移ったとランナーが確かめた回。欄1つの値と打った全文を比べる下の照合は、入った文字を「入っていない」と言う
            var carriedOn = false
            SlowCallWatchdog.mark(Self.sendingTextPhase)
            do {
                do {
                    try await TypeClearFirstScope.$leftoverSeen.withValue(leftLeftover) {
                        try await TypeClearFirstScope.typing(clearFirst: joinsReplaceClear, returnFollows: wantsEnter, replacing: wantsReplace, with: typeDriver) {
                            try await typeDriver.type(ref: resolvedTypeRef, text: content)
                        }
                    }
                } catch DriverError.staleRef(let detail) where (relocatedTypeRef != nil && resolvedTypeRef == relocatedTypeRef)
                    || (rescuedNativeRef != nil && resolvedTypeRef != nil) {
                    // 消去の後に引いた欄が撃つ瞬間にまた動いた(キーボードの出入りで y が往復するアラートの欄)。
                    // stale-ref は「撃つ前に断った = 届いていない」と確定している断りなので、読み直して一度だけ撃ち直してよい
                    // 救済の欄(対象なし)も同じ: 欄をタップして上がったキーボードで動く
                    let reread = try? await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass)
                    let again = (priorElement ?? rescuedField).flatMap { field in reread.flatMap { Self.relocateAfterClear(field, in: $0.elements, before: priorElement == nil ? rescuedFieldTree : treeBeforeType) } }
                    // 消去の直後はまだ木にあった欄が、せり上がるキーボードで木から消えた形(上の `typesIntoFocusOffTree` と同じ)
                    let offTree = again == nil && relocatedTypeRef != nil
                        && reread.map { ClearedFieldRelocation.keepsFocusOffTree($0, driver: typeDriver) } == true
                    guard let reread, again != nil || offTree else {
                        throw DriverError.staleRef(detail: wantsReplace ? "the field moved again after it was cleared" : detail)
                    }
                    if offTree { note += " (\(ClearedFieldRelocation.typedOffTreeNote))" }
                    try await TypeClearFirstScope.typing(clearFirst: false, replacing: wantsReplace, with: typeDriver) {
                        try await typeDriver.type(ref: again.map { typeFieldRef($0, in: reread.elements) }, text: content)
                    }
                }
                // XCUITest ランナーが打ち直した事実(OKResponse.note)を返答に載せる
                let bridgeTypeNote = Self.driverFallbackNote(typeDriver)
                note += bridgeTypeNote
                carriedOn = typeDriver.lastActionNote?.contains(TypeReadback.carriedOnNote) == true
                // Android の改行を含まない type の注記は、注入器が焦点の欄を読み返せた後にだけ付く(`InputInjector` の `truncationNote` / `noKeyboardInputNote` / `offKeyboardNote`)= 焦点の欄を掴めている
                // (改行を含むと `AndroidDriver.innerNewlineNote` も来る)
                bridgeReadTheFieldBack = !bridgeTypeNote.isEmpty && Self.platformName(args) == "android" && !content.contains("\n")
                // 出現待ちは次の ref 操作の撮り直しで払う(verifiedRef。DSL の pendingTypeKeyboard と同じ = 読みを足さない)
                pendingTypeKeyboardChecks[Self.sessionKey(args)] = PendingTypeKeyboardCheck(
                    before: keyboardBeforeType, typedNewline: content.hasSuffix("\n"))
            } catch is ClearFirstRefused {
                // 何も送られていないと確定している断り。読み直しから1回だけやり直す(元の ref のまま = 付け替えの注記と記録を作り直す)
                return try await ftType(args, joinsClear: false)
            } catch {
                let mayHaveArrived = noteMayHaveArrived(error, "type \"\(content)\"" + (targetRef.map { " into \(sentTargetName(ref: $0, args: args))" } ?? ""),
                                                        args: args, keepsTapMemory: targetRef == nil && !content.contains("\n"))
                // 届いたか分からない回: 焦点が叩いた欄にあったなら、次に別の欄へ移っていれば届いてアプリが進めた先。
                // それ以外(救済で撃った・木を読めなかった)は数えない(届いていなければ、前の欄に残った焦点を進んだ先と読む)
                if mayHaveArrived, targetRef == nil, focusWasOnTarget { sessions[Self.sessionKey(args)]?.typedSinceLastTap = true }
                // **ref なしで撃った失敗だけ**、前面の SpringBoard アラートを名指しする
                // 一発物の照会を添える(SystemUIGate の申告は木に載らないので、素の失敗は
                // 「焦点が無い」としか言えず、原因がアラートだと気づけないまま撃ち直しがちになる)。
                // target が無い形なので systemAlertGate(要素前提)ではなく frontSystemAlert を使う
                if resolvedTypeRef == nil {
                    // 消去は済んでいる(replace)なら、消した事実と、届いたか分からない手なら入っているかもしれない旨も言う
                    var afterClear = ""
                    if wantsReplace, !skipsReplaceClear, !joinsReplaceClear, unemptied == nil {
                        afterClear = " The field had already been cleared (replace)"
                            + ((error as? DriverError)?.deliveryIsUnknown == true
                                ? ", and the new text may already have been typed (fully or in part)." : ".")
                    }
                    if let annotated = await alertAnnotated(error, afterClear: afterClear) { throw annotated }
                }
                if wantsReplace, skipsReplaceClear || joinsReplaceClear {
                    // 消去は省いた(欄は空と読めていた)ので「消去は済んでいる」とは言わない。届いたか分からない手だけ読み直しを案内する
                    if (error as? DriverError)?.deliveryIsUnknown == true {
                        throw MCPAnnotatedError(underlying: error,
                                                suffix: " — replace: \(joinsReplaceClear ? "the field read as empty" : "clearing was skipped (the field read as empty)"), and the new text may already"
                                                    + " have been typed (fully or in part) — ft_snapshot to read the field before typing again")
                    }
                    throw error
                }
                if wantsReplace, unemptied == nil {
                    // 失敗の文言は「何も送っていない」だが、replace の消去は済んでいる(欄は空)
                    // 接続が応答の途中で切れた手(bridgeUnreachable)は打鍵が届いている/途中まで入っていることがある
                    // (実測: 「cleared before this failure」だけだと、欄に全文が入っていたのに空と読める)
                    let maybeTyped = (error as? DriverError)?.deliveryIsUnknown == true
                    throw MCPAnnotatedError(underlying: error,
                                            suffix: maybeTyped
                                                ? " — replace: the field had already been cleared before this failure, and the"
                                                    + " new text may already have been typed (fully or in part) — ft_snapshot to read the field before typing again"
                                                : " — replace: the field had already been cleared before this failure")
                }
                throw error
            }
            // **ref を渡したときだけ読み返しで検証される**。iOS の XCUITest ランナーは
            // ref から対象を引けたときだけ TypeReadback の resend/deleteExcess を回し、
            // 引けない(= ref なし)ときは無検証の `typeText` へ落ちて OK を返す。
            // Android は焦点ノードを読み返すので ref なしでも検証される。
            // **ref なしは replace でもここで読む**(既定が置き換えなので普通の「tap → type」がこの形)。入った欄の名指し(typedIntoNote)と
            // F1 の抑制を通す。読みは1回(`verificationCache`)で、下の replaceVerificationNote も同じ木を使う = 二重に払わない
            SlowCallWatchdog.mark(Self.readingWhereTextWentPhase)
            if targetRef == nil {
                // **注意書きで済ませず、ここで確かめる**: iOS の XCUITest ランナーは ref から
                // 対象を引けたときだけ TypeReadback を回すので、ref なしは無検証で OK が返る。
                // 木は `focused` を持っているのだから、撮り直して**どこへ入ったか**を名指しできる。
                // **Android も払う**(焦点ノードの読み返しだけでは「焦点のある欄に入った」しか
                // 言えず、**それが別の欄だった**ことを言えない = F13)。
                // **生読み(adoptSnapshot を通さない)**: この読みは入力という操作の**後**に
                // 撮っているので、freshSnapshot 経由だと lastSnapshots[key] を上書きし、
                // 続く snapshotAfterBody の settle-lite 基準(操作前の木のつもり)が
                // 操作後の木になってしまい「変化なし」と誤報する
                let rawAfterType = try? await typeDriver.snapshot(
                    bypassingCache: typeDriver.supportsCacheBypass)
                verificationCache = .some(rawAfterType)
                // 注入器が欄を読み返せたなら、木に焦点が無くても「どこにも行っていないかも」とは言わない(41周目 phys F1。DSL と同じ)
                if !carriedOn, !(bridgeReadTheFieldBack && rawAfterType.map { $0.elements.contains { $0.focused == true } } == false) {
                    note += await Self.typedIntoNote(driver: typeDriver, expected: content,
                                                     snapshot: rawAfterType)
                }
            }
            // **secure 欄の文字数・改行入りの宛先の照合**(判定は DSL と共有 = `TypedInputVerdict`)。ref あり / なしとも。
            // 打った文字は既に届いているので、失敗にしても撃ち直しは勧めない
            let isAndroidTarget = Self.platformName(args) == "android"
            SlowCallWatchdog.mark(Self.checkingTypedTextPhase)
            if let unemptied {
                let after = await cachedVerification().flatMap { TypeReadback.match(of: unemptied.before, in: $0.elements) }
                guard UnemptiedFieldAppend.holdsOnlyTyped(after, typed: content) else {
                    recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                      replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                    throw MCPAnnotatedError(underlying: unemptied.failure,
                                            suffix: " — \(UnemptiedFieldAppend.typedButNotHeldFact)")
                }
                note += " (replace: \(UnemptiedFieldAppend.typedNote))"
            }
            if TypedInputCheck.needsAfterRead(prior: typedPrior, text: content, isAndroid: isAndroidTarget),
               let fresh = await cachedVerification(),
               let failure = TypedInputCheck.failure(prior: typedPrior, text: content, isAndroid: isAndroidTarget,
                                                     after: fresh.elements) {
                recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                  replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                throw MCPError(failure + " (the text was already sent; ft_snapshot shows the field — do not type it again blindly)")
            }
            // **追記が置き換えになった回は赤**(判定は DSL と共有 = `AppendOverwrite`。読みは下の追記の読み返しと同じ1枚)
            if let appendBefore, AppendOverwrite.wantsCheck(before: appendBefore, typed: content),
               let fresh = await cachedVerification(),
               let field = TypeReadback.match(of: appendBefore, in: fresh.elements),
               AppendOverwrite.replaced(before: appendBefore, typed: content, after: field) {
                recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                  replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                throw MCPError("replace: false appends, but the field's earlier content"
                    + " \"\(SnapshotRenderer.truncate(TypeReadback.normalizedValue(of: appendBefore), 30))\" is gone: it now reads only the typed text"
                    + " (the app or the OS replaced it, e.g. the focusing tap selected a word). The text was already sent;"
                    + " ft_snapshot shows the field — do not type it again blindly")
            }
            switch await untakenTextVerdict(typeDriver, text: content, args: args) {
            case .emptyButAppReacted:
                note += " (warning: the app itself says this field is empty now, although the screen tree reports the typed text as its value —"
                    + " the app either filtered the input (e.g. a digits-only field) or took it and emptied the field; check the rest of the screen)"
            case .taken, .unknown: break
            case .untaken:
                recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                  replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                throw MCPError(TypedEchoOCRCheck.nothingTakenFailure)
            }
            if skipsReplaceClear, let priorElement {
                // **安全網(失敗経路だけ)**: 空と読んで消去を省いたが、打った後に打った文字列のほかの中身があった = 判定が誤っていた。
                // 消してから全文を打ち直す(1回まで。DSL の `retypeAfterSkippedClear` と同じ)。
                // 読めない・欄を引けないときは確かめていない事実を注記に残す(DSL の `replace-clear-skip-unverified` と同じ。合否は変えない)
                if let fresh = await cachedVerification(),
                   let field = TypeReadback.match(of: priorElement, in: fresh.elements),
                   !TypeReadback.isMaskedInput(field) {
                    if ReplaceClearSkip.holdsExtraContent(fieldValue: TypeReadback.normalizedValue(of: field), typed: content) {
                        SlowCallWatchdog.mark(Self.clearingFieldPhase)
                        // 以降の失敗は「消去を省いて1回打った後」の手 = 他の失敗の経路に倣い、記録と事実の添え書きを付けて投げる
                        let safetyNetFailureSuffix = " — replace: clearing was skipped (the field read as empty), the text was typed once, and"
                            + " the field then held other content; clearing it and typing again did not complete — ft_snapshot to read the field"
                        func failSafetyNet(_ error: Error) -> Error {
                            recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                              replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                            return MCPAnnotatedError(underlying: error, suffix: safetyNetFailureSuffix)
                        }
                        let reread: SnapshotResponse
                        let refound: ElementInfo
                        do {
                            // `field` は生読み(typeDriver.snapshot)から引いたので ref はもう native(nativeRef を通すと世代の base を二重に足す)
                            try await typeDriver.clearInput(ref: field.ref)
                            reread = try await typeDriver.snapshot(bypassingCache: typeDriver.supportsCacheBypass)
                        } catch { throw failSafetyNet(error) }
                        guard let found = Self.relocateAfterClear(priorElement, in: reread.elements, before: treeBeforeType) else {
                            recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                              replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                            throw MCPError("replace read the field as empty and skipped clearing it, but it held other content after typing;"
                                + " after emptying it the field could not be found on the screen (nothing was typed again) —"
                                + " ft_snapshot, then ft_type the new text")
                        }
                        refound = found
                        // 消え残りなら打ち直さない(DSL の `performClearInput` と同じ。重ねて打つと連結になる)
                        if !TypeReadback.normalizedValue(of: refound).isEmpty {
                            recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                                              replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool, failure: Self.typedButNotVerified)
                            throw MCPError("replace read the field as empty and skipped clearing it, but it held other content after typing;"
                                + " clearing it left \"\(TypeReadback.normalizedValue(of: refound))\" in the field, so nothing was typed again —"
                                + " ft_snapshot shows the field (use fastReplace: false to always clear first)")
                        }
                        do {
                            try await TypeClearFirstScope.typing(clearFirst: false, replacing: true, with: typeDriver) {
                                try await typeDriver.type(ref: refound.ref, text: content)
                            }
                        } catch { throw failSafetyNet(error) }
                        verificationCache = nil
                        note += " (replace: the field read as empty so clearing was skipped, but it held other content after typing — cleared it and typed again)"
                        if let again = await cachedVerification(),
                           let field2 = TypeReadback.match(of: priorElement, in: again.elements),
                           ReplaceClearSkip.holdsExtraContent(fieldValue: TypeReadback.normalizedValue(of: field2), typed: content) {
                            // 消してから打った後に残る中身はアプリが足したもの(整形)。DSL の `replaceClearSkipExtraKept` と同じ扱いで通す
                            note += " (the field still held more than the typed text after clearing it and typing again, so the extra content is taken as"
                                + " added by the app (formatting))"
                        }
                    }
                } else {
                    note += " (replace: the field read as empty so clearing was skipped, but the field could not be read again after"
                        + " typing, so it was not checked that nothing else was left in it — fastReplace: false always clears first)"
                }
            }
            if wantsReplace {
                // **無条件の「replaced」を断言しない**: clearInput → type の後、
                // 読み返しなしで無条件に付けていた。in-app iOS の UIKit 経路は検証なしで YES を
                // 返すので、clear が効いていなくても(旧値の後ろに新しい文字が連結されても)
                // 「replaced」と嘘をつく。読み返して期待どおり/マスクで検証不能/旧値残存/
                // 読めないの4形に分ける(replaceVerificationNote)
                // ref なしで焦点の欄が木に無いときの「どこへも入っていないかも」は typedIntoNote(F1 の抑制つき)が言い済み
                // = ここで二重に、しかも抑制を外して言わない。焦点の欄が読めたときだけ、置き換わったか(旧値の連結)を見る
                let fresh = await cachedVerification()
                if unemptied == nil, !carriedOn,
                   targetRef != nil || rescuedField != nil || fresh?.elements.contains(where: { $0.focused == true }) == true {
                    note += Self.replaceVerificationNote(target: rescuedField ?? wrappedField ?? priorElement, expected: content, fresh: fresh)
                }
            } else if !carriedOn, let prior = priorValue, !prior.isEmpty {
                // **予告ではなく観測**(appendVerificationNote の doc に witness)
                note += Self.appendVerificationNote(target: wrappedField ?? priorElement, typed: content,
                                                    prior: prior,
                                                    fresh: await cachedVerification())
            }
        } else {
            // **clear-only({replace:true, text:"" or 省略})も無条件に「cleared」と断言しない**
            //: 読み返して期待どおり(空)/マスク/残存の3形に分ける
            // (replaceVerificationNote は expected 空でこの3形を返す)
            // 消した後の確かめ。Enter 付きなら上の引き直しの読みと同じ木(`verificationCache`)を使う = ref の表が作り直されない
            if wantsReplace {
                note += Self.replaceVerificationNote(
                    target: rescuedField ?? wrappedField ?? priorElement, expected: "", fresh: await cachedVerification())
            }
            // **焦点を合わせる tap は Enter を撃つときだけ**(Enter が無ければ消去で手は完了)。押す ref は消去後の読みの木から引き直した値
            if wantsEnter, let nativeTargetRef, let ref = targetRef {
                let nativeTarget = relocatedNativeRef ?? nativeTargetRef
                // 入力せず Enter だけ撃つときも、対象が指定されていればフォーカスを立ててから。
                // **タップの直後に撃たない**(下の awaitFocus): 直前に別の欄へ入力していると
                // フォーカスの移動が間に合わず、Enter が**前の欄**へ飛んで黙って何も起きない
                // (Android で観測。ime カウンタが増えなかった)
                SlowCallWatchdog.mark(Self.focusingFieldPhase)
                touchedAfterVerificationRead = true
                do { try await typeDriver.tap(ref: nativeTarget) }
                catch {
                    let focusingTap = "tap \(sentTargetName(ref: ref, args: args)) to focus it for Enter"
                    guard wantsReplace else {  // Enter だけの手は消していない
                        noteMayHaveArrived(error, focusingTap, args: args)
                        throw error
                    }
                    // 消去は済んでいる = 下書きにも消した手を残す(Enter はまだ撃っていない)
                    recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: "",
                                      replace: true, fastReplace: args["fastReplace"] as? Bool)
                    noteMayHaveArrived(error, focusingTap, args: args)
                    throw MCPAnnotatedError(underlying: error, suffix: " — replace: the field was cleared\(note), then the tap that"
                        + " focuses it for Enter failed, so Enter was not pressed. ft_snapshot, then ft_type with pressEnter: true"
                        + " and no text on the field")
                }
                // Enter だけの手も、欄を叩いた事実を下書きに残す(`pressEnter()` だけだと、シナリオは焦点のある別の欄で確定する)
                if !wantsReplace { recordInteraction(action: "tap", resolvedRef: ref, args: args) }
                note += await awaitFocus(ref: ref, driver: typeDriver, args: args)
            }
        }
        // 入力欄も**セレクタで再現できないと書けない**(E)。ref を渡さない
        // (フォーカス任せの)呼び方では対象が確定しないので黙る
        // 空文字で消した手(`text: ""` の置き換え)も記録する(DSL の `type("")` = 欄を空にする、と同じ動き。落とすと下書きから消去が消える)
        // text を省いた `{replace: true, pressEnter: true}` も欄を消した手なので、`text: ""` と同じに残す
        if content == nil, wantsReplace {
            recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: "",
                              replace: true, fastReplace: args["fastReplace"] as? Bool)
        } else if let content, !content.isEmpty || wantsReplace {
            recordInteraction(action: "type", resolvedRef: targetRef, args: args, text: content,
                              replace: wantsReplace, fastReplace: args["fastReplace"] as? Bool)
        }
        guard wantsEnter else {
            let afterBody = await snapshotAfterBody(args, outsideTheAppTree: false,
                                                    firstRead: touchedAfterVerificationRead ? nil : verificationCache ?? nil)
            return text("Typed: \"\(content ?? "")\"\(note)\(typedSelector)"
                + waitForWithoutSnapshotAfterNote(args)
                + afterBody)
        }
        SlowCallWatchdog.mark(Self.pressingEnterPhase)
        let clearOnlyMove = clearOnly && wantsReplace
        do {
            try await typeDriver.pressEnter()
            recordInteraction(action: "pressEnter", resolvedRef: nil, args: args)
        } catch {
            // 印なしで残すと、案内どおり Enter を撃ち直した下書きが2回確定する
            if !noteMayHaveArrived(error, "pressEnter", args: args) {
                recordInteraction(action: "pressEnter", resolvedRef: nil, args: args, failure: error.localizedDescription)
            }
            // 文字は既に届いている(撃ち直すと二重に入る)ので、入力済みを先に言って Enter の失敗だけを分ける
            if clearOnlyMove {
                throw MCPError("Cleared the field" + note + typedSelector + " — Enter was not delivered: "
                    + error.localizedDescription + " (the clear was already sent — ft_snapshot shows the field, its value and"
                    + " its focus; if it reads empty, call ft_type with pressEnter: true and no text on the field,"
                    + " or ft_tap the field first)")
            }
            let typedPart = content.map { "Typed: \"\($0)\"" } ?? "Nothing was typed"
            throw MCPError(typedPart + note + typedSelector + " — the text was typed, but Enter was not delivered: "
                + error.localizedDescription + " (the text was already sent — do not type it again; ft_snapshot"
                + " shows the field and its focus, then call ft_type with pressEnter: true and no text on the field,"
                + " or ft_tap the field first)")
        }
        return text((content.map { "Typed: \"\($0)\" and pressed Enter" } ?? "Pressed Enter")
            + note + typedSelector + waitForWithoutSnapshotAfterNote(args)
            + (await snapshotAfterBody(args, outsideTheAppTree: false)))
    }

    /// 消去の後の木で、消した欄と同じ欄を引き直す(nil = 撃たない)。判定は DSL と共有(`ClearedFieldRelocation.relocate`。
    /// MCP は ref 指定なのでロケータを持たない)
    static func relocateAfterClear(_ element: ElementInfo, in elements: [ElementInfo], before: [ElementInfo]) -> ElementInfo? {
        ClearedFieldRelocation.relocate(element, in: elements, before: before)
    }

    enum EmptyRefusalResolution {
        case notEmptyRefusal
        case refused(Error)
        case cleared(note: String)
    }

    /// 消去の途中で欄が消えた失敗を、起こしたアプリのプロセスが居ないと確かめられた回だけ言い換える(ランナーの文は
    /// web view の読み直しを挙げる)。確かめは失敗の経路でだけ。判定は DSL と共有
    func namingExitedAppOnClear(_ args: [String: Any],
                                run: ([String: Any]) async throws -> [[String: Any]]) async throws -> [[String: Any]] {
        do {
            return try await run(args)
        } catch {
            let cause = (error as? MCPAnnotatedError)?.underlying ?? error
            guard FieldClearRefusal.isFieldWentAway(cause),
                  let bundleID = launchedBundleIDs[Self.sessionKey(args)],
                  let probe = (try? await driver(args)) as? AppProcessAnswering,
                  await probe.appProcessRunning(bundleID: bundleID) == false else { throw error }
            throw MCPError("the app \(bundleID) is not running (checked after the field disappeared during the clear);"
                + " nothing was typed. ft_launch \(bundleID) to start it again")
        }
    }

    static func isEmptyRefusal(_ error: Error) -> Bool {
        guard case DriverError.badResponse(422, let body) = error else { return false }
        return body.hasPrefix(ClearResidualCheck.runnerEmptyRefusalPrefix)
    }

    /// XCUITest ランナーの 422「could not empty the field」の扱い。`answer` nil = 画面で確かめていない(OCR は fmAndVision: true のときだけ)。
    /// 描かれていなければ通す(DSL と同じ判定)・それ以外は同じ 422 のまま本文に確かめた事実か確かめなかった理由を足す
    static func emptyRefusalResolution(_ error: Error, answer: ClearResidualCheck.Answer?) -> EmptyRefusalResolution {
        guard case DriverError.badResponse(422, let body) = error, body.hasPrefix(ClearResidualCheck.runnerEmptyRefusalPrefix) else {
            return .notEmptyRefusal
        }
        guard let answer else {
            return .refused(DriverError.badResponse(status: 422, body: body + emptyRefusalNotCheckedFact))
        }
        if answer.residual != nil, answer.notDrawn {
            return .cleared(note: " (the runner refused with 422 \"\(body)\", but the field's area on the screen shows no text"
                + " apart from its placeholder (OCR), so it was treated as cleared)")
        }
        return .refused(DriverError.badResponse(status: 422, body: body + ClearResidualCheck.screenFact(answer)))
    }

    static let emptyRefusalNotCheckedFact = " (not checked against the screen: in MCP only ft_clear_input with fmAndVision: true reads it."
        + " Some fields — a Material3 SearchBar on iOS — keep a fixed hint in their value, so this refusal can come from an"
        + " empty field: look at ft_screenshot or the next ft_snapshot)"

    func ftClearInput(_ args: [String: Any]) async throws -> [[String: Any]] {
        // ref 省略 = フォーカス中の欄(DSL の clearInput() と同じ)
        let clearDriver = try await driver(args)
        wireAndroidUIFramework(clearDriver, args: args)
        var clearRef = try Self.intArgument(args, "ref")
        var clearNote = ""
        var clearTarget: ElementInfo?
        var wrappedField: ElementInfo?
        if clearRef == nil,
           let refusal = await refusalForRefLessInputOnOtherApp(clearDriver, args: args, what: "clearing") {
            throw MCPError(refusal)
        }
        var treeBeforeClear: [ElementInfo] = []
        if let ref = clearRef {
            let verified = try await verifiedRef(ref, driver: clearDriver, args: args, operation: "clear input")
            clearRef = verified.ref
            clearNote = verified.note
            clearTarget = lastSnapshots[Self.sessionKey(args)]?
                .elements.first { $0.ref == verified.ref }
            if let text = clearTarget, let elements = lastSnapshots[Self.sessionKey(args)]?.elements,
               let field = TypedFieldEvidence.fieldUnderText(text, in: elements) {
                clearRef = field.ref
                clearTarget = field
                clearNote += Self.fieldUnderTextNote(field, text: verified.ref)
            }
            treeBeforeClear = lastSnapshots[Self.sessionKey(args)]?.elements ?? []
            // ft_type と同じ門(そちらの doc 参照)。容器(内側に入力欄がちょうど1つ)は
            // 警告のうえで撃つが、それ以外の非入力欄は撃つ前に拒否する
            if let clearTarget, let elements = lastSnapshots[Self.sessionKey(args)]?.elements {
                switch TapTargetGeometry.typeTargetVerdict(clearTarget, in: elements) {
                case .textInput:
                    // XCUITest が押せないと答えた欄は撃たずに断る(DSL の clearInput と同じ門。DR-252)。容器は欄ではないので聞かない
                    try await clippedRefTouchRefusal(clearTarget, in: lastSnapshots[Self.sessionKey(args)], ref: clearTarget.ref,
                                                     operation: "clear input", driver: clearDriver, args: args, field: true,
                                                     note: verified.note)
                case .containerWithOneField(nil): wrappedField = TypeReadback.sameFrameInput(of: clearTarget, in: elements)
                case .containerWithOneField(let warn?): clearNote += " (warning: \(warn))"
                case .notATextField:
                    throw MCPError(Self.notATextFieldRefusal(clearTarget, ref: verified.ref))
                }
            }
        }
        // **`ft_tap(容器)` → 対象なしの消去は、叩いた容器の中の欄を消す**(`ft_type` の消去・DSL の `clearInput()` と同じ
        // `InputFocusRescue`)。素の `ref: nil` は焦点の欄 = 前の欄を空にする。返る ref は生読みの native
        var rescuedNativeRef: Int?
        var rescuedTree: [ElementInfo] = []
        if clearRef == nil, let tapped = lastTapTargets[Self.sessionKey(args)],
           let fresh = try? await clearDriver.snapshot(bypassingCache: clearDriver.supportsCacheBypass) {
            let place = InputFocusRescue.place(from: tapped, in: fresh, before: treesBeforeLastTap[Self.sessionKey(args)],
                                               typedSinceTap: sessions[Self.sessionKey(args)]?.typedSinceLastTap ?? false)
            if case .movedOn = place { lastTapTargets[Self.sessionKey(args)] = nil }
            if case .elsewhere(let focused) = place {
                let focusedName = focused.map(RefGuard.describe)
                if let field = InputFocusRescue.fieldToType(after: tapped, in: fresh.elements,
                                                            before: treesBeforeLastTap[Self.sessionKey(args)]) {
                    rescuedNativeRef = field.ref
                    rescuedTree = fresh.elements
                    clearTarget = field
                    treeBeforeClear = fresh.elements
                    clearNote += " (tapping \(RefGuard.describe(tapped)) left input focus"
                        + (focusedName.map { " on \($0)" } ?? " nowhere")
                        + ", so the field inside it was cleared instead, \(RefGuard.describe(field)))"
                } else if let focused, !InputFocusRescue.focusWasAlreadyThere(
                              before: focusedBeforeLastTaps[Self.sessionKey(args)], after: focused) {
                    // 焦点は叩いた操作が動かした先 = 意図どおり
                } else if focused != nil || !KeyboardWait.isShown(fresh) {
                    clearNote += " (warning: tapping \(RefGuard.describe(tapped)) left input focus"
                        + (focusedName.map { " on \($0)" } ?? " nowhere")
                        + ", and no single input field inside the tapped element could be chosen"
                        + " — the field that has focus was cleared; pass the field's ref)"
                }
            }
        }
        // clearRef はセッション ref。ブリッジへ渡す直前にだけ native へ戻す
        var clearedByScreenCheck = false
        do {
            do {
                try await clearDriver.clearInput(ref: rescuedNativeRef ?? clearRef.map { nativeRef($0, args: args) })
            } catch DriverError.staleRef(let detail) where rescuedNativeRef != nil {
                // 直前のタップで上がるキーボードが欄を動かした。撃つ前の断りと確定しているので読み直して1回だけやり直す(ft_type と同じ)
                let reread = try? await clearDriver.snapshot(bypassingCache: clearDriver.supportsCacheBypass)
                guard let field = clearTarget,
                      let moved = reread.flatMap({ Self.relocateAfterClear(field, in: $0.elements, before: rescuedTree) }) else {
                    throw DriverError.staleRef(detail: detail)
                }
                try await clearDriver.clearInput(ref: moved.ref)
            }
        } catch {
            // ref 指定の失敗はランナーが既にタップを撃った後(焦点待ちの 422 等)——
            // 記録せずに投げると、次の ft_type/ft_snapshot が「このセッションの誰も
            // 変えていないのに木が変わった」と外部要因のせいにする(M5b実測)
            // 「消え残り」の 422 は DSL と同じ確かめ(欄の絵の OCR。中核は ClearResidualCheck.read)を通す。
            // MCP は既定で OCR を使わないので、使わなかった事実を文に添える
            var answer: ClearResidualCheck.Answer?
            if Self.isEmptyRefusal(error), args["fmAndVision"] as? Bool == true {
                let before = clearTarget
                answer = await ClearResidualCheck.read(clearDriver, residual: nil) { snap in
                    before.flatMap { ClearedFieldRelocation.matchFocused($0, in: snap) } ?? snap.elements.first { $0.focused == true }
                }
            }
            let resolution = Self.emptyRefusalResolution(error, answer: answer)
            if case .cleared(let note) = resolution {
                clearNote += note // 成功の経路が下で記録する
                clearedByScreenCheck = true
            } else {
                if let clearRef, !noteMayHaveArrived(error, "clearInput \(sentTargetName(ref: clearRef, args: args))", args: args) {
                    recordInteraction(action: "clearInput", resolvedRef: clearRef, args: args, failure: error.localizedDescription)
                }
                if case .refused(let enriched) = resolution { throw enriched }
                throw error
            }
        }
        recordInteraction(action: "clearInput", resolvedRef: clearRef, args: args)
        // **無条件の「cleared」を断言しない**(ft_type replace / 追記と同じ型の掃討)——
        // in-app iOS の UIKit 経路は clearInput の成否を検証なしで YES を返すので、値が残っていても
        // 「消した」と言ってしまう。呼び手はこの後 ft_type を撃つので、**残っていると黙って連結される**。
        // 判定は replace の clear-only 検証と同じ関数(空を期待して読み返す)
        // 文言は「clear」——このツールは一度も replace を頼んでいない
        // **snapshotAfter の1枚を読み返しにも使う**(ft_type の replace と同じ = 同じ瞬間の木を2回読まない)。
        // snapshotAfter の読みが失敗したときだけ生読みへ落ちる
        var afterBody = ""
        var verification: SnapshotResponse?
        if args["snapshotAfter"] as? Bool == true {
            let result = await snapshotAfterBodyWithStatus(args, outsideTheAppTree: false)
            afterBody = result.text
            if result.succeeded { verification = lastSnapshots[Self.sessionKey(args)] }
        }
        if verification == nil {
            verification = try? await clearDriver.snapshot(bypassingCache: clearDriver.supportsCacheBypass)
        }
        // 焦点の別の欄まで空になっていないか(DSL の performClearInput と同じ判定。警告止まり)
        var otherClearedNote = ""
        if let clearTarget, let verification,
           let other = TypedInputVerdict.otherInputCleared(target: clearTarget, before: treeBeforeClear, after: verification.elements) {
            otherClearedNote = " — warning: " + TypedInputVerdict.clearedOtherInputMessage(other)
        }
        // 絵で空と確かめた欄は value が空を映さない欄(固定の案内文)= value の読み返しは「残っている」と誤って言う
        let clearedVerdict = clearedByScreenCheck ? "" : Self.replaceVerificationNote(
            target: wrappedField ?? clearTarget, expected: "", fresh: verification, requestedAs: "clear")
        return text("clearInput sent\(clearNote)\(clearedVerdict)\(otherClearedNote)"
            + (clearRef.map { reproductionNote(resolvedRef: $0, args: args) } ?? "")
            + waitForWithoutSnapshotAfterNote(args) + afterBody)
    }

    /// 全面一色の絵 + 木に要素がある、の注記(ft_screenshot と ft_batch の「画面が変わらなかった」の後で同じ文)
    static func flatScreenshotNote(elementCount: Int) -> String {
        "note: the screen is a single flat colour (judged from a screenshot) while the element tree lists \(elementCount)"
            + " elements — the display may be off or blank (for example right after the device woke from sleep),"
            + " in which case taps may not reach the app even though they report done. If the screen really"
            + " should show content, wake or unlock the device and re-check with ft_snapshot."
    }

    /// ロック画面の木 + 全面一色の絵。ロック画面は画面の保護で絵が真っ黒になりうる(木は読める)ので、
    /// 木に要素が無くても言う。一色でなければ nil(ロック画面が普通に映る端末では言わない)
    static func lockedBlankScreenshotNote(snapshot: SnapshotResponse, isBlank: Bool) -> String? {
        guard isBlank, isLockScreenOrAlwaysOnTree(snapshot) else { return nil }
        return "note: the device is on the lock screen (or the always-on display) and this image is a single flat"
            + " colour — the lock screen can hide its content from screenshots, so a black image does not mean the"
            + " app is blank. Unlock the device and take the screenshot again."
    }

    /// **操作の後で画面が変わらなかったときだけ**絵を1枚撮り、全面一色なら注記を返す(操作のたびに撮らない。
    /// 実機は白紙・文字消えの検出が効かないので、ここで拾えるのは「撃っても変わらず、絵も一色」の組だけ)。撮れなければ nil
    func displayOffNoteAfterUnchangedAction(driver: AppDriver, elementCount: Int) async -> String? {
        guard elementCount > 0, let png = try? await driver.screenshot(),
              BlankFrameDetector.isUniformBlank(pngData: png) else { return nil }
        return "\n" + Self.flatScreenshotNote(elementCount: elementCount) + "\n"
    }

    func ftScreenshot(_ args: [String: Any]) async throws -> [[String: Any]] {
        let screenshotDriver = try await driver(args)
        // 鮮度判定は StaleFrameDetector.judge(FTCore。DSL の occlusion-guard と共有・
        // 契約はそちらのコメント参照)。撮影前の snapshot は取らない
        // (往復は screenshot 1回 + snapshot 1回の計2回)。
        // **限界**: 木の変化が画素に出ない変化(a11y のみ)は誤検知になり得るが、指紋は
        // type/id/label/frame なので実害は薄い
        let png = try await screenshotDriver.screenshot()
        var staleNote: [[String: Any]] = []
        // 木の取得に失敗したら判定せず、記録も汚さない(前回の記録を残す)
        if let after = try? await freshSnapshot(screenshotDriver, args: args) {
            let key = Self.sessionKey(args)
            let (record, isStale) = StaleFrameDetector.judge(
                png: png, elements: after.elements, treeSource: .init(ofMainDriver: after), previous: lastScreenshots[key])
            if isStale {
                staleNote = [["type": "text", "text":
                    "note: the element tree has changed since the previous ft_screenshot, but"
                    + " this image is byte-identical to that previous one — the frame is likely"
                    + " STALE (a frozen display can keep serving an old frame). Do not read"
                    + " results off this image; trust ft_snapshot, and re-take the screenshot"
                    + " after interacting with the screen."]]
            }
            // 画面が一色のままなのに木には要素がある = 表示が落ちている(スリープ明けの全面黒等)可能性。
            // 木は読めるので ft_tap 等は「done」と言うが、入力が届いていないことがある。警告だけ(一色の動画・起動画面もありうる)
            let isBlank = BlankFrameDetector.isUniformBlank(pngData: png)
            if let lockNote = Self.lockedBlankScreenshotNote(snapshot: after, isBlank: isBlank) {
                staleNote += [["type": "text", "text": lockNote]]
            } else if isBlank, !after.elements.isEmpty {
                staleNote += [["type": "text", "text": Self.flatScreenshotNote(elementCount: after.elements.count)]]
            }
            lastScreenshots[key] = record
        }
        guard (args["fullSize"] as? Bool) != true else {
            // 横向きの PNG は画素が縦のまま向きを eXIf で持つ。画素を読む相手のために表示の向きへ回す
            return staleNote
                + [["type": "image", "data": (ImageDownscale.displayOrientedPNG(png: png) ?? png).base64EncodedString(),
                    "mimeType": "image/png"]]
        }
        // 縮小できないとき(壊れた PNG・ImageIO 失敗)は絵を返さないより原寸のほうがまし
        guard let scaled = ImageDownscale.jpeg(
            png: png,
            maxWidth: try Self.intArgument(args, "maxWidth") ?? Self.screenshotMaxWidth,
            quality: try Self.doubleArgument(args, "quality") ?? Self.screenshotQuality) else {
            return staleNote
                + [["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"]]
        }
        return staleNote + [["type": "image", "data": scaled.data.base64EncodedString(),
                              "mimeType": "image/jpeg"]]
    }

    /// **手前の部品に中心を覆われた要素は見本にしない**(切り抜きは覆いの絵になる。保存は永続で、分類器が以後ずっと誤る)。
    /// 判定は DSL・タップの遮蔽と同じ OcclusionGeometry.overlayCovering。nil = 保存してよい
    /// 名指さない組(`OccluderNaming`)でも**断りは残す**(保存は永続)。文言から相手の名前と断言を外す(先頭の "nothing was saved" は保つ)
    static func captureCoverRefusal(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                    naming: OccluderNamingContext) -> String? {
        let paintOrderIsReal = PaintOrder.isReal(in: elements, isAndroid: naming.isAndroid, framework: naming.framework)
        guard let chosen = OcclusionGeometry.overlayCovering(element, in: elements, screen: screen,
                                                             paintOrderIsReal: paintOrderIsReal),
              // 塗り順が「覆いは奥」と答えた組は同じ点の他の候補で見直し、全部が奥なら見本の覆いではない(DR-235)
              let cover = naming.reconsideredCover(chosen, target: element, candidates: OcclusionGeometry.overlayCoverings(
                  element, in: elements, screen: screen, paintOrderIsReal: paintOrderIsReal)) else { return nil }
        guard naming.mayName(cover, element) else {
            return "nothing was saved: \(RefGuard.describe(element)) may be covered by another element on this screen"
                + " (paint order is not known here), so its capture could show something else. Check with ft_screenshot"
                + " that nothing is drawn over it, then capture again"
        }
        return "nothing was saved: \(RefGuard.describe(element)) is covered by \(RefGuard.describe(cover))"
            + " drawn in front of it, so its crop would be a picture of that instead. Close or move what covers it,"
            + " then capture again"
    }

    func ftCaptureElement(_ args: [String: Any]) async throws -> [[String: Any]] {
        // 中核(ラベル検査・保存と重複時の巻き戻し・点検)は VisionSample を CLI と共有する
        let classifier = try Self.requiredStringArgument(args, "classifier")
        let label = try Self.requiredStringArgument(args, "label")
        if let issue = VisionSample.labelIssue(classifier: classifier, label: label) { throw MCPError(issue) }
        // 構文検査はデバイスに触る前(ref/selector どちらを使うか決まるより先)
        if let raw = args["selector"] as? String {
            _ = try Self.parseSelectorArgument(raw, argument: "selector")
        }
        let variantName = try Self.stringArgument(args, "variant")
        if let refusal = VariantCapture.refusal(
            variant: variantName, selector: args["selector"] as? String, ref: try Self.intArgument(args, "ref"),
            name: try Self.stringArgument(args, "name"), profile: args["profile"] as? String) {
            throw MCPError(refusal)
        }
        let project = try ScenarioHost.project(named: args["project"] as? String)
        var variant: ResolvedVariant?
        if let variantName, let profile = args["profile"] as? String {
            do {
                variant = try VariantCapture.resolve(
                    name: variantName, profile: profile,
                    declared: try ProfileResolver.declaredVariants(project: project, runName: profile))
            } catch {
                throw MCPError(ErrorText.user(error))
            }
        }
        let d = try await driver(args)
        guard let variant else {
            return text(try await captureElementBody(args, project: project, classifier: classifier, label: label,
                                                     driver: d, variant: nil))
        }
        // ①〜③ 開始時の値を読む → バリアントの値へ設定して読み返す。⑦ どの終わり方でも開始時の値へ戻す
        let key = Self.sessionKey(args)
        let transport: DisplaySettingsTransport
        // OS はプロファイルからも決める(platform を省いた Android のプロファイルを iOS と読まない)
        if Self.platformName(args) == "android" {
            guard let serial = connectedAndroidSerials[key] else {
                throw MCPError("variant: the Android device's serial is not known for this session, so its display settings cannot be changed")
            }
            transport = AndroidDisplaySettingsTransport(serial: serial)
        } else {
            guard let udid = udids[key] ?? nil, !udid.isEmpty else {
                throw MCPError("variant: the iOS device's UDID is not known for this session, so its display settings cannot be changed")
            }
            transport = IOSDisplaySettingsTransport(udid: udid)
        }
        var session = VariantDisplaySession(transport: transport, variant: variant)
        var failure: String? = session.begin()
        var message = ""
        if failure == nil {
            do {
                if let unsettled = try await waitForStillScreen(d, args: args) {
                    failure = unsettled
                } else {
                    message = try await captureElementBody(args, project: project, classifier: classifier, label: label,
                                                           driver: d, variant: variant)
                }
            } catch {
                failure = ErrorText.user(error)
            }
        }
        let restored = session.restore()
        if let failure { throw MCPError(failure + "\n" + restored) }
        return text(message + "\n" + restored)
    }

    /// ③ 画面の静止を待つ。段1 = ブリッジの画像の静止判定(DSL の waitForSettle と同じ部品・窓は同じ既定)、
    /// 段2 = 木が絵に追いつくまで(連続する2枚の署名が同じ。文字サイズで枠が動く = 切り出す枠を古い木から取らない)。
    /// 外観だけの切り替えは枠が動かないので段2では分からない = 段1が本体。上限はどちらも `isScreen` の既定の待ちの中。
    /// nil = 静止した。非 nil = 保存しない理由
    private func waitForStillScreen(_ d: AppDriver, args: [String: Any]) async throws -> String? {
        let isAndroid = Self.platformName(args) == "android"
        let quietMs = Int(WaitForSettleDefaults.quietSeconds(framework: knownUIFramework(args: args),
                                                            isAndroid: isAndroid) * 1000)
        let waitSeconds = FlowStep.defaultIsScreenWaitSeconds
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(waitSeconds))
        let response = try await d.waitForSettle(WaitForSettleRequest(region: nil, quietMs: quietMs,
                                                                     timeoutMs: Int(waitSeconds * 1000)),
                                                 timeoutSeconds: waitSeconds + 5)
        let unsettled = "nothing was saved: the screen kept changing for \(Int(waitSeconds)) s after the display"
            + " settings changed; an image of a moving screen is not kept"
        guard response.settled else { return unsettled }
        var previous = VariantCapture.signature(try await freshSnapshot(d, args: args).elements)
        while clock.now < deadline {
            let current = VariantCapture.signature(try await freshSnapshot(d, args: args).elements)
            if current == previous { return nil }
            previous = current
        }
        return unsettled
    }

    /// 要素を探し(variant の回は ④ 撮り直した木からセレクタで引き直す)、切り出して保存する。返すのは応答の本文
    private func captureElementBody(_ args: [String: Any], project: TestProject, classifier: String, label: String,
                                    driver d: AppDriver, variant: ResolvedVariant?) async throws -> String {
        let element: ElementInfo
        let screen: FTRect
        let elements: [ElementInfo]
        let naming: OccluderNamingContext
        var refNote = ""
        if let ref = try Self.intArgument(args, "ref") {
            let target = try await verifiedRef(ref, driver: d, args: args, operation: "capture")
            guard let snapshot = lastSnapshots[Self.sessionKey(args)],
                  let found = snapshot.elements.first(where: { $0.ref == target.ref }) else {
                throw MCPError("[\(ref)] is not on the current screen. Take a fresh ft_snapshot")
            }
            element = found
            screen = snapshot.screen
            elements = snapshot.elements
            naming = await refOccluderNaming(snapshot, driver: d, args: args, askingFor: found)
            refNote = target.note
        } else if let selector = args["selector"] as? String {
            let snapshot = try await freshSnapshot(d, args: args)
            let parsed = try Self.parseSelectorArgument(selector, argument: "selector")
            let step = FlowStep(assert: "exists", locator: parsed.primary,
                                fallbacks: parsed.fallbacks.isEmpty ? nil : parsed.fallbacks)
            guard let (found, _) = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) else {
                // ⑤ 見つからなければ保存しない
                throw MCPError((variant.map { "nothing was saved: no element matches \(selector) on the current screen"
                    + " under variant \"\($0.name)\"" }) ?? "no element matches \(selector) on the current screen")
            }
            element = found
            screen = snapshot.screen
            elements = snapshot.elements
            naming = await refOccluderNaming(snapshot, driver: d, args: args, askingFor: found)
        } else {
            throw MCPError("ref or selector is required")
        }
        // CheckStateClassifier の見本は checkIsON/OFF が判定する部品を切り抜く(`RowStatePart` → `NestedSwitch`)
        let isAndroid = Self.platformName(args) == "android"
        let parts = VisionSample.captureParts(of: element, in: elements, classifier: classifier, isAndroid: isAndroid)
        let subject = parts.subject
        if subject.ref != element.ref {
            refNote += " (cropped the part that carries the state for it, as checkIsON does)"
        }
        if let refusal = Self.captureCoverRefusal(subject, in: elements, screen: screen, naming: naming) { throw MCPError(refusal) }
        let png = try await d.screenshot()
        // **一色の絵は見本にしない**(判定は DSL の分類と同じ BlankFrameDetector.isUnjudgeable)。撮れていない・何も
        // 描かれていない絵の切り出しは OFF に似ていて、見本に入ると分類器が以後ずっと誤る(保存は永続)
        if BlankFrameDetector.isUnjudgeable(pngData: png) {
            throw MCPError("nothing was saved: the app area of the screenshot is a single colour (nothing is drawn"
                + " there yet, or the capture failed). Wait for the screen to draw, then capture again")
        }
        if parts.crop.ref != subject.ref { refNote += " (cropped the switch control inside it, as checkIsON does)" }
        guard let image = VisionClassifier.crop(png: png, frame: parts.crop.frame, screen: screen) else {
            throw MCPError(VisionClassifier.cropFailureReason(png: png, screen: screen))
        }
        let captureName = try variant.map { VariantCapture.fileName(variant: $0.name) } ?? Self.stringArgument(args, "name")
        let file: URL
        do {
            file = try VisionSample.save(image, projectRoot: project.rootURL, classifier: classifier,
                                         label: label, name: captureName)
        } catch {
            throw MCPError(ErrorText.user(error))
        }
        let report = await VisionSample.report(projectRoot: project.rootURL, classifier: classifier)
        return "saved \(image.width)x\(image.height) px of \(RefGuard.describe(subject)) to \(file.path)."
            + refNote + "\n" + report.lines.joined(separator: "\n")
    }
}
