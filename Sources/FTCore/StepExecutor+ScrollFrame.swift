// StepExecutor+ScrollFrame.swift
// scrollFrame の解決とスクロール経路の合成。本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {

    /// `scrollFrame` を解決するためだけの snapshot。**scroll/flick は scrollFrame の有無に
    /// 関わらず毎回呼ぶ**(未指定でも画面全体を対象に座標を作る必要があり、かつ
    /// キーボード表示中かどうかの唯一の検知手段でもある)。scrollToEdge はこの関数を使わない
    /// (settledSignature が毎周すでに撮っている木をそのまま使い回す)
    func snapshotForScrollFrame(phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        let clock = ContinuousClock()
        let start = clock.now
        let snapshot = try await driver.snapshot()
        phase.snapshotMs += Self.ms(clock.now - start)
        return snapshot
    }


    /// 実移動量が容器のこの割合を超えたら刻みを詰める(飛び越しの余裕を残す)
    /// **もう動かない**と判定するまでの連続周回数。1 だと遅れて描画される行を取りこぼす
    static let unmovedRoundsToStopSearch = 2

    /// 逆走査の刻み(容器に対する割合)と上限本数。**失敗が確定してからしか撃たない**ので
    /// 上限は「近くを通り過ぎた」を拾える程度でよい(遠くまで戻すと失敗が遅くなるだけ)
    static let reverseSweepSpanRatio: Double = 0.5
    static let reverseSweepMaxSwipes = 8
    /// 順方向の払いが行を飛び越した(`contentSkipped`)探索の逆走査で、探索で撃った払い1本あたり(寄せ・回収・払い直しも数える = 多めに倒れる)に許すドラッグの本数(DR-263)。
    /// 根拠: 飛び越した払いは1本で容器の1倍以上送り、実測の最大は約 1.85 倍(SE3 の実機・Flutter・枠なし 620pt / 容器 339pt)。
    /// 逆走査の1本は容器の半分(`reverseSweepSpanRatio`)なので、払い1本ぶんを戻すのに 4 本。普段は開始位置を越えた・動かなくなったで
    /// 先に止まる(上限は安全網)。尽きたときは失敗文が「開始位置へ戻る前に上限で止めた」と言う
    static let reverseSweepDragsPerSkippingSwipe = 4

    /// 逆走査の上限本数。飛び越しを観測しなかった探索は `reverseSweepMaxSwipes` のまま
    static func reverseSweepBudget(forwardSwipes: Int, contentSkipped: Bool) -> Int {
        guard contentSkipped else { return reverseSweepMaxSwipes }
        return max(reverseSweepMaxSwipes, forwardSwipes * reverseSweepDragsPerSkippingSwipe)
    }
    /// 逆走査のドラッグ速度(px/s)。**フリングの閾値を下回る**ことが目的で、速いと慣性で走り、
    /// 遅いと1周が高くつく
    static let reverseSweepDragSpeed: Double = 120

    static let travelCeilingRatio: Double = 0.8
    /// 詰めるときの倍率(急に効かせすぎると往復が増えるので緩やかに)
    static let spanShrinkFactor: Double = 0.6
    /// 刻みの下限(これ以上小さくすると周回数が増えるだけ)
    static let minSpanScale: Double = 0.25

    /// 直前のスワイプで**実際に動いた量**。前後のスナップショットに共通する要素の frame 差の
    /// 中央値で測る(1要素だと再利用セルのラベル振れに引きずられる)。
    ///
    /// **共通要素が無いときは nil(不明)を返す**。「1画面ぶん動いた」とは限らず、画面遷移や
    /// id を持たない画面でも同じ状態になるため、行き過ぎと読むと**刻みを縮め続けて到達できなくなる**
    /// (実際に踏んだ: #txt_offscreen への scrollTo が maxSwipes を使い切って失敗)
    /// **スワイプで中身が入れ替わった領域**の推測 = スクロールした容器。
    /// 2枚の木を比べ、**後の木にだけ現れた要素**の clip 元を数えて最頻のものを採る。
    ///
    /// **スワイプ点から推測してはいけない**: 既定スワイプの始点はブリッジ側の比率
    /// (Android は画面 70%)で、ホストは知らない。中央と決め打つと、下寄せの容器で nil になる
    /// (実測)。**動いた要素から採るのも駄目** —— 飛び越したときは
    /// 2枚の木に共通の要素が1つも無い(だから「消えた/現れた」で見る)
    static func changedContentContainer(before: SnapshotResponse, after: SnapshotResponse)
        -> FTRect? {
        let known = Set(before.elements.compactMap(\.identifier).filter { !$0.isEmpty })
        var tally: [String: (rect: FTRect, count: Int)] = [:]
        for element in after.elements {
            guard let id = element.identifier, !id.isEmpty, !known.contains(id),
                  let container = ContainerGeometry.clippingContainer(of: element, in: after.elements,
                                                    inferring: true)
            else { continue }
            let key = "\(container.x),\(container.y),\(container.width),\(container.height)"
            tally[key] = (container, (tally[key]?.count ?? 0) + 1)
        }
        return tally.values.max { $0.count < $1.count }?.rect
    }

    /// 中身の**入れ替わり**では採れないときの対**: 位置が動いた要素の clip 元。
    /// iOS(Compose)は可視域の外の行も木に残す(ghost)ので id 集合が変わらず、
    /// `changedContentContainer` が nil になる —— そのぶんフレームは動くのでこちらで拾える
    static func movedContentContainer(before: SnapshotResponse, after: SnapshotResponse,
                                      vertical: Bool) -> FTRect? {
        // 同じ id の先頭同士を組まない(動いていない一覧も「動いた」と数える。鍵は `uniquelyIdentified`)
        let index = uniquelyIdentified(before.elements)
        var tally: [String: (rect: FTRect, count: Int)] = [:]
        for (id, element) in uniquelyIdentified(after.elements) {
            guard let old = index[id] else { continue }
            let delta = vertical ? element.frame.y - old.frame.y : element.frame.x - old.frame.x
            guard abs(delta) > 1,
                  let container = ContainerGeometry.clippingContainer(of: element, in: after.elements,
                                                    inferring: true)
            else { continue }
            let key = "\(container.x),\(container.y),\(container.width),\(container.height)"
            tally[key] = (container, (tally[key]?.count ?? 0) + 1)
        }
        return tally.values.max { $0.count < $1.count }?.rect
    }

    /// 木の**形だけ**から採るスクロール容器(2枚の比較が要らない最後の手段)。
    /// **子がはみ出している clip 領域**を探す —— はみ出しはスクロールで外へ出た子の姿で、
    /// 静止した木にも残る。iOS(Compose)は id 集合も frame も変わらないことがあり、
    /// `changedContentContainer` / `movedContentContainer` がどちらも nil になる
    static func overflowingContainer(in snapshot: SnapshotResponse) -> FTRect? {
        var tally: [String: (rect: FTRect, count: Int)] = [:]
        for element in snapshot.elements {
            guard let container = ContainerGeometry.clippingContainer(of: element, in: snapshot.elements,
                                                    inferring: true),
                  // 完全に外 = スクロールで押し出された子(またぎは数えない)
                  ScrollGeometry.intersection(element.frame, container) == nil
            else { continue }
            let key = "\(container.x),\(container.y),\(container.width),\(container.height)"
            tally[key] = (container, (tally[key]?.count ?? 0) + 1)
        }
        return tally.values.max { $0.count < $1.count }?.rect
    }

    /// `region` の中のラベルの集合が前の木と違うか(id の無い行・id を共有する行の一覧が動いた印)。突き合わせで動いた要素が無い読みを
    /// 「moved 0」と書かず「moved ?」と書く境界にだけ使う(記録の文だけ・判定と払いの重みには使わない)。中が空の読みは言わない
    static func labelsChanged(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let a = regionLabels(before, region), b = regionLabels(after, region)
        return !a.isEmpty && !b.isEmpty && a != b
    }

    /// `region` の中のラベルが前の木と1つも共通しない(どちらも空でない)= 突き合わせの鍵が無い行(id を共有する・id の無い行)の一覧を
    /// 1本で窓ごと送り越した印。id を共有する行の一覧(RN の年の一覧 = `text1`)で飛び越しを数えないと容器の大きさへの切り替え(DR-263)が
    /// 撃たれず、一覧にある行を「無い」と赤にした(r4 alocal F1 = 1本 13〜14 行・窓 8 行)
    /// **比べるのは id を木で共有する要素だけ・その中で動かなかった物(ラベルも枠も同じ = id を共有するタブの項目等)は外す** —— 枠の無い探索の
    /// 比べる範囲は画面全体で、動かない物を残すと共通に数えられて飛び越しを1度も数えなかった(デバイスで 6/6 赤のまま)。共有する id に絞るのは、退行の元(同じ id の行を
    /// 組まなくした = 04c0446ef)の範囲だけを戻すため: id の無い一覧・その場で書き換わる表示(時計・%)を飛び越しに数えると、DR-263 の切り替え・
    /// 逆走査の予算・「行き過ぎた」の注記が id の無い一覧にまで新しく掛かる
    static func labelsShareNone(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let a = labelledPairs(before, region, sharedIDsOnly: true), b = labelledPairs(after, region, sharedIDsOnly: true)
        let still = a.intersection(b)
        let moved = { (pairs: Set<String>) in Set(pairs.subtracting(still).map { String($0.prefix { $0 != "\u{1}" }) }) }
        let left = moved(a), arrived = moved(b)
        return !left.isEmpty && !arrived.isEmpty && left.isDisjoint(with: arrived)
    }

    /// `region` の中のラベルと枠の組が前の木と同じ(空でない)= 突き合わせの鍵が無い木で「何も動いていない」と言える事実(記録の文だけ)
    static func labelledFramesUnchanged(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let a = labelledPairs(before, region, sharedIDsOnly: false)
        return !a.isEmpty && a == labelledPairs(after, region, sharedIDsOnly: false)
    }

    private static func labelledPairs(_ s: SnapshotResponse, _ region: FTRect, sharedIDsOnly: Bool) -> Set<String> {
        var idCount: [String: Int] = [:]
        if sharedIDsOnly { for e in s.elements { if let id = e.identifier, !id.isEmpty { idCount[id, default: 0] += 1 } } }
        return Set(s.elements.compactMap { e -> String? in
            guard let label = e.label, !label.isEmpty, ScrollGeometry.intersection(e.frame, region) != nil else { return nil }
            if sharedIDsOnly, (e.identifier.flatMap { idCount[$0] } ?? 0) < 2 { return nil }
            return "\(label)\u{1}\(e.frame.x),\(e.frame.y),\(e.frame.width),\(e.frame.height)"
        })
    }

    private static func regionLabels(_ s: SnapshotResponse, _ region: FTRect) -> Set<String> {
        Set(s.elements.compactMap { e -> String? in
            guard let label = e.label, !label.isEmpty, ScrollGeometry.intersection(e.frame, region) != nil else { return nil }
            return label
        })
    }

    /// 払った後の木の `region` に、前の木に無かった `#id` の要素が出たか(中身が入れ替わった印)。記録の文だけに使う(判定には使わない)
    static func contentReplaced(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let previous = Set(before.elements.compactMap { $0.identifier }.filter { !$0.isEmpty })
        return after.elements.contains { element in
            guard let id = element.identifier, !id.isEmpty, !previous.contains(id) else { return false }
            return ScrollGeometry.intersection(element.frame, region) != nil
        }
    }

    /// 木に突き合わせの鍵(`uniquelyIdentified`)を持つ要素が1つでもあるか。`measuredTravel` / `measuredContentDirection` は
    /// 鍵のある要素しか突き合わせないので、無い木では「量れない」(入れ替わった・飛び越したとは言えない)
    static func hasIdentifiedElement(_ snapshot: SnapshotResponse) -> Bool {
        !uniquelyIdentified(snapshot.elements).isEmpty
    }

    /// 突き合わせの鍵 → 要素。鍵は**木の中で1つだけの id**、id を共有する要素は **id とラベルの組がその木で1つだけ**のとき
    /// その組(ラベルの無い・同じラベルの重複は鍵にしない)。**同じ id の先頭同士を組まない** —— 行を使い回す一覧
    /// (`android:id/text1` = RN の年の一覧)では先頭が別の行に替わり、向きも量も別物になった(実際は上へ動いたのに
    /// 「content went down」= r3 探索)。出現順で組むのも誤る(払いの端数ぶんずれた位置同士を組む)。画面外の行も残す木
    /// (iOS の Compose)は id とラベルの組で同じ行を組める
    static func uniquelyIdentified(_ elements: [ElementInfo]) -> [String: ElementInfo] {
        var idCount: [String: Int] = [:]
        for e in elements { if let id = e.identifier, !id.isEmpty { idCount[id, default: 0] += 1 } }
        var seen: [String: ElementInfo] = [:], dup: Set<String> = []
        for e in elements {
            guard let id = e.identifier, !id.isEmpty else { continue }
            let key: String
            if idCount[id] == 1 { key = id } else if let label = e.label, !label.isEmpty { key = id + "\u{1}" + label } else { continue }
            if seen[key] != nil { dup.insert(key) } else { seen[key] = e }
        }
        return seen.filter { !dup.contains($0.key) }
    }

    /// `ignoringUnmoved`: 動かなかった要素を中央値から外す(探索の記録用)。固定の見出し・タブなど id 付きで動かない要素が
    /// 多い木では、中身が動いても中央値が 0 になる(Google マップの場所シートの口コミ一覧で実測)。刻みの自己補正は今の値のまま
    static func measuredTravel(before: SnapshotResponse, after: SnapshotResponse,
                               vertical: Bool, ignoringUnmoved: Bool = false) -> Double? {
        var deltas: [Double] = []
        let index = uniquelyIdentified(before.elements)
        for (id, element) in uniquelyIdentified(after.elements) {
            guard let previous = index[id] else { continue }
            deltas.append(vertical ? previous.frame.y - element.frame.y
                                   : previous.frame.x - element.frame.x)
        }
        guard !deltas.isEmpty else { return nil }
        let moved = deltas.map(abs).filter { $0 > 1 }
        let sorted = (ignoringUnmoved && !moved.isEmpty ? moved : deltas.map(abs)).sorted()
        return sorted[sorted.count / 2]
    }

    /// 中身が動いた向き(`up` / `down` / `left` / `right`)。共通の id の要素のうち 1 より動いたものの符号つきの中央値。
    /// 動いた要素が無ければ nil。探索の記録に添える測る口(上向きの探索が実際に上へ動いたかを後から読む)で、判定には使わない
    static func measuredContentDirection(before: SnapshotResponse, after: SnapshotResponse, vertical: Bool) -> String? {
        let index = uniquelyIdentified(before.elements)
        let deltas = uniquelyIdentified(after.elements).compactMap { id, element -> Double? in
            guard let previous = index[id] else { return nil }
            let delta = vertical ? previous.frame.y - element.frame.y : previous.frame.x - element.frame.x
            return abs(delta) > 1 ? delta : nil
        }.sorted()
        guard !deltas.isEmpty else { return nil }
        let median = deltas[deltas.count / 2]
        return vertical ? (median > 0 ? "up" : "down") : (median > 0 ? "left" : "right")
    }

    /// 指定した `scrollFrame` が**スクロールできない領域**を指していないか。
    /// 指していれば座標は正しく作られ、スワイプは 200 を返し、**何も起きない**(端に達したのと
    /// 区別できないので署名では検出できない)= 黙った空振りになる。
    ///
    /// **判定に使えるのは「true を見つけたとき」だけ**: `scrollable` を申告できないブリッジ
    /// (Compose/Flutter の in-app)では全要素が nil になるので、そこで警告すると誤報になる。
    /// だから**画面のどこかに scrollable=true が1つでもあるとき**にだけ判定する。
    /// 戻り値は注記(nil = 問題なし・申告できないブリッジ)
    static func scrollFrameNote(_ frame: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        guard snapshot.elements.contains(where: { $0.scrollable == true }) else { return nil }
        if frame.scrollable == true { return nil }
        // 容器そのものが scrollable でなくても、**中のスクロール可能な要素**が動けば意図は満たされる
        // (「リストを包む枠」を指定するのは自然な書き方)
        let inside = snapshot.elements.contains { element in
            element.scrollable == true && ScrollGeometry.intersection(element.frame, frame.frame) != nil
        }
        if inside { return nil }
        return "the specified scrollFrame is not scrollable"
            + " (the swipe lands there but nothing moves)"
    }

    /// 失敗の文言に、直前の探索(同じステップの内蔵探索か1つ前の scrollTo)が撃った見切れの寄せの事実を添える。
    /// **同じ対象に撃った操作が失敗したときだけ**(対象の鍵が合わなければ黙る)
    func annotatedWithClipRecovery(_ status: StepResult.Status) -> StepResult.Status {
        guard case .failed(let message) = status, let element = resolvedElementThisStep,
              let fact = clipRecoveryFactThisStep ?? clipRecoveryFactFromPreviousStep,
              !fact.key.isEmpty, fact.key == Self.clipFactKey(element) else { return status }
        return .failed(FailureTextLayout.addingToFact(" (note: " + fact.note + ")", to: message))
    }

    /// 型つきの scrollFrame が解けないとき、**同じ id の要素が別の型で木にある**なら、その型と書き方を言う
    /// (型の呼び名は in-app の木と XCUITest の木で違う: 片方の `other` が他方では `scrollView`)。型を無視して採りはしない
    /// (型で絞った書き手の意図を黙って外さない)。id か型が無い指定・同じ id が木に無いときは nil
    static func scrollFrameTypeAdvice(_ step: FlowStep, in snapshot: SnapshotResponse) -> String? {
        guard let locator = step.scrollFrame, let type = locator.type, locator.id != nil, locator.index == nil,
              locator.relative?.isEmpty ?? true else { return nil }
        var untyped = locator
        untyped.type = nil
        let others = (LocatorResolver.candidates(untyped, elements: snapshot.elements) ?? [])
            .filter { $0.type != type && !$0.type.isEmpty }
        guard let other = others.first(where: { $0.scrollable == true }) ?? others.first,
              let id = other.identifier, !id.isEmpty else { return nil }
        return "The tree has #\(id) as `\(other.type)`, not `\(type)` (a type name can differ between the in-app and XCUITest"
            + " trees) — write scrollFrame: \"#\(id)\" or \".\(other.type)#\(id)\"."
    }

    /// 明示 scrollFrame が解決できないときの fail-fast 文言。呼び手ごとに動詞(action)を渡す
    /// (scrollTo/exist/notExist 系="search"・scroll/scrollToEdge="swipe"・flick="flick")。
    /// **`swipes > 0`(容器が解決していたのに送信中に消えた)なら文言を差し替える** ——
    /// スワイプ送信後にも「送られなかった」と言うのは嘘になるため(動詞は action のまま。アプリが消えた回は
    /// `scrollFrameDisappearedFailure` が先に事実を言う)
    /// `typeAdvice` = `scrollFrameTypeAdvice`(型つきの指定が、同じ id の別の型の要素に当たらなかったときの書き方の案内)
    static func scrollFrameFailFastMessage(_ step: FlowStep, action: String, swipes: Int, typeAdvice: String? = nil) -> String {
        let sel = step.scrollFrame?.summary ?? "?"
        guard swipes > 0 else {
            let verb = action == "search" ? "the search was not run" : "the \(action) was not sent"
            return "scrollFrame \"\(sel)\" matched nothing on this screen, so \(verb) —"
                + " a whole-screen swipe could tap something under the finger."
                + FailureTextLayout.remedyLine("Fix the scrollFrame selector, or remove it to search the whole screen.")
                + (typeAdvice.map { FailureTextLayout.remedyLine($0) } ?? "")
        }
        return "scrollFrame \"\(sel)\" disappeared from the tree after \(swipes) swipe(s),"
            + " so the \(action) stopped."
    }

    /// 名指しの容器(`scrollFrame:`)がブリッジの申告で払う軸と別の軸にしか動かないなら、撃たずに断る文(`ContainerGeometry.declaresOnlyOtherAxis`)。
    /// 撃つと指が容器の高さの中で項目の上から出ず、Android の View・CMP・RN はその項目の click にする(E2E の横のカルーセルの項目が選ばれた)。
    /// 申告の無い容器(iOS・in-app)・枠なしは nil = 従来どおり撃つ
    static func declaredOtherAxisRefusal(step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool) -> String? {
        guard let container = DeclaredScrollEdge.namedContainerOnOtherAxis(step: step, in: snapshot, vertical: vertical) else { return nil }
        let argument = step.action == "scrollTo" ? "direction" : "scroll"
        let along = vertical ? "horizontally" : "vertically", across = vertical ? "vertical" : "horizontal"
        return "the scrollFrame \(TapTargetGeometry.describe(container)) reports it scrolls only \(along),"
            + " and a \(across) swipe inside it can press one of its items"
            + FailureTextLayout.remedyLine((step.locator == nil ? "Swipe it \(along)" : "Search along its own axis with \(argument): \(vertical ? ".left / .right" : ".up / .down")")
                + ", or name the area that scrolls \(vertical ? "vertically" : "horizontally") with scrollFrame:")
    }

    /// 探索の断り(`declaredOtherAxisRefusal`)。最初の読みで何も撃つ前に呼ぶ。対象を探していない = `searchStoppedWithoutLooking`
    /// (select の空要素・notFound の記録・notExist の緑にしない)
    func declaredOtherAxisStop(step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool, viaXCUITest: Bool) -> ScrollSearchResult? {
        guard let refusal = Self.declaredOtherAxisRefusal(step: step, in: snapshot, vertical: vertical) else { return nil }
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: 0, swipes: 0)
        stopped.scrollFrameOtherAxis = true
        stopped.refusedOtherAxis = true
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — no swipe was sent: \(refusal)"
        return stopped
    }

    /// 指定した `scrollFrame` が払う軸と違う軸にしか動かないときの注記(flick 用。申告か直下の子の並びで言えるときだけ)
    static func scrollFrameOtherAxisNote(_ frame: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool) -> String? {
        guard ContainerGeometry.runsOtherAxis(frame, in: snapshot.elements, vertical: vertical) else { return nil }
        return "the specified scrollFrame scrolls \(vertical ? "horizontally" : "vertically") only"
            + " (the flick goes \(vertical ? "vertically" : "horizontally"), so nothing moves)"
    }

    /// 指定した `scrollFrame` が**複数の要素に当たった**ときの申告。`matchDetailed` は
    /// 添字が無ければ `matches[0]` を黙って採るので、同名の容器が並ぶ画面
    /// (Android の `#recycler_view` は1画面に3〜4個)では**preorder 先頭の横カルーセル**を
    /// 掴んだまま「見つからない」で終わる。何を掴んだかと `[n]` の書き方まで出す。
    /// 添字を明示しているときは選択済みなので黙る
    static func ambiguousScrollFrameNote(_ locator: FlowLocator, picked: ElementInfo,
                                         in snapshot: SnapshotResponse) -> String? {
        guard locator.index == nil,
              let matches = LocatorResolver.candidates(locator, elements: snapshot.elements),
              matches.count >= 2 else { return nil }
        let f = picked.frame
        let position = matches.firstIndex { $0.ref == picked.ref } ?? 0
        let used = position == 0 ? "the first one" : ScrollFrameResolution.skippedFirstPhrase(position)
        return "the scrollFrame selector matched \(matches.count) elements; \(used)"
            + " (\(Int(saturating: f.x)),\(Int(saturating: f.y)) \(Int(saturating: f.width))x\(Int(saturating: f.height))) was used"
            + " — add [n] to pick another"
    }

    /// `scrollFrame` 指定時のスワイプ座標。**nil = 全画面固定へ落ちる**。
    /// 落ちる条件は「指定が無い」「削りすぎて動かせない」の2つ(「その画面で解決できない」は
    /// runScrollSearch と scroll/scrollToEdge/flick の fail-fast が扱う ——
    /// ここで黙って nil を返すと、呼び手が全画面スワイプへ退化してしまう)。
    ///
    /// **毎回の snapshot から解決し直す**: 容器の矩形はスクロールやレイアウト変化で動く。
    /// 較正値は持たない(WebView のヒント跳躍と同じ自己補正の方針)
    func scrollPath(step: FlowStep, intent: FTSwipeIntent,
                            in snapshot: SnapshotResponse) -> FTSwipePath? {
        guard Self.coordinateScrollEnabled else { return nil }
        // FlowStep.direction は**指の向き**(ブリッジへ渡る語彙)。コンテンツ基準へ戻すのに
        // 逆写像を書き足さない —— 写像は `FTScrollDirection.swipe` の1箇所だけという契約
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let direction = FTScrollDirection.allCases.first { $0.swipe == finger } ?? .down
        let vertical = direction == .up || direction == .down

        guard let container = scrollContainer(step: step, in: snapshot, vertical: vertical) else {
            return nil
        }

        // 自己補正(spanScale)は探索だけに掛ける。**較正表を持たない**のが方針で、
        // 実移動量を毎周測って次の刻みを詰める(WebView のヒント跳躍と同じ考え方)
        let base = step.startMarginRatio
            ?? FTScrollDefaults.startMarginRatio(intent: intent, vertical: vertical)
        let baseEnd = step.endMarginRatio
            ?? FTScrollDefaults.endMarginRatio(intent: intent, vertical: vertical)
        let scaled = Self.scaledMargins(start: base, end: baseEnd, scale: spanScale)
        // **ソフトキーボードの上でスワイプの始点を作らない**: viewport は常に `snapshot.screen`
        // だったため、キーボード表示中は始点がキーボード面に乗り(常にタッチを飲む)、
        // 中身がほぼ動かなかった(iPhone 13 実測: .search マージンで始点 y=633、
        // キーボード上端 y=509)。**container の式は変えない** —— viewport 側だけを実効
        // キーボード矩形(chrome 込み)で削る。キーボードが無ければ excludingKeyboard: nil で
        // screen がそのまま返るので、無キーボード時は1バイトも変わらない
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame,
                                                 in: snapshot.elements, screen: snapshot.screen).frame
        let screen = snapshot.screen
        let viewport = ScrollGeometry.viewport(screen, excludingKeyboard: keyboard)
        // **キーボードで実際に削られたときだけ**キーボード側のマージンを詰める(iPhone 13
        // 実測: .search マージンのまま 509pt に縮んだ viewport を刻むと 13 スワイプ/21秒かかった。
        // クリップ前は screen と一致するので、この比較で「削られたか」だけを見分ける)
        var margins = scaled
        if let keyboard, viewport.height < screen.height {
            let keyboardBelow = keyboard.y > screen.y + screen.height / 2
            margins = ScrollGeometry.marginsForKeyboardClippedViewport(
                start: scaled.start, end: scaled.end, direction: direction,
                keyboardBelow: keyboardBelow)
        } else if let area = ScrollGeometry.intersection(container, viewport) {
            // **キーボードで削られていないときだけ**下部 chrome の床を掛ける(削られているなら
            // 下端はキーボードの上端で、そこはタブバーではない = 上の分岐が担当する)。
            // 比だけの始点は窓が低いほど下端へ寄り、横向きではタブバーの上に落ちる
            // (`BridgeAPI.bottomChromeClearance` の実測)
            margins.start = ScrollGeometry.startMarginClearingBottomChrome(
                start: margins.start, area: area,
                viewportBottom: viewport.y + viewport.height, direction: direction)
        }
        // **枠を覆う一覧の外の手前の層(シート等)の上で指を置かない**(塗り順のある木だけ。`DragStartFrontLayer`。探索の見切れの窓と同じ見分け):
        // E2EY-RN の半分のシートで、型だけの `.scrollView` が先頭のシートの裏の本文の一覧(0,168 402x672)に当たり、始点 y≈740 が
        // シート(568〜)の上に落ちて一覧が動かなかった。下部 chrome の床は外す前の窓で決める(外した下端はタブバーではない)
        // 層の下端が「画面の下端に届く」は下端のシステムバーを除いた見えている帯で見る(バーの分だけ届かないミニプレーヤーを外す)
        let reach = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: vertical).map {
            DragStartFrontLayer.visibleViewport(
                viewport, target: $0, in: snapshot.elements, paintOrderIsReal: paintOrderIsReal(snapshot.elements),
                systemBottomBand: DragStartFrontLayer.bottomSystemBand(
                    of: viewport, screen: screen, isAndroid: isAndroid, pointScale: driver.pointScale))
        } ?? viewport
        var path = ScrollGeometry.path(
            container: container,
            viewport: reach,
            direction: direction,
            startMarginRatio: margins.start,
            endMarginRatio: margins.end)
        // Android は指がタッチの遊びを越えるまで中身が動かない = 刻みから遊びの分が欠ける。終点を延ばして刻みどおり動かす
        if isAndroid, let base = path {
            path = ScrollGeometry.compensatingTouchSlop(
                base, slop: ScrollGeometry.androidTouchSlopDp * driver.pointScale, viewport: reach)
        }
        // **容器は解決したのに動かせる幅が無い**(margin で潰れた・画面と交差しない等)。
        // fail-fast はここを通らない(容器自体は見つかっている)ので、黙って全画面へ落ちる前に
        // 理由を残す(1ステップにつき1回 = pendingScrollFrameNote の空きで判定)
        if path == nil, step.scrollFrame != nil || step.scrollFrameRect != nil,
           pendingScrollFrameNote == nil {
            // 「specified」は書き手が locator で渡したときだけ。rect はツールが内部で借りる枠(モーダル・見切れ・キーボードの帯等)でも埋まる
            pendingScrollFrameNote = (step.scrollFrame != nil ? "the specified scrollFrame" : "the scroll frame in use")
                + " resolved but leaves nothing to move, so the whole screen was swiped"
        }
        if let path { lastScrollPathScreen = (path, screen) }
        return path
    }

    /// キーボードの帯を除いた範囲の中の払いの余白比(両端)。帯の上に残る領域は横向きで低く(Pixel 4a の横向きで上の約 344px)、
    /// 通常の余白(.search で始点 0.85 側)だと始点が縁へ寄って掴めない一方、広げすぎるとキーボードの縁へ落ちる。
    /// 尽きたとき(`ScrollGeometry.minUsableDistance` 未満)は軌跡を作らず、キーボードを閉じる
    static let keyboardBandSwipeMarginRatio: Double = 0.15
    /// 軌跡の長さの下限 = タッチの遊び(`androidTouchSlopDp`)の何倍か。指が遊びを越えるまで中身は動かないので、
    /// 越えた後に動く距離が残る 3 倍を下限にする。下回る帯は軌跡を作らずキーボードを閉じる
    static let keyboardBandMinSlops: Double = 3

    /// 画面の端に付いたキーボードを除いた残りの帯(キーボードの上/下)。端に付いていなければ nil。
    /// `ScrollGeometry.viewport` と違い、帯が画面の中心線をまたいでも画面全体にしない
    /// 画面の上端に付く帯から外す上の余白(dp)。Android の木の screen はステータスバーを含み、上端の近くから指を下ろすと
    /// 通知シェードを引き出した(Pixel 4a の横向き・帯 344px で始点 y≈51px)。ステータスバーは 24dp・切り欠きのある機種で
    /// 最大 48dp 前後なので 48dp を外す。残りが軌跡の下限に足りなければ呼び手はキーボードを閉じる側へ倒れる。
    /// iOS(pointScale 1 = 48pt)も上端から指を下ろすと通知センターを引き出すので外す(横向きの帯 0〜178pt から 48pt 外しても 130pt 残る)
    static let keyboardBandTopReserveDp: Double = 48

    static func keyboardFreeBand(screen: FTRect, keyboard: FTRect, topReserve: Double = 0) -> FTRect? {
        if keyboard.y + keyboard.height >= screen.y + screen.height - 1 {
            let top = screen.y + topReserve
            guard keyboard.y - top > 0 else { return nil }
            return FTRect(x: screen.x, y: top, width: screen.width, height: keyboard.y - top)
        }
        if keyboard.y <= screen.y + 1 {
            let top = keyboard.y + keyboard.height
            return FTRect(x: screen.x, y: top, width: screen.width, height: screen.y + screen.height - top)
        }
        return nil
    }

    /// `ScrollGeometry.viewport(_:excludingKeyboard:)` の結果がなおキーボードに重なるとき(帯が中心線をまたいだ = 横向き)だけ、
    /// 帯の中へ収める。収められなければ(帯が無い・重なりが尽きる)そのまま返す。iOS も同じ(横向きの iPhone はキーボードが常に中心線をまたぐ)
    func keyboardAvoidingViewport(_ viewport: FTRect, screen: FTRect, keyboard: FTRect?) -> FTRect {
        let clipped = ScrollGeometry.viewport(viewport, excludingKeyboard: keyboard)
        guard let keyboard,
              let overlap = ScrollGeometry.intersection(clipped, keyboard), overlap.width > 0, overlap.height > 0,
              let band = Self.keyboardFreeBand(screen: screen, keyboard: keyboard, topReserve: Self.keyboardBandTopReserveDp * driver.pointScale), band.height > 0,
              let inside = ScrollGeometry.intersection(clipped, band), inside.height > 0 else { return clipped }
        return inside
    }

    /// path の無い払いへ、キーボードの帯を除いた範囲の中の軌跡を与える(iOS のブリッジ既定の払いも画面中央から撃つので、横向きでは
    /// キーボードの上に乗る)。iOS にも掛ける: 横向きの iPhone(画面高 402pt)はキーボード(上端 178〜218pt)が中心線をまたぎ、
    /// 探索の払いがキーを打った(E2EX-RN の xcuitest モードで払い 8 本がパスワード欄に 8 文字入れた)。
    /// 作れなければ `closeKeyboardWithoutSideEffects` で閉じて path なしのまま返す(閉じた後の全画面の払いはキーボードを通らない)。
    /// 閉じられなければ従来どおり(path なし)で返し、探索の trace に事実を残す。
    /// **path があるときは、軌跡の始点か終点がキーボードの矩形の中に入るときだけ**帯の中の軌跡へ作り直す(横向きでキーボードが
    /// 画面の中心線をまたぐと `ScrollGeometry.viewport` が画面全体を返し、`scrollPath` がキーボードの上を通る軌跡を作る)。外れていれば何もしない。
    /// 例外は iOS の枠の無い払いで端がナビゲーションバーの上にあるとき(作り直す。帯に収まらなければ閉じずに元の軌跡のまま)
    func keyboardSafePath(_ path: FTSwipePath?, direction: FTSwipeDirection, in snapshot: SnapshotResponse,
                          step: FlowStep, phase: inout PhaseAccumulator) async throws -> FTSwipePath? {
        guard KeyboardWait.isShown(snapshot) else { return path }
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                 screen: snapshot.screen).frame
        guard let keyboard else { return path }
        // iOS のブリッジ既定の払い(path なし)は画面中央から撃つ = 中央がキーボードの外なら乗らないので変えない(縦向きの払いを既定のまま残す)
        if path == nil, !isAndroid, !keyboard.containsClosed(x: snapshot.screen.centerX, y: snapshot.screen.centerY) { return nil }
        // iOS: 帯の上辺にかかるナビゲーションバー(型 `navigationBar` = UIKit の部品・中身と一緒に動かない)の上から払っても中身は動かない
        // (SwiftUI の横向き: 全画面の軌跡 437,55>437,185 は始点がバーの中で中身が動かず、始点 y 78 以上なら動く = バーの下端 78 で割れた。
        // r4 ilocal F1)。端がバーの中の軌跡も作り直し、帯をバーの下から始める。Compose / Flutter の木にこの型は無く変わらない。
        // Android の木は px で別の根拠なので外す。キーボードの無い払いには広げない(反例を見ていない)。バーは画面と交わる全部を見る(シートの
        // 裏のバーとシートのバーが並ぶ形)。端がバーの中の軌跡を作り直すのは枠の無い払いだけ(書き手が名指した容器の払いは付け替えない)
        let bars = isAndroid ? [] : snapshot.elements.filter {
            $0.type == "navigationBar" && $0.frame.width > 0 && $0.frame.height > 0 && ScrollGeometry.intersection($0.frame, snapshot.screen) != nil
        }
        let startsOrEndsOnBar = step.scrollFrame == nil && step.scrollFrameRect == nil && path.map { path in
            bars.contains { $0.frame.containsClosed(x: path.fromX, y: path.fromY) || $0.frame.containsClosed(x: path.toX, y: path.toY) }
        } == true
        if let path,
           !keyboard.containsClosed(x: path.fromX, y: path.fromY),
           !keyboard.containsClosed(x: path.toX, y: path.toY), !startsOrEndsOnBar { return path }
        // **`ScrollGeometry.viewport` は使わない**: 帯が中心線をまたぐ(横向きでキーボードが画面の半分超を占める)と画面全体を返す =
        // 全画面の払いに戻ってキーボードの上を通る。端に付いた帯だけを見て、残りの帯(キーボードの上/下)を直接採る
        let screen = snapshot.screen
        var band = Self.keyboardFreeBand(screen: screen, keyboard: keyboard, topReserve: Self.keyboardBandTopReserveDp * driver.pointScale)
        // 帯と交わり下端が帯の中にあるバーのうち、いちばん下の下端から帯を始める(バーが帯の上端より下から始まる縦向きのノッチ機も)
        if let current = band,
           let top = bars.map({ $0.frame.y + $0.frame.height })
               .filter({ $0 > current.y && $0 < current.y + current.height }).max() {
            band = FTRect(x: current.x, y: top, width: current.width, height: current.y + current.height - top)
        }
        let scrollDirection = FTScrollDirection.allCases.first { $0.swipe == direction } ?? .down
        let vertical = scrollDirection == .up || scrollDirection == .down
        // タッチの遊びは Android の値(dp)。iOS には持ち込まない(遊びの補正をせず、軌跡の下限は pt の `minUsableDistance`)
        let slop = isAndroid ? ScrollGeometry.androidTouchSlopDp * driver.pointScale : 0
        let minimumDistance = isAndroid ? Self.keyboardBandMinSlops * slop : ScrollGeometry.minUsableDistance
        let container = band.flatMap { band in
            Self.keyboardScrollContainer(in: snapshot, vertical: vertical)
                .flatMap { ScrollGeometry.intersection($0.frame, band) } ?? band
        }
        if let band, band.height > 0, let container,
           var made = ScrollGeometry.path(container: container, viewport: band, direction: scrollDirection,
                                          startMarginRatio: Self.keyboardBandSwipeMarginRatio,
                                          endMarginRatio: Self.keyboardBandSwipeMarginRatio),
           made.distance >= minimumDistance {
            made = ScrollGeometry.compensatingTouchSlop(made, slop: slop, viewport: band)
            made.region = path?.region
            scrollSearchTrace.append("keyboard on screen: swipe kept inside \(Self.traceRectText(band))")
            return made
        }
        // 作り直した理由がバーだけ(軌跡はキーボードに入らない)なら、帯に収まらなくてもキーボードを閉じない(閉じても始点はバーの上のまま)
        if let path, !keyboard.containsClosed(x: path.fromX, y: path.fromY), !keyboard.containsClosed(x: path.toX, y: path.toY) { return path }
        if case .closed(let closedNote, _, _) = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) {
            scrollSearchTrace.append("keyboard on screen and no swipe path fits above it: closed it before swiping")
            // trace は失敗文にしか出ない = 緑で閉じたことが読み手に届かない。救済の経路(`ScrollSearch` のキーボード再探索)と同じく注記で言う
            if pendingScrollFrameNote == nil {
                pendingScrollFrameNote = "no swipe path fit above the soft keyboard, so the search \(closedNote) before swiping"
            }
        } else {
            scrollSearchTrace.append("keyboard on screen and no swipe path fits above it: could not close it, swiped anyway")
        }
        return path
    }

    /// このステップのスクロール対象領域。**nil = 全画面固定へ落ちる**。
    /// スワイプ座標の計算(`scrollPath`)と、見つけた要素の見切れ判定の**両方**がこれを使う ——
    /// 見切れは画面ではなく**容器の縁**で起きるので、判定を画面基準にすると
    /// 「容器の外にはみ出した行」を可視とみなしてタップが容器の外(タブバー等)へ落ちる
    /// (実測: #row_30 が y=745・容器の下端 762 で見つかり、中心 773 のタップが
    /// タブバーに当たって別画面へ遷移した)
    func scrollContainer(step: FlowStep, in snapshot: SnapshotResponse,
                         vertical: Bool) -> FTRect? {
        guard Self.coordinateScrollEnabled else { return nil }
        // **rect は常に解決済み**(MCP が ref から起こした矩形。id の重複・欠落で
        // セレクタが書けない容器のための経路): scrollFrameUnresolved は locator しか見ないので、
        // これを先に返すだけで fail-fast を素通りできる — 別途の分岐は要らない
        if let rect = step.scrollFrameRect { return rect }
        if let locator = step.scrollFrame {
            guard let element = ScrollFrameResolution.resolve(locator, in: snapshot, vertical: vertical) else {
                // **未解決は呼び手(runScrollSearch / scroll・scrollToEdge・flick アクション)が
                // fail-fast する**(全画面スワイプへの黙った退化がカードのボタン等を
                // 誤発火させた実害があったため)。この関数自身は判定せず nil を返すだけでよい
                return nil
            }
            // 空振りの申告は1ステップにつき1回だけ(周回ごとに積むとレポートが埋まる)
            if pendingScrollFrameNote == nil {
                pendingScrollFrameNote = Self.scrollFrameNote(element, in: snapshot)
                    ?? Self.ambiguousScrollFrameNote(locator, picked: element, in: snapshot)
            }
            return element.frame
        }
        // **未指定はブリッジの既定に任せる**(実装 → 撤回 → 条件を変えて再投入 → 再び撤回。
        // **3度目は無い**)。2度目の撤回理由:
        //  - 狙いだった Compose の飛び越しには**効かない**。Compose の容器は xcuitest で
        //    `other` として出て `scrollable` を申告できず、そもそも対象に選べない
        //  - in-app では**到達距離が縮んで既定 maxSwipes(8)で届かなくなる**(実測:
        //    E2E-iOS/ios-inapp-boost の `tap("#row_40")` が失敗)。in-app の 0.85 ページ送りは
        //    ブリッジ既定として維持する、という決定にも反する
        // 領域を絞りたい利用者は `scrollFrame` を書く(そこでは価値が出ている)
        //
        // **例外: ソフトキーボードが立っているとき**。ブリッジ既定(`app.swipeUp()` 等)は
        // 画面全体の固定比率で始点を作るため、キーボードの上を撃って何も動かない
        // (キーボードは常にタッチを飲む)。ここで screen を返すだけで、scrollPath 側の
        // viewport クリップ(ScrollGeometry.viewport)がキーボードを避けた始点を作るようになる。
        // キーボードが無ければ nil のまま(3度目の暗黙座標化にはしない)
        if KeyboardWait.isShown(snapshot) {
            return Self.keyboardScrollContainer(in: snapshot, vertical: vertical)?.frame ?? snapshot.screen
        }
        return nil
    }

    /// キーボード表示中の枠なし払いの容器。画面全体を容器にすると始点が一覧の外(固定ヘッダ・反転チャットの上の帯)に落ちて
    /// 何も動かない(払いの始点は枠の比で決まる)ので、**キーボードの上に残った領域の中心を含む最大の scrollable**を採る
    /// (最大 = 入れ子なら外側。ブリッジ既定の全画面払いが外側を動かしていたのと同じ側)。払う軸と違う軸だけを申告する容器と、
    /// キーボードの外に見えている部分の無い容器(キーボードの部品・その下に丸ごと隠れた欄)は外す。
    /// 無ければ nil = 画面全体のまま
    static func keyboardScrollContainer(in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        let occlusion = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame,
                                                  in: snapshot.elements, screen: snapshot.screen)
        let viewport = ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: occlusion.frame)
        let cx = viewport.centerX, cy = viewport.centerY
        let onAxis = snapshot.elements.filter { element in
            element.scrollable == true
                && !ScrollActionsAxis.declaresOnlyOtherAxis(element.scrollActions, vertical: vertical)
        }
        // 見えている面積 = 画面の中でキーボードの実効矩形(部品を含む)に重ならない部分。viewport と交わらせない: キーボードが中心線を
        // またぐ(横向き)と viewport は画面全体に戻り、中心がキーボードの部品(自動入力バー)に入る・キーボードの下に丸ごと隠れた欄を
        // 見えていると数える = 容器の下部を覆わない形に読んで、探索がキーボードを閉じてやり直す手順を外す
        func visibleArea(_ element: ElementInfo) -> Double {
            guard let onScreen = ScrollGeometry.intersection(element.frame, snapshot.screen) else { return 0 }
            let hidden = occlusion.frame.flatMap { ScrollGeometry.intersection(onScreen, $0) }.map { $0.width * $0.height } ?? 0
            return onScreen.width * onScreen.height - hidden
        }
        if let centred = onAxis.filter({ $0.frame.containsClosed(x: cx, y: cy) && visibleArea($0) > 0 })
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
            return centred
        }
        // 中心を含む容器が無い(一覧が画面の下寄せで、上半分が固定の帯)ときは、キーボードの上に見えている面積が最大の容器。
        // 画面全体へ落とすと、探索が容器の上へはみ出した行を「見えている」と読んで1本も払わずに止まり、払っても始点が一覧の外で動かない
        // (E2E-iOS のキーボードの覆い画面: 一覧 (0,380 402x460)・キーボード上端 573 = 中心 286 を含まない)
        return onAxis.filter { visibleArea($0) > 0 }.max { visibleArea($0) < visibleArea($1) }
    }

    /// 申告の上端で払わずに止めた探索の結果(`searchStartsAtDeclaredTop`)。1本も払っていない = 「動かなかった」とは言わない
    func declaredTopStop(step: FlowStep, snapshot: SnapshotResponse, viaXCUITest: Bool) -> ScrollSearchResult {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: 0, swipes: 0, stoppedUnmoving: true)
        result.stoppedAtDeclaredTop = true
        result.searchedVertically = true
        // 判定した容器を「送った容器」として渡す(入れ子の内側を別の容器に数えない)
        recordSameAxisAreas(&result, step: step, snapshot: snapshot, vertical: true,
                            swept: DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true)?.frame)
        return result
    }

    /// 申告の上端で、待ち(waitSeconds・exist 等の既定の待ち。scrollTo は書いたときだけ)が尽きるまで払わずに読み直す(動かない探索の予算の
    /// 待ちと同じ間隔)。nil = 木が最初の読みから変わった(容器の中の変化・対象の一致が現れた・前面の交代・間引き・キーボード)=
    /// 探索の次の周回で解決からやり直し、まだ払っていなければ近道も判定し直す(呼び手は払いの周回に数えない)。
    /// 比べるのは容器の中だけ(容器の外の時計・進捗で周回をやり直さない)+ **対象の一致が現れたか**(容器の外 = ツールバーに遅れて現れた
    /// 対象を待ちの間に解決する。一致の数え方は `LocatorResolver.candidates`。採るかは周回の解決が決める)。
    /// **変化の扱いはここで持たない**(割り込みを閉じる・前面の確かめ・解決は探索のループが読みごとにやる)。変わらないまま尽きたら止める
    func declaredTopWaitOrStop(step: FlowStep, first: SnapshotResponse, since searchStart: ContinuousClock.Instant, viaXCUITest: Bool,
                               phase: inout PhaseAccumulator) async throws -> ScrollSearchResult? {
        let clock = ContinuousClock()
        let region = DeclaredScrollEdge.scrollContainerElement(step: step, in: first, vertical: true)?.frame
        func contentPrint(_ snapshot: SnapshotResponse) -> Int {
            StaleFrameDetector.treeFingerprint(of: snapshot.elements.filter { e in region.map { ScrollGeometry.intersection(e.frame, $0) != nil } ?? true })
        }
        func matchCount(_ snapshot: SnapshotResponse) -> [Int] {  // 代替セレクタ(fallbacks)も1つずつ数える = どれかが現れたら戻す(近道は対象が木に無いときだけ = 最初はどれも 0)
            ([step.locator].compactMap { $0 } + (step.fallbacks ?? [])).map { LocatorResolver.candidates($0, elements: snapshot.elements)?.count ?? 0 }
        }
        let firstPrint = contentPrint(first), firstMatches = matchCount(first)
        var composeSeen = ElementRenderer.containsCompose(first.elements)  // Compose の遅れはキャッシュを迂回して読む(他の待ちと同じ)
        while let budget = step.timeout, clock.now - searchStart < .seconds(budget) {
            let waitStart = clock.now
            try await Task.sleep(for: Self.unmovedBudgetPollInterval)
            phase.waitMs += Self.ms(clock.now - waitStart)
            let readStart = clock.now
            let snapshot = try await freshSnapshot(.repoll(afterSearchSwiped: false, composeSeen: composeSeen))
            phase.snapshotMs += Self.ms(clock.now - readStart)
            composeSeen = composeSeen || ElementRenderer.containsCompose(snapshot.elements)
            if snapshot.sessionBundleID != first.sessionBundleID || snapshot.truncatedCount != first.truncatedCount
                || KeyboardWait.isShown(snapshot) != KeyboardWait.isShown(first)
                || contentPrint(snapshot) != firstPrint || matchCount(snapshot) != firstMatches { return nil }
        }
        return declaredTopStop(step: step, snapshot: first, viaXCUITest: viaXCUITest)
    }

    /// 申告の上端で止めた探索の失敗文の括弧。**「既に上端」と断定しない** = 一覧と一緒に縮む自前のヘッダ(nestedScroll)は申告にも木にも出ず、
    /// 一覧が上端でも払えばヘッダが開いて対象が出る(E2EY-CMP の折りたたみヘッダでタブを替えた後。実機 Pixel 4a で `scrollUp()` の後に通った)
    static func declaredTopStopped(step: FlowStep, finger: FTSwipeDirection) -> String {
        " (no swipe was sent: the scroll area reports it is at its top — a header that collapses as the list scrolls is not part of that report;"
            + " the opposite direction was not searched)"
            + FailureTextLayout.remedyLine("If the element is on that side, search with"
                + " \(step.action == "scrollTo" ? "direction" : "scroll"): .\(finger.rawValue)")
            + FailureTextLayout.remedyLine("If it is in a header that collapsed as the list scrolled, reopen the header with scrollUp() before this step")
    }

    /// 自己補正の倍率をマージンへ写す。span = 1 - start - end を scale 倍し、両端へ等分に戻す
    static func scaledMargins(start: Double, end: Double, scale: Double)
        -> (start: Double, end: Double) {
        guard scale < 0.999 else { return (start, end) }
        let span = max(0.05, (1 - start - end) * scale)
        let margin = max(0, (1 - span) / 2)
        return (margin, margin)
    }

    /// 座標スクロールの殺しスイッチ。`FT_SCROLL_TARGET=legacy` でブリッジ側の
    /// 固定比率(従来経路)へ丸ごと戻す
    static let coordinateScrollEnabled =
        ProcessInfo.processInfo.environment["FT_SCROLL_TARGET"] != "legacy"


    /// **枠なしの探索の払いが、比べている一覧と別の送れる一覧の上から始まる**なら、比べている一覧の見えている上の部分(帯)とその別の一覧(当たらなければ nil =
    /// 従来どおりブリッジ既定の払い)。Android だけ(ブリッジ既定の始点 `ScrollStartCover.androidDefaultSwipeStart` が分かる)。
    /// 実測(Pixel 3a・4a の E2EY-Flutter・半分に開いたシート): 比べる一覧(背面)は1度も動かず、始点が落ちたシートの中の一覧だけが送られ、
    /// シートの一覧の末尾で「端に着いた」と読んで赤。見えている部分 = 比べる一覧の上端から、別の一覧と、その上に積まれた幅いっぱいの層
    /// (比べる一覧の部分木の外・木の順で後ろ = シートの見出し)の上端まで。塗り順に頼らない(Flutter・CMP の Android は申告しない)。
    /// 別の一覧が上から覆う形・作った始点がまだ別の一覧の上なら nil(同じ誤りを座標で撃たない)
    /// 呼び手(探索)は比べる一覧の帯を先に払い、その一覧が端に着いたら既定の払いへ戻す(`avoidingOtherList`。対象がシートの中の先にある画面のため)。
    /// 帯は見つけた判定の窓にも使う(帯の下 = シートの裏の行を見つけたにしない)
    func unframedVisibleBandAboveOtherScrollable(step: FlowStep, intent: FTSwipeIntent,
                                                 in snapshot: SnapshotResponse) -> (band: FTRect, other: ElementInfo)? {
        guard isAndroid, step.scrollFrame == nil, step.scrollFrameRect == nil,
              let region = Self.searchContentRegion(step, in: snapshot) else { return nil }
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let vertical = finger == .up || finger == .down
        guard vertical else { return nil }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        // 別の軸だけを申告する一覧(縦の一覧の中の横の棚)は数えない: 縦の払いは棚を越えて外の一覧へ渡る
        func otherScrollable(at x: Double, _ y: Double) -> ElementInfo? {
            snapshot.elements.first { e in
                e.scrollable == true && e.frame.containsClosed(x: x, y: y)
                    && !ContainerGeometry.sameFrame(e.frame, region) && !TapTargetGeometry.frameContains(e.frame, region)
                    && !ScrollActionsAxis.declaresOnlyOtherAxis(e.scrollActions, vertical: true)
            }
        }
        // 比べる一覧の要素が木に無い(形から推した領域)なら部分木が分からない = 当てない
        guard let regionElement = snapshot.elements.first(where: { $0.scrollable == true && ContainerGeometry.sameFrame($0.frame, region) })
        else { return nil }
        let inside = Set(LocatorResolver.scopeDescendants(of: regionElement, in: snapshot.elements).map(\.ref))
        // 比べる一覧の中の縦に送れる子(複数行の欄・入れ子の一覧)は別の一覧ではない
        guard region.containsClosed(x: start.x, y: start.y), let other = otherScrollable(at: start.x, start.y),
              !inside.contains(other.ref), other.frame.y > region.y else { return nil }
        let lastInside = inside.max() ?? regionElement.ref
        let stacked = snapshot.elements.filter { e in
            e.ref > lastInside && !inside.contains(e.ref) && e.frame.width >= region.width * DragStartFrontLayer.bandMinimumWidthRatio
                && e.frame.y > region.y && e.frame.y < other.frame.y && e.frame.y + e.frame.height >= other.frame.y
        }
        let cut = stacked.map(\.frame.y).reduce(other.frame.y, min)
        return (FTRect(x: region.x, y: region.y, width: region.width, height: cut - region.y), other)
    }

    /// `unframedVisibleBandAboveOtherScrollable` の帯の中の払いの軌跡(帯が無い・作った始点がまだ別の一覧の上なら nil)
    func unframedSwipeAvoidingOtherScrollable(step: FlowStep, intent: FTSwipeIntent, in snapshot: SnapshotResponse) -> FTSwipePath? {
        guard let (band, other) = unframedVisibleBandAboveOtherScrollable(step: step, intent: intent, in: snapshot) else { return nil }
        var redirected = step
        redirected.scrollFrameRect = band
        // 借りた枠で作れなかった回に「指定した scrollFrame が…」の注記を残さない(利用者は枠を書いていない)
        let note = pendingScrollFrameNote
        defer { pendingScrollFrameNote = note }
        guard let path = scrollPath(step: redirected, intent: intent, in: snapshot),
              !other.frame.containsClosed(x: path.fromX, y: path.fromY), path.fromY < band.y + band.height else { return nil }
        return path
    }
}
