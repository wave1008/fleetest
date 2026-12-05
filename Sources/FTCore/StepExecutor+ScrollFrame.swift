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
        let index = Dictionary(before.elements.compactMap { element -> (String, ElementInfo)? in
            guard let id = element.identifier, !id.isEmpty else { return nil }
            return (id, element)
        }, uniquingKeysWith: { first, _ in first })
        var tally: [String: (rect: FTRect, count: Int)] = [:]
        for element in after.elements {
            guard let id = element.identifier, let old = index[id] else { continue }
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

    /// `ignoringUnmoved`: 動かなかった要素を中央値から外す(探索の記録用)。固定の見出し・タブなど id 付きで動かない要素が
    /// 多い木では、中身が動いても中央値が 0 になる(Google マップの場所シートの口コミ一覧で実測)。刻みの自己補正は今の値のまま
    /// 払った後の木の `region` に、前の木に無かった `#id` の要素が出たか(中身が入れ替わった印)。記録の文だけに使う(判定には使わない)
    static func contentReplaced(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let previous = Set(before.elements.compactMap { $0.identifier }.filter { !$0.isEmpty })
        return after.elements.contains { element in
            guard let id = element.identifier, !id.isEmpty, !previous.contains(id) else { return false }
            return ScrollGeometry.intersection(element.frame, region) != nil
        }
    }

    /// 木に identifier の付いた要素が1つでもあるか。`measuredTravel` / `contentReplaced` は identifier の付いた要素しか見ないので、
    /// 無い木では「量れない」(入れ替わった・飛び越したとは言えない)
    static func hasIdentifiedElement(_ snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains { !($0.identifier ?? "").isEmpty }
    }

    static func measuredTravel(before: SnapshotResponse, after: SnapshotResponse,
                               vertical: Bool, ignoringUnmoved: Bool = false) -> Double? {
        var deltas: [Double] = []
        let index = Dictionary(before.elements.compactMap { element -> (Int, ElementInfo)? in
            guard let id = element.identifier, !id.isEmpty else { return nil }
            return (id.hashValue, element)
        }, uniquingKeysWith: { first, _ in first })
        for element in after.elements {
            guard let id = element.identifier, !id.isEmpty,
                  let previous = index[id.hashValue] else { continue }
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
        let index = Dictionary(before.elements.compactMap { element -> (String, ElementInfo)? in
            guard let id = element.identifier, !id.isEmpty else { return nil }
            return (id, element)
        }, uniquingKeysWith: { first, _ in first })
        let deltas = after.elements.compactMap { element -> Double? in
            guard let id = element.identifier, !id.isEmpty, let previous = index[id] else { return nil }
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
        return .failed(message + " (note: " + fact.note + ")")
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
        let reach = Self.scrollContainerElement(step: step, in: snapshot, vertical: vertical).map {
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
            pendingScrollFrameNote = "the specified scrollFrame resolved but leaves nothing to move,"
                + " so the whole screen was swiped"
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
    /// 最大 48dp 前後なので 48dp を外す。残りが軌跡の下限に足りなければ呼び手はキーボードを閉じる側へ倒れる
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

    /// `ScrollGeometry.viewport(_:excludingKeyboard:)` の結果がなおキーボードに重なるとき(Android・帯が中心線をまたいだ)だけ、
    /// 帯の中へ収める。収められなければ(帯が無い・重なりが尽きる)そのまま返す。iOS は常にそのまま
    func keyboardAvoidingViewport(_ viewport: FTRect, screen: FTRect, keyboard: FTRect?) -> FTRect {
        let clipped = ScrollGeometry.viewport(viewport, excludingKeyboard: keyboard)
        guard isAndroid, let keyboard,
              let overlap = ScrollGeometry.intersection(clipped, keyboard), overlap.width > 0, overlap.height > 0,
              let band = Self.keyboardFreeBand(screen: screen, keyboard: keyboard, topReserve: Self.keyboardBandTopReserveDp * driver.pointScale), band.height > 0,
              let inside = ScrollGeometry.intersection(clipped, band), inside.height > 0 else { return clipped }
        return inside
    }

    /// path の無い払いへ、キーボードの帯を除いた範囲の中の軌跡を与える(Android だけ。iOS の枠なしの払いは
    /// ブリッジ既定の経路があり、キーボード表示中の容器は `scrollContainer` が与える)。
    /// 作れなければ `closeKeyboardWithoutSideEffects`(戻るキー)で閉じて path なしのまま返す(閉じた後の全画面の払いはキーボードを通らない)。
    /// 閉じられなければ従来どおり(path なし)で返し、探索の trace に事実を残す。
    /// **path があるときは、軌跡の始点か終点がキーボードの矩形の中に入るときだけ**帯の中の軌跡へ作り直す(横向きでキーボードが
    /// 画面の中心線をまたぐと `ScrollGeometry.viewport` が画面全体を返し、`scrollPath` がキーボードの上を通る軌跡を作る)。外れていれば何もしない
    func keyboardSafePath(_ path: FTSwipePath?, direction: FTSwipeDirection, in snapshot: SnapshotResponse,
                          step: FlowStep, phase: inout PhaseAccumulator) async throws -> FTSwipePath? {
        guard isAndroid, KeyboardWait.isShown(snapshot) else { return path }
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                 screen: snapshot.screen).frame
        guard let keyboard else { return path }
        if let path,
           !keyboard.containsClosed(x: path.fromX, y: path.fromY),
           !keyboard.containsClosed(x: path.toX, y: path.toY) { return path }
        // **`ScrollGeometry.viewport` は使わない**: 帯が中心線をまたぐ(横向きでキーボードが画面の半分超を占める)と画面全体を返す =
        // 全画面の払いに戻ってキーボードの上を通る。端に付いた帯だけを見て、残りの帯(キーボードの上/下)を直接採る
        let screen = snapshot.screen
        let band = Self.keyboardFreeBand(screen: screen, keyboard: keyboard, topReserve: Self.keyboardBandTopReserveDp * driver.pointScale)
        let scrollDirection = FTScrollDirection.allCases.first { $0.swipe == direction } ?? .down
        let vertical = scrollDirection == .up || scrollDirection == .down
        let slop = ScrollGeometry.androidTouchSlopDp * driver.pointScale
        let container = band.flatMap { band in
            Self.keyboardScrollContainer(in: snapshot, vertical: vertical)
                .flatMap { ScrollGeometry.intersection($0.frame, band) } ?? band
        }
        if let band, band.height > 0, let container,
           var made = ScrollGeometry.path(container: container, viewport: band, direction: scrollDirection,
                                          startMarginRatio: Self.keyboardBandSwipeMarginRatio,
                                          endMarginRatio: Self.keyboardBandSwipeMarginRatio),
           made.distance >= Self.keyboardBandMinSlops * slop {
            made = ScrollGeometry.compensatingTouchSlop(made, slop: slop, viewport: band)
            made.region = path?.region
            scrollSearchTrace.append("keyboard on screen: swipe kept inside \(Self.traceRectText(band))")
            return made
        }
        if case .closed = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) {
            scrollSearchTrace.append("keyboard on screen and no swipe path fits above it: closed it before swiping")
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
    /// (最大 = 入れ子なら外側。ブリッジ既定の全画面払いが外側を動かしていたのと同じ側)。払う軸と違う軸だけを申告する容器は外す。
    /// 無ければ nil = 画面全体のまま
    static func keyboardScrollContainer(in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame,
                                                 in: snapshot.elements, screen: snapshot.screen).frame
        let viewport = ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: keyboard)
        let cx = viewport.centerX, cy = viewport.centerY
        let onAxis = snapshot.elements.filter { element in
            element.scrollable == true
                && !ScrollActionsAxis.declaresOnlyOtherAxis(element.scrollActions, vertical: vertical)
        }
        if let centred = onAxis.filter({ $0.frame.containsClosed(x: cx, y: cy) })
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
            return centred
        }
        // 中心を含む容器が無い(一覧が画面の下寄せで、上半分が固定の帯)ときは、キーボードの上に見えている面積が最大の容器。
        // 画面全体へ落とすと、探索が容器の上へはみ出した行を「見えている」と読んで1本も払わずに止まり、払っても始点が一覧の外で動かない
        // (E2E-iOS のキーボードの覆い画面: 一覧 (0,380 402x460)・キーボード上端 573 = 中心 286 を含まない)
        func visibleArea(_ element: ElementInfo) -> Double {
            ScrollGeometry.intersection(element.frame, viewport).map { $0.width * $0.height } ?? 0
        }
        return onAxis.filter { visibleArea($0) > 0 }.max { visibleArea($0) < visibleArea($1) }
    }

    /// `scrollContainer` と同じ解決規則で、rect ではなく**この swipe が当たる要素そのもの**を返す
    /// (`ElementInfo.scrollActions` を読むため。scrollToEdge の空振り回避に使う)。
    /// **未指定(scrollFrame も rect も無い)は、画面に scrollable がちょうど1つのときだけ確定**
    /// (2つ以上・0個は「どれに当たるか分からない」ので nil = 呼び手は今までどおり撃って確かめる)
    /// `vertical`(払う軸)を渡すと、**軸の違う向きだけを申告した容器を外す**(同じ枠に横のページャと縦の一覧が
    /// 重なる画面で、ページャの申告「forward・right」を縦の端と読み、scrollToTop が1本も払わずに終わった。
    /// E2EY-CMP の折りたたみヘッダ)。軸を申告しない容器(nil・汎用の backward/forward だけ)は残す。
    /// 同期相手: AndroidRunner の BridgeRouter.smallestScrollableOnAxis(あちらは軸の分からない容器も外す)
    static func scrollContainerElement(step: FlowStep, in snapshot: SnapshotResponse,
                                       vertical: Bool? = nil) -> ElementInfo? {
        if let rect = step.scrollFrameRect {
            return snapshot.elements.first { $0.scrollable == true && ContainerGeometry.sameFrame($0.frame, rect) }
        }
        if let locator = step.scrollFrame {
            // 払う軸が決まっている呼び手は、軸に送れる一致へ移る(`scrollContainer` と同じ解決)
            return vertical.map { ScrollFrameResolution.resolve(locator, in: snapshot, vertical: $0) }
                ?? ScrollFrameResolution.resolve(locator, in: snapshot)
        }
        // 未指定はブリッジが払う画面中央の下の容器。**入れ子(SwipeRefreshLayout の中の RecyclerView 等)は
        // 最小のもの**を採る(「ちょうど1つのときだけ」だと入れ子で常に nil になり、引っ張って更新の一覧で
        // 端の確認の送りが更新を撃っていた)。`edgeContentRegion` と同じ規則
        let screen = snapshot.screen
        return snapshot.elements
            .filter { element in
                element.scrollable == true
                    && element.frame.containsClosed(x: screen.centerX, y: screen.centerY)
                    && !(vertical.map { ScrollActionsAxis.declaresOnlyOtherAxis(element.scrollActions, vertical: $0) } ?? false)
            }
            .min { a, b in
                let areaA = a.frame.width * a.frame.height, areaB = b.frame.width * b.frame.height
                if areaA != areaB { return areaA < areaB }
                // **同じ大きさなら払う軸の向きを申告している容器を採る**(RN の collapsible-tab-view: 同じ枠に
                // 汎用の forward だけの容器が2つと up/down を申告する一覧。先頭を採ると縦の端と読み、
                // scrollToTop が1本も払わずに終わった)
                guard let vertical else { return false }
                return ScrollActionsAxis.declares(a.scrollActions, vertical: vertical)
                    && !ScrollActionsAxis.declares(b.scrollActions, vertical: vertical)
            }
    }

    /// 払う前の木の申告から、`finger` へ送る払いが**既に効果が無い**と言えるか(scrollToEdge と、探索の上端の近道 `searchStartsAtDeclaredTop` が使う。行が降順の容器はここで外す = 反転チャット)。
    /// 容器を一意に決められない・申告が無い(iOS・旧ブリッジ)ときは false = 従来どおり撃って確かめる
    static func declaredAtEdge(step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> Bool {
        let vertical = finger == .up || finger == .down
        guard let element = scrollContainerElement(step: step, in: snapshot, vertical: vertical) else { return false }
        // **行が読みの逆順(preorder で y / x が降順)に並ぶ容器の申告は信じない** = 撃って確かめる側へ戻す。
        // RN の反転一覧(FlatList inverted)は申告が上下鏡映で、最新の端を「上端」と読んで scrollToTop が1本も払わずに ✅ だった
        // (60周目 amax F2・12/12)。CMP の reverseLayout も降順だが申告は正しい = 木で見分けられない(OI-163)ので、
        // 両方とも近道を使わない(代償は端の確かめの1本)
        if rowsRunAgainstAxis(of: element, in: snapshot, vertical: vertical) { return false }
        guard ScrollActionAvailability.atEdge(
            container: element,
            enclosing: enclosingScrollables(of: element, step: step, in: snapshot),
            forSwipe: finger) else { return false }
        return !nestedScrollableMoves(inside: element, in: snapshot, finger: finger, vertical: vertical)
    }

    /// **探索を1本も払わずに上端で止めてよいか**(上端で払うと引っ張って更新が走る): Android で先頭側へ探す(指が下 = `scroll: .up`)最初の読みで、容器が端と申告し
    /// (`declaredAtEdge`)、行が読みの順に軸に沿って並ぶ(`ContainerGeometry.rowOrigins` が狭義に増える3行以上)とき。上端で払うと引っ張って更新が走る
    /// (Android の 4 SUT で 14/14)。反転チャット(申告が上下鏡映・行は降順)は `declaredAtEdge` が外す。昇順の検査が外すのは順の分からない容器(行が2つ以下・
    /// 増減が混じる = 降順の検査を素通りする)・iOS(申告の材料が違う・上端は `EdgeProbe`)・末尾側(払っても副作用が無い)は従来どおり払って確かめる
    static func searchStartsAtDeclaredTop(isAndroid: Bool, step: FlowStep, in snapshot: SnapshotResponse,
                                          finger: FTSwipeDirection) -> Bool {
        // 間引かれた木(載っていない行がありうる)・キーボード(閉じて読み直す救済)は払う側へ。待ち(step.timeout)は呼び手が払わずに読み直す
        guard isAndroid, finger == .down, snapshot.truncatedCount == 0, !KeyboardWait.isShown(snapshot),
              declaredAtEdge(step: step, in: snapshot, finger: finger),
              let container = scrollContainerElement(step: step, in: snapshot, vertical: true),
              // 同じ軸に容器が複数ある画面は使わない(他の容器を探さずに「無い」と言わない)。数えた唯一の容器が判定した容器と同じこと
              step.scrollFrame != nil || step.scrollFrameRect != nil
                || ContainerGeometry.uniqueScrollContainer(in: snapshot, vertical: true).map({ ContainerGeometry.sameFrame($0.frame, container.frame) }) == true
        else { return false }
        return ContainerGeometry.rowOrigins(of: container, in: snapshot, vertical: true).map { origins in
            zip(origins, origins.dropFirst()).allSatisfy { $0 < $1 }
        } ?? false
    }

    /// 申告の上端で払わずに止めた探索の結果(`searchStartsAtDeclaredTop`)。1本も払っていない = 「動かなかった」とは言わない
    func declaredTopStop(step: FlowStep, snapshot: SnapshotResponse, viaXCUITest: Bool) -> ScrollSearchResult {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: 0, swipes: 0, stoppedUnmoving: true)
        result.stoppedAtDeclaredTop = true
        result.searchedVertically = true
        // 判定した容器を「送った容器」として渡す(入れ子の内側を別の容器に数えない)
        recordSameAxisAreas(&result, step: step, snapshot: snapshot, vertical: true,
                            swept: Self.scrollContainerElement(step: step, in: snapshot, vertical: true)?.frame)
        return result
    }

    /// 申告の上端で、待ち(waitSeconds・exist 等の既定の待ち。scrollTo は書いたときだけ)が尽きるまで払わずに読み直す(動かない探索の予算の
    /// 待ちと同じ間隔)。nil = 木が最初の読みから変わった(遅れて載る行・ダイアログ・前面の交代・間引き・キーボード)= 探索の次の周回で読み直す。
    /// **変化の扱いはここで持たない**(割り込みを閉じる・前面の確かめ・解決は探索のループが読みごとにやる)。変わらないまま尽きたら止める
    func declaredTopWaitOrStop(step: FlowStep, first: SnapshotResponse, since searchStart: ContinuousClock.Instant, viaXCUITest: Bool,
                               phase: inout PhaseAccumulator) async throws -> ScrollSearchResult? {
        let clock = ContinuousClock()
        // 比べるのは容器の中だけ(容器の外の時計・インジケーターで読み直しをやり直さない = 探索のループの比べ方と同じ)
        let region = Self.scrollContainerElement(step: step, in: first, vertical: true)?.frame
        func contentPrint(_ snapshot: SnapshotResponse) -> Int {
            StaleFrameDetector.treeFingerprint(of: snapshot.elements.filter { e in region.map { ScrollGeometry.intersection(e.frame, $0) != nil } ?? true })
        }
        let firstPrint = contentPrint(first)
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
                || contentPrint(snapshot) != firstPrint { return nil }
        }
        return declaredTopStop(step: step, snapshot: first, viaXCUITest: viaXCUITest)
    }

    /// 申告の上端で止めた探索の失敗文の括弧
    static func declaredTopStopped(step: FlowStep, finger: FTSwipeDirection) -> String {
        " (no swipe was sent: the scroll area reports it is already at its top;"
            + " the opposite direction was not searched — if the element is on that side, search with"
            + " \(step.action == "scrollTo" ? "direction" : "scroll"): .\(finger.rawValue))"
    }

    /// 容器のすぐ下の段の行(枠のあるもの・3つ以上)の起点が、preorder で払う軸に沿って狭義に減っていくか
    static func rowsRunAgainstAxis(of container: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool) -> Bool {
        ContainerGeometry.rowOrigins(of: container, in: snapshot, vertical: vertical).map { o in zip(o, o.dropFirst()).allSatisfy { $0 > $1 } } ?? false
    }

    /// 端と申告した容器の**内側**に、同じ列(縦の送りなら容器の中央の x を含む)で同じ軸の、その向きへ送れると申告する
    /// scrollable があるか。あれば端ではない: 外側の ScrollView が [forward] だけでも、バーが戻った後の内側の一覧は
    /// backward を持ち、ブリッジの /scrollAction はその一覧を送る(11/4 の探索 = 12周目の所見 ⑧。同期相手: AndroidRunner の
    /// BridgeRouter.nestedSenderInColumn)。軸は向きの名前(up/down・left/right)か子の並び(`ContainerGeometry.directChildrenFlow`)で
    /// 決まるものだけ数え、決まらない内側は数えない(分からないものを「送れる」の根拠にしない)
    static func nestedScrollableMoves(inside container: ElementInfo, in snapshot: SnapshotResponse,
                                      finger: FTSwipeDirection, vertical: Bool) -> Bool {
        guard let start = snapshot.elements.firstIndex(where: { $0.ref == container.ref }) else { return false }
        let column = vertical ? container.frame.x + container.frame.width / 2 : container.frame.y + container.frame.height / 2
        for candidate in snapshot.elements[(start + 1)...] {
            guard candidate.depth > container.depth else { break }
            guard candidate.scrollable == true, let actions = candidate.scrollActions,
                  !ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: finger) else { continue }
            let lo = vertical ? candidate.frame.x : candidate.frame.y
            let hi = lo + (vertical ? candidate.frame.width : candidate.frame.height)
            guard column >= lo, column < hi else { continue }
            let named = actions.contains { vertical ? ($0 == "up" || $0 == "down") : ($0 == "left" || $0 == "right") }
            // 並びは**直接の子**(preorder で一段深い要素)だけで見る。枠の中の全要素で見ると、一覧の上に浮かぶ FAB や
            // 下のバーまで数えて列が揃わず nil になった(E2EY-Android の横向き・FAB が x=2640)
            let flow = ContainerGeometry.directChildrenFlow(of: candidate, in: snapshot.elements)
            if named || flow == (vertical ? .alongY : .alongX) { return true }
        }
        return false
    }

    /// `container` を包む scrollable(端の判定で「外側がまだ送れるか」を見る相手)。
    /// **scrollFrame を明示した送りは外へ出ない**(指定した容器の中だけを動かす契約)ので空を返す
    static func enclosingScrollables(of container: ElementInfo, step: FlowStep,
                                     in snapshot: SnapshotResponse) -> [ElementInfo] {
        guard step.scrollFrameRect == nil, step.scrollFrame == nil else { return [] }
        return snapshot.elements.filter {
            $0.scrollable == true && $0.ref != container.ref
                && !ContainerGeometry.sameFrame($0.frame, container.frame)
                && $0.frame.x <= container.frame.x && $0.frame.y <= container.frame.y
                && $0.frame.x + $0.frame.width >= container.frame.x + container.frame.width
                && $0.frame.y + $0.frame.height >= container.frame.y + container.frame.height
        }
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
