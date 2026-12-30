// TapTargetGeometry+TouchAdvisory.swift
// TapTargetGeometry の触れるかどうかの判定(touchBlock)と、撃つ前の警告(縁・見切れ・画面外・無効・キーボード・上の安全域)。ホスト専用で、ブリッジのソース集合には入れない。

import Foundation

extension TapTargetGeometry {

    /// **塗り順の分からない木(Android の Web)で、画面に固定された押せる要素の下へ送り込まれた対象の覆い**。木の並びは手前を表さない
    /// (position:fixed のバーが行より先に並ぶ)ので、「対象は基準の読み(`previous`)から動いた(か現れた)のに、中心を含む押せる要素は
    /// 同じ枠のまま」で言う。相手は対象を持つ送れる容器の中の物だけ(手前の窓の中の対象と、背面の動かないページの行を取り違えない)。
    /// 容器を丸ごと含む背景・祖先と子孫は除く。無ければ nil
    static func screenPinnedCover(_ element: ElementInfo, previous: [ElementInfo], in elements: [ElementInfo]) -> ElementInfo? {
        func stayed(_ item: ElementInfo) -> Bool {
            previous.contains {
                $0.identifier == item.identifier && $0.label == item.label && $0.type == item.type && $0.frame == item.frame
            }
        }
        guard !stayed(element), let index = elements.firstIndex(where: { $0.ref == element.ref }),
              let scroller = ContainerGeometry.nearestScrollableAncestor(of: element, at: index, in: elements) else { return nil }
        let inside = Set(LocatorResolver.scopeDescendants(of: scroller, in: elements).map(\.ref))
        // 祖先は木に出した本当の祖先で引く: 素の depth では、行の入れ物が木に出ない頁で直前の見出しが祖先に見え、覆う側から外れる
        let parents = LocatorResolver.keptAncestors(of: element, in: elements) ?? ancestors(of: element, in: elements)
        let family = Set([element.ref] + parents.map(\.ref) + LocatorResolver.scopeDescendants(of: element, in: elements).map(\.ref))
        let x = element.frame.centerX, y = element.frame.centerY
        // Web は押せない物でも上に描かれれば押しを取る(position:sticky の見出し)。覆いと見るのは、頁の上端か下端に接する幅いっぱいの文字だけ
        func pinnedBand(_ item: ElementInfo) -> Bool {
            scroller.type == "webView" && item.type == "staticText"
                && item.frame.x <= scroller.frame.x + 1 && item.frame.x + item.frame.width >= scroller.frame.x + scroller.frame.width - 1
                && (abs(item.frame.y - scroller.frame.y) <= 1
                    || abs(item.frame.y + item.frame.height - scroller.frame.y - scroller.frame.height) <= 1)
        }
        // 見出しは高さが数 px 揺れる: 同じ端に貼り付いたままなら動いていない(枠の完全一致を求めない)
        func stayedPinned(_ band: ElementInfo) -> Bool {
            previous.contains {
                $0.identifier == band.identifier && $0.label == band.label && $0.type == band.type
                    && $0.frame.x == band.frame.x && $0.frame.width == band.frame.width
                    && (abs(band.frame.y - scroller.frame.y) <= 1 ? $0.frame.y == band.frame.y
                        : $0.frame.y + $0.frame.height == band.frame.y + band.frame.height)
            }
        }
        return elements.last {
            inside.contains($0.ref) && !family.contains($0.ref) && $0.frame != element.frame
                && $0.frame.containsClosed(x: x, y: y) && !frameContains($0.frame, scroller.frame)
                && ((AmbiguousMatch.isPressable($0) && stayed($0)) || (pinnedBand($0) && stayedPinned($0)))
        }
    }

    /// **触れない理由と、送れば出せる向き**(`scroll:` に書く向き。".up" 等)。nil = 触れる。DSL の3か所が同じ判定を使う:
    /// 探索の「見つかった」(触れない間は見つかったにしない)・最初に掴む一致(`[n]` なしなら触れる一致へ替える)・撃つ前の断り。
    /// 別々に判定すると、探索が見つかったと言った対象を撃つ前に断る・断りに従って `scroll:` を書いても同じ断りになる、が起きた
    /// (11周目の探索 iultra F7・F8)。`searchFinger` は探索の指の向き(縁のバーの判定はそれで決まる。探索でないときは nil)
    /// `paintOrderIsReal` = `PaintOrder.isReal`。false の木では手前の推測に頼る2つ(1回の送りで外せない覆い・縁のバー)を見ない
    /// (既定値を置かない = 呼び手に決めさせる)
    public static func touchBlock(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                  safeAreaTop: SafeAreaTop, scale: Double, inferring: Bool,
                                  searchFinger: FTSwipeDirection?, paintOrderIsReal: Bool) -> (cover: String, scroll: String)? {
        if paintOrderIsReal,
           let over = coveredOutsideContainerBeyondOneLift(element, in: elements, screen: screen, inferring: inferring),
           let container = primaryScrollContainer(in: elements, screen: screen)?.frame {
            return (describe(over), element.frame.centerY < container.y ? ".up" : ".down")
        }
        if inferring, let outer = clippedByOuterScroller(element, in: elements, screen: screen, scale: scale) {
            let name = elements.first { $0.scrollable == true && $0.frame == outer }.map(describe) ?? "the list around it"
            let cy = element.frame.centerY, cx = element.frame.centerX
            let scroll = cy < outer.y ? ".up" : cy > outer.y + outer.height ? ".down" : cx < outer.x ? ".left" : ".right"
            // 枠を添えるのは事実の記録(遷移の直後にだけ低率で出る断りで、断った回の木は残らない)
            func rect(_ r: FTRect) -> String {
                func n(_ v: Double) -> String { v.isFinite ? String(Int(saturating: v.rounded())) : "?" }
                return "(\(n(r.x)),\(n(r.y)) \(n(r.width))x\(n(r.height)))"
            }
            return ("the outer scrolling list \(name) at \(rect(outer)), which clips it (the target is at \(rect(element.frame)))", scroll)
        }
        if paintOrderIsReal, let finger = searchFinger,
           let bar = edgeBarCoveringCentre(element, in: elements, screen: screen, safeAreaTop: safeAreaTop, finger: finger) {
            return (bar, finger == .down ? ".up" : ".down")
        }
        return nil
    }

    /// 向きを書いた探索が、**送れば外れる側の縁のバー**の下に中心がある対象を「見つかった」にしないための判定。覆いの名指し
    /// (失敗文用)を返す。nil = その形ではない。指が下向き(上を見に行く探索 = `scroll: .up`)なら上端(ステータスバーの帯・
    /// ナビゲーションバー)、指が上向きなら下端(タブバー・ツールバー)を見る。送り続ければ中身と一緒に対象がバーの下から出る。
    /// 実測(E2EX-iOS の SwiftUI の入力画面・10周目の探索 im4 F1・F2): 一覧が全画面(0,0)で対象は「一覧の中・画面の中」と読まれ、
    /// 探索がバーの下で止まって select は空要素・tap は帯を叩いて焦点が移らなかった。バー自身の子孫(タイトル・戻る)は対象外
    public static func edgeBarCoveringCentre(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                             safeAreaTop: SafeAreaTop, finger: FTSwipeDirection) -> String? {
        let cx = element.frame.centerX, cy = element.frame.centerY
        let lineage = self.lineage(of: element, in: elements)
        func bar(_ types: Set<String>) -> ElementInfo? {
            elements.first { bar in
                types.contains(bar.type) && !lineage.contains(bar.ref) && PaintOrder.drawnAbove(bar, element)
                    && bar.frame.x <= cx && cx <= bar.frame.x + bar.frame.width
                    && bar.frame.y <= cy && cy <= bar.frame.y + bar.frame.height
            }
        }
        switch finger {
        case .down:
            if topSafeAreaAdvisory(for: element, safeAreaTop: safeAreaTop, screen: screen) != nil { return "the top safe-area band" }
            return bar(["navigationBar"]).map(describe)
        case .up:
            return bar(["tabBar", "toolbar"]).map(describe)
        default:
            return nil
        }
    }

    /// **指を下へ払う探索(`scroll: .up`)が、もう1本払って出すべき上端の帯**の下端。nil = 対象の中心は帯の外。
    /// 帯 = 上の安全領域と、画面の上端から続くナビゲーションバー(バーの上の隙間も含む。バー自身の子孫は除く)。
    /// 重なり順を使わない = z の無い木でも効く。**覆いの断り(`touchBlock`)には足さない**: 払っても動かない対象は
    /// 呼び手がそのまま「見つかった」にする(送り切ってもバーの裏にある中身を赤にしない)
    public static func topEdgeHoldBottom(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                         safeAreaTop: SafeAreaTop) -> Double? {
        let cx = element.frame.centerX, cy = element.frame.centerY
        guard cy >= screen.y else { return nil }
        let bars = elements.filter { $0.type == "navigationBar" }
        // 所属は `scopeDescendants`(`ancestors` の depth だけの復元は、後ろに並ぶ中身をバーの子に数えうる)
        if bars.contains(where: { bar in
            bar.ref == element.ref
                || LocatorResolver.scopeDescendants(of: bar, in: elements).contains { $0.ref == element.ref }
        }) { return nil }
        var bottom: Double?
        if case .measured(let top) = safeAreaTop,
           topSafeAreaAdvisory(for: element, safeAreaTop: safeAreaTop, screen: screen) != nil {
            bottom = screen.y + top
        }
        for bar in bars {
            let barBottom = bar.frame.y + bar.frame.height
            guard barBottom <= screen.y + screen.height * topBarMaximumBottomRatio,
                  bar.frame.x <= cx, cx <= bar.frame.x + bar.frame.width, cy < barBottom else { continue }
            bottom = max(bottom ?? barBottom, barBottom)
        }
        return bottom
    }
    /// 上端の帯のドラッグを撃ってよいか。**縦に送れる容器の中身だけ**(外に固定された要素は動かず、引っ張って更新・シートを閉じる)。
    /// `swiped` = この探索がもう送った。まだなら、容器が上端に居ないと木から言えるときだけ(申告で戻れる・容器より上に中身がある・
    /// 中心がステータスバーの高さ = 上の安全領域か上端のバーより上)。上端と申告した容器では撃たない。
    /// `countsStatusStrip` = false は中心がステータスバーの高さに居ることを数えない(画面の上端から始まる一覧の先頭は、上端に居てもその高さに来る)
    static func topEdgeDragAllowed(_ element: ElementInfo, in snapshot: SnapshotResponse, swiped: Bool,
                                   countsStatusStrip: Bool = true) -> Bool {
        let cx = element.frame.centerX, cy = element.frame.centerY, screen = snapshot.screen
        let barLimit = screen.y + screen.height * topBarMaximumBottomRatio
        let aboveTopBar = snapshot.elements.contains { bar -> Bool in
            guard bar.type == "navigationBar", bar.frame.y + bar.frame.height <= barLimit else { return false }
            return bar.frame.x <= cx && cx <= bar.frame.x + bar.frame.width && cy < bar.frame.y
        }
        let inStatusStrip = aboveTopBar
            || topSafeAreaAdvisory(for: element, safeAreaTop: snapshot.safeAreaTop, screen: screen) != nil
        return ContainerGeometry.scrollContainers(in: snapshot, vertical: true).contains { container in
            let inside = LocatorResolver.scopeDescendants(of: container, in: snapshot.elements)
            guard inside.contains(where: { $0.ref == element.ref }) else { return false }
            if let actions = container.scrollActions { return !ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: .down) }
            return swiped || (countsStatusStrip && inStatusStrip)
                || inside.contains { $0.frame.height > 0 && $0.frame.y + $0.frame.height <= container.frame.y }
        }
    }

    /// 上端から続くと数えるナビゲーションバーの下端の上限(画面の高さ比)。大きい題のバー(実測の組で約 0.2)は入り、
    /// 半開きのシートの中のバー(画面の中ほど)は外れる
    static let topBarMaximumBottomRatio = 0.25

    /// 画面の主たる縦のスクロール容器 = `scrollable` を申告する要素のうち画面の
    /// `primaryContainerMinimumAreaRatio` 以上を占める最大のもの(対象を含む容器が無い形の送り先)
    public static func primaryScrollContainer(in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        let screenArea = screen.width * screen.height
        guard screenArea > 0 else { return nil }
        // 縦の容器か: 高さが「幅と画面の高さの小さいほう」の半分以上。幅だけで比べると、横向きの縦の一覧(874x272)が
        // 横長で外れ、隠れたバーの断りが横向きで効かなかった(10周目の探索 iultra F6)。細い横の帯(402x48)は従来どおり外れる
        return elements.filter {
            $0.scrollable == true && $0.frame.height >= min($0.frame.width, screen.height) * 0.5
                && $0.frame.width * $0.frame.height >= screenArea * primaryContainerMinimumAreaRatio
        }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
    /// 主たる容器とみなす面積比(画面比)。実測 E2EY-Flutter 一覧 402x700 / 402x874(0.80)・小さな横レーン(0.05 未満)を外す
    static let primaryContainerMinimumAreaRatio = 0.3

    /// 縁に「揃っている」とみなす差(座標の単位 = pt / Android は px)。貼り付く見出しは容器の縁に
    /// 正確に載る(実測 RN: 見出し y=403・容器 y=403)ので、丸めのぶんだけ許す
    static let pinnedBandEdgeTolerance = 2.0
    /// 帯とみなす幅(容器の幅に対する比)。見出しは容器いっぱい(実測 996/996)。縁に置いた小さなラベルを外す
    static let pinnedBandMinimumWidthRatio = 0.8

    /// **ソフトキーボードに潜った対象を上へ逃がす量**(`uncoverScrollJump` と同じ符号規約)。キーボードは常に下の帯なので、
    /// `uncoverScrollJump` の「覆いが容器の半分以上なら送らない」「覆いが容器の中心線のどちら側か」(モーダル・帯の判定)を当てない ——
    /// 背の低い容器では両方に当たり、送れば外れるのに送らなかった(E2EX-CMP の入力画面・in-app: 容器 306..840・キーボード 541..874・
    /// 対象 550..662 で 24/24 が赤)。外れきらない回は呼び手が撮り直して再判定する
    public static func uncoverKeyboardScrollJump(target: ElementInfo, keyboard: FTRect, container: FTRect,
                                                 minimumJump: Double = 60, margin: Double = 8) -> Double? {
        guard container.height > 0 else { return nil }
        let needed = target.frame.y + target.frame.height - keyboard.y + margin
        guard needed > 0 else { return nil }
        let jump = max(needed, minimumJump)
        return jump < container.height ? jump : nil
    }

    /// キーボードに潜った対象を送るときに指を当てる領域 = 容器のうちキーボードより上(`uncoverDragArea` の中心線の判定を当てない。
    /// 理由は `uncoverKeyboardScrollJump`)
    /// 低さの床は置かず、ドラッグを撃てる高さがあれば返す(`ScrollGeometry.canDrag`。iPad は 77pt しか残らないことがある)
    public static func keyboardUncoverDragArea(container: FTRect, keyboard: FTRect) -> FTRect? {
        let bottom = min(container.y + container.height, keyboard.y)
        let area = FTRect(x: container.x, y: container.y, width: container.width, height: bottom - container.y)
        return ScrollGeometry.canDrag(extent: area.height) ? area : nil
    }

    /// 1本で送る量。始点を入力欄の外に置けるまで縮める(残りは次の1本が送る)。欄が縦に詰まった画面では、帯の全長を引く始点が
    /// 欄の上にしか取れず、1本も送らずに諦めていた(iPhone SE3・E2EX-CMP の「入力の種類」: 帯 170pt に欄が3つ)。
    /// 置き場がどの量でも無ければ元の量(呼び手の `slowDrag` が断る)
    static func liftJumpStartingOffInputs(_ jump: Double, area: FTRect, elements: [ElementInfo]) -> Double {
        guard let full = ScrollGeometry.dragGesture(jump: jump, container: area, viewport: area) else { return jump }
        let longest = abs(full.toY - full.fromY) / ScrollGeometry.dragGestureTravelRatio
        for share in [1, 0.75, 0.5] {
            let candidate = share == 1 ? jump : (jump < 0 ? -longest : longest) * share
            guard let g = ScrollGeometry.dragGesture(jump: candidate, container: area, viewport: area) else { break }
            if dragStartAvoidingTextInputs(fromY: g.fromY, x: g.fromX, distance: abs(g.toY - g.fromY), fingerUp: g.toY < g.fromY,
                                           area: area, elements: elements) != nil { return candidate }
        }
        return jump
    }

    /// キーボードの下から出す送りの本数の天井。1本の移動は iPad Air 11 で 84〜90pt(領域 143pt)で、領域が撃てる下限に近いと
    /// 約半分になる。12本あれば iPad のキーボードの高さ(400pt 前後)を下限の領域でも運び切れる
    static let keyboardLiftCeiling = 12

    /// 1本目で実際に動いた量から見積もる、キーボードの下から出し切るまでの本数(1本目を含む・天井は `keyboardLiftCeiling`)。
    /// 1本の移動は揺れる(84〜90pt)ので1本の余りを足す(出た時点で止まる)。動いていない・出し切っていれば 0
    static func keyboardLiftLimit(before: FTRect, after: FTRect, keyboard: FTRect, margin: Double = 8) -> Int {
        // 容器の縁で切られた対象は y が変わらず高さだけ伸びる
        let moved = max(abs(before.y - after.y), abs(before.height - after.height))
        let remaining = after.y + after.height - keyboard.y + margin
        guard moved > 0, remaining > 0 else { return 0 }
        return min(2 + Int(min((remaining / moved).rounded(.up), Double(keyboardLiftCeiling))), keyboardLiftCeiling)
    }

    /// 要素の枠が文字として読めない形(可視性検証の赤に添える事実の材料。合否には使わない)
    enum CutFrame: Equatable {
        case beyondScreenEdge
        case lowerThanALine(Double)
        case narrowerThanALine(Double)
    }

    /// これより低い枠には標準の最小の文字も収まらない高さ(pt/dp)。iOS の最小の書体 caption2 は 11pt(1行は約 13)・Material 3 の labelSmall は 11sp。
    /// 本文の1行(20)にすると、切れていない注釈の小さな文字にも「低すぎる」と言う
    static let minimumTextLineHeight = 11.0

    /// 画面の端を越える枠、または高さ(幅)が文字1行の高さに満たない枠。
    /// 幅は2文字以上のときだけ見る(1文字は切れていなくても1行の高さより細い)
    static func cutFrame(_ element: ElementInfo, screen: FTRect, pointScale: Double) -> CutFrame? {
        let f = element.frame, t = clipTolerance
        guard f.width > 0, f.height > 0 else { return nil }
        if f.x < screen.x - t || f.y < screen.y - t
            || f.x + f.width > screen.x + screen.width + t || f.y + f.height > screen.y + screen.height + t {
            return .beyondScreenEdge
        }
        let line = minimumTextLineHeight * pointScale
        if f.height < line { return .lowerThanALine(line) }
        if f.width < line, (element.label ?? element.value ?? "").count > 1 { return .narrowerThanALine(line) }
        return nil
    }

    public static func uncoverScrollJump(target: ElementInfo, coveredBy over: FTRect,
                                         container: FTRect,
                                         minimumJump: Double = 60, margin: Double = 8) -> Double? {
        guard container.height > 0 else { return nil }
        guard over.height < container.height / 2 else { return nil }
        // **どちら向きに送るかは「覆いが容器の中心線のどちら側にあるか」で決まる**。
        // 「覆いが対象の上か下か」では決まらない —— 中心を覆っている以上、覆いの矩形は
        // 必ず対象の中心を含むので、上下どちらの比較も成り立たない(最初の実装の誤り)。
        // **「容器の縁に接しているか」でも決まらない** —— タブバーの下端は
        // セーフエリアぶん内側にあり、内容を潜らせた容器の下端とは揃わない
        // (E2E-iOS の witness で実測: 帯 778..840 / 容器 200..873)。
        // 中心線を跨ぐ覆い(中央のダイアログ等)は「どちらへ送っても外れない」ので nil
        let containerCentre = container.y + container.height / 2
        let overBottom = over.y + over.height
        if over.y > containerCentre {
            // 下側の帯(タブバー・固定フッタ・ソフトキーボード)= 対象を上へ逃がす
            let needed = target.frame.y + target.frame.height - over.y + margin
            guard needed > 0 else { return nil }
            let jump = max(needed, minimumJump)
            return jump < container.height ? jump : nil
        }
        if overBottom < containerCentre {
            // 上側の帯(ナビゲーションバー)= 対象を下へ逃がす
            let needed = overBottom - target.frame.y + margin
            guard needed > 0 else { return nil }
            let jump = max(needed, minimumJump)
            return jump < container.height ? -jump : nil
        }
        return nil
    }

    public static func describe(_ element: ElementInfo) -> String {
        if let id = element.identifier, !id.isEmpty { return "#\(id)" }
        if let label = element.label.map(FlowMatchMode.normalizeInvisibleCharacters), !label.isEmpty {
            return "\(element.type) \"\(label)\""
        }
        // id もラベルも無い入力欄はプレースホルダで名指しする(木の表記 `ph="…"` と同じ形)。型名だけだと、同じ画面の
        // 別の入力欄(焦点が残っている欄など)と区別できず、注記が別の欄を指しているように読める
        if let placeholder = element.placeholder.map(FlowMatchMode.normalizeInvisibleCharacters), !placeholder.isEmpty {
            return "\(element.type) ph=\"\(placeholder)\""
        }
        return element.type
    }

    /// 要素が画面の縁で**見切れている**か。ビューポートより大きい要素(長文など)は
    /// どう送っても収まらないので false(送り続けて maxSwipes を使い切らせない)。
    /// はみ出しが `clipTolerance` 以下なら縁ぴったり = 見切れていない
    public static func isClippedByViewport(_ element: ElementInfo, screen: FTRect) -> Bool {
        let frame = element.frame
        // **等しいときは「大きい」ではない**: リストの行は容器と同じ幅を持つのが普通で、
        // `<` にすると幅一致の行が丸ごと判定から漏れる(実測: 下端で見切れた行が
        // 可視とみなされ、タップが容器の外のタブバーに当たって別画面へ遷移した)
        guard frame.height > 0, frame.width > 0,
              frame.height <= screen.height, frame.width <= screen.width else { return false }
        let t = clipTolerance
        return frame.y < screen.y - t
            || frame.y + frame.height > screen.y + screen.height + t
            || frame.x < screen.x - t
            || frame.x + frame.width > screen.x + screen.width + t
    }

    /// 見切れと数えないはみ出し[pt / Android は px]。座標の浮動小数の割れを吸う: Flutter は見切れた要素の枠を
    /// 見えている部分へ切り詰めて出し、その縁が容器の縁を 1e-5 だけ割る(E2EX-Flutter のグリッド: 容器の上端 170 に
    /// `#cell_46` が y=169.99998)。割れを見切れと読むと戻しの寄せが極小になって全力の送りへ落ち、対象を飛び越した。
    /// CMP の in-app でも下端 766.67 が割れた。0.5 = 割れ(1e-5)と XCUITest の座標の刻み(1/3pt)を吸い、
    /// 1pt のはみ出しは本物の見切れとして従来どおり扱う(`testClippedByViewportDetectsEachEdge`)
    public static let clipTolerance: Double = 0.5

    /// **またぎ解消に必要な最小スクロール量**(+マージン)。またぎ補正に recoveryJump
    /// (容器の 40% 位置へ寄せる)を使うと寄せ過ぎる —— 実害: SwiftUI の素の
    /// scrollView が木に出るようになった(版58)ことで補正がネイティブ画面でも発火し、
    /// 約330px の寄せが観測対象の echo ラベルまで仮想化の外へ流して、タップは成立したのに
    /// アサーションが要素を見失った(E2E-iOS の3シナリオが決定的に失敗)。
    /// 60 の床上げは dragGesture の実行下限(距離 50 超)を割らないため —— 割ると
    /// overflow の小さいまたぎ(Compose の実測は中心が縁から 2〜12px 外)で寄せ自体が不発になる
    public static func straddleJump(for element: ElementInfo, container: FTRect) -> Double? {
        let margin = edgeLiftMargin
        let bottomOverflow = (element.frame.y + element.frame.height)
            - (container.y + container.height) + margin
        let topOverflow = container.y - element.frame.y + margin
        if bottomOverflow > margin { return max(bottomOverflow, minimumEdgeLiftJump) }
        if topOverflow > margin { return -max(topOverflow, minimumEdgeLiftJump) }
        return nil
    }

    /// 縁から外す送りの余白(pt/px)。縁にぴったり付けると丸めで再び 1 未満はみ出すので少し内側へ
    static let edgeLiftMargin = 12.0
    /// 縁から外す送りの下限(pt/px)。dragGesture の実行下限(距離 50 超)を割らないため(straddleJump の doc)
    static let minimumEdgeLiftJump = 60.0

    /// **容器の下端で見切れた要素を、撃つ前に全体が見えるまで上へ送る量**(DSL の tap / type)。
    /// iOS は ref を撃つとブリッジが frame の中心へ解決するので、見切れた要素の中心は描かれていない所に落ち、
    /// 焦点が立たないまま打った(実測: E2EX-CMP の `#field_bottom` は枠 827..873 と申告されるが絵は上の縁しか
    /// 描かれず、XCUITest の type が 0 文字で 422)。**Android も送る**: 木は枠を容器の見えている所に切るが、容器の枠は
    /// 送られない内側の余白を含みうり、見えている部分の中心がその余白に落ちて何も押さなかった(実測: CMP の DropdownMenu の
    /// 容器 (180,209 770x330)・最初の行は 22px = 8dp 下から・切れた最下行 (180,495 770x44) の本当に見えているのは上の 22px。
    /// DR-231 の追補)。判定は `clippedAtContainerEdge`(警告と同じ)、欠けた高さは
    /// 同じ幅・同じ型・同じ深さの兄弟の行の高さから推す。送り過ぎは害が無い(次の判定で見切れが無ければ撃つ)。
    /// 余白は Android の px の木でも 12 のまま(換算しない): Pixel 4a の DR-231 の追補の形(欠け 88px・送りの外の余白 22px)は送り 100px の後、
    /// 木が行を容器の枠で切るので再判定で見切れが消え、中心が余白より上に入って選べた(3/3。行の下 10px は余白の下のまま = 「全体が見えた」
    /// ではない)。所要は tap 3.43 秒・余白を換算した 121px の版で 3.52 / 3.56 秒 = 差はドラッグが伸びた分の範囲で、2本目の送りは出ていない見込み
    /// (足跡の pass は見ていない)。余白が大きく行が低い組では中心が余白に残りうる(未観測)
    public static func bottomEdgeClipLift(_ element: ElementInfo, in elements: [ElementInfo]) -> Double? {
        bottomEdgeClip(element, in: elements)?.jump
    }

    /// `bottomEdgeClipLift` の送り量と、**見切れの原因の容器**(下端で見切れたと判定した祖先。注記が名指すのもこの容器)。
    /// 送る(ドラッグを置く)容器は呼び手がこれを使う: 最も近い送れる祖先(`ContainerGeometry.clippingContainer`)を使うと、入れ子の
    /// 縦の一覧の中の横の棚(見切れて画面の下端に貼り付いた枠)を選び、覆いの矩形が容器の全部になってドラッグを置く場所が無かった
    public static func bottomEdgeClip(_ element: ElementInfo, in elements: [ElementInfo]) -> (container: FTRect, jump: Double)? {
        guard let container = clippedAtContainerEdge(element, in: elements),
              isClippedAtBottomEdge(element, container: container) else { return nil }
        let rowHeight = elements.filter {
            $0.ref != element.ref && $0.depth == element.depth && $0.type == element.type
                && sameRowWidth($0.frame.width, element.frame.width)
        }.map(\.frame.height).max() ?? element.frame.height
        return (container.frame, max(rowHeight - element.frame.height + edgeLiftMargin, minimumEdgeLiftJump))
    }

    /// **欄の中心が、欄を切り取る容器の上端より上にあるとき、中へ戻す送り量(負 = 内容を下へ・指を下へ)**。
    /// 焦点を立てるタップ(type / clearInput)は欄の中心を叩く。直前の欄をキーボードの下から出す送りが次の欄を容器の上へ押し出すと、
    /// 見えているのは下の一部だけで、中心は容器の外(固定の帯・縁)に落ち、焦点が前の欄に残った(E2EX-RN 入力の種類: 欄が
    /// (16,234 370x56)・容器が (16,266 370x388) = 中心 262 は上端 266 の外)。
    /// 判定は幾何の事実(容器の枠と欄の枠)だけ: 中心が上端より上・欄の一部はまだ容器の中。塗り順は見ない。
    /// 容器の外へ出きった欄(一部も無い)は「通り過ぎた」で、ここでは送らない。量は `straddleJump` と同じ(下限つき)
    public static func topEdgeCentreLift(_ element: ElementInfo, container: FTRect) -> Double? {
        guard element.frame.centerY < container.y,
              element.frame.y + element.frame.height > container.y,
              let jump = straddleJump(for: element, container: container), jump < 0 else { return nil }
        return jump
    }

    /// `topEdgeCentreLift` の下端版(正 = 内容を上へ)。中心が容器の下端より下・欄の一部はまだ中。
    /// `bottomEdgeClip` は枠が容器の下端で切られた木だけを拾うので、枠が下端の外まで伸びる木(iOS の React Native)はこちらで見る。
    /// 容器より背の高い欄は送っても収まらないので送らない
    public static func bottomEdgeCentreLift(_ element: ElementInfo, container: FTRect) -> Double? {
        guard element.frame.height <= container.height,
              element.frame.centerY > container.y + container.height,
              element.frame.y < container.y + container.height,
              let jump = straddleJump(for: element, container: container), jump > 0 else { return nil }
        return jump
    }

    /// **容器の縁にまたがった(一部が容器の外へ出ている)タップ対象**と、その容器・寄せ量。
    /// DSL(`StepExecutor` の寄せ)と MCP(`ft_tap` の警告)が共有する唯一の判定。
    /// 容器と全く交差しないもの(`outsideDeclaredScroller` / ghost の側)は含めない
    public static func straddlingContainerEdge(_ element: ElementInfo, in elements: [ElementInfo],
                                               inferring: Bool = true)
        -> (container: FTRect, jump: Double)? {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements,
                                                                  inferring: inferring),
              ScrollGeometry.intersection(element.frame, container) != nil,
              isClippedByViewport(element, screen: container),
              focusMayShiftContent(element) || !centreInside(element.frame, container),
              let jump = straddleJump(for: element, container: container) else { return nil }
        return (container, jump)
    }

    /// 縁またぎを危険と言う相手の型。**またぎの害は焦点で中身が動くこと**(Compose は文字の欄が焦点を受けると bringIntoView で
    /// 中身を寄せ、キーボードで縮んだ窓へ大きく動かすと隣の行が指の下へ来る)なので、焦点を取らない部品(ボタン等)で中心が容器の中なら
    /// 中心のタップはその部品に届く(実測・Apple マップの地図モードのボタンが容器から 2pt はみ出すだけで警告と空振りの寄せが出た。
    /// タップは届いて checked になった)。中心が容器の外の形は型に関わらず従来どおり
    static let focusShiftTypes = SnapshotRenderer.textInputTypes

    static func focusMayShiftContent(_ element: ElementInfo) -> Bool {
        focusShiftTypes.contains(element.type)
    }

    static func centreInside(_ frame: FTRect, _ container: FTRect) -> Bool {
        container.x <= frame.centerX && frame.centerX <= container.x + container.width
            && container.y <= frame.centerY && frame.centerY <= container.y + container.height
    }

    /// **報告された frame の中心が容器の外に落ちるとき、実際に見えている部分の矩形**を返す。
    /// 中心が容器の中なら nil = ref でタップする(ブリッジが frame の中心へ解決)。
    /// DSL と MCP の ft_tap(ref)が共有する唯一の判定。
    ///
    /// フレームワークは縁をまたぐ行を「原点はクリップ前・サイズはクリップ後」の混成で返すため、
    /// **frame の中心が可視域の外に落ちる**。実測(S0110 を8並列で 80 サンプル):
    /// **失敗 40 件の全部**でタップ座標が容器の外だった(完全に外 14 / またぎ 26)。
    /// **整定でも追加スワイプでも直らない**(木は1ピクセルも動かない = frame は安定していて、ただ間違っている)。
    /// 送る方向は 2/10 → 5/10 の自傷を実測済み。残るのは**座標そのものを直す**ことだけで、
    /// 見えている部分は実在するのでそこを撃てば当たる
    public static func visibleTapRect(for element: ElementInfo, in elements: [ElementInfo],
                                      inferring: Bool = ContainerGeometry.containerInferenceEnabled,
                                      scale: Double = 1) -> FTRect? {
        // **床は木の単位へ換算してから比べる**(scale = AppDriver.pointScale。iOS=1・Android=密度)
        let floor = minimumVisibleTapExtent * scale
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring),
              let visible = ScrollGeometry.intersection(element.frame, container),
              // **細すぎる帯は撃たない**(容器の推測が外れていた場合、わずかな重なりを叩くと より悪い場所へ当たる)
              visible.height >= floor,
              visible.width >= floor else { return nil }
        let center = (x: element.frame.centerX, y: element.frame.centerY)
        let inside = center.x >= container.x && center.x <= container.x + container.width
            && center.y >= container.y && center.y <= container.y + container.height
        return inside ? nil : visible
    }

    /// 中心が容器の外で、一部だけ中に見えている(細すぎる帯も含む)= 動いている途中かもしれないので、押す・断る前に読み直す
    public static func isPartlyOutsideContainer(_ element: ElementInfo, in elements: [ElementInfo], inferring: Bool, scale: Double) -> Bool {
        visibleTapRect(for: element, in: elements, inferring: inferring, scale: scale) != nil
            || thinVisibleSliver(for: element, in: elements, inferring: inferring, scale: scale) != nil
    }

    /// **中心が容器の外に落ち、見えている部分が床(`minimumVisibleTapExtent` × scale)に届かない**要素の、
    /// 見えている厚み(短いほうの辺)と換算後の床。`visibleTapRect` が nil を返す理由のうち
    /// 「細すぎる」だけを取り出す —— nil のまま ref で撃つと frame の中心 = 容器の外の余白を叩き、
    /// 何も押さないまま ok になる(横向き CMP の容器の下端に 2px だけ入った行)。
    /// 容器と重ならない(交わりが無い)・中心が容器の中の要素は対象外(nil)。単位は木の単位(iOS=pt / Android=px)
    public static func thinVisibleSliver(for element: ElementInfo, in elements: [ElementInfo],
                                         inferring: Bool = ContainerGeometry.containerInferenceEnabled,
                                         scale: Double = 1) -> (visible: Double, floor: Double)? {
        let floor = minimumVisibleTapExtent * scale
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring),
              let visible = ScrollGeometry.intersection(element.frame, container),
              visible.height < floor || visible.width < floor else { return nil }
        let inside = element.frame.centerX >= container.x && element.frame.centerX <= container.x + container.width
            && element.frame.centerY >= container.y && element.frame.centerY <= container.y + container.height
        return inside ? nil : (min(visible.height, visible.width), floor)
    }

    /// 縁またぎの警告文(MCP が使う。DSL は寄せるので文言を持たない)。
    /// 見えている部分を撃っても、Compose は focus 時に内容を動かして隣の行が指の下へ来ることがある
    /// `operation` = 文言の操作名("tap" / "long press" / "double tap" / "drag" 等。既定値を置かない = 呼び手に決めさせる)
    public static func straddleAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                        inferring: Bool = true, operation: String) -> String? {
        guard straddlingContainerEdge(element, in: elements, inferring: inferring) != nil else {
            return sideEdgeCentreAdvisory(for: element, in: elements, inferring: inferring, operation: operation)
        }
        return "the target straddles the edge of its scroll container (partly clipped), so the"
            + " \(operation) may land on a neighbouring row — scroll it fully inside the container first"
    }

    /// **横の容器の左右の縁で切れ、frame の中心が容器の外に落ちる**要素の警告(`straddleAdvisory` の横版)。
    /// `straddleJump` は縦の寄せ量しか持たないので `straddlingContainerEdge` には載らず、ref(= frame の中心)を撃つ MCP は
    /// 容器の外の余白を無警告で撃っていた(実機 SE3 の横カルーセル: 中心 x=12・容器の左端 16)。DSL は
    /// `TapTargetGeometry.visibleTapRect` が見えている部分へ寄せるので当たる。**中心が容器の中なら言わない**
    /// (縁で切れていても中心は描かれていて当たる = 横カルーセルの端の項目ごとに警告すると毎回のノイズ)。
    /// 縦に切れた要素は `straddlingContainerEdge` の側が先に拾うので、ここは横の外側だけを見る
    static func sideEdgeCentreAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                       inferring: Bool, operation: String) -> String? {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements,
                                                                  inferring: inferring),
              container.width > 0, element.frame.width > 0,
              element.frame.width <= container.width,
              ScrollGeometry.intersection(element.frame, container) != nil else { return nil }
        let centreX = element.frame.centerX
        guard centreX < container.x || centreX > container.x + container.width else { return nil }
        return "its centre (\(Int(centreX)), \(Int(saturating: element.frame.centerY))) falls outside the side edge of its scroll"
            + " container (partly clipped), so the \(operation) lands on the empty margin beside it, not on the visible part —"
            + " scroll it fully inside the container first"
    }

    /// 「そもそも無効」。**撃つ座標に依らない**ので、どの経路でも同じことが言える
    public static func disabledAdvisory(for element: ElementInfo) -> String? {
        element.enabled ? nil : "the target is disabled, so this almost certainly did nothing"
    }

    /// `waitUntilEnabledOutcome` が期限まで待ち切れずに撃った回の説明。**撃った後に有効になったかは木から分からない**ので断言しない
    /// (待ちの終わりと撃つ間に読み込みが終わって効いた回がある)。`disabledAdvisory` の代わりに呼び手が選ぶ
    public static func disabledAfterWaitAdvisory(waitedMs: Int) -> String {
        "the target was still disabled when last read, after waiting \(waitedMs)ms for it to become enabled, so the action may have done nothing"
            + " — if it enables later (loading), raise waitSeconds:"
    }

    /// 「中心が画面の外」。ウィンドウ外のタッチは hitTest に乗らず**黙って落ちる**ので、
    /// frame の中心を撃つ経路では確実に空振りになる。これも**frame の中心を撃つときにしか
    /// 言えない**(`visibleTapRect` で見えている部分へ寄せたなら撃つ点は画面内)。
    ///
    /// 実測(Compose iOS のカレンダー): ヘッダ裏へスクロールで抜けた
    /// `#slot_07` (0,-46 402x56) — 中心 y=-18 — への ref タップが "done" を返し、
    /// 画面は 1px も変わらなかった。スクロール直後の木は縁の外の要素を frame ごと残すので、
    /// エージェントが古い位置感覚のまま撃つとこの形になる
    /// 画面の縁の丸め誤差を「画面外」と言わないための猶予(pt/px)。
    /// 実測(Apple マップの ios-home): 下端バーの `#SubtitleLabel` は中心が 874.3 と
    /// screen.height=874 を **0.3pt** だけ超える —— 見えているラベルに「ほぼ確実に空振り」は嘘
    public static let offscreenCentreTolerance = 2.0

    public static func offscreenAdvisory(for element: ElementInfo, screen: FTRect) -> String? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        let cx = element.frame.x + element.frame.width / 2
        let cy = element.frame.y + element.frame.height / 2
        let pad = offscreenCentreTolerance
        let inside = cx >= screen.x - pad && cx <= screen.x + screen.width + pad
            && cy >= screen.y - pad && cy <= screen.y + screen.height + pad
        guard !inside else { return nil }
        // 枠の一部が画面に見えているなら「何も起きない」と断言しない(横向きで下へはみ出した行は押せた・下端の細い帯は押せなかった・別の行を押した回もある =
        // 見える部分があっても当たるかは位置次第で、木からは分からない)
        let visibleW = min(element.frame.x + element.frame.width, screen.x + screen.width) - max(element.frame.x, screen.x)
        let visibleH = min(element.frame.y + element.frame.height, screen.y + screen.height) - max(element.frame.y, screen.y)
        if visibleW > 0, visibleH > 0 {
            return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is outside the visible screen, although part of it"
                + " (\(Int(visibleW))x\(Int(visibleH))) is drawn — a touch at the centre may miss it, so this may have done nothing or pressed another element"
        }
        return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is outside the visible screen,"
            + " so this almost certainly did nothing"
    }

    /// 「撃つ座標そのものが画面の矩形内か」の**無検証の生判定**(要素の中心ではなく、呼び手が
    /// 直接渡した (x, y))。**MCP(`offscreenCoordinateError`)とライブ操作(`ApiLiveCommand`)が
    /// 共有する唯一の定義元**(`LiveControlExitParityTests` の `sharedJudgements` に載っている名前 =
    /// `isPointOnScreen`。片方だけ判定すると同じ座標が一方でだけ拒否される)。
    /// `offscreenAdvisory` とは別物 —— あちらは要素の中心に丸め誤差の猶予(2pt)を持つ「たぶん
    /// 空振り」の助言、こちらは縁も含めた exact な範囲判定(縁は外: 幅 1080 なら x∈[0,1080))。
    ///
    /// screen が分からない(width/height <= 0)ときは true(「分からない」を「外れている」と
    /// 読まない)。非有限値は false
    public static func isPointOnScreen(x: Double, y: Double, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0 else { return true }
        guard x.isFinite, y.isFinite else { return false }
        return x >= screen.x && x < screen.x + screen.width
            && y >= screen.y && y < screen.y + screen.height
    }

    /// 画面の外の点の側へ探す `scroll:` の向き(上の外なら `.up`)。縦を先に見る
    static func scrollTowardPoint(x: Double, y: Double, screen: FTRect) -> String {
        if y < screen.y { return ".up" }
        if y >= screen.y + screen.height { return ".down" }
        return x < screen.x ? ".left" : ".right"
    }

    /// 点が画面の**上の外**(y < screen.y)か。`isPointOnScreen` と同じ screen(分からなければ false・非有限は false)。
    /// 上の外へ撃つとステータスバーのタップ(先頭へ戻る)になり、要素は押されない。下・横の外は探索が動かせるので含めない
    public static func isPointAboveScreen(x: Double, y: Double, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0, x.isFinite, y.isFinite else { return false }
        return y < screen.y
    }

    /// 要素の中心が画面の上の外にあるか。**画面より背の高い要素は除く**(中心の位置が「押せる場所」を言わない =
    /// `offscreenScrollGateAdvisory` の寸法免除と同じ考え方)
    public static func centreIsAboveScreen(_ element: ElementInfo, screen: FTRect) -> Bool {
        guard element.frame.height <= screen.height else { return false }
        return isPointAboveScreen(x: element.frame.centerX, y: element.frame.centerY, screen: screen)
    }

    /// DSL の `swipePointToPoint` の始点・終点が**画面の外**か。`isPointOnScreen` と違い**縁ちょうどは内**(閉区間 =
    /// in-app ブリッジの画面内判定と同じ。幅 402 の終点 x=402 を使うシナリオを赤にしない)。
    /// `screen` が nil(まだ読んでいない)のときは**読まずに言える分だけ**: 非有限と原点より前(負の座標)。
    /// 画面の大きさの外は読んだときだけ言える(払いの毎手に木の読みを足さない)。画面が分からない(幅高さ 0)ときは false
    public static func isDragPointOffScreen(x: Double, y: Double, screen: FTRect?) -> Bool {
        guard x.isFinite, y.isFinite else { return true }
        guard let screen, screen.width > 0, screen.height > 0 else { return x < 0 || y < 0 }
        return x < screen.x || x > screen.x + screen.width || y < screen.y || y > screen.y + screen.height
    }

    /// スクロール探索の「見つかった」ゲート専用の画面外判定。`TapTargetGeometry.isClippedByViewport`
    /// と同じサイズ免除を**軸ごとに**重ねる ——ある軸のサイズが `0 < size <= screen` に収まる
    /// ときだけ、その軸の中心はみ出しを判定に使う。収まらない(oversized/ゼロ)軸は判定から外す。
    /// **isClippedByViewport の全体免除とは意味が違う**: あちらは「寄せ(nudge)を諦める」判定で
    /// 要素全体の可否を1つに畳んでよいが、ここは「found を疑うか」の判定なので、収まる軸で
    /// 中心が画面外なら oversized な相方の軸に免除を借りて found と言ってはいけない
    /// (実例: 画面 402x874 で高さ1000のページャセルが x=800 = 横に完全に画面外。縦が
    /// oversized でも、収まる横軸の画面外は無視できない)。両軸とも oversized/ゼロなら
    /// 判定材料が無いので nil(先述の全体免除と同じ帰結)。MCP 側の scroll_to 再照合
    /// (`MCPServer+Snapshot.swift`)もこれへ揃える(単独の `offscreenAdvisory` ではなくこちら)
    public static func offscreenScrollGateAdvisory(for element: ElementInfo, screen: FTRect) -> String? {
        guard let c = offscreenScrollGateCentre(for: element, screen: screen) else { return nil }
        return "its centre (\(Int(saturating: c.x)), \(Int(saturating: c.y))) is outside the visible screen,"
            + " so this almost certainly did nothing"
    }

    /// `offscreenScrollGateAdvisory` の**判定だけ**(文言を持たない)。ゲートが効くとき要素の中心を返す。
    /// **共有するのは判定であって文言ではない**: 探索の「見つかった」ゲート・MCP の再照合・
    /// `visibility:` の幾何 Tier-0(`StepExecutor.occlusionFlip`)が同じ述語を使い、
    /// 「撃っても何も起きない」「見えていない」は呼び手が自分の言葉で書く
    public static func offscreenScrollGateCentre(for element: ElementInfo,
                                                 screen: FTRect) -> (x: Double, y: Double)? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        let frame = element.frame
        let widthFits = frame.width > 0 && frame.width <= screen.width
        let heightFits = frame.height > 0 && frame.height <= screen.height
        guard widthFits || heightFits else { return nil }
        let cx = frame.x + frame.width / 2
        let cy = frame.y + frame.height / 2
        let pad = offscreenCentreTolerance
        let xInside = cx >= screen.x - pad && cx <= screen.x + screen.width + pad
        let yInside = cy >= screen.y - pad && cy <= screen.y + screen.height + pad
        guard (widthFits && !xInside) || (heightFits && !yInside) else { return nil }
        return (cx, cy)
    }

    /// 「中心が中身のどこにも乗らない」。**frame の中心を撃つときにしか言えない** ——
    /// 呼び出し側が見えている部分の中心へ寄せる(`TapTargetGeometry.visibleTapRect`)場合、
    /// 撃つ点が変わるので「背後へ抜けた」は嘘になる
    public static func missedContentAdvisory(for element: ElementInfo, in elements: [ElementInfo],
                                             screen: FTRect) -> String? {
        guard let inner = missesItsOwnContent(element, in: elements, screen: screen) else {
            return nil
        }
        // **`describe` と同じ「名指し」であってセレクタの保証はしない**
        // (ラベルはエスケープを通していない)。「代わりにこれを狙え」という助言だが、
        // 対象は読み手が見て選ぶための短い名前で、DSL に書ける保証まで負わせていない
        let name = inner.identifier.map { "#\($0)" } ?? inner.label.map { "\"\($0)\"" } ?? inner.type
        // **届いたとは言い切らない**: 型が other でも押せる要素がある(RN の accessible={false} の Pressable は木に押せる印を出さず、
        // 撃てば onPress に届く = 35周目 im4 F1 4/4)。押した後の画面の変化はここでは見ていない
        return "the target does not report itself as interactive and its centre is not over any of its own content,"
            + " so the touch may have gone to whatever is behind it — if nothing happened, aim at \(name) instead"
    }

    /// キーボード chrome とみなす identifier。**申告 keyboardFrame と交差するものだけ**を
    /// 対象にする(無条件に identifier で拾うと、画面の別の場所にある同名要素で矩形が暴発する)
    public static let keyboardChromeIdentifiers: Set<String> = ["inputView", "SystemInputAssistantView"]

    /// 「中心が画面上端の安全領域(ステータスバー・ノッチ・Dynamic Island の帯)の中」の**中心点だけの判定**。
    /// 材料はブリッジが申告する `SnapshotResponse.safeAreaTop` だけ —— 帯の高さは木に載らず機種で違うので、
    /// 定数では決めない。**`.unknown`(XCUITest・API 30 未満の Android・キーウィンドウ無し)は何も言わない**
    /// (「不明」を「帯が無い」とも「帯の中」とも読まない)。申告が 0(横向き等)も帯が無いので言わない。
    /// 中心が画面の上端より上は `offscreenAdvisory` の担当なのでここでは言わない。**警告のみ**。
    /// 文言の中核だけ共有し、前後の名指しと逃げ道は呼び手が足す(`KeyboardOcclusion.advisory` と同じ分担)
    public static func topSafeAreaAdvisory(for element: ElementInfo, safeAreaTop: SafeAreaTop,
                                           screen: FTRect) -> String? {
        guard case .measured(let top) = safeAreaTop, top > 0, top.isFinite else { return nil }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard cy >= screen.y, cy < screen.y + top else { return nil }
        return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is inside the top safe-area band (the top \(Int(saturating: top)) of the screen:"
            + " status bar / notch / Dynamic Island), where the touch can go to the system instead of"
            + " this element. Scroll it clear of the band first if the tap has no effect"
    }

    /// 中心が上端の帯の中の要素を、**帯の下に見えている部分**の中心へ寄せる y(寄せなければ nil)。
    /// 下端のジェスチャ帯(`ScrollGeometry.tapYClearingBottomGestureBand`)と同じ形。帯の判定は `topSafeAreaAdvisory` と同じ材料
    /// (`.unknown`・0 は nil)。見えている部分が 1pt 以下なら寄せない(警告のまま)
    public static func topBandTapY(for frame: FTRect, safeAreaTop: SafeAreaTop, screen: FTRect) -> Double? {
        guard case .measured(let top) = safeAreaTop, top > 0, top.isFinite else { return nil }
        let bandBottom = screen.y + top
        guard frame.centerY >= screen.y, frame.centerY < bandBottom else { return nil }
        let bottom = min(frame.y + frame.height, screen.y + screen.height)
        guard bottom > bandBottom + 1 else { return nil }
        return (bandBottom + bottom) / 2
    }

    /// 「中心がソフトキーボードの下」の**中心点だけの判定**。木からは判定できない
    /// (キーボードはスナップショットの対象外)ので、ブリッジが申告する `keyboardFrame` でだけ
    /// 言える。**警告のみ**(新しい検知は拒否でなく警告から。start-new-detections-as-warnings)。
    ///
    /// 実測(iOS): キーボード下の候補行 ref タップが警告なしで顔文字キーに当たった。
    /// ツリー内の inputView は子孫が全部除外された空葉になり、既存の空葉コンテナ除外
    /// (`OcclusionGeometry.isBlankLeafContainer`。誤検知対策)で遮蔽候補から外れる —— だからツリー由来の
    /// 遮蔽判定では原理的に拾えない。
    ///
    /// **chrome 自身の除外はこの関数の責務ではない** —— それは `KeyboardOcclusion.advisory(for:)`
    /// が呼び出し前に行う。直接呼ぶ側(単体テスト等)は中心点だけで判定される
    public static func keyboardCoveredAdvisory(_ element: ElementInfo,
                                               keyboardFrame: FTRect?, operation: String = "tap") -> String? {
        guard let keyboardFrame else { return nil }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard cx >= keyboardFrame.x, cx <= keyboardFrame.x + keyboardFrame.width,
              cy >= keyboardFrame.y, cy <= keyboardFrame.y + keyboardFrame.height else { return nil }
        return "its centre (\(Int(saturating: cx)), \(Int(saturating: cy))) is under the soft keyboard — the \(operation) will land"
            + " on the keyboard, not this element. Close the keyboard first (hideKeyboard), or scroll"
            + " the element clear of it"
    }

    /// inapp-boost モードで type / clear を XCUITest へ回してよいか: 焦点の無い欄の中心が、主ドライバ(in-app)の申告した
    /// キーボードの下なら回さない(true)。XCUITest の枠は Enter で焦点が次の欄へ移る間に画面の外(y=891)で来るので、ランナーは
    /// 中心を撃ってキーを押し、焦点のある別の欄を書き換えた(OI-163 ①)。in-app は自分の確かな枠で見えている帯を叩くか、撃たずに断る
    /// (`FocusLanding.focusTapPoint`)。焦点のある欄はドライバが叩かないので見ない(`reachPastKeyboard` の同じ例外)
    public static func focusTapCentreUnderKeyboard(_ element: ElementInfo, keyboardWitness: FTRect?, screen: FTRect?) -> Bool {
        guard element.focused != true, let kb = keyboardWitness,
              screen.map({ KeyboardWait.onScreen(kb, screen: $0) }) ?? true else { return false }
        return keyboardCoveredAdvisory(element, keyboardFrame: kb) != nil
    }

    /// 対象の枠と、その中心を覆う最前面の枠が、2つの木で同じか(キーボードを閉じた後の読み直しの終わり =
    /// `StepExecutor.settleCoverAfterKeyboardClose`)
    public static func coverGeometryUnchanged(_ before: ElementInfo, in a: SnapshotResponse,
                                              _ after: ElementInfo, in b: SnapshotResponse) -> Bool {
        guard before.frame == after.frame else { return false }
        let coverA = overlayCoveringForUncover(before, in: a.elements, screen: a.screen)?.frame
        let coverB = overlayCoveringForUncover(after, in: b.elements, screen: b.screen)?.frame
        return coverA == coverB
    }

    /// 容器の縁で細い帯に切れた要素(ラベルは付いているが実際には掴めないほど狭い)。
    /// 実測(Apple マップ): 右端で幅9pxに切れたタブ「サンライズ瀬戸」(9x137)。
    /// アイコン(9x13 等)は縦横比条件(細い辺の対辺が `sliverLongDimension` 未満)で除外される
    public static let sliverThinDimension: Double = 10
    public static let sliverLongDimension: Double = 30

    /// **画面端に接した**細い帯の閾値。sliverThinDimension(10)より緩めるが、
    /// デザイン上ただ細いだけの要素(端に接していない)を巻き込まないよう画面端接触を必須にする
    /// (実測: Google マップのモードタブ「2 時間 26」が (1068,449 12x59)・画面幅1080で
    /// 幅12px、素の閾値10を取りこぼした)
    public static let edgeSliverThinDimension: Double = 14
    /// 画面端とみなす許容誤差(pt/px)。縁の丸め差を「接していない」と誤判定しないための猶予
    public static let edgeSliverTolerance: Double = 1

    /// 枠が細い帯(高さか幅が `sliverThinDimension` 以下・もう一辺が `sliverLongDimension` 以上)に潰れた要素。ラベルは問わない。
    /// キーボードで窓が縮み、下のボタンの枠が高さ 2 まで潰れて残る形(実機 CMP)の判定に使う = 中心を撃っても要素には当たらない
    public static func isCollapsedFrame(_ element: ElementInfo) -> Bool {
        let w = element.frame.width, h = element.frame.height
        return (h <= sliverThinDimension && w >= sliverLongDimension)
            || (w <= sliverThinDimension && h >= sliverLongDimension)
    }

    /// キーボードが出ている間に、下のバー(タブ列等)が縮んだ窓の底へ上がってきて対象の中心を覆っている形(実機 RN: キーボード表示中に
    /// 下のクリアボタンを撃つとタブへ当たる)。覆いの下端がキーボードの上端に接している(`keyboardTouchTolerance` 以内か食い込む)ときだけ。
    /// キーボードを閉じればバーは下へ戻る = 人は閉じてから押す。**覆いが別の理由で居るとき(モーダル等)は言わない**
    public static func coveredByBarRaisedAboveKeyboard(_ element: ElementInfo, in elements: [ElementInfo],
                                                       screen: FTRect, keyboard: FTRect?) -> ElementInfo? {
        guard let keyboard,
              let over = overlayCoveringForUncover(element, in: elements, screen: screen),
              over.frame.y + over.frame.height >= keyboard.y - keyboardTouchTolerance else { return nil }
        return over
    }
    /// 覆いの下端がキーボードの上端に「接している」とみなす隙間(pt / px)。丸め・影の差を許す
    static let keyboardTouchTolerance = 2.0

    public static func isClippedSliver(_ element: ElementInfo, screen: FTRect) -> Bool {
        let label = FlowMatchMode.normalizeInvisibleCharacters(element.label ?? "")
        guard label.count >= 2 else { return false }
        let w = element.frame.width
        let h = element.frame.height
        if (w <= sliverThinDimension && h >= sliverLongDimension)
            || (h <= sliverThinDimension && w >= sliverLongDimension) {
            return true
        }
        guard screen.width > 0 else { return false }
        let tol = edgeSliverTolerance
        let atLeftOrRight = element.frame.x <= screen.x + tol
            || element.frame.x + element.frame.width >= screen.x + screen.width - tol
        guard atLeftOrRight, w <= edgeSliverThinDimension, h >= sliverLongDimension else {
            return false
        }
        return true
    }
}
