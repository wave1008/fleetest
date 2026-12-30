// StepExecutor+TapDiagnosis.swift
// 失敗したステップに付ける、直前の tap の診断(飲まれた・対象が動いた・覆われた)と探す範囲の案内の文言。
// 本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {
    /// 救済の送りの後も掴んだ要素が座標のクランプされた残骸(同じ点に中身のある要素が積み重なる = 注記の stacked と同じ
    /// `OcclusionGeometry.stackedRefs`)のままのとき、撃たずに返す失敗文(DR-188)。その点に描かれているのは別の物で、撃つと
    /// 別の画面が開いて ✅ になった(iOS 連絡先の編集フォーム・XCUITest の木)
    static func stackedLeftoverRefusal(_ step: FlowStep, target: ElementInfo, trace: [String]) -> String {
        "did not touch \(step.locatorSummary): it resolved to \(TapTargetGeometry.describe(target)), which is still reported"
            + " outside its scroll container with clamped coordinates (stacked on the same spot as other elements), so a touch there"
            + " would land on whatever is drawn at that point (nothing was touched)."
            + (trace.isEmpty ? "" : " [rescue: " + trace.joined(separator: "; ") + "]")
            + FailureTextLayout.remedyLine("Scroll the list until it is drawn first (for example scrollTo or scrollToBottom()) and then touch it")
    }

    /// `scroll: .noScroll` を明示したステップで、容器の外と報告されたままの対象に撃たない断り(救済の払いも送らない = DR-332)
    static func noScrollLeftoverRefusal(_ step: FlowStep, target: ElementInfo?, trace: [String]) -> String {
        "did not touch \(step.locatorSummary): it resolved to \(target.map(TapTargetGeometry.describe) ?? "an element"), which is reported"
            + " outside its scroll container, and scroll: .noScroll sends no swipe, so it was not brought back into the container (nothing was touched)."
            + (trace.isEmpty ? "" : " [rescue: " + trace.joined(separator: "; ") + "]")
            + FailureTextLayout.remedyLine("To let the tool scroll it into view, pass a direction (scroll: .down etc.) or leave out scroll: .noScroll")
    }

    /// 救済の後も、容器の窓の外へ探索の軸と直交する向きに外れたままの対象に撃たない断り(横の棚の窓の外のカード。
    /// 窓の外は画面に掛かっていても描かれない = 見えている幅 0)
    static func acrossAxisLeftoverRefusal(_ step: FlowStep, target: ElementInfo, container: FTRect, trace: [String]) -> String {
        "did not touch \(step.locatorSummary): it resolved to \(TapTargetGeometry.describe(target)), which sits outside the visible window of its"
            + " scroll container \(StepTraceFormat.rect(container)) (across the search direction), so none of it is drawn on the screen (nothing was touched)."
            + (trace.isEmpty ? "" : " [rescue: " + trace.joined(separator: "; ") + "]")
            + FailureTextLayout.remedyLine("Scroll the container that holds it toward it until it is drawn, for example"
                + " \(blockToward(target, container: container))(scrollFrame: <that container>) { }, and then touch it")
    }

    /// 救済の送りの後も、容器の窓の外へ探索の軸の向きに外れたままの対象に撃たない断り(送っても窓へ入らなかった。窓の外は描かれない)
    static func alongAxisLeftoverRefusal(_ step: FlowStep, target: ElementInfo, container: FTRect, trace: [String]) -> String {
        "did not touch \(step.locatorSummary): it resolved to \(TapTargetGeometry.describe(target)), which is still outside the visible window of its"
            + " scroll container \(StepTraceFormat.rect(container)) (along the search direction) after the rescue swipes, so none of it is drawn on the screen (nothing was touched)."
            + (trace.isEmpty ? "" : " [rescue: " + trace.joined(separator: "; ") + "]")
            + FailureTextLayout.remedyLine("Scroll that container toward it until it is drawn, for example"
                + " \(blockToward(target, container: container))(scrollFrame: <that container>) { }, and then touch it")
    }

    /// 窓と交わらない対象へ近づく向きの `withScroll…`。向きは枠が窓から離れている軸で決める(両方の軸で離れていれば離れの大きい方)
    static func blockToward(_ target: ElementInfo, container: FTRect) -> String {
        let f = target.frame
        let right = f.x - (container.x + container.width), left = container.x - (f.x + f.width)
        let below = f.y - (container.y + container.height), above = container.y - (f.y + f.height)
        let finger: FTSwipeDirection = max(right, left) > max(below, above) ? (right > left ? .left : .right) : (below > above ? .up : .down)
        return ScrollFrameRemedy.withScrollBlock(finger: finger)
    }

    /// 撃たずに断る場面か: 救済の後も対象の枠が容器の窓と交わらない(見えている幅・長さ 0)。軸と直交する向きの外(`acrossAxisLeftoverRefusal`)と
    /// 軸の向きの外(`alongAxisLeftoverRefusal`)。中心だけ外で枠が窓に掛かっているカードは見えているので nil(断らない)。
    /// in-app ブリッジの ref のタップは窓の外の要素も発火させる(`#card_1_05`)が、人には押せない形なので断る側。
    /// 軸の向きは `rescueSentAndTargetFollowed`(救済の払いを1本以上送り、`ghostDidNotMove` でない)のときだけ断る: 払っていない回は文の
    /// 「after the rescue swipes」が嘘になり、対象だけ動かなかった回は容器の読み違い(中身でない物を外と読んだ)= 描かれている物を断る
    static func acrossAxisLeftoverRefusalIfOutside(_ step: FlowStep, target: ElementInfo?, in snapshot: SnapshotResponse,
                                                   trace: [String], rescueSentAndTargetFollowed: Bool) -> String? {
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        guard let target,
              let container = ContainerGeometry.clippingContainer(of: target, in: snapshot.elements, inferring: step.containerInference ?? true)
        else { return nil }
        if ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(target, container: container, searching: finger),
           ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(target, container: container, searching: finger) {
            return acrossAxisLeftoverRefusal(step, target: target, container: container, trace: trace)
        }
        if rescueSentAndTargetFollowed, ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(target, container: container, searching: finger) {
            return alongAxisLeftoverRefusal(step, target: target, container: container, trace: trace)
        }
        return nil
    }

    /// 直前のタップについて、失敗した側の木から**分かることだけ**を失敗文言へ添える。
    /// **判定には触れない**(正しく変化しない操作もあるので、理由付けにだけ使う)。
    /// 呼び手は**既に持っている木の要素列**を渡すこと(このために追加取得しない)。
    ///
    /// 出るのは排他な2つ。**この2つを分けることが目的**で、事後の幾何だけでは区別できない
    /// (実際に取り違えた: 失敗時に対象が容器の縁へずれていたのを「掴んだ時点で
    /// 壊れていた」と読み、探索側を直したが**一度も発火しなかった**):
    ///   1. **木が1ピクセルも変わっていない** → タップが丸ごと飲まれた(真の空振り)
    ///   2. **対象があの後動いた** → タップは**動く前の座標**を撃った可能性(古い座標)
    ///
    /// StepExecutor+Assert.swift の失敗経路から呼ぶため internal
    func tapDiagnosisHint(_ elements: [ElementInfo]?) -> String {
        let last = lastTapHint(elements)
        let earlier = stillUnchangedEarlierTaps(unchangedEarlierTaps, at: elements)
        if last.unchanged || !earlier.isEmpty {
            noteCodesThisStep.insert(.unchangedTapBeforeFailure)
        }
        return last.text + earlierTapsHint(earlier) + coveredTouchHint()
    }

    /// 前のタップのうち、**失敗側の木がまだそのタップの時点の木と同じもの**だけ残す。違えば、その後に画面が変わった
    /// (遅れて効いた・別の scene へ移った)ので「飲まれたかも」と挙げない。木が無ければ比べられないので全部残す。返すのは呼び名
    func stillUnchangedEarlierTaps(_ taps: [UnchangedTap], at elements: [ElementInfo]?) -> [String] {
        guard let elements, !taps.isEmpty else { return taps.map(\.description) }
        let now = ContentSignature.of(elements)
        return taps.filter { $0.signature == now }.map(\.description)
    }

    /// 覆いの名指しを抑える組(`OccluderNaming`)に使う材料。**判定と撃ち方には使わない**(文言と案内だけ)
    /// 塗り順は、その木について控えた答えがあるときだけ載せる(`paintRanksCache`。取りに行くのは `resolvingPaintOrder`)
    func occluderNaming(for elements: [ElementInfo]) -> OccluderNamingContext {
        let ranks = paintRanksCache.flatMap { $0.signature == ContentSignature.of(elements) ? $0.answer : nil }
        return OccluderNamingContext(isAndroid: isAndroid, framework: uiFramework, paintRanks: ranks)
    }

    /// 名指しの出口の計算を、塗り順の答え無しで1回 → 名指しを抑えた(`suppressed`)ときだけ答えを取りに行って計算し直す(DR-235)。
    /// **普通のタップに往復を足さない** = 聞くのは今の規則で名指せない組がある回だけ(Android の Flutter・同じ仮想の土台の中の組)。
    /// ブリッジの ref は直近の木の中でだけ有効なので、**木を撮った直後(撃つ前)の呼び手だけが聞く**(`fetch: false` は控えだけ使う)。
    /// 答えの木が違えば `PaintRankAnswer.make` が捨てる。
    /// 名指し以外にも、Flutter で撃つ対象の中心に系譜の外の押せる要素が重なる回は聞く(`semanticsConfirmedCover` の pressableCover)
    func resolvingPaintOrder<R>(_ snapshot: SnapshotResponse, fetch: Bool,
                                _ compute: (OccluderNamingContext) -> R, suppressed: (R) -> Bool) async -> R {
        let base = OccluderNamingContext(isAndroid: isAndroid, framework: uiFramework, paintRanks: nil)
        let first = compute(base)
        guard suppressed(first) else { return first }
        if fetch { _ = await paintRanks(for: snapshot) }
        let naming = occluderNaming(for: snapshot.elements)
        guard naming.paintRanks != nil else { return first }
        let again = compute(naming)
        if !suppressed(again) { noteCodesThisStep.insert(.occluderOrderFromSemantics) }
        return again
    }

    /// 塗り順の無い Android の木で、今の規則では名指せず(`namingSuppressed`)アプリの塗り順の答え(DR-235)で手前と言えた、
    /// 対象の中心を覆う要素(DR-262)。答えが無い・今の規則で名指せる組(答えに頼っていない)は nil = 撃ち方を変えない。
    /// 押せない覆い(シートの題名)と、今の規則が何も覆いと見ない中心(シートの一覧の行の無い帯)では、答えで手前と言えた
    /// スクロール容器が中心にあれば覆いとして返す(`frontScrollCover`)。
    /// 木を撮った直後(撃つ前)の呼び手だけ(`resolvingPaintOrder` の fetch)
    func semanticsConfirmedCover(_ element: ElementInfo, in snapshot: SnapshotResponse) async -> ElementInfo? {
        guard isAndroid, !paintOrderIsReal(snapshot.elements) else { return nil }
        if let over = await namingGatedCover(element, in: snapshot) { return over }
        return await pressableCover(element, in: snapshot)
    }

    /// 中心に押せる別の要素が重なる回は、木の順によらずアプリに塗り順を聞く(対象が覆いより後ろに並ぶと今の規則は覆いと見ず、
    /// 横向きの下のタブの裏のボタンを押すとタブが押されて ✅ になる)。重なりの無い回は聞かない。答えられないアプリは何もしない
    private func pressableCover(_ element: ElementInfo, in snapshot: SnapshotResponse) async -> ElementInfo? {
        guard uiFramework == .flutter, !TapTargetGeometry.pressablesOverCentre(element, in: snapshot.elements).isEmpty,
              let ranks = await paintRanks(elements: snapshot.elements, app: snapshot.sessionBundleID, notingUnavailable: false),
              let over = TapTargetGeometry.pressableAppDrawnOverCentre(element, in: snapshot.elements, paintRanks: ranks)
        else { return nil }
        noteCodesThisStep.insert(.occluderOrderFromSemantics)
        guard TapTargetGeometry.frontPressableRefuses(over, over: element, in: snapshot.elements) else {
            noteCodesThisStep.insert(.frontPressableNotRefused)
            frontPressableNotRefusedThisStep = (TapTargetGeometry.describe(over), TapTargetGeometry.describe(element))
            return nil
        }
        return over
    }

    /// 今の規則が名指せなかった組と、中心の手前のスクロール容器
    private func namingGatedCover(_ element: ElementInfo, in snapshot: SnapshotResponse) async -> ElementInfo? {
        let compute: (OccluderNamingContext) -> TapTargetGeometry.TapAdvisoryResult = {
            TapTargetGeometry.advisoryKindResult(for: element, in: snapshot.elements, screen: snapshot.screen, naming: $0)
        }
        let base = compute(OccluderNamingContext(isAndroid: isAndroid, framework: uiFramework, paintRanks: nil))
        guard base.namingSuppressed else {
            // 押せない入れ物の帯は今の規則の候補にならない。答えを聞くのは Flutter だけ(VM サービスの答えがあるのは Flutter の debug だけ =
            // `OccluderNaming` と同じ門)
            guard base.kind == nil, uiFramework == .flutter else { return nil }
            return await frontScrollCover(element, in: snapshot, fetch: true)
        }
        let result = await resolvingPaintOrder(snapshot, fetch: true, compute, suppressed: \.namingSuppressed)
        guard !result.namingSuppressed else { return nil }
        switch result.kind {
        case .overlayCovering(let over)?:
            if TapTargetGeometry.receivesTouchesItself(over, in: snapshot.elements, target: element) { return over }
            return await frontScrollCover(element, in: snapshot, fetch: false)
        case nil:
            // 答えで候補が奥と分かった組。抑えていない側の `kind == nil` と同じく、中心の手前のスクロール容器は数える
            return await frontScrollCover(element, in: snapshot, fetch: false)
        default:
            return nil
        }
    }

    /// 中心を含む手前のスクロール容器(`TapTargetGeometry.frontScrollContainerAtCentre`)を覆いとして返す。名指しは同じ枠の id つきの入れ物。
    /// 中心に系譜の外のスクロール容器が重ならなければ聞かない(重なる画面 = シート・FAB・一覧に重なるバーでは木ごとに1回聞いて控える)。
    /// `fetch: false` = 控えた答えだけ使う。この経路の「答えが無い」は名指しを抑えた事実ではないので注記にしない(足跡だけ)
    private func frontScrollCover(_ element: ElementInfo, in snapshot: SnapshotResponse, fetch: Bool) async -> ElementInfo? {
        guard !TapTargetGeometry.scrollContainersOverCentre(element, in: snapshot.elements).isEmpty else { return nil }
        let ranks = fetch
            ? await paintRanks(elements: snapshot.elements, app: snapshot.sessionBundleID, notingUnavailable: false)
            : occluderNaming(for: snapshot.elements).paintRanks
        guard let ranks,
              let scroller = TapTargetGeometry.frontScrollContainerAtCentre(element, in: snapshot.elements, paintRanks: ranks) else { return nil }
        noteCodesThisStep.insert(.occluderOrderFromSemantics)
        return TapTargetGeometry.sameFrameIdentifiedWrapper(of: scroller, in: snapshot.elements) ?? scroller
    }

    /// その木の塗り順の答え(DR-235)。控えが無ければ聞く(Android だけ)。**呼ぶのは木を撮った直後(撃つ前・検証の段)だけ** ——
    /// ブリッジの ref は直近の木の中でだけ有効(違えば `make` が捨てる)。答えの木が違った回は控えない(同じ内容の木で次に聞けば合いうる)
    func paintRanks(for snapshot: SnapshotResponse) async -> PaintRankAnswer? {
        await paintRanks(elements: snapshot.elements, app: snapshot.sessionBundleID)
    }

    /// `app` = 木のアプリ(`sessionBundleID`。無ければ起こしたアプリ)。VM サービスが無いと答えたアプリの控えの鍵
    /// `notingUnavailable: false` = 答えが無くても注記 `semantics-order-unavailable` を立てない(名指しを抑えていない経路。足跡は残す)
    func paintRanks(elements: [ElementInfo], app: String?, notingUnavailable: Bool = true) async -> PaintRankAnswer? {
        guard isAndroid else { return nil }
        let signature = ContentSignature.of(elements)
        if let cached = paintRanksCache, cached.signature == signature { return cached.answer }
        let response = await askSemanticsOrder(elements: elements, app: app)
        let answer = PaintRankAnswer.make(response: response, elements: elements)
        if answer == nil {
            if notingUnavailable { noteCodesThisStep.insert(.semanticsOrderUnavailable) }
            var facts = ["outcome": "unavailable", "reason": Self.unavailableReason(response)]
            facts["detail"] = response?.detail
            traceThisStep.append(.semanticsOrder, facts: facts)
            // ブリッジが答えられないと言い、その答えを控えた回だけ控える(木の食い違い・1回目の一時的な理由は控えない)
            if let reason = response?.reason,
               semanticsOrderCache?.signature == signature || SemanticsOrderReason.lasting.contains(reason) { paintRanksCache = (signature, nil) }
        } else {
            traceThisStep.append(.semanticsOrder, ["outcome": "answered"])
            paintRanksCache = (signature, answer)
        }
        return answer
    }

    /// 足跡の理由: ブリッジの語彙(`reason`)か、ホストで使えなかった理由(no-response = 答えが返らない・旧ブリッジ /
    /// unusable-answer = 答えの中心がホストの木と合わない・ダンプに対応する要素が無い)
    static func unavailableReason(_ response: SemanticsOrderResponse?) -> String {
        guard let response else { return "no-response" }
        return response.reason ?? "unusable-answer"
    }

    /// ブリッジの `POST /semanticsorder` を聞く唯一の口。同じ木なら控えを返す・VM サービスが無いと答えたアプリへは聞かない。
    /// **ダンプを使う呼び手も `PaintRankAnswer.make` が通った答えだけを信じる**(ダンプは聞いた瞬間のもの = 木と同じ時点かは中心の照合でしか言えない)
    func askSemanticsOrder(elements: [ElementInfo], app: String?) async -> SemanticsOrderResponse? {
        let signature = ContentSignature.of(elements)
        if let cached = semanticsOrderCache, cached.signature == signature { return cached.response }
        if let miss = semanticsOrderTransientMisses[signature], miss.count >= 2 { return miss.response }
        // アプリが分からない木(`sessionBundleID` が無い)では控えを引かず、残さない(起こしたアプリで代用すると、別のアプリの答えで
        // 起こしたアプリを「VM サービス無し」と覚える)
        if let known = semanticsOrderUnavailableApp, known == app {
            return SemanticsOrderResponse(dump: nil, nodes: nil, reason: SemanticsOrderReason.noVMService)
        }
        let response = await driver.semanticsOrder()
        if response?.reason == SemanticsOrderReason.noVMService, let app { semanticsOrderUnavailableApp = app }
        // 控えるのは、ブリッジが答えられないと言った回と、答えがこの木のもの(中心が合う)回だけ。食い違った答えは控えない
        // (同じ内容の木を次に撮れば、ブリッジの直近の木と合いうる)。理由付きの答えはブリッジの直近の木についてで、ホストの木と同じかは
        // 確かめられない(別の呼び手が間に撮った木の答えが混ざりうる)が、倒れる先は答え無し = DR-230 のまま

        // 一時的な理由(締め切り・ダンプの失敗等)は同じ木でもう1回だけ聞く(たまたま遅かった1回で、その画面の間ずっと答え無しにしない)。
        // 2回続けば控える(同じ画面で毎回締め切りを払わない = 払うのは1画面あたり最大2回)
        if let reason = response?.reason, !SemanticsOrderReason.lasting.contains(reason) {
            let count = (semanticsOrderTransientMisses[signature]?.count ?? 0) + 1
            semanticsOrderTransientMisses[signature] = (count, response)
            guard count >= 2 else { return response }
        }
        if response?.reason != nil || PaintRankAnswer.make(response: response, elements: elements) != nil {
            semanticsOrderCache = (signature, response)
        }
        return response
    }

    /// `TapTargetGeometry.occlusionAdvisory` の文言を返し、名指しを抑えたら事実として注記 `occluderNamingSuppressed` を残す
    func occlusionAdvisoryNoted(for element: ElementInfo, in snapshot: SnapshotResponse) async -> String? {
        let result = await resolvingPaintOrder(snapshot, fetch: true, {
            TapTargetGeometry.occlusionAdvisoryResult(for: element, in: snapshot.elements, screen: snapshot.screen, naming: $0)
        }, suppressed: \.namingSuppressed)
        if result.namingSuppressed { noteCodesThisStep.insert(.occluderNamingSuppressed) }
        if result.text != nil, await centreCoverPassesTouch(element, in: snapshot) { return nil }
        return result.text
    }

    /// 中心を覆うと名指す層(`overlayCovering`)に、in-app の当たり判定でタッチが届かず対象に届くと言えるか = 「当たったかも」と言わない。
    /// 塗り順で手前でもタッチを下へ通す層がある(RN の react-navigation のドロワーの層。横向きの in-app の木にだけ載り z が対象より大きい)。
    /// 答えの無いドライバ(xcuitest・Android = nil)・覆いにも届く・引けない ref は false = 従来どおり言う。撃つ前の木の ref で聞く(撃つ前に呼ぶ)
    func centreCoverPassesTouch(_ element: ElementInfo, in snapshot: SnapshotResponse) async -> Bool {
        guard case .overlayCovering(let over)? = TapTargetGeometry.advisoryKindResult(
            for: element, in: snapshot.elements, screen: snapshot.screen, naming: occluderNaming(for: snapshot.elements)).kind else { return false }
        return TapTargetGeometry.touchClearsCovers(
            await touchLandsReusingThisStep(x: element.frame.centerX, y: element.frame.centerY, refs: [element.ref, over.ref], in: snapshot.elements, reuse: true),
            target: element.ref, covers: [over.ref])
    }

    /// `/touchlands` を聞いて控える。`reuse` のときだけ、同じステップで同じ点・同じ ref の集合・その ref の枠で聞いた答えを返す
    /// (撃つ前の確かめ `coveredTouchPlan` と、その直後の名指しの抑止 `centreCoverPassesTouch` が同じ往復を2回撃っていた)。
    /// 撃つ前の確かめは `reuse: false` = 待ちの再試行のたびに聞き直す(覆いは枠を変えずにタッチの通し方を変えうる)。
    /// ref の集合は一致だけ使う(上位集合の答えは他の ref の unresolved で「分からない」に畳まれうる)
    func touchLandsReusingThisStep(x: Double, y: Double, refs: [Int], in elements: [ElementInfo], reuse: Bool) async -> TouchLandsResponse? {
        let key = TouchLandsAsked.key(x: x, y: y, refs: refs, in: elements)
        if reuse, let asked = touchLandsAskedThisStep, asked.key == key { return asked.answer }
        let answer = await driver.touchLands(x: x, y: y, refs: refs)
        touchLandsAskedThisStep = TouchLandsAsked(key: key, answer: answer)
        return answer
    }

    /// `coveringHint` を実行機の OS・アプリの答えで呼び、名指しを抑えたら注記を残す。失敗の木 = ブリッジの直近の木とは限らないので
    /// 塗り順は控えだけを使う(聞かない)
    func coveringHintNoted(element: ElementInfo?, elements: [ElementInfo], screen: FTRect) -> String {
        let result = CoveringHint.coveringHintResult(element: element, elements: elements, screen: screen,
                                             naming: occluderNaming(for: elements))
        if result.namingSuppressed { noteCodesThisStep.insert(.occluderNamingSuppressed) }
        // 疑いであって事実ではない(木の順だけで手前と読んだ背景の板も名指しうる)ので、失敗文の1行目に載せず次の行へ置く(DR-283)
        return result.hint.isEmpty ? "" : FailureTextLayout.remedyLine(result.hint.trimmingCharacters(in: .whitespaces))
    }

    /// 直前の触る操作が覆いの重なった疑いのまま撃たれていたら、それを名指して直し方を言う(失敗のときだけ呼ばれる)。
    /// **原因と断定しない**(「それが原因なら」)。重なりは画面の大きさで変わるので、直すのは出たデバイスを見た利用者
    func coveredTouchHint() -> String {
        guard let last = lastInteraction else { return "" }
        guard let cover = last.coverSuspect else {
            if let axHit = last.axHitSuspect, !last.coverSuspectSuppressed {
                return " (when the preceding \(last.description) was fired, the accessibility hit test at the target's centre answered"
                    + " \(axHit), so the touch may have landed on it instead)"
                    + FailureTextLayout.remedyLine("If that is why this step failed, fix the scenario so the target is not covered at that step")
            }
            guard last.coverSuspectSuppressed else { return "" }
            // 名指しを抑えた組(DR-230)は相手の名前を言わずに疑いだけ言う
            noteCodesThisStep.insert(.occluderNamingSuppressed)
            return " (when the preceding \(last.description) was fired, another element may have overlapped the target's"
                + " centre on this device (this app's accessibility tree does not tell which one is drawn in front), so the"
                + " touch may have landed on it instead)"
                + FailureTextLayout.remedyLine("If that is why this step failed, check with a screenshot and fix the"
                    + " scenario so the target is not covered at that step")
        }
        noteCodesThisStep.insert(.coveredTouchBeforeFailure)
        return " (when the preceding \(last.description) was fired, \(cover) overlapped the target's centre on this device,"
            + " so the touch may have landed on \(cover) instead)"
            + FailureTextLayout.remedyLine("If that is why this step failed, fix the scenario so the target is not covered at that step")
            + Self.uncoverRemedy(cover: cover, step: nil)
    }

    /// 次のタップの時点で画面が変わっていなかった、それより前のタップ(`unchangedEarlierTaps`)。
    /// 直前のタップの結果とは独立に添える —— 直前のタップが「画面を変えないのが正常」な操作でも、
    /// その前のタップが効いていなかった事実は消さない
    private func earlierTapsHint(_ taps: [String]? = nil, also: Bool = true, nextAction: String = "the tap") -> String {
        let taps = taps ?? unchangedEarlierTaps.map(\.description)
        guard !taps.isEmpty else { return "" }
        let names = taps.joined(separator: ", then ")
        return " (earlier, the screen was\(also ? " also" : "") unchanged between \(names) and \(nextAction) after it"
            + " — that interaction may have been swallowed\(outOfAppCaveat))"
    }

    /// 「見つからない」の失敗に添える: スコープの容器は見つかったが、木の上で中身を持たない(判定は
    /// `LocatorResolver.childlessScopeContainer`。MCP の `ft_tap` 等の selector の断りと共有)。木が無ければ空
    /// 理由は木の形と OS から言えるものだけ(葉の型なら「中身を持たない型」・iOS の入れ物の型だけ CMP の平坦化)。例は一般形
    /// (特定のアプリの id を出さない)
    /// **スコープが原因の「見つからない」の理由**(容器に中身が無い → 容器が木に無い → 対象がスコープの外に居る)。どれでもなければ ""。
    /// どれも待っても送っても閉じても直らない事実なので、tap・検証・送りの探索の失敗文はこれを言うときほかの案内(待ち・送り・覆い・
    /// 自分のダイアログ)を添えない(58周目: 「スコープの外」の後に scroll: / waitSeconds: / 閉じろが続いた・検証は言わなかった)。
    /// 対象がスコープの外に居るときは近い候補も挙げない(`LocatorResolver.candidateHint`)
    /// 送りの探索の失敗に添えるスコープの理由。`scopeReasonHint` に加えて、**容器も対象も木に無い**ときも言う(探索はもう送って待った後 =
    /// 容器が無ければ何も探せなかったのは事実。言わないとシートを広げろ・閉じろの案内へ落ちた = 59周目 iultra F2)。
    /// 送りの無い操作・検証では言わない(容器が読み込み中なら待てば出る = 待ちの案内を消さない)
    static func searchScopeHint(_ step: FlowStep, _ elements: [ElementInfo]?, isAndroid: Bool, framework: AppUIFramework? = nil) -> String {
        let reason = scopeReasonHint(step, elements, isAndroid: isAndroid, framework: framework)
        guard reason.isEmpty, let locator = step.locator, let elements, !(locator.scope ?? []).isEmpty,
              LocatorResolver.scopedPool(locator.scope, elements: elements) == nil else { return reason }
        return " (the scope's container is not in the tree after the search either, so there was nothing to search inside —"
            + " check the container's selector, or make sure the container is on this screen)"
    }

    static func scopeReasonHint(_ step: FlowStep, _ elements: [ElementInfo]?, isAndroid: Bool, framework: AppUIFramework? = nil) -> String {
        let childless = childlessScopeHint(step, elements, isAndroid: isAndroid, framework: framework)
        if !childless.isEmpty { return childless }
        if let locator = step.locator, let index = locator.index, let elements,
           let count = LocatorResolver.ordinalBeyondScope(locator, in: elements) {
            return " (inside the scope, \(count) element\(count == 1 ? " matches" : "s match") in the tree now, so there is no [\(index + 1)]"
                + " — the number counts what is in the tree at that moment, and a list that builds only the visible rows never holds the later ones:"
                + " point at the target by its label or #id)"
        }
        if let locator = step.locator, let index = locator.index, let elements, LocatorResolver.scopedPool(locator.scope, elements: elements) != nil,
           !(locator.scope ?? []).isEmpty, LocatorResolver.candidates(locator, elements: elements)?.isEmpty ?? true {
            return " (inside the scope, nothing in the tree now matches the part before [\(index + 1)]"
                + " — check its type or text against the tree, or point at the target by its label or #id)"
        }
        guard let locator = step.locator, let elements,
              let target = LocatorResolver.targetOutsideScope(locator, in: elements) else { return "" }
        let named = LocatorResolver.nearMatchSummary(target)
        if LocatorResolver.scopedPool(locator.scope, elements: elements) == nil {
            // 容器が木に無い理由は区別できない(セレクタの誤り / 画面の外 = Android の木は見えている窓だけ)。送れば出うる側を潰さない
            return " (the target itself is in the tree (\(named)), but the scope's container is not — either the container's selector is wrong,"
                + " or the container is off screen and scrolling may bring it into view; check the selector, or drop the scope /"
                + " name a container that holds the target)"
        }
        return " (the target itself is in the tree (\(named)) but not inside the scope, so waiting or scrolling will not bring it in"
            + " — drop the scope, or name the container that holds the target)"
    }

    static func childlessScopeHint(_ step: FlowStep, _ elements: [ElementInfo]?, isAndroid: Bool, framework: AppUIFramework? = nil) -> String {
        guard let locator = step.locator, let elements,
              let container = LocatorResolver.childlessScopeContainer(of: locator, in: elements) else { return "" }
        let reason: String
        if !LocatorResolver.childlessContainerIsGroup(container) {
            reason = " — it is \(EnglishArticle.indefinite(container.type)), which holds no other elements"
        } else if LocatorResolver.childlessScopeMayBeComposeFlattening(isAndroid: isAndroid, framework: framework) {
            reason = " — on iOS, Compose Multiplatform lists the contents of a Row/Column that only has a testTag beside it rather than under it"
        } else {
            reason = ""
        }
        return " (the scope's container \(TapTargetGeometry.describe(container)) is in the tree but has nothing under it,"
            + " so nothing can be found inside it\(reason). Point at the target without this scope: a unique #id, a label,"
            + " or a relative selector from an element next to it (e.g. #<id of a neighbour>:right))"
    }

    /// 操作の対象が解決できなかった失敗に添える(検証の失敗の `tapDiagnosisHint` と同じ証跡)。この手が tap なら直前の tap は
    /// 手の入口で控えたもの(`tapEvidenceAtEntry`)を使い、まだ比べていない直前の tap は解決に使った木と比べて足す。**追加の撮影はしない・タップの記録は変えない**。
    /// 名指しした回はステップの注記の印(`unchangedTapBeforeFailure`)を立てる = 失敗の文面を組むときだけ呼ぶ
    /// (sut-ec-mobile: 保存の tap が空振り → 戻る → 次の tap が「解決できない」で、空振りした保存を名指しできなかった)
    func unresolvedActionTapHint(_ elements: [ElementInfo]) -> String {
        var taps = stillUnchangedEarlierTaps(tapEvidenceAtEntry.earlier, at: elements)
        if let pending = tapEvidenceAtEntry.pending, !pending.treeChangedAfterFire, ContentSignature.same(pending.before, elements) {
            taps.append(pending.description)
        }
        guard !taps.isEmpty else { return "" }
        noteCodesThisStep.insert(.unchangedTapBeforeFailure)
        // 比べた相手は次のタップとは限らない(この手は type 等でありうる)= 「次の手」と言う
        return earlierTapsHint(Array(taps.suffix(Self.unchangedEarlierTapsLimit)), also: false, nextAction: "the step")
    }

    /// iOS の木はアプリのプロセスだけ(in-app / XCUITest とも)。SpringBoard のアラート(権限の要求等)を
    /// 出したタップも木では「無変化」に見えるので、飲まれたと言い切らない(M1mini の E2E-iOS 16 S0010:
    /// 写真の権限アラートが 5 秒以内に出なかった赤に、この注記が「飲まれた」と誤誘導した)。
    /// Android は権限ダイアログがアクティブウィンドウとして木に載るので足さない
    private var outOfAppCaveat: String {
        isAndroid ? "" : ", or it raised a system alert (e.g. a permission request), which is drawn outside"
            + " the app and never appears in its tree"
    }

    /// **失敗したステップの対象が直前の tap の対象と違っても黙らない**: tap の結果を別の要素(選択の表示等)で確かめて落ちる場面が、
    /// この注記がいちばん役に立つ所(SwallowedInteractionTests.testFailureReportsHowFarTheTargetMovedAfterTheTap)。文言は事実だけ(OI-184 ②)
    private func lastTapHint(_ elements: [ElementInfo]?) -> (text: String, unchanged: Bool) {
        guard let last = lastInteraction, let elements, !elements.isEmpty else { return ("", false) }
        // 撃った後に別の署名の木を観測していた(通った検証・探索の払い・時間で元へ戻る画面)なら「全く変えなかった」は事実と違う
        // その tap が容器の寄せを撃っていたなら、基準(`before`)は寄せの後の木 = 押した結果が寄せで木の外へ出た形も「無変化」に見える。
        // 寄せのほうは失敗文の別の行(annotatedWithPrecedingNudge)が事実として言うので、ここで「飲まれたかも」と名指さない
        let nudgedByThatTap = [nudgeInForceThisStep, nudgeThisStep].contains { $0?.description == last.description }
        if !last.treeChangedAfterFire, !nudgedByThatTap, ContentSignature.of(elements) == ContentSignature.of(last.before) {
            var text = " (the preceding \(last.description) did not change the screen at all"
                + "; the interaction may have been swallowed\(outOfAppCaveat)"
            if let taken = last.pointTakenBy {
                // 名指しであって貼れるセレクタの保証はしない(TapTargetGeometry.describe と同じ判断。
                // エスケープ未対応)
                let label = taken.identifier.map { "#\($0)" } ?? taken.label.map { "\"\($0)\"" }
                    ?? taken.type
                text += " — its point was inside \(label), which is in front of the target"
            } else if last.pointTakenSuppressed {
                noteCodesThisStep.insert(.occluderNamingSuppressed)
            }
            if last.underSystemWindow {
                text += " — a system window floating above the app (such as a notification or the clipboard preview) was over"
                    + " its point when it was sent"
            }
            // 複数一致で押せない型(文字)を撃っていたなら、画面が変わらなかった理由はそれが本命(名指しで避けられる)
            if let ambiguous = last.ambiguousUnpressableFact {
                return (text + " — \(ambiguous))" + FailureTextLayout.remedyLine(AmbiguousMatch.nameRemedy), true)
            }
            return (text + ")", true)
        }
        guard let now = ElementCorrespondence.relocate(last.target, in: elements) else { return ("", false) }
        let dx = now.frame.x - last.target.frame.x
        let dy = now.frame.y - last.target.frame.y
        guard (dx * dx + dy * dy).squareRoot() >= Self.movedTargetThreshold else { return ("", false) }
        // 「動く前の座標を撃った」とは言わない: tap は ref で撃たれ、ブリッジが撃つ時点の枠の中心へ解決する。動いたのは tap の結果
        // (焦点 → キーボードで押し上げ等)のことが多く、失敗したステップが tap と無関係でも同じ文が付いていた
        // 動いたのは直前の tap の対象(失敗したステップの対象とは限らない)= 主語を「the target」にしない(探索 11/27 amax F1)
        return (" (the element that \(last.description) hit has moved (\(Int(saturating: dx)),\(Int(saturating: dy))) since that tap"
            + " — the layout shifted after that tap\(keyboardIsShownOnLastRead ? " (the soft keyboard is up, which may have pushed the content)" : "")."
            + " This is only a fact about the screen: the tap itself may have been fine)", false)
    }

    /// 直近に読んだ木でキーボードが出ているか。読んでいなければ false = 「キーボードのせい」の例示は添えない
    private var keyboardIsShownOnLastRead: Bool {
        lastTreeThisStep.map(KeyboardWait.isShown) == true
    }

    /// 「動いた」と言い切る下限(pt)。整定のわずかな揺れやサブピクセルで注記を出さないための床。
    /// 実測の取りこぼしは 98pt 級(docs/verification/ の計装記録)なので、この値で十分拾える
    static let movedTargetThreshold: Double = 8

}

/// ステップの中で聞いた `/touchlands` の控え(`StepExecutor.touchLandsReusingThisStep`)。
/// 鍵に ref の枠を含める = 間に木を撮り直して番号が別の要素を指すようになったら一致しない
struct TouchLandsAsked {
    struct Key: Equatable {
        let x: Double, y: Double, refs: [Int], frames: [FTRect?]
    }
    let key: Key
    let answer: TouchLandsResponse?

    static func key(x: Double, y: Double, refs: [Int], in elements: [ElementInfo]) -> Key {
        let sorted = Array(Set(refs)).sorted()
        return Key(x: x, y: y, refs: sorted, frames: sorted.map { ref in elements.first { $0.ref == ref }?.frame })
    }
}
