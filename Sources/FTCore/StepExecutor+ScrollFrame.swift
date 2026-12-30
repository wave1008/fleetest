// StepExecutor+ScrollFrame.swift
// scrollFrame の解決とスクロール経路の合成。本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {
    /// Flutter の iOS は遊び以下の払いをタップと読み、行が押される。指で払う構成(主が XCUITest)でだけ掛ける
    /// (in-app の送りはアクセシビリティの scroll = 長さに依らない)
    func flutterReadsAsTap(_ path: FTSwipePath) -> Bool {
        !isAndroid && uiFramework == .flutter && typeDriver == nil && path.distance <= ScrollGeometry.flutterTouchSlopPt
    }

    /// 端送りの払い直し先(唯一の容器)の中の払いがタップになるか
    func redirectReadsAsTap(_ area: ElementInfo, step: FlowStep, in snapshot: SnapshotResponse) -> Bool {
        var framed = step
        framed.scrollFrameRect = area.frame
        return scrollPath(step: framed, intent: .edge, in: snapshot).map(flutterReadsAsTap) ?? false
    }

    /// `scrollFrame` を解決するためだけの snapshot。**scroll/flick は scrollFrame の有無に
    /// 関わらず毎回呼ぶ**(未指定でも画面全体を対象に座標を作る必要があり、かつ
    /// キーボード表示中かどうかの唯一の検知手段でもある)。scrollToEdge はこの関数を使わない
    /// (settledSignature が毎周すでに撮っている木をそのまま使い回す)
    func snapshotForScrollFrame(phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        let clock = ContinuousClock()
        let start = clock.now
        let snapshot = try await driver.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        treeBeforeSendThisStep = snapshot
        return snapshot
    }


    /// 実移動量が容器のこの割合を超えたら刻みを詰める(飛び越しの余裕を残す)
    /// **もう動かない**と判定するまでの連続周回数。1 だと遅れて描画される行を取りこぼす
    static let unmovedRoundsToStopSearch = 2

    /// 逆走査のドラッグ速度(px/s)。**フリングの閾値を下回る**ことが目的で、速いと慣性で走り、
    /// 遅いと1周が高くつく
    static let reverseSweepDragSpeed: Double = 120

    static let travelCeilingRatio: Double = 0.8
    /// 詰めるときの倍率(急に効かせすぎると往復が増えるので緩やかに)
    static let spanShrinkFactor: Double = 0.6
    /// 刻みの下限(これ以上小さくすると周回数が増えるだけ)
    static let minSpanScale: Double = 0.25

    /// 中身が動いた向き(`up` / `down` / `left` / `right`)。共通の id の要素のうち 1 より動いたものの符号つきの中央値。
    /// 動いた要素が無ければ nil。探索の記録に添える測る口(上向きの探索が実際に上へ動いたかを後から読む)で、判定には使わない
    static func measuredContentDirection(before: SnapshotResponse, after: SnapshotResponse, vertical: Bool) -> String? {
        let index = ScrollTravel.uniquelyIdentified(before.elements)
        let deltas = ScrollTravel.uniquelyIdentified(after.elements).compactMap { id, element -> Double? in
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
        let others = (LocatorResolver.candidates(untyped, elements: snapshot.elements, screen: snapshot.screen) ?? [])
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
    static func scrollFrameFailFastMessage(_ step: FlowStep, action: String, swipes: Int, typeAdvice: String? = nil,
                                          outerList: ScrollGeometry.OuterList? = nil) -> String {
        let sel = step.scrollFrame?.summary ?? "?"
        guard swipes > 0 else {
            // 案内の scrollTo は利用者がそのまま貼る行なので DSL の書き方(`#id`)で出す(summary は `id=…` の形)
            let dslSel = step.scrollFrame.map { FTSelector.serialize(primary: $0, fallbacks: []) } ?? sel
            let verb = action == "search" ? "the search was not run" : "the \(action) was not sent"
            return "scrollFrame \"\(sel)\" matched nothing on this screen, so \(verb) —"
                + " a whole-screen swipe could tap something under the finger."
                + (step.outerScrollFrame.map {
                    FailureTextLayout.remedyLine("An outer withScroll… does not search for an inner scrollFrame — bring it on screen first:"
                        + " scrollTo(\"\(dslSel)\", scrollFrame: \"\($0)\")")
                } ?? "")
                + (step.outerScrollFrame == nil ? outerList.map {
                    FailureTextLayout.remedyLine("If it sits in an outer scrolling list, bring it on screen there first:"
                        + " scrollTo(\"\(dslSel)\"" + ($0.selector.map { ", scrollFrame: \"\($0)\"" } ?? "") + ")")
                } ?? "" : "")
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

    /// 申告の上端が古いと分かった探索の断り(`DeclaredEdgeDeparture`)。上に何があるか確かめていない = `searchStoppedWithoutLooking`
    /// (notExist・select の空要素を緑にしない)。払って確かめないのは、本当に上端なら払いが頁を再読み込みするから
    func staleDeclaredTopStop(step: FlowStep, viaXCUITest: Bool) -> ScrollSearchResult {
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: 0, swipes: 0)
        stopped.staleDeclaredTop = true
        stopped.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — no swipe was sent: the web page"
            + " reports it is at its top, but this run scrolled it away from there and has not seen it get back (a stale report),"
            + " so what is above was not searched"
            + FailureTextLayout.remedyLine("Repeat scrollUp() until the screen no longer moves, then run this step again (a swipe past the real top can reload the page)")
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
              let matches = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen),
              matches.count >= 2 else { return nil }
        let f = picked.frame
        let position = matches.firstIndex { $0.ref == picked.ref } ?? 0
        let used = position == 0 ? "the first one" : ScrollFrameResolution.skippedFirstPhrase(position)
        return "the scrollFrame selector matched \(matches.count) elements; \(used)"
            + " (\(Int(saturating: f.x)),\(Int(saturating: f.y)) \(Int(saturating: f.width))x\(Int(saturating: f.height))) was used"
            + " — add [n] to pick another"
    }

    /// `scrollFrame` 指定時のスワイプ座標。**nil = 全画面固定へ落ちる**(名指しの枠で動かせない回だけは
    /// `scrollFrameNoRoomThisStep` が立ち、払いの出口が止める)。
    /// nil になる条件は「指定が無い」「削りすぎて動かせない」の2つ(「その画面で解決できない」は
    /// runScrollSearch と scroll/scrollToEdge/flick の fail-fast が扱う ——
    /// ここで黙って nil を返すと、呼び手が全画面スワイプへ退化してしまう)。
    ///
    /// **毎回の snapshot から解決し直す**: 容器の矩形はスクロールやレイアウト変化で動く。
    /// 較正値は持たない(WebView のヒント跳躍と同じ自己補正の方針)
    func scrollPath(step: FlowStep, intent: FTSwipeIntent,
                            in snapshot: SnapshotResponse) -> FTSwipePath? {
        scrollFrameNoRoomThisStep = nil
        guard ScrollGeometry.coordinateScrollEnabled else { return nil }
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
        let scaled = ScrollGeometry.scaledMargins(start: base, end: baseEnd, scale: spanScale)
        // **ソフトキーボードの上でスワイプの始点を作らない**: viewport は常に `snapshot.screen`
        // だったため、キーボード表示中は始点がキーボード面に乗り(常にタッチを飲む)、
        // 中身がほぼ動かなかった(iPhone 13 実測: .search マージンで始点 y=633、
        // キーボード上端 y=509)。**container の式は変えない** —— viewport 側だけを実効
        // キーボード矩形(chrome 込み)で削る。キーボードが無ければ excludingKeyboard: nil で
        // screen がそのまま返るので、無キーボード時は1バイトも変わらない
        let keyboard = KeyboardOcclusion.swipeBlockedFrame(in: snapshot)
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
        // 画面の縁に届かない枠の縁を覆う層(横向きで枠の上端に重なる隠れるバー)は、上の画面の窓からは外れない = 指を置く側だけ枠の中で外す。
        // 外すと軌跡を作れない回は従来の窓で作る
        let startReach = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: vertical).flatMap { element in
            DragStartFrontLayer.startSideReach(reach, container: container, target: element, in: snapshot.elements,
                                               finger: finger, paintOrderIsReal: paintOrderIsReal(snapshot.elements))
        }
        func framed(_ window: FTRect) -> FTSwipePath? {
            ScrollGeometry.path(container: container, viewport: window, direction: direction,
                                startMarginRatio: margins.start, endMarginRatio: margins.end)
        }
        var path = startReach.flatMap(framed) ?? framed(reach)
        // Android は指がタッチの遊びを越えるまで中身が動かない = 刻みから遊びの分が欠ける。終点を延ばして刻みどおり動かす
        if isAndroid, let base = path {
            path = ScrollGeometry.compensatingTouchSlop(
                base, slop: ScrollGeometry.androidTouchSlopDp * driver.pointScale, viewport: reach)
        }
        // iOS の短い軌跡も同じ(薄く見えている枠の 14pt は 4pt しか動かない)。終点は枠の見えている部分に留める。飛び越して縮めた刻みには足さない
        if !isAndroid, spanScale >= 1, let base = path, !flutterReadsAsTap(base),
           base.distance < ScrollGeometry.iosSlopShareLimit * ScrollGeometry.iosTouchSlopPt {
            path = ScrollGeometry.compensatingTouchSlop(base, slop: ScrollGeometry.iosTouchSlopPt,
                                                        viewport: ScrollGeometry.intersection(container, reach) ?? reach)
        }
        // 名指しの枠の軌跡がキーボードに乗る回(横向きで帯が中心線をまたぎ、窓が画面全体のまま)は、**枠の**見えている部分で作り直す
        // (払いの出口 `keyboardSafePath` に任せると別の容器の軌跡に替わる)。作れなければ下で余地無し = 閉じる側へ
        var reachable: FTRect? = reach, usesBandMargins = false
        if namedScrollFrameThisStep != nil, let keyboard, viewport == screen,
           path.map({ keyboard.containsClosed(x: $0.fromX, y: $0.fromY) || keyboard.containsClosed(x: $0.toX, y: $0.toY) })
               ?? (ScrollGeometry.intersection(container, keyboard) != nil) {
            reachable = namedFrameViewport(in: snapshot); usesBandMargins = path != nil
            if path != nil { path = keyboardFreeSwipeBand(keyboard, in: snapshot).flatMap { keyboardBandPath(in: container, band: $0, direction: direction) } }
        }
        // 名指しの枠だけ(ツールが選んだ唯一の容器の払い直しは、撃つ所で見る)
        if namedScrollFrameThisStep != nil, let made = path, flutterReadsAsTap(made) {
            path = nil
        }
        // **容器は解決したのに動かせる幅が無い**(margin で潰れた・画面と交差しない等)。書き手の名指しなら事実を控え、
        // `swipeWithFallback` が画面全体を払わずに止める(DR-386)。ツールが内部で借りた枠(モーダル・見切れ・キーボードの帯等)は
        // ブリッジ既定の払いへ落ち、黙らずに理由を残す(1ステップにつき1回 = pendingScrollFrameNote の空きで判定)
        if path == nil {
            if let named = namedScrollFrameThisStep {
                // 自己補正で刻みを縮めたせいで作れない回は、縮めない刻みで作り直す(自分の縮小を「余地が無い」と言わない)
                if spanScale < 1 {
                    let shrunk = spanScale
                    spanScale = 1
                    defer { spanScale = shrunk }
                    return scrollPath(step: step, intent: intent, in: snapshot)
                }
                scrollFrameNoRoomThisStep = ScrollFrameNoRoom(name: named.name, frame: container,
                                                              reachable: reachable.flatMap { ScrollFrameNoRoom.reachable(container, in: $0) },
                                                              marginsGiven: !usesBandMargins && (step.startMarginRatio != nil || step.endMarginRatio != nil))
            } else if step.scrollFrame != nil || step.scrollFrameRect != nil, pendingScrollFrameNote == nil {
                pendingScrollFrameNote = "the scroll frame in use resolved but leaves nothing to move, so the whole screen was swiped"
            }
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

    /// `ScrollGeometry.viewport(_:excludingKeyboard:)` の結果がなおキーボードに重なるとき(帯が中心線をまたいだ = 横向き)だけ、
    /// 帯の中へ収める。収められなければ(帯が無い・重なりが尽きる)そのまま返す。iOS も同じ(横向きの iPhone はキーボードが常に中心線をまたぐ)
    func keyboardAvoidingViewport(_ viewport: FTRect, screen: FTRect, keyboard: FTRect?) -> FTRect {
        let clipped = ScrollGeometry.viewport(viewport, excludingKeyboard: keyboard)
        guard let keyboard,
              let overlap = ScrollGeometry.intersection(clipped, keyboard), overlap.width > 0, overlap.height > 0,
              let band = KeyboardGeometry.keyboardFreeBand(screen: screen, keyboard: keyboard, topReserve: Self.keyboardBandTopReserveDp * driver.pointScale), band.height > 0,
              let inside = ScrollGeometry.intersection(clipped, band), inside.height > 0 else { return clipped }
        return inside
    }

    /// 寄せ・戻しのドラッグの指の置き場。画面の端に付いたキーボードを避けられないなら nil = ドラッグを撃たない
    /// (キーの上をなぞると焦点の欄へ文字が入る)。浮いたキーボードは空きが残るので `area` の中のまま
    func keyboardFreeDragArea(_ area: FTRect, screen: FTRect, keyboard: FTRect?) -> FTRect? {
        guard let keyboard else { return area }
        // `area` と交わらせる: 画面を前提にした切り詰めは、キーボードの上で終わる容器を下へ伸ばす
        guard let inside = ScrollGeometry.intersection(area, keyboardAvoidingViewport(area, screen: screen, keyboard: keyboard)) else { return nil }
        let attached = keyboard.y + keyboard.height >= screen.y + screen.height - 1 || keyboard.y <= screen.y + 1
        if attached, let hidden = ScrollGeometry.intersection(inside, keyboard), hidden.width > 0, hidden.height > 0 { return nil }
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
        let keyboard = KeyboardOcclusion.swipeBlockedFrame(in: snapshot)
        guard let keyboard else { return path }
        // iOS のブリッジ既定の払い(path なし)は画面中央から撃つ = 中央がキーボードの外なら乗らないので変えない(縦向きの払いを既定のまま残す)
        if path == nil, !isAndroid, !keyboard.containsClosed(x: snapshot.screen.centerX, y: snapshot.screen.centerY) { return nil }
        // iOS: 帯の上辺にかかるナビゲーションバー(型 `navigationBar` = UIKit の部品・中身と一緒に動かない)の上から払っても中身は動かない
        // (SwiftUI の横向き: 全画面の軌跡 437,55>437,185 は始点がバーの中で中身が動かず、始点 y 78 以上なら動く = バーの下端 78 で割れた。
        // r4 ilocal F1)。端がバーの中の軌跡も作り直し、帯をバーの下から始める。Compose / Flutter の木にこの型は無く変わらない。
        // Android の木は px で別の根拠なので外す。キーボードの無い払いには広げない(反例を見ていない)。バーは画面と交わる全部を見る(シートの
        // 裏のバーとシートのバーが並ぶ形)。端がバーの中の軌跡を作り直すのは枠の無い払いだけ(書き手が名指した容器の払いは付け替えない)
        let bars = navigationBars(in: snapshot)
        let startsOrEndsOnBar = step.scrollFrame == nil && step.scrollFrameRect == nil && path.map { path in
            bars.contains { $0.frame.containsClosed(x: path.fromX, y: path.fromY) || $0.frame.containsClosed(x: path.toX, y: path.toY) }
        } == true
        let screen = snapshot.screen
        let band = keyboardFreeSwipeBand(keyboard, in: snapshot)
        let scrollDirection = FTScrollDirection.allCases.first { $0.swipe == direction } ?? .down
        let vertical = scrollDirection == .up || scrollDirection == .down
        if let path,
           !keyboard.containsClosed(x: path.fromX, y: path.fromY),
           !keyboard.containsClosed(x: path.toX, y: path.toY), !startsOrEndsOnBar { return path }
        let container = band.flatMap { band in
            KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: vertical)
                .flatMap { ScrollGeometry.intersection($0.frame, band) } ?? band
        }
        if let band, let container, var made = keyboardBandPath(in: container, band: band, direction: scrollDirection) {
            made.region = path?.region
            made.onlyAvoidsKeyboard = path == nil
            // 呼び手の下端のジェスチャ帯の寄せは作り直す前の軌跡に掛かっている(キーボードの下の空きは画面の下端まで続く)
            made = try await clearingBottomGestureBand(made, frame: band, screen: screen)
            scrollSearchTrace.append("keyboard on screen: swipe kept inside \(StepTraceFormat.rect(band))")
            return made
        }
        // 作り直した理由がバーだけ(軌跡はキーボードに入らない)なら、帯に収まらなくてもキーボードを閉じない(閉じても始点はバーの上のまま)
        if let path, !keyboard.containsClosed(x: path.fromX, y: path.fromY), !keyboard.containsClosed(x: path.toX, y: path.toY) { return path }
        if case .closed(let closedNote, _, _) = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) {
            scrollSearchTrace.append("keyboard on screen and no swipe path fits above it: closed it before swiping")
            // 閉じた動き(画面の組み直し)を払いの移動に数えないため、整定した後の木を探索の比較の起点にする
            keyboardClosedBeforeSwipe = try await settledSignature(phase: &phase).snapshot
            // trace は失敗文にしか出ない = 緑で閉じたことが読み手に届かない。救済の経路(`ScrollSearch` のキーボード再探索)と同じく注記で言う
            if pendingScrollFrameNote == nil {
                pendingScrollFrameNote = "no swipe path fit above the soft keyboard, so the search \(closedNote) before swiping"
            }
        } else {
            scrollSearchTrace.append("keyboard on screen and no swipe path fits above it: could not close it, swiped anyway")
        }
        return path
    }

    /// **XCUITest の指で送る払い**の始点が、キーボードの上に押し上がったタブ等の中なら、帯をその上で終えた軌跡(横向き: 始点 437,147・タブ
    /// 312,93 250x62 でタブが替わった)。in-app の送りは始点の下の物を押さないので掛けない(短くすると本数だけ増える)= 送り先を決めた後に
    /// `swipeWithFallback` が呼ぶ。書き手が名指した容器の払いは付け替えない。短すぎて送れない帯(遊びの数倍に足りない)なら元の軌跡のまま
    func clearingRestingBar(_ path: FTSwipePath?, direction: FTSwipeDirection, in snapshot: SnapshotResponse?, step: FlowStep?) -> FTSwipePath? {
        guard let shorter = restingBarCleared(path, direction: direction, in: snapshot, step: step)?.path else { return path }
        scrollSearchTrace.append("a bar rests on the keyboard: swipe kept above it (from y \(Int(saturating: shorter.fromY.rounded())))")
        return shorter
    }

    /// 押し上がったバーの上に払う余地が無い(`Cleared.leavesNoRoom`)とき、副作用の無い手段でキーボードを閉じる。閉じたら true
    /// (`keyboardClosedBeforeSwipe` に閉じた後の木)。閉じられなければ呼び手が軌跡を縮めて送る
    func closedKeyboardUnderRestingBar(_ path: FTSwipePath?, direction: FTSwipeDirection, in snapshot: SnapshotResponse?, step: FlowStep?,
                                       phase: inout PhaseAccumulator) async throws -> Bool {
        guard let step, let cleared = restingBarCleared(path, direction: direction, in: snapshot, step: step), cleared.leavesNoRoom,
              case .closed(let closedNote, _, _) = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) else { return false }
        scrollSearchTrace.append("a bar rests on the keyboard and leaves no room to swipe above it: closed the keyboard before swiping")
        keyboardClosedBeforeSwipe = try await settledSignature(phase: &phase).snapshot
        if pendingScrollFrameNote == nil {
            pendingScrollFrameNote = "a bar rested on the soft keyboard with no room to swipe above it, so the search \(closedNote) before swiping"
        }
        return true
    }

    /// 指で送る直前の軌跡: バーの上に余地が無ければキーボードを閉じて元の軌跡(`requested` = キーボードを避けて作り直す前)、あれば縮めた軌跡
    func fingerPathOffRestingBar(_ path: FTSwipePath?, requested: FTSwipePath?, direction: FTSwipeDirection, in snapshot: SnapshotResponse?,
                                 step: FlowStep?, phase: inout PhaseAccumulator) async throws -> (path: FTSwipePath?, closedKeyboard: Bool) {
        if try await closedKeyboardUnderRestingBar(path, direction: direction, in: snapshot, step: step, phase: &phase) { return (requested, true) }
        return (clearingRestingBar(path, direction: direction, in: snapshot, step: step), false)
    }

    /// 始点がバーの中でなければ nil
    private func restingBarCleared(_ path: FTSwipePath?, direction: FTSwipeDirection, in snapshot: SnapshotResponse?,
                                   step: FlowStep?) -> KeyboardRestingBar.Cleared? {
        guard let path, let snapshot, let step, !isAndroid, step.scrollFrame == nil, step.scrollFrameRect == nil,
              KeyboardWait.isShown(snapshot), !paintOrderIsReal(snapshot.elements),
              let keyboard = KeyboardOcclusion.swipeBlockedFrame(in: snapshot),
              let band = keyboardFreeSwipeBand(keyboard, in: snapshot) else { return nil }
        let scrollDirection = FTScrollDirection.allCases.first { $0.swipe == direction } ?? .down
        let held = KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: scrollDirection == .up || scrollDirection == .down)
        guard let (above, barHeight) = KeyboardRestingBar.bandAbove(startX: path.fromX, startY: path.fromY, band: band, container: held,
                                                                    keyboardTop: keyboard.y, in: snapshot) else { return nil }
        guard var shorter = keyboardBandPath(in: held.flatMap { ScrollGeometry.intersection($0.frame, above) } ?? above, band: above,
                                             direction: scrollDirection),
              shorter.distance >= Self.keyboardBandMinSlops * ScrollGeometry.iosTouchSlopPt else { return .init(path: nil, barHeight: barHeight) }
        shorter.region = path.region
        shorter.onlyAvoidsKeyboard = path.onlyAvoidsKeyboard
        return .init(path: shorter, barHeight: barHeight)
    }

    /// 画面と交わるナビゲーションバー(iOS だけ。帯をその下から始める理由は `keyboardSafePath` の中)
    private func navigationBars(in snapshot: SnapshotResponse) -> [ElementInfo] {
        isAndroid ? [] : snapshot.elements.filter {
            $0.type == "navigationBar" && $0.frame.width > 0 && $0.frame.height > 0 && ScrollGeometry.intersection($0.frame, snapshot.screen) != nil
        }
    }

    /// キーボードを除いた、払いの指を置ける帯。残りが無ければ nil
    func keyboardFreeSwipeBand(_ keyboard: FTRect, in snapshot: SnapshotResponse) -> FTRect? {
        // **`ScrollGeometry.viewport` は使わない**: 帯が中心線をまたぐ(横向きでキーボードが画面の半分超を占める)と画面全体を返す =
        // 全画面の払いに戻ってキーボードの上を通る。端に付いた帯だけを見て、残りの帯(キーボードの上/下)を直接採る
        let screen = snapshot.screen
        var band = KeyboardGeometry.keyboardFreeBand(screen: screen, keyboard: keyboard, topReserve: Self.keyboardBandTopReserveDp * driver.pointScale)
        // 浮いたキーボード(タブレットの Gboard)は払いが重ならない空きが必ず残るので、閉じずに広い側で払う。iOS は浮いた形を観測していないので従来どおり
        if band == nil, isAndroid {
            band = KeyboardGeometry.floatingKeyboardFreeBand(screen: screen, keyboard: keyboard,
                                                             topReserve: Self.keyboardBandTopReserveDp * driver.pointScale)
        }
        // 帯と交わり下端が帯の中にあるバーのうち、いちばん下の下端から帯を始める(バーが帯の上端より下から始まる縦向きのノッチ機も)
        if let current = band,
           let top = navigationBars(in: snapshot).map({ $0.frame.y + $0.frame.height })
               .filter({ $0 > current.y && $0 < current.y + current.height }).max() {
            band = FTRect(x: current.x, y: top, width: current.width, height: current.y + current.height - top)
        }
        return band.flatMap { $0.height > 0 ? $0 : nil }
    }

    /// 帯の中の軌跡。Android は遊びを越えた後に動く距離も要る。短すぎれば nil(呼び手はキーボードを閉じる)
    func keyboardBandPath(in container: FTRect, band: FTRect, direction: FTScrollDirection) -> FTSwipePath? {
        // タッチの遊びは Android の値(dp)。iOS には持ち込まない(遊びの補正をせず、軌跡の下限は pt の `minUsableDistance`)
        let slop = isAndroid ? ScrollGeometry.androidTouchSlopDp * driver.pointScale : 0
        let minimumDistance = isAndroid ? Self.keyboardBandMinSlops * slop : ScrollGeometry.minUsableDistance
        guard let made = ScrollGeometry.path(container: container, viewport: band, direction: direction,
                                             startMarginRatio: Self.keyboardBandSwipeMarginRatio,
                                             endMarginRatio: Self.keyboardBandSwipeMarginRatio),
              made.distance >= minimumDistance else { return nil }
        return ScrollGeometry.compensatingTouchSlop(made, slop: slop, viewport: band)
    }

    /// このステップのスクロール対象領域。**nil = 全画面固定へ落ちる**。
    /// スワイプ座標の計算(`scrollPath`)と、見つけた要素の見切れ判定の**両方**がこれを使う ——
    /// 見切れは画面ではなく**容器の縁**で起きるので、判定を画面基準にすると
    /// 「容器の外にはみ出した行」を可視とみなしてタップが容器の外(タブバー等)へ落ちる
    /// (実測: #row_30 が y=745・容器の下端 762 で見つかり、中心 773 のタップが
    /// タブバーに当たって別画面へ遷移した)
    func scrollContainer(step: FlowStep, in snapshot: SnapshotResponse,
                         vertical: Bool) -> FTRect? {
        guard ScrollGeometry.coordinateScrollEnabled else { return nil }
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
            return KeyboardGeometry.keyboardScrollContainer(in: snapshot, vertical: vertical)?.frame ?? snapshot.screen
        }
        return nil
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
            ([step.locator].compactMap { $0 } + (step.fallbacks ?? [])).map { LocatorResolver.candidates($0, elements: snapshot.elements, screen: snapshot.screen)?.count ?? 0 }
        }
        let firstPrint = contentPrint(first), firstMatches = matchCount(first)
        var composeSeen = ElementRenderer.containsCompose(first.elements)  // Compose の遅れはキャッシュを迂回して読む(他の待ちと同じ)
        while let budget = step.timeout, clock.now - searchStart < .seconds(budget) {
            let waitStart = clock.now
            try await Task.sleep(for: Self.unmovedBudgetPollInterval)
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            let readStart = clock.now
            let snapshot = try await freshSnapshot(.repoll(afterSearchSwiped: false, composeSeen: composeSeen))
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - readStart)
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
              let region = SearchContentRegion.region(step, in: snapshot) else { return nil }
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

    /// 先頭に居る Web のページの内側の枠の中の払い(`WebPageTopSwipe`)
    func unframedSwipeInsideWebArea(step: FlowStep, intent: FTSwipeIntent, in snapshot: SnapshotResponse) -> FTSwipePath? {
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        guard step.scrollFrame == nil, step.scrollFrameRect == nil, !KeyboardWait.isShown(snapshot),
              let area = WebPageTopSwipe.innerArea(in: snapshot, isAndroid: isAndroid, finger: finger, intent: intent, pageReportIsStale: {
                  declaredEdgeDeparture.contradicts(step: step, in: snapshot, finger: finger)
              }) else { return nil }
        var redirected = step
        redirected.scrollFrameRect = area
        let note = pendingScrollFrameNote  // 借りた枠の注記を残さない(`unframedSwipeAvoidingOtherScrollable` と同じ)
        defer { pendingScrollFrameNote = note }
        return scrollPath(step: redirected, intent: intent, in: snapshot)
    }

    /// 逆走査の相手(`WebPageTopSwipe.sweepArea`)。`searching` = 探索の指の向き(逆走査はその逆)
    func sweepAreaKeepingWebPage(_ chosen: FTRect, searching: FTSwipeDirection, step: FlowStep, in snapshot: SnapshotResponse) -> FTRect {
        guard searching == .up, step.scrollFrame == nil, step.scrollFrameRect == nil else { return chosen }
        return WebPageTopSwipe.sweepArea(chosen, in: snapshot, isAndroid: isAndroid, intent: .search, pageReportIsStale: {
            declaredEdgeDeparture.contradicts(step: step, in: snapshot, finger: .down)
        })
    }

    /// 寄せのドラッグの領域を、開いた面の側へ狭めたもの(面が無い・重ならないなら `area` のまま)。始点が外の幕に乗ると面が閉じる
    func insideOpenPanel(_ area: FTRect, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> FTRect {
        guard !isAndroid, let region = SheetScrim.panelRegion(in: snapshot, finger: finger, knownScrim: scrimAtSearchStart) else { return area }
        let panel = finger == .down ? SheetScrim.belowPanelHeader(region, screen: snapshot.screen) : region
        return ScrollGeometry.intersection(area, panel) ?? area
    }

    /// 開いた面(シート・ドロワー)の外の幕から始まる枠なしの払いを、面の上へ移した軌跡(`SheetScrim.openPanelRegion`)。iOS だけ。
    /// 幕が木に無いダイアログ(`SheetScrim.contentIsland`)と OS のメニュー(`PopupMenuSwipe`)も同じ口で移す
    /// キーボード表示中は既定の払いがキーボードを避けた帯へ移るので当てない
    func unframedSwipeInsideOpenPanel(step: FlowStep, intent: FTSwipeIntent, in snapshot: SnapshotResponse) -> FTSwipePath? {
        guard !isAndroid, step.scrollFrame == nil, step.scrollFrameRect == nil, !KeyboardWait.isShown(snapshot) else { return nil }
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let panel = SheetScrim.openPanelRegion(in: snapshot, finger: finger)
        let menu = panel == nil ? PopupMenuSwipe.rows(in: snapshot) : nil
        // in-app の払いは要素への送りで、始点では選ばない。軌跡を渡すと本物の指の払いに替わり、中身の少ない画面の引っ張って更新が走る
        let island = !primaryCaptureOmitsSystemUI && panel == nil && menu == nil && (finger == .up || finger == .down)
            ? SheetScrim.contentIsland(in: snapshot) : nil
        guard panel != nil || menu != nil || island != nil else { return nil }
        var redirected = step
        redirected.scrollFrameRect = panel ?? snapshot.screen
        let note = pendingScrollFrameNote  // 借りた枠の注記を残さない(`unframedSwipeAvoidingOtherScrollable` と同じ)
        defer { pendingScrollFrameNote = note }
        let path = scrollPath(step: redirected, intent: intent, in: snapshot)
        if let menu {
            return path.flatMap { PopupMenuSwipe.path($0, area: menu.area, rowHeight: menu.rowHeight, screen: snapshot.screen, finger: finger) }
        }
        guard let island else { return path }
        if let edge = SheetScrim.edgeMenuItems(in: snapshot) {
            return path.flatMap { SheetScrim.startingOnMenuItem($0, menu: edge) }
        }
        return path.flatMap { SheetScrim.startingInsideIsland($0, island: island, screen: snapshot.screen) }
    }
}
