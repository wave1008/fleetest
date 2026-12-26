// 塗り順 `z` の無い木(iOS の SwiftUI・CMP・Flutter)で「別の層に覆われているかもしれない」対象を拾う粗い門。
// 門は3つ: 別のスクロール容器(`otherLayerCoverCandidates`)→ 窓の外の行(`outsideWindowOverlapProbe`)→ 同じ画面全体の容器(`sharedFullScreenScrollerOverlapProbe`)の順。
// 呼び手(DSL の `coveredTouchPlan`・MCP の ref 経路)は、この門が要素を返したときだけ XCUITest の `isHittable` を聞き、
// false と答えたときだけ撃たずに断る。文言は呼び手ごと(判定だけ共有)。
extension TapTargetGeometry {
    /// 対象の中心に重なる押せる要素のうち、**対象とは別のスクロール容器の中身**であるもの(複数なら木の順で最初)。無ければ nil。
    /// 粗い門であって断定ではない: 手前かどうかは木から決められない(`PaintOrder` の無い木)ので、断るかどうかは
    /// プラットフォームの答え(`isHittable`)で決める。**使うのは false だけ、true は使わない** —— false は半分のシートの裏の行・
    /// 隠れたバーのボタン・縮んだヘッダの裏の行で正しかったが、SwiftUI で送って戻した FAB で誤った(本物のタッチは届く)ので、
    /// in-app で聞けるときは `touchClearsCovers` で確かめる。true は誤ることがある
    /// (SwiftUI の半分のシートの裏の行は全部 true・CMP の縮んだヘッダでナビゲーションバーの裏のボタンが true)。
    /// 「別のスクロール容器」の条件を外すと実アプリの木で発火が約3倍になる(同じ一覧の中の行どうしの重なりまで拾う)ので必須。
    public static func otherLayerCoverSuspect(_ element: ElementInfo, in elements: [ElementInfo],
                                              screen: FTRect) -> ElementInfo? {
        otherLayerCoverCandidates(element, in: elements, screen: screen).first
    }

    /// `otherLayerCoverSuspect` の候補の全部(木の順)。`touchClearsCovers` で「どれにも届かない」を確かめるのに使う
    public static func otherLayerCoverCandidates(_ element: ElementInfo, in elements: [ElementInfo],
                                                 screen: FTRect) -> [ElementInfo] {
        guard elements.allSatisfy({ $0.z == nil }) else { return [] }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard isPointOnScreen(x: cx, y: cy, screen: screen) else { return [] }
        let lineage = lineage(of: element, in: elements)
        let targetScroller = innermostScrollableAncestor(of: element, in: elements)
        var found: [ElementInfo] = []
        for other in elements {
            guard other.ref != element.ref, !lineage.contains(other.ref),
                  BridgeSnapshotThinning.operableTypes.contains(other.type),
                  pointInside(cx, cy, other.frame),
                  !contains(other.frame, element.frame),
                  !contains(element.frame, other.frame),
                  !ContainerGeometry.isOutsideContainer(other, in: elements, screen: screen)
            else { continue }
            let otherScroller = innermostScrollableAncestor(of: other, in: elements)
            if otherScroller?.ref != targetScroller?.ref { found.append(other) }
        }
        return found
    }

    /// 候補のうち、赤になったときの名指し(疑いの控え)に使ってよい最初のもの。**押す前の断りには使わない**(断りは候補の全部)。
    /// 外すのは、最内のスクロール容器が画面と同じ幅のまま横へはみ出し、木の順で対象より前にある候補 =
    /// xcuitest の木が画面を移った直後だけ残す、左へ退いた前の画面の行
    public static func reportableCoverSuspect(for element: ElementInfo, among covers: [ElementInfo],
                                              in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        guard let targetIndex = elements.firstIndex(where: { $0.ref == element.ref }) else { return covers.first }
        let t = screenOverrunTolerance
        return covers.first { cover in
            guard let container = innermostScrollableAncestor(of: cover, in: elements),
                  let index = elements.firstIndex(where: { $0.ref == container.ref }), index < targetIndex
            else { return true }
            let f = container.frame
            let shiftedAside = abs(f.width - screen.width) <= t
                && (f.x < screen.x - t || f.x + f.width > screen.x + screen.width + t)
            return !shiftedAside
        }
    }

    /// `otherLayerCoverCandidates` が「送り残し」として外した行(容器の窓の外へ出た別の層の押せる要素)のうち、対象の中心に重なるもの
    /// (木の順で最初)。無ければ nil。**手前だとは言わない**(窓の外の行は描かれていないかもしれない = 木から言えない)。
    /// 対象を丸ごと包む行も拾う(候補の門の「包むラッパーは覆いでない」は外す: 窓の外の行がボタンを包む形が隠れたバーの実測)。
    /// 使い道は `isHittable` を聞くきっかけだけ: 呼び手は候補が空のときにだけ使い、false の答えのときだけ撃たずに断る(名指さない)。
    /// 隠れたバーのボタンの中心に、容器の上端の外へ出た行が重なる形(隠れたバーは木に元の位置のまま残る)
    public static func outsideWindowOverlapProbe(_ element: ElementInfo, in elements: [ElementInfo],
                                                 screen: FTRect) -> ElementInfo? {
        guard elements.allSatisfy({ $0.z == nil }) else { return nil }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard isPointOnScreen(x: cx, y: cy, screen: screen) else { return nil }
        let lineage = lineage(of: element, in: elements)
        let targetScroller = innermostScrollableAncestor(of: element, in: elements)
        return elements.first { other in
            other.ref != element.ref && !lineage.contains(other.ref)
                && BridgeSnapshotThinning.operableTypes.contains(other.type)
                && pointInside(cx, cy, other.frame)
                && !contains(element.frame, other.frame)
                && ContainerGeometry.isOutsideContainer(other, in: elements, screen: screen)
                && innermostScrollableAncestor(of: other, in: elements)?.ref != targetScroller?.ref
        }
    }

    /// 対象の中心に重なる押せる要素のうち、**対象と同じ「画面全体を占めるスクロール容器」の中身**であるもの(木の順で最初)。無ければ nil。
    /// CMP の XCUITest の木は送れる容器を画面全体の1つだけ申告し、シートの一覧も背面の一覧も同じ容器の中身に読める
    /// (`otherLayerCoverCandidates` の「別のスクロール容器」では層を分けられない)。実測(E2EY-CMP の半分のシート・iPad): シートの上端で
    /// 切られて描かれていない背面の行が元の枠のまま木に残り、`isHittable` は false・中心を押すとシートの行が選ばれた。
    /// 同じ一覧の行どうしの重なりは拾わない: 画面より小さい容器(一覧そのもの)と、深さも直接の親も同じ組(木の同じ枝)を外す。
    /// Web ページの中身とリンクも外す(折り返した文字のリンクは枠どうしが普通に重なる = 実アプリのコーパスで 24 件、全部ページの中)。
    /// 一方が他方を丸ごと含む重なりも外す(行とその中の部品・包む入れ物と見分けられない = 小さなボタンを大きな行が覆う形は拾わない)。
    /// 使い道は `isHittable` を聞くきっかけだけで、断るのは false の答えのときだけ。手前の要素を押す手でも開く(裏へ潜った行がタブ・戻るに重なる)が、
    /// 実測(3 つの CMP の SUT・32 画面を送りながら)で手前の要素は全部 true、false は潜った行・隠れたバーのボタン・描かれていない行だけだった
    public static func sharedFullScreenScrollerOverlapProbe(_ element: ElementInfo, in elements: [ElementInfo],
                                                            screen: FTRect) -> ElementInfo? {
        // 祖先は木に出した祖先の数で引く(素の depth は、一覧の直後に並ぶ手前の層のボタンを一覧の中身に読む)
        func parents(_ e: ElementInfo) -> [ElementInfo] {
            LocatorResolver.keptAncestors(of: e, in: elements) ?? ancestors(of: e, in: elements)
        }
        guard elements.allSatisfy({ $0.z == nil }),
              let shared = parents(element).first(where: { $0.scrollable == true }), coversScreen(shared.frame, screen) else { return nil }
        let cx = element.frame.centerX
        let cy = element.frame.centerY
        guard isPointOnScreen(x: cx, y: cy, screen: screen) else { return nil }
        let lineage = lineage(of: element, in: elements)
        func onPage(_ e: ElementInfo) -> Bool {
            e.type == "link" || parents(e).contains { $0.type == "webView" }
        }
        guard !onPage(element) else { return nil }
        return elements.first { other in
            other.ref != element.ref && !lineage.contains(other.ref)
                && BridgeSnapshotThinning.operableTypes.contains(other.type)
                && pointInside(cx, cy, other.frame)
                && !contains(other.frame, element.frame)
                && !contains(element.frame, other.frame)
                && parents(other).first(where: { $0.scrollable == true })?.ref == shared.ref
                && (other.depth != element.depth || parents(other).first?.ref != parents(element).first?.ref)
                && !onPage(other)
        }
    }

    private static func coversScreen(_ f: FTRect, _ screen: FTRect) -> Bool {
        let t = screenOverrunTolerance
        return f.x <= screen.x + t && f.y <= screen.y + t
            && f.x + f.width >= screen.x + screen.width - t && f.y + f.height >= screen.y + screen.height - t
    }

    /// `isHittable` が false と答えた対象を、本物のタッチの当たり判定(in-app の `/touchlands`)で撃ってよいと言えるか。
    /// 言えるのは **全部の view を引けて、タッチが対象に届き、覆いの候補のどれにも届かない** ときだけ(nil・1つでも不明は false)。
    /// 自前描画(Flutter・CMP)は全要素が同じ view なので覆いにも「届く」= 常に false(断りのまま)。
    /// 実測: SwiftUI で送って戻した FAB の中心は対象だけに届き、隠れたバーの下の行は対象に届かない
    public static func touchClearsCovers(_ answer: TouchLandsResponse?, target: Int, covers: [Int]) -> Bool {
        guard let answer, answer.unresolved.isEmpty, !covers.isEmpty, answer.lands.contains(target) else { return false }
        return covers.allSatisfy { !answer.lands.contains($0) }
    }

    /// `isHittable` が true と答えた対象を断ってよいか(true は誤ることがある = SwiftUI の半分のシートの裏の行。実測: 届く先はシート)。
    /// 断るのは **全部の view を引けて、タッチが対象に届かず、覆いの候補のどれかに届く** と言い切れたときだけ(積極的な材料)。
    /// 自前描画(Flutter・CMP)は全要素が同じ view なので対象にも届く = 断らない。返すのは届いた覆いの候補
    public static func touchLandsOnCoverInstead(_ answer: TouchLandsResponse?, target: Int, covers: [ElementInfo]) -> ElementInfo? {
        guard let answer, answer.unresolved.isEmpty, !answer.lands.contains(target) else { return nil }
        return covers.first { answer.lands.contains($0.ref) }
    }

    /// `touchLandsOnUnrelatedElement` に聞く ref の上限。根拠: 聞く相手は「中心を含む別の要素」とその直下の子(シートとそのグラバー等)で、
    /// 画面全体を覆う層まで含むと数百件になり、その層の子のほとんどは UIView に辿れず(`unresolved`)答えが「分からない」に畳まれる。
    /// 超えたら聞かない(= 何も言わない。尽きたときの発話は無い)
    public static let unrelatedLandsAskLimit = 32

    /// 対象の中心を枠に含む、対象の祖先・子孫でない要素と、その直下の子(`touchLandsOnUnrelatedElement` で聞く相手)。
    /// グラバーのように、枠は中心を含まないが当たり判定だけ広い要素は、中心を含む別の要素(シート)の子として拾う。幾何の事実だけで手前かは言わない。
    /// 上限(`unrelatedLandsAskLimit`)を超えるなら空(聞かない)
    /// `point` = 聞く点(省略は対象の中心。覆われていない部分を押す点を聞くときに渡す)
    public static func unrelatedLandsCandidates(for target: ElementInfo, in elements: [ElementInfo],
                                                at point: (x: Double, y: Double)? = nil) -> [ElementInfo] {
        let family = Set(lineage(of: target, in: elements))
        let cx = point?.x ?? target.frame.centerX, cy = point?.y ?? target.frame.centerY
        var out: [ElementInfo] = []
        var seen = Set<Int>()
        func add(_ e: ElementInfo) {
            guard e.ref != target.ref, !family.contains(e.ref), seen.insert(e.ref).inserted else { return }
            out.append(e)
        }
        for e in elements where !family.contains(e.ref) && e.ref != target.ref && e.frame.width > 0 && e.frame.height > 0
            && pointInside(cx, cy, e.frame) {
            add(e)
            for child in LocatorResolver.descendants(of: e, in: elements) where child.depth == e.depth + 1 { add(child) }
            if out.count > unrelatedLandsAskLimit { return [] }
        }
        return out
    }

    /// **本物のタッチが対象に届かず、木の別の要素(対象の祖先・子孫でない)に届くと言い切れるとき、その要素**。
    /// 覆いの候補に無い要素(畳んだシートのグラバー = 当たり判定だけ枠より広い)でも断る材料になる。
    /// 材料は `lands`(聞いた木の要素の view に届くか)だけ: 対象の view を引けて(`unresolved` に無い)届かず、聞いた別の要素の view に届いた。
    /// OI-172 で取り消した「受け手が無関係な view なら断る」(木に無い透明な入力欄へ届く正しい OTP も赤)とは材料が違い、木の要素に届いた
    /// ときだけ言う(受け手の型名は使わない)。自前描画(Compose・Flutter)は全要素が同じ view = 対象にも届くので言わない。
    /// axHit(Compose の最小タッチ領域で枠の外の要素を返しうる)は使わない。
    /// **届いた先の枠が触れる点(対象の中心 `centre`)を含むときは断らない**: グラバー(51x3)のように枠が中心を含まないのに当たり判定だけ広いなら
    /// 別物に当たる材料だが、対象と同じ枠の透明なボタンの兄弟は中心を含み、従来どおり押して通っていた(幾何で狭めた断り。
    /// 誤って断った報告が出たら CLAUDE.md「新しい検知はまず警告から」に従い警告へ戻す = DR-249)
    public static func touchLandsOnUnrelatedElement(_ answer: TouchLandsResponse?, target: Int, centre: (x: Double, y: Double),
                                                    asked: [ElementInfo]) -> ElementInfo? {
        guard let answer, !answer.unresolved.contains(target), !answer.lands.contains(target) else { return nil }
        return asked.first { answer.lands.contains($0.ref) && !pointInside(centre.x, centre.y, $0.frame) }
    }

    /// 聞いた相手のどれにも届かなかったとき、AX の当たり判定(`axHit`)が答えた要素を、本物のタッチが届くか聞き直す相手にしてよいか。
    /// 聞き直すのは **対象の view を引けてタッチが対象に届かない**(`lands` が言えた)うえで、axHit が対象の祖先・子孫でなく、
    /// 枠が触れる点を含まない木の要素のときだけ。グラバー(枠 51x3・当たり判定だけ広い)は木の別の枝にあり、中心を含む要素の子でもないので
    /// `unrelatedLandsCandidates` に入らなかった(E2EY-iOS の畳んだシートで実測: lands=[]・axHit=グラバー)。axHit 単独では断らない
    /// (Compose の最小タッチ領域 = 全要素が同じ view なので `lands` が対象を含み、ここへ来ない)。断るのは聞き直した `lands` が届くと言えたときだけ
    public static func axHitToConfirm(_ answer: TouchLandsResponse?, target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard let answer, !answer.unresolved.contains(target.ref), !answer.lands.contains(target.ref),
              let other = axHitElsewhere(target: target, in: elements, axHit: answer.axHit),
              !pointInside(target.frame.centerX, target.frame.centerY, other.frame) else { return nil }
        return other
    }

    /// `axHitElsewhere` のうち、答えた要素の枠が撃つ点(対象の中心)を含むもの。Compose の最小タッチ領域で枠の外の要素を答えた形
    /// (枠が点を含まない = `axHitToConfirm` の側。同じ `pointInside` で分ける)と分ける。今は測る口(注記 `ax-hit-other-element-at-centre`)
    /// だけで、撃ち方は変えない(OI-170 ①)
    public static func axHitCoversCentre(target: ElementInfo, in elements: [ElementInfo], axHit: Int?) -> ElementInfo? {
        guard let other = axHitElsewhere(target: target, in: elements, axHit: axHit),
              pointInside(target.frame.centerX, target.frame.centerY, other.frame) else { return nil }
        return other
    }

    /// 非公開の AX 当たり判定(`TouchLandsResponse.axHit`)が答えた要素が、対象でも対象の祖先・子孫でもないとき、その要素。
    /// **警告の材料だけ**(Compose の最小タッチ領域で枠の少し外の要素を返しうる = 拒否・撃ち方の変更に使わない)。
    /// 実測(CMP): 縮んだヘッダの裏のボタンの中心でナビバーのタイトルを返し、見えている行・手前のタブでは対象自身を返した。答えが無ければ nil
    public static func axHitElsewhere(target: ElementInfo, in elements: [ElementInfo], axHit: Int?) -> ElementInfo? {
        guard let axHit, !lineage(of: target, in: elements).contains(axHit) else { return nil }
        return elements.first { $0.ref == axHit }
    }

    /// 対象の中心を、対象の祖先・子孫でない別の要素の枠が含むか(AX の当たり判定を聞くかの門。幾何の事実だけで、手前かは言わない)
    public static func centreOverlappedOutsideLineage(_ target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        let centre = (x: target.frame.centerX, y: target.frame.centerY)
        let family = lineage(of: target, in: elements)
        return elements.contains { e in
            !family.contains(e.ref) && e.frame.width > 0 && e.frame.height > 0
                && e.frame.x <= centre.x && centre.x <= e.frame.x + e.frame.width
                && e.frame.y <= centre.y && centre.y <= e.frame.y + e.frame.height
        }
    }

    /// 容器の枠のはみ出しとみなす量(pt)。根拠: 木の枠は pt の小数で来るので、縁ちょうどの容器の丸めを拾わない
    static let screenOverrunTolerance = 1.0

    /// 対象を持つ最も内側のスクロール容器の枠が画面の外へはみ出しているとき、その容器(無ければ nil・対象の中心が画面の外も nil)。
    /// 使い道は XCUITest に「押せるか・どこを押すか」(`hitTestWithPoint`)を聞くきっかけだけで、はみ出し自体では何も言わない。
    /// XCUITest の木は容器の枠を、それを切り取って描く範囲で絞らない(キーボードで縮んだメニューの台は y≈529 で終わるのに、
    /// 一覧は (15,82 250x874) と画面の下へはみ出して出る = 中心が台の外の項目を押すと台の外に当たり、何も選ばれない)。
    /// 実アプリのコーパス(iOS 23 画面)ではみ出すのは入れ子の内側の一覧の2画面だけ(聞く回が増えるだけで断る材料にはならない)
    public static func screenOverrunningContainer(of element: ElementInfo, in elements: [ElementInfo],
                                                  screen: FTRect) -> ElementInfo? {
        guard screen.width > 0, screen.height > 0,
              isPointOnScreen(x: element.frame.centerX, y: element.frame.centerY, screen: screen),
              let container = innermostScrollableAncestor(of: element, in: elements) else { return nil }
        let f = container.frame
        let t = screenOverrunTolerance
        let overruns = f.x < screen.x - t || f.y < screen.y - t
            || f.x + f.width > screen.x + screen.width + t || f.y + f.height > screen.y + screen.height + t
        return overruns ? container : nil
    }

    /// XCTest が押す点(`HitTestDetail` の点)へ寄せる必要があるときの点。点が対象の枠の中にあり、中心から
    /// `hitPointShiftTolerance` より離れているときだけ(普通の要素では XCTest の点は中心 = nil で従来どおり中心を押す)。
    /// **点が対象の中の別の押せる要素(子孫)の上なら nil**(中心を押す)—— そこを押すと対象でなくその子が効く。
    /// 実測(DR-252 の入れ直し): 文中のリンクを子に持つ行(E2EY-iOS の `#row_with_link`)は XCTest の点がリンクの上に来て、点を押すと `link=inner`・
    /// 中心を押すと `link=row`(= 点が中心から外れても中心が押せないとは限らない)/ キーボードで縮んだメニューの台の縁の項目は点が子の無い
    /// 見えている部分に来て、点を押すと選ばれ・中心を押すと台の外で何も起きない。子の上の点で中心を押す形は、点の段を置かない形と同じ挙動
    /// (どの形も今より悪くならない)。点を押すのは XCTest の `tap()` 自身と同じ押し方
    public static func hitPointAwayFromCentre(_ detail: HitTestDetail, target: ElementInfo,
                                              in elements: [ElementInfo]) -> (x: Double, y: Double)? {
        guard detail.answer == .hittable(true), let x = detail.pointX, let y = detail.pointY,
              pointInside(x, y, target.frame) else { return nil }
        let onOperableChild = LocatorResolver.descendants(of: target, in: elements).contains {
            BridgeSnapshotThinning.operableTypes.contains($0.type) && pointInside(x, y, $0.frame)
        }
        guard !onOperableChild else { return nil }
        let dx = x - target.frame.centerX, dy = y - target.frame.centerY
        return (dx * dx + dy * dy).squareRoot() > hitPointShiftTolerance ? (x, y) : nil
    }

    /// XCTest の押す点が避けるべき覆い(DSL の `hitPointPartPlan` と MCP の `coverHitPointTouch` が共有する1箇所)。空なら点を聞かない
    /// (DSL は加えて自前描画では聞かない)。別の層の押せる要素(`otherLayerCoverCandidates`)・中心の最前面の覆い(`OcclusionGeometry.overlayCovering`)のうち
    /// **押せる型のもの**・申告された一覧の貼り付く見出しの帯(この順)。押せない最前面の覆いは足さない(大きな入れ物を名指すことがあり、
    /// その枠が点を含むと測定済みの形まで止まる)。実測の A13(E2EY-iOS・RN の xcuitest)は覆いが行と同じ層の押せる兄弟 = overlayCovering だけで来る。
    /// 押せる要素の上の点は `hitPointClearOfCovers` が層を問わず捨てる
    public static func hitPointAvoidedCovers(for element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                             inferContainer: Bool, paintOrderIsReal: Bool) -> [ElementInfo] {
        var avoid = otherLayerCoverCandidates(element, in: elements, screen: screen)
        func add(_ e: ElementInfo?) { if let e, !avoid.contains(where: { $0.ref == e.ref }) { avoid.append(e) } }
        if let over = OcclusionGeometry.overlayCovering(element, in: elements, screen: screen, paintOrderIsReal: paintOrderIsReal),
           BridgeSnapshotThinning.operableTypes.contains(over.type) {
            add(over)
        }
        add(pinnedBandInDeclaredScroller(for: element, in: elements, inferContainer: inferContainer))
        return avoid
    }

    /// 覆い(`hitPointAvoidedCovers`)に中心を覆われた対象で、XCTest が覆いを避けて選んだ押す点。
    /// `hitPointAwayFromCentre` が返す点が**どの覆いの枠にも、系列の外の押せる要素(層を問わない)の枠にも入らない**ときだけ(入るなら nil = 従来どおり)。
    /// 実測(手元の Simulator・xcuitest): UIKit の view で描く画面(SwiftUI・RN)は覆いの外の点を返し、押すと対象が効いた(E2EY A13・E2EX-RN の
    /// 貼り付く見出し)。自前描画(CMP・Flutter)は覆いが AX の当たり判定に載らず点は中心のまま = nil(OI-216)
    public static func hitPointClearOfCovers(_ detail: HitTestDetail, target: ElementInfo, covers: [FTRect],
                                             in elements: [ElementInfo]) -> (x: Double, y: Double)? {
        guard let point = hitPointAwayFromCentre(detail, target: target, in: elements),
              !covers.contains(where: { $0.containsClosed(x: point.x, y: point.y) }) else { return nil }
        // 層は問わない: 塗り順の無い木では別の層の要素が手前か奥か言えない。奥の要素で点を捨てても従来どおり(中心)に戻るだけで、
        // 手前の要素の上の点を使うと別の物を押した緑になる
        let related = lineage(of: target, in: elements)
        let onOtherOperable = elements.contains {
            $0.ref != target.ref && !related.contains($0.ref) && $0.scrollable != true
                && BridgeSnapshotThinning.operableTypes.contains($0.type) && $0.frame.containsClosed(x: point.x, y: point.y)
        }
        return onOtherOperable ? nil : point
    }

    /// 中心と XCTest の点の差を「同じ点」とみなす量(pt)。根拠: 実測で全体が見える項目の点は中心と 0.0 で一致、縁の項目は 16pt 以上離れた
    static let hitPointShiftTolerance = 1.0

    private static func innermostScrollableAncestor(of element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        ancestors(of: element, in: elements).first { $0.scrollable == true }
    }

    private static func pointInside(_ x: Double, _ y: Double, _ frame: FTRect) -> Bool {
        x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
    }
}
