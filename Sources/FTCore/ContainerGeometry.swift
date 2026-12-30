// ContainerGeometry.swift
// 容器推定・chrome 判定・クランプ座標の検知(純粋な幾何判定)。StepExecutor+Settle.swift のジェスチャ整定とは別領域

import Foundation

public enum ContainerGeometry {

    /// 木に**払う軸で動かせる scrollable がちょうど1つ**(枠の同じものは1つと数える)のときのその要素。複数・0 は nil。
    /// 枠なしの払いが「nothing moved at all」で終わる経路の払い直し先。軸の違う向きだけを申告する容器は数えない。
    /// 複数なら当てずっぽうに選ばない(別の一覧を動かす)ので nil = 呼び手は払い直さず `scrollFrame` を勧める
    public static func uniqueScrollContainer(in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        let found = scrollContainers(in: snapshot, vertical: vertical)
        return found.count == 1 ? found[0] : nil
    }

    /// 払う軸で動かせる scrollable(枠の同じものは1つ)。`uniqueScrollContainer` の数え方そのまま = 「唯一」と「複数」が食い違わない
    /// (探索の失敗文が「同じ軸に他の容器がある」と言う条件も同じ数え方を使う)
    /// `mergesSameFrame: false` = 枠が同じ別の一覧(背面の一覧と、広がったシートの中の一覧)も1つずつ数える
    public static func scrollContainers(in snapshot: SnapshotResponse, vertical: Bool, mergesSameFrame: Bool = true) -> [ElementInfo] {
        let axis: Set<String> = vertical ? ["up", "down"] : ["left", "right"]
        let other: Set<String> = vertical ? ["left", "right"] : ["up", "down"]
        var found: [ElementInfo] = []
        // キーボードの部品(自動入力バー・予測変換バー)はアプリの容器に数えない(`ScrollFrameCandidates` と同じ除外)
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
        for element in snapshot.elements where element.scrollable == true && !keyboard.isKeyboardChrome(element)
            && element.frame.width > 0 && element.frame.height > 0 {
            if let actions = element.scrollActions {
                let set = Set(actions)
                if set.isDisjoint(with: axis), !set.isDisjoint(with: other) { continue }
            }
            // 向きを申告しない容器(Flutter の汎用 forward だけ・iOS)は中の子の並びで軸を決める。並びから決まらない容器は
            // 数える(推測で外さない)。横に並ぶ容器を縦の探索で数えると、縦の一覧と合わせて2つになり払い直しも案内も出なかった
            if !ScrollActionsAxis.declares(element.scrollActions, vertical: true),
               !ScrollActionsAxis.declares(element.scrollActions, vertical: false) {
                if let flow = directChildrenFlow(of: element, in: snapshot.elements) {
                    if vertical ? flow == .alongX : flow == .alongY { continue }
                } else if vertical, isSidewaysShelf(element, in: snapshot.elements) {
                    continue
                }
            }
            // 横の払い直しは、横へ動くと言える容器(申告か子の横の並び)だけを数える(DR-190)。並びの決まらない全画面の容器を
            // 「横の唯一の容器」にして、縦の本体の中央をもう一度払っていた(SUT Store の iOS の並べ替えチップ・XCUITest の木)
            if !vertical, !ScrollActionsAxis.declares(element.scrollActions, vertical: false),
               directChildrenFlow(of: element, in: snapshot.elements) != .alongX { continue }
            if mergesSameFrame, found.contains(where: { sameFrame($0.frame, element.frame) }) { continue }
            found.append(element)
        }
        return found
    }

    /// `scrollContainers` に、子の並びで軸が言えなくても**内容の広さの申告がこの軸に越える**容器と、広さの申告も無い木(XCUITest)で
    /// 形が横の棚(`isSidewaysShelf`)の容器を足したもの(枠から少しはみ出す子・丸ごと収まる子が3つ未満の横の棚)。スコープで名指しされた容器の判定と、送っていない容器の数え方だけが使う ——
    /// 払う先を自分で選ぶ経路(`uniqueScrollContainer`)は `scrollContainers` のまま
    static func scrollContainersIncludingExtent(in snapshot: SnapshotResponse, vertical: Bool) -> [ElementInfo] {
        var found = scrollContainers(in: snapshot, vertical: vertical)
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
        for element in snapshot.elements where element.scrollable == true && !keyboard.isKeyboardChrome(element)
            && element.frame.width > 0 && element.frame.height > 0
            && (ScrollFrameResolution.extentOverflows(element, vertical: vertical)
                ?? (!vertical && !ScrollActionsAxis.declares(element.scrollActions, vertical: true)
                    && isSidewaysShelf(element, in: snapshot.elements)))
            && !runsOtherAxis(element, in: snapshot.elements, vertical: vertical)
            && !found.contains(where: { sameFrame($0.frame, element.frame) }) {
            found.append(element)
        }
        return found
    }

    /// 段を成す子の y の差の上限(`childrenFlow` の「同じ段」と同じ 2)
    static let shelfRowTolerance: Double = 2
    /// 子が容器の上下へはみ出してよい上限。根拠: 実測は SwiftUI の横の棚のタグが高さ 56 の容器に 62(上下 3)。
    /// 尽きたとき(これより大きくはみ出す)は棚と読まず、縦に払える容器に数える(従来どおり)
    static let shelfCrossOverflowLimit: Double = 4

    /// 子の並びで軸が言えない容器が、形から**横にだけ動く棚**か: 最も近いスクロール祖先がこの容器である子孫が全部上下の縁にほぼ収まり、
    /// うち3つ以上が同じ段で、左右の縁を越える子がある。WebView は除く(ページの中身は切り取られた矩形で来るので帯に収まって見える)
    static func isSidewaysShelf(_ container: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard container.type.lowercased() != "webview",
              let start = elements.firstIndex(where: { $0.ref == container.ref }) else { return false }
        var children: [FTRect] = []
        var innerDepth: Int?
        for element in elements[(start + 1)...] {
            guard element.depth > container.depth else { break }
            if let depth = innerDepth, element.depth > depth { continue }
            innerDepth = nil
            guard element.frame.width > 0, element.frame.height > 0 else { continue }
            if element.scrollable == true { innerDepth = element.depth }
            children.append(element.frame)
        }
        let f = container.frame
        guard children.allSatisfy({ $0.y >= f.y - shelfCrossOverflowLimit
                  && $0.y + $0.height <= f.y + f.height + shelfCrossOverflowLimit }),
              children.contains(where: { $0.x < f.x - 1 || $0.x + $0.width > f.x + f.width + 1 }) else { return false }
        return children.contains { row in
            children.filter { $0.y >= row.y && $0.y - row.y <= shelfRowTolerance }.count >= 3
        }
    }

    enum ChildrenFlow { case alongX, alongY }

    /// 容器の直下の子。**木の部分木(preorder で深さが戻るまで)があれば、その中で最も浅い深さの要素**(固定の +1 にしない =
    /// Android のブリッジは間引いた入れ物を挟んで子を depth+2 以下に出す。部分木に入らない兄弟 = 一覧の上に浮かぶ FAB は数えない)。
    /// **部分木が空の平らな木**(Flutter の横向き = 子が容器と同じ深さに並ぶ)だけ、容器の枠に収まる要素のうち一番外側のもの
    /// (別の候補の枠に収まる要素 = ボタンの中のラベルを外す・容器と同じ枠の入れ物は数えない)
    static func directChildren(of container: ElementInfo, in elements: [ElementInfo]) -> [ElementInfo] {
        if let start = elements.firstIndex(where: { $0.ref == container.ref }) {
            var subtree: [ElementInfo] = []
            for e in elements[(start + 1)...] {
                if e.depth <= container.depth { break }
                subtree.append(e)
            }
            // 間引かれた木では、容器の後ろに並ぶ隣の枝(Flutter の縮むヘッダのタブ)が深さだけで子に見える。
            // 容器の枠と重なる要素の深さを子の段とする(重なるものが無ければ従来どおり最も浅い段)
            let c = container.frame
            let overlapping = subtree.filter {
                $0.frame.x < c.x + c.width && c.x < $0.frame.x + $0.frame.width
                    && $0.frame.y < c.y + c.height && c.y < $0.frame.y + $0.frame.height
            }
            if let shallowest = (overlapping.isEmpty ? subtree : overlapping).map(\.depth).min() { return subtree.filter { $0.depth == shallowest } }
        }
        let f = container.frame
        func inside(_ a: FTRect, _ b: FTRect) -> Bool {
            a.x >= b.x - 1 && a.y >= b.y - 1 && a.x + a.width <= b.x + b.width + 1 && a.y + a.height <= b.y + b.height + 1
        }
        func sameFrame(_ a: FTRect, _ b: FTRect) -> Bool { inside(a, b) && inside(b, a) }
        let contained = elements.filter {
            $0.ref != container.ref && $0.frame.width > 0 && $0.frame.height > 0
                && inside($0.frame, f) && !sameFrame($0.frame, f)
        }
        return contained.filter { e in
            !contained.contains { o in o.ref != e.ref && inside(e.frame, o.frame) && !sameFrame(e.frame, o.frame) }
        }
    }

    /// 軸を決める並びは**直下の子だけ**で見る(`childrenFlow` に木全体を渡すと、子の中の文字が段をずらして並びを言えず、
    /// 横のカルーセルが「縦に動かせる唯一の容器」に数えられた。容器の軸の判定は全部ここを通す = `scrollFrameRunsOtherAxis` と同じ取り方)
    static func directChildrenFlow(of container: ElementInfo, in elements: [ElementInfo]) -> ChildrenFlow? {
        childrenFlow(of: container, in: directChildren(of: container, in: elements))
    }

    /// 容器の中の子が横に並ぶ(`alongX` = 横へ動く容器)か縦に積まれる(`alongY`)か。起点の座標が 2 点以内に揃うのを「同じ段・同じ列」と数える。
    /// 子が 3 つ未満・どちらにも揃わないときは nil(並びと言えない = 呼び手は推測で埋めない)。縦横比は使わない(横向きの低い縦の一覧が横に見える)
    static func childrenFlow(of container: ElementInfo, in elements: [ElementInfo]) -> ChildrenFlow? {
        let f = container.frame
        let children = elements.filter {
            $0.ref != container.ref && $0.frame.width > 0 && $0.frame.height > 0
                && $0.frame.x >= f.x - 1 && $0.frame.y >= f.y - 1
                && $0.frame.x + $0.frame.width <= f.x + f.width + 1 && $0.frame.y + $0.frame.height <= f.y + f.height + 1
        }
        guard children.count >= 3 else { return nil }
        func spread(_ values: [Double]) -> Double { (values.max() ?? 0) - (values.min() ?? 0) }
        let xs = spread(children.map(\.frame.x)), ys = spread(children.map(\.frame.y))
        if ys <= 2, xs > 2 { return .alongX }
        if xs <= 2, ys > 2 { return .alongY }
        return nil
    }

    /// 容器がこの軸に動く証拠が木にあるか(向きつきの申告・`scrollAxis`・直下の子の並び)。無い容器(汎用の forward だけで頁が1つの
    /// ページャ等)は false = 分からないものを「この軸」と言わない
    static func showsAxis(_ container: ElementInfo, in elements: [ElementInfo], vertical: Bool) -> Bool {
        if let axis = container.scrollAxis { return axis == (vertical ? "vertical" : "horizontal") }
        if ScrollActionsAxis.declares(container.scrollActions, vertical: vertical) { return true }
        if ScrollActionsAxis.declares(container.scrollActions, vertical: !vertical) { return false }
        if let flow = directChildrenFlow(of: container, in: elements) { return flow == (vertical ? .alongY : .alongX) }
        return vertical && stacksDirectChildren(of: container, in: elements)
    }

    /// 直下の子が2つ以上、左端を揃えて縦に並ぶか(`childrenFlow` の3つに届かない低い一覧。横向きで2行だけ見える)。
    /// ブリッジ側(BridgeRouter.hasUnknownAxisForwardSender)はこの条件を持たない(「端」と言わないだけ。ホストが指の払いで確かめる)
    static func stacksDirectChildren(of container: ElementInfo, in elements: [ElementInfo]) -> Bool {
        let frames = directChildren(of: container, in: elements).map(\.frame).filter { $0.width > 0 && $0.height > 0 }
        guard let first = frames.first else { return false }
        return frames.allSatisfy { abs($0.x - first.x) <= 2 } && frames.contains { abs($0.y - first.y) > 2 }
    }

    /// 直下の子が、払う軸の2つ以上の位置に並ぶか(グリッドも含む。別の軸にも並ぶかは問わない)
    static func spreadsDirectChildren(of container: ElementInfo, in elements: [ElementInfo], vertical: Bool) -> Bool {
        let starts = directChildren(of: container, in: elements).map(\.frame).filter { $0.width > 0 && $0.height > 0 }
            .map { vertical ? $0.y : $0.x }
        return starts.contains { abs($0 - (starts.first ?? $0)) > 2 }
    }

    /// 直下の子が1つだけで、容器の高さを満たさないか(行が1つだけ見える低い一覧)。満たす子1つは頁が1つのページャと区別できないので false
    static func showsOneShortRow(_ container: ElementInfo, in elements: [ElementInfo]) -> Bool {
        let frames = directChildren(of: container, in: elements).map(\.frame).filter { $0.width > 0 && $0.height > 0 }
        guard frames.count == 1, let row = frames.first else { return false }
        return row.height < container.frame.height - 2
    }

    /// 容器が**ブリッジの申告した軸**(Android の `scrollAxis` = 向きつきの scroll 操作・CollectionInfo・ScrollView の型)で、送る軸と違う軸にだけ動き、
    /// 部分木に送る軸へ動きうる容器(申告の違う・申告の無い scrollable)が無いか。**申告の無い容器は false** —— 直下の子の並び
    /// (`runsOtherAxis`)は縦の容器を横と読む反例が実アプリのコーパスにあり、払わない判定には使わない
    public static func declaresOnlyOtherAxis(_ container: ElementInfo, in elements: [ElementInfo], vertical: Bool) -> Bool {
        guard let axis = container.scrollAxis, axis == (vertical ? "horizontal" : "vertical"),
              let start = elements.firstIndex(where: { $0.ref == container.ref }) else { return false }
        for element in elements[(start + 1)...] {
            guard element.depth > container.depth else { break }
            if element.scrollable == true, element.scrollAxis != axis { return false }
        }
        return true
    }

    /// 容器が払う軸(`vertical`)と**違う軸にしか動かない**か。申告した向きがあればそれが全て、無ければ直下の子の並び。言い切れなければ false
    static func runsOtherAxis(_ container: ElementInfo, in elements: [ElementInfo], vertical: Bool) -> Bool {
        if let actions = container.scrollActions,
           ScrollActionsAxis.declares(actions, vertical: true) || ScrollActionsAxis.declares(actions, vertical: false) {
            return ScrollActionsAxis.declaresOnlyOtherAxis(actions, vertical: vertical)
        }
        // 向きの申告が無い木(in-app)は容器自身の内容の広さで見る。**片方の軸だけが見えている広さを越えるとき**だけ言う
        // (実測 E2E-iOS の SwiftUI・inapp-boost: `#carousel_tags` content 2552x56 / visible 370x56。子のタグは容器の枠より縦に
        // はみ出していて直下の子と数えられず、並びでは言えなかった)
        if let along = ScrollFrameResolution.extentOverflows(container, vertical: vertical),
           let across = ScrollFrameResolution.extentOverflows(container, vertical: !vertical), along != across {
            return across
        }
        // **直下の子だけで並びを見る**: 子の中の文字(ボタンの中のラベル)まで数えると段がずれて並びを言えず、横のタブ列に
        // 縦の向きを案内した(CMP の iOS の `#stab_row`)
        guard let flow = directChildrenFlow(of: container, in: elements) else { return false }
        return vertical ? flow == .alongX : flow == .alongY
    }

    /// **容器をツリーから推測して行う補正**の殺しスイッチ。`FT_CONTAINER_INFERENCE=off` で
    /// まとめて止め、推測を持たなかった頃の挙動(見切れ判定は画面基準・掴み直し無し・
    /// 座標補正無し・候補の除外無し)へ戻す。
    ///
    /// **なぜ要るか**: 容器は「pre-order で直前にある depth の小さい要素」+「同 depth の兄弟が
    /// 2つ以上その中に居る」という**推測**で決めている(`clippingContainer`)。E2E は自前の SUT しか
    /// 見ていないので、想定外のツリーでは推測が外れ得る。外れたときに起きるのは
    /// **より悪い事態**(別の場所を叩く・明後日の方向へ送る・正当な要素が候補から消える)なので、
    /// 利用者が1つの環境変数で全部止められるようにしておく。
    /// 実効値は `StepExecutor.execute` の入口で `step.containerInference` へ1回だけ畳み
    /// (このスイッチ > ステップ指定 > 実行プロファイル)、DSL の下流はそれだけを見る。
    /// ここを `inferring:` の既定値として直に読むのは、ステップを持たない呼び手(MCP・テスト)のため
    public static let containerInferenceEnabled =
        ProcessInfo.processInfo.environment["FT_CONTAINER_INFERENCE"] != "off"

    /// 要素を **clip している容器**の矩形(見切れ判定の viewport)。**スクロールの座標化には
    /// 使わない** = 暗黙の座標化とは別物(あちらは2度撤回済みで3度目は無い)。
    ///
    /// Compose iOS は容器の外・縁に子を報告する。`scrollable` の申告は Compose では出ないので、
    /// **報告された木そのものから容器を採る**: スナップショットは pre-order + depth なので、
    /// 直前にある depth の小さい要素が容器の候補。ただし**ブリッジは要素を間引く**
    /// (identifier の無い other 等)ので候補が叔父のことがある。そこで
    /// 「同じ depth の兄弟が2つ以上その中に居る」ことを確かめてから採用する ——
    /// 叔父を掴んだときは兄弟が誰も中に居ないので nil に落ちる。
    ///
    /// **交差の有無で絞らない** —— 「容器と交差しないときだけ容器を返す」条件を入れると、
    /// **縁をまたぐ要素で nil に落ちて viewport が画面全体になる**。
    /// Compose は縁をまたぐ行を「原点はクリップ前・サイズはクリップ後」の混成で返すので、
    /// `#list_rows` が y 230..692 のとき `#row_30` が `(16,206 370x43)` = **中心 227.5 が容器の外**
    /// になる。画面基準では「見えている」と判定されて探索が止まり、隙間をタップして飲まれていた
    /// (S0110 の失敗 21 件中 **12 件**がこの形)。
    ///
    /// **scrollable を申告している祖先があればそれを優先する**(受け手の最小再現):
    /// 横カルーセル(`other scroll`)> カード(`clickable`)> ラベル+バッジ、の木では上の規則が
    /// **カード自身**を容器に選ぶ(同じ深さの子を2つ持つ直近の祖先だから)。右にはみ出したカードを
    /// 画面と交差させると幅 42pt しか残らず、幅 98pt のラベルが「viewport より大きい」扱いになって
    /// 見切れ判定が免除され、回復ドラッグに入らないまま既定の全画面スワイプ(縦容器基準)が
    /// 横カルーセルに届かず `nothing moved` で落ちた。クリップするのはカードではなくスクロール容器
    /// なので、**申告があるときはそれが正**。申告の無い木(Compose iOS は xcuitest で申告できない)は
    /// 上の規則のみ = 挙動は変わらない
    static func clippingContainer(of element: ElementInfo, in elements: [ElementInfo],
                                  inferring enabled: Bool = ContainerGeometry.containerInferenceEnabled) -> FTRect? {
        guard enabled,
              let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return nil }
        // Web の部品を切るのは、DOM が送れる枠と申告した物と WebView の縁だけ。同じ深さの兄弟を包む箱(カード等)は切る枠ではないので推定しない
        // (カードは WebView の縁の先まで続く枠のまま届き、中の半分切れた文字を「収まっている」と読んで送らなかった = E2EZ-CMP)
        if element.web == true { return webWindow(of: element, at: index, in: elements) }
        let tight = siblingRuleContainer(of: element, at: index, in: elements)
        // **申告の祖先へ倒すのは「深さ由来の候補が小さすぎる」ときだけ**。
        //
        // 申告を無条件で優先すると、縦リストのように**行の容器が scrollable を
        // 申告せず外側の全画面 scrollView だけが申告する**木で容器が画面全体へ広がり、
        // 慣性で動いている最中の見切れ・整定判定が効かなくなる(iOS xcuitest 限定の退行。
        // MN-4.5.1)。**それ以外は元の経路とまったく同じ**にする ——
        // 候補が無ければ nil を返すところまで含めて(nil と「画面全体」は下流で別物として効く)。
        //
        // 倒す条件は**元の不具合そのものの形**: 横カルーセルではカード(164 幅)を容器に選び、
        // カルーセル(402 幅)で切ると **42 幅**になって要素「スタンプラリー」(98 幅)を収められず、
        // 「viewport より大きい」扱いで見切れ判定が免除された。**小さすぎる候補だけを退ける**。
        //
        // **収まり・重なりでは判定しない**(2案とも実機で否定した)。動いている最中は
        // 行が容器の縁・外に報告されるので、位置を見る述語は**効いてほしい瞬間だけ**申告容器へ
        // 倒れる。代償として、位置的に無関係な候補を退ける力は失う(実アプリのコーパス
        // `and-browser_weather_weekly` の ghost 1件ぶん、基準値が戻る)——
        // スクロール探索が別の行を撃つ実害と、警告レベルの検知1件を秤にかけた判断
        guard let tight else {
            // 深さの規則が候補を出せない木でも、scrollable を申告する祖先があればそれが clip 元。
            // 実測(E2E-iOS in-app・#txt_offscreen): 700pt の余白の後ろの最後の要素は
            // 可視域に兄弟が 1 つしか居ないので nil に落ち、viewport が画面全体へ広がって
            // 容器の下端(778)を 18pt はみ出した要素(776..796)が「見えている」で探索を止めていた。
            // 実際にはタブバーの裏で 2pt しか描かれておらず、FM の転写が正しく反転する = 探索側の穴。
            // 申告が無い木は nil のまま(下流は nil と画面全体を別物として扱う)
            guard let scroller = nearestScrollableAncestor(of: element, at: index, in: elements),
                  holdsContentLike(element, scroller: scroller, in: elements) else { return nil }
            return scroller.frame
        }
        if let scroller = nearestScrollableAncestor(of: element, at: index, in: elements),
           let clipped = ScrollGeometry.intersection(tight, scroller.frame),
           !canHold(clipped, element.frame) {
            return scroller.frame
        }
        return tight
    }

    /// Web の部品が見える窓 = 包む WebView と、送れると申告した祖先(ページの中の枠・WebView を載せたアプリの一覧)を外から順に重ねた範囲。
    /// ページは WebView の外には描かれない(実測: iPad の WebView は画面の下端より 20pt 上で終わり、半分切れた日「13」の中心を外で押した)。
    /// 重なって低くなり部品を収められなくなった枠は重ねない(見切れの判定が免除される)。もともと部品より低い枠は重ねる(送っても収まらない =
    /// 寄せない)。包む物が木に無い(Safari で WebView が載らない回)なら nil = 画面で見る
    /// 祖先は木の本物の親子だけ(`isKeptDescendant`。素の depth は直前に並ぶ別の枝の一覧も祖先に読む)。土台は WebView = 重ならない枠は使わない
    private static func webWindow(of element: ElementInfo, at index: Int, in elements: [ElementInfo]) -> FTRect? {
        var frames: [(frame: FTRect, holds: Bool)] = [], page: FTRect?, depth = element.depth
        let kept = elements.allSatisfy { $0.keptDepth != nil }
        for outer in elements[..<index].reversed() where outer.depth < depth {
            guard TapTargetGeometry.isKeptDescendant(element, of: outer, in: elements) else { continue }
            depth = outer.depth
            guard outer.frame.width > 0, outer.frame.height > 0 else { continue }
            if page == nil, ElementInfo.normalizedType(outer.type) == ElementInfo.normalizedType("webView") {
                page = outer.frame
            } else if outer.scrollable == true {
                frames.append((outer.frame, kept && outer.web != true))
            }
        }
        guard var window = page ?? frames.popLast()?.frame else { return nil }
        for (frame, holds) in frames.reversed() {
            guard let cut = ScrollGeometry.intersection(window, frame), canHold(cut, element.frame) || !canHold(frame, element.frame) else {
                // WebView を載せたアプリの一覧(本物の親)の縁から部品がはみ出している = その一覧を送れば見える。一覧に丸ごと入っているなら、
                // 切っているのは WebView の側(低い・送られて縁だけ残った)= 一覧の枠を返すと「見えている」と読む
                if holds, !TapTargetGeometry.contains(frame, element.frame) { return frame }
                continue
            }
            window = cut
        }
        return window
    }

    /// 深さの規則が候補を出せなかった要素を、`scroller`(preorder + depth で復元した申告の祖先)の中身と見てよいか。
    /// 見てよいのは、枠が容器と交わる(縁をまたぐ最後の行など)か、同じ深さの別の要素が容器の中に居るとき。
    /// **どちらでもない = 容器の外に固定された別の物**: RN の FlatList はラッパー(testID 付き)と内側の scroll が別ノードで出て
    /// (`SnapshotDedupe.wrapperScrollMerge` が内側を畳む)、一覧の下の入力バーが木の上ではラッパーの子に再配線される。
    /// それを容器の外へ押し出された行(ghost)と読むと、救済のスワイプ2本・6〜7 秒・「飲まれたかも」の警告が出る
    private static func holdsContentLike(_ element: ElementInfo, scroller: ElementInfo,
                                         in elements: [ElementInfo]) -> Bool {
        if ScrollGeometry.intersection(element.frame, scroller.frame) != nil { return true }
        let visible = LocatorResolver.descendants(of: scroller, in: elements).filter {
            $0.ref != element.ref && ScrollGeometry.intersection($0.frame, scroller.frame) != nil
        }
        // **窓の中に子孫が1つも無い**なら、外の子孫は送り出された中身(末尾の余白だけが見えている窓。横向きの RN で一覧 75pt <
        // 末尾の余白 80pt になり、最後の行が窓の上へ出た)。入力バーの形は窓の中に行が見えているのでこちらに来ない
        if visible.isEmpty { return true }
        return visible.contains { $0.depth == element.depth }
    }

    /// 「同じ深さの子を2つ持つ直近の祖先」= Compose iOS 向けの近似(申告の無い木ではこれが唯一の手)。
    /// preorder 祖先の連鎖(ancestors(of:in:) と同じ復元)を辿り、**同じ depth の行を1件も含まない
    /// 候補は飛ばす**(実機 iPhone 13: 見出し `staticText "アカウント"` d11 95x22 が
    /// `#btn_logout` d12 の直前に来て、単純な「直前の depth の小さい要素=親」という仮定を崩し、
    /// 容器を丸ごと見失っていた。見出しは行を1件も含まないので葉と分かる)。
    /// **要素自身との交差を gate にしてはいけない**: ghost(容器の完全に外へ報告された行)は容器と
    /// 交差しないが、その容器こそ `isOutsideContainer` が要る答え。行を1件でも含む候補はそのまま
    /// (2件未満なら nil で確定、上へは辿らない = 「直近の祖先1つ」の規律)
    private static func siblingRuleContainer(of element: ElementInfo, at index: Int,
                                             in elements: [ElementInfo]) -> FTRect? {
        var depth = element.depth
        var cursor = index
        while cursor > 0 {
            cursor -= 1
            let candidate = elements[cursor]
            guard candidate.depth < depth else { continue }
            // **入力欄は容器候補にしない**(`depth` も下げない = 本物の容器まで遡り続ける)。
            // 実機 iPhone 13 の検索結果で実測: 上に貼り付いた
            // `textView #field_search` (56,55 326x57) は、平坦な木では後続の全要素を「子孫」に
            // 持つため「同じ depth の行を2件以上含む候補」を満たして採用され、画面の下半分に
            // ある**正しく描かれたカードのハート4件**まで「容器の外」= ⚠️scroll-leftover に
            // なった(本当に潜っている2件は別経路なので無印のまま)。行を2件供給していたのは
            // その欄の下に潜り込んだクランプ残骸そのもので、**誤りが強いほど条件を満たす**形
            if TypeReadback.isTextInput(candidate) { continue }
            // 素の depth は出さなかった入れ物も数え、直前に並ぶ別の枝(固定ヘッダ・フッタ)を祖先に読む。keptDepth が部分木でないと言うものは飛ばす
            guard TapTargetGeometry.isKeptDescendant(element, of: candidate, in: elements) else { continue }
            depth = candidate.depth
            guard candidate.frame.width > 0, candidate.frame.height > 0 else { continue }
            let siblings = LocatorResolver.descendants(of: candidate, in: elements).filter { $0.depth == element.depth }
            let inside = siblings.filter { ScrollGeometry.intersection($0.frame, candidate.frame) != nil }
            if inside.isEmpty { continue }
            guard inside.count >= 2 else { return nil }
            // **行の中心を1件も収めない候補も飛ばす**(縁で交差するだけ)。XCUITest の木は push の最中、前の画面の
            // ボタン(d13・画面の左外 -105,156 135x58)を新しい画面の行(d14)の直前に置き、行2件が角で交差して
            // 容器に選ばれていた → visibleTapRect が 14x12pt の角を撃って外した(E2EY-iOS 58 S0020・M1Max で 10/10)。
            // 本物の容器は見えている行の中心を内側に持つ(縁にかかる行・ghost が混ざっても他の行で満たす)
            guard inside.contains(where: { holdsCentre(candidate.frame, $0.frame) }) else { continue }
            return candidate.frame
        }
        return nil
    }

    private static func holdsCentre(_ outer: FTRect, _ inner: FTRect) -> Bool {
        let cx = inner.x + inner.width / 2, cy = inner.y + inner.height / 2
        return cx >= outer.x && cx <= outer.x + outer.width && cy >= outer.y && cy <= outer.y + outer.height
    }

    /// `outer` が `inner` を**収められる大きさ**か(位置は見ない。上の doc)。
    /// 偽 = 「viewport として成立しない candidate」で、そのときだけ申告容器へ倒す
    /// **1pt の丸めは許容**(木の座標は丸められて届く。ランナーの frame 照合と同じ許容値)
    private static func canHold(_ outer: FTRect, _ inner: FTRect) -> Bool {
        let tol = 1.0
        return outer.width + tol >= inner.width && outer.height + tol >= inner.height
    }

    /// 祖先の連鎖(pre-order + depth: 手前に遡って depth が下がるたびに1段上の祖先)を辿り、
    /// `scrollable == true` を申告する**最も近い**ものを返す。サイズ 0 の申告は容器として無意味なので飛ばす
    static func nearestScrollableAncestor(of element: ElementInfo, at index: Int,
                                          in elements: [ElementInfo]) -> ElementInfo? {
        var depth = element.depth
        var cursor = index
        while cursor > 0 {
            cursor -= 1
            let candidate = elements[cursor]
            guard candidate.depth < depth else { continue }
            depth = candidate.depth
            if candidate.scrollable == true, candidate.frame.width > 0, candidate.frame.height > 0 {
                return candidate
            }
        }
        return nil
    }

    /// 要素が**容器の完全に外**に報告されているか(ghost)。`clippingContainer` と違い
    /// **交差しないことが条件**で、こちらは「掴んでしまった要素を捨てて掴み直す」判断に使う。
    /// **またぐ要素を含めてはいけない** —— 縁で救済スワイプを撃つと自傷する(grabbedGhost の記録)
    ///
    /// public なのは fleetest-mcp の RefGuard が同じ判定を使うため(ref を撃つ直前の照合)。
    /// **判定はここ1箇所** —— MCP 側に別の閾値を置くと、DSL と MCP で「ghost の定義」が割れる
    ///
    /// **容器の外側の帯に固定された chrome は ghost から除く**(and-sutec_home で実際に踏んだ):
    /// Android ブリッジが無ラベルの NavigationBar を間引く(`SnapshotBuilder.shouldInclude`)と、
    /// preorder+depth の復元がタブを容器(`#screen_home`)の子に再配線し、非交差になる。
    /// `isChromePinnedOutside` の doc を参照
    public static func isOutsideContainer(_ element: ElementInfo, in elements: [ElementInfo],
                                          screen: FTRect) -> Bool {
        guard let container = clippingContainer(of: element, in: elements) else { return false }
        guard ScrollGeometry.intersection(element.frame, container) == nil else { return false }
        if isFloatingOverDeclaredScroller(element, in: elements) { return false }
        let chain = TapTargetGeometry.ancestors(of: element, in: elements)
        // ブリッジが木に出した入れ物の数(keptDepth)で、容器の部分木に居ないなら送り残しではない(depth の復元が間引かれた
        // 入れ物を挟んで兄弟を子に見せた形。実測(Compose の Android): 商品詳細の固定フッタ・上部バーのボタンは keptDepth が容器と同じ 0)
        if let holder = chain.first(where: { sameFrame($0.frame, container) }),
           !TapTargetGeometry.isKeptDescendant(element, of: holder, in: elements) { return false }
        // 容器が横一列の申告容器で、要素が縦にだけ外れているなら送り残しではない(`TapTargetGeometry.isOffTheRowAxis`。
        // MCP の `outsideDeclaredScroller` と同じ除外 = ghost の定義を割らない)。実測(Compose の Android): 木に出ない
        // 検索結果グリッドのカードがカテゴリチップの行の子に復元され、救済のドラッグがチップを押して絞り込みを変えた
        if chain.contains(where: { $0.scrollable == true && sameFrame($0.frame, container)
                                    && TapTargetGeometry.isOffTheRowAxis(element, of: $0, in: elements) }) { return false }
        let containerIsViewport = chain
            .contains { $0.scrollable == true && sameFrame($0.frame, container) }
        return !isChromePinnedOutside(element, container: container,
                                      containerIsViewport: containerIsViewport,
                                      in: elements, screen: screen)
    }

    /// **スクロール容器の上に浮いている物**(FAB・固定ボタン。木の上では容器の子に再配線されるだけの
    /// 兄弟)か。ghost(スクロールで押し出された中身)は **申告スクロール容器の枠の外**にあるか、
    /// **同じ型・同じ x/幅の仲間が他に居る**(行・カード)。浮いている物は枠の内側に大半が載り、仲間が居ない。
    /// 送って容器へ入れようとしても動かない(送るのは容器の中身)ので、掴み直しの対象にしない。
    /// 申告が無い木(Compose iOS)は nearestScrollableAncestor が nil = 従来どおり
    static func isFloatingOverDeclaredScroller(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }),
              // 深さでたどれないときは、要素の中心を含む最小の申告スクロール容器で代える —— 包むビューが木に出ない
              // FAB(RN の iOS の Animated.View)は、深さでたどると直前に並んだ上部バーが親に見え、祖先に
              // スクロール容器が居ない(E2EY-RN の隠れるバー: 上部バーの外 = ghost と読んで一覧を送っていた)
              let scroller = nearestScrollableAncestor(of: element, at: index, in: elements)
                ?? smallestDeclaredScroller(containingCentreOf: element, in: elements),
              // Web の中身は常にスクロールの中身(position:fixed の浮きは稀)。固定コーパスの
              // and-browser_weather_weekly「洗濯指数10」は仲間の居ない真の ghost で、WebView が申告容器
              !scroller.type.lowercased().contains("webview"),
              let overlap = ScrollGeometry.intersection(element.frame, scroller.frame),
              element.frame.width * element.frame.height > 0,
              overlap.width * overlap.height >= element.frame.width * element.frame.height * floatingOverlapRatio
        else { return false }
        return !elements.contains {
            $0.ref != element.ref && $0.type == element.type
                && abs($0.frame.x - element.frame.x) <= floatingPeerTolerance
                && abs($0.frame.width - element.frame.width) <= floatingPeerTolerance
        }
    }
    static func smallestDeclaredScroller(containingCentreOf element: ElementInfo,
                                         in elements: [ElementInfo]) -> ElementInfo? {
        let cx = element.frame.x + element.frame.width / 2, cy = element.frame.y + element.frame.height / 2
        return elements.filter {
            $0.ref != element.ref && $0.scrollable == true && $0.frame.width > 0 && $0.frame.height > 0
                && cx >= $0.frame.x && cx <= $0.frame.x + $0.frame.width
                && cy >= $0.frame.y && cy <= $0.frame.y + $0.frame.height
        }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// 浮いているとみなす、要素が申告容器の枠に載る面積比(半分以上。縁をまたぐ要素は従来の扱い)
    static let floatingOverlapRatio = 0.5
    /// 仲間とみなす x/幅の差(pt/px の丸め)
    static let floatingPeerTolerance = 2.0

    /// 容器の外側の帯に固定された chrome(下部タブ・上部バー)か。ghost(スクロールで容器の外へ
    /// 押し出された行)と区別する。判定は自分自身、または**自分を含む祖先**(タブのラベルのように
    /// chrome の中に居る要素)のどれかが帯の一員であること。
    ///
    /// 実測(and-sutec_home): Compose Scaffold の NavigationBar が無ラベルで
    /// 間引かれ(`SnapshotBuilder.shouldInclude`)、preorder+depth の復元がタブを
    /// `#screen_home`(scrollView・d9)の子(d10)に再配線する。タブは容器と交差せず、
    /// `isOutsideContainer` / `outsideDeclaredScroller` の両方が ghost/scrolledOut と判定していた。
    ///
    /// 呼び出し側は**非交差(1)を確認済み**という前提。ここで見るのは (5) 容器が本物の viewport
    /// (scrollable 申告、または画面の `TapTargetGeometry.fullScreenContainerAreaRatio` 以上)——
    /// 小さな推測容器を viewport 扱いすると、本物の ghost(`and-browser_weather_weekly` の
    /// 「洗濯指数10」= 517x97 の偶発的な祖先)まで免除してしまう。残りは `chromeBarMember`。
    /// **祖先以外の要素を host にしない** —— 幾何的に含むだけの無関係なパネルで免除されないため
    static func isChromePinnedOutside(_ element: ElementInfo, container: FTRect,
                                      containerIsViewport: Bool, in elements: [ElementInfo],
                                      screen: FTRect) -> Bool {
        let screenArea = screen.width * screen.height
        let containerArea = container.width * container.height
        guard containerIsViewport
            || (screenArea > 0
                && containerArea >= screenArea * TapTargetGeometry.fullScreenContainerAreaRatio)
        else { return false }
        let f = element.frame
        let hosts = TapTargetGeometry.ancestors(of: element, in: elements).filter {
            TapTargetGeometry.contains($0.frame, f)
                && ScrollGeometry.intersection($0.frame, container) == nil
        }
        return ([element] + hosts).contains {
            chromeBarMember($0, container: container, in: elements, screen: screen)
        }
    }

    /// 要素自身が「容器の外側に固定された帯」の一員か。全部そろって初めて chrome:
    ///  (2) 進行軸の**外側の帯**(容器の下端/上端に接する側)に居る
    ///  (3) 画面に**完全に収まる**(はみ出す ghost は「今そこに無い」ので対象外のまま)
    ///  (4) その画面端に**固定**されている: 残りの隙間が自分の高さ以下。上帯だけは
    ///      `chromeTopBandGapFactor` 倍まで許す(status bar のぶん下がって始まる)。
    ///      スケールに依らない相対条件 —— pt 固定値の `bottomUncoveredBand` は使わない
    ///      (px の木で黙って誤る)
    ///  (6) **バーの形**: 同じ depth・同じ y/height(±1)・水平に重ならない兄弟が、容器の外・
    ///      画面内にもう1件いる
    ///  (7) **行ではない**: 容器の内側に同じ depth・同じ高さ(±1)の要素が無い —— スクロールで
    ///      容器の外へ出た行(2列グリッドの最終行など)は内側の兄弟と同じ高さで並ぶが、
    ///      chrome は内側の何とも高さが揃わない
    ///
    /// **残差**(意図して塞がない): 単独の固定 chrome(FAB・1タブだけのバー)は(6)で弾かれず
    /// 保守的に ghost 側へ残る。`hasClampedCoordinates`・`stackedRefs`・`isOriginClamped`
    /// (クランプ系)とは無関係 —— `.stacked` が優先されるチェーンの順序は変えない
    private static func chromeBarMember(_ element: ElementInfo, container: FTRect,
                                        in elements: [ElementInfo], screen: FTRect,
                                        joiningBars: Bool = true) -> Bool {
        let tol = chromePinnedEdgeTolerance
        let f = element.frame
        let bottomBand = f.y >= container.y + container.height - tol
        let topBand = f.y + f.height <= container.y + tol
        guard bottomBand || topBand else { return false }
        guard TapTargetGeometry.contains(screen, f) else { return false }
        // **同じバーに並ぶ背の低い要素**(上帯だけ): バーの一員と判定された要素の縦の範囲に中心が収まるなら同じバー。
        // 戻るボタンと同じ段の題名は、背が低く縦に中央寄せされるので (4) の「上端からの隙間が自分の高さの2倍以内」に
        // 収まらない(Emulator の E2EX 入力画面: 戻る y=164 h=126 は通り、題名 y=185 h=82 は隙間 185 > 164 で ghost と読まれ、
        // 毎回 ⚠️scroll-leftover が付いていた)。判定の連鎖は1段だけ(joiningBars: false で呼ぶ)
        // **横に並ぶものだけ**(バーの部品は横に重ならない)。重なる物は行: 横向きの RN で上へ押し出された全幅の行(縦の中心が
        // 「先頭へ」ボタンの段に入った)がバーの一員と読まれ、容器の外の行を撃って ok になった
        if topBand, joiningBars, elements.contains(where: { other in
            other.ref != element.ref
                && (other.frame.x + other.frame.width <= f.x + tol || other.frame.x >= f.x + f.width - tol)
                && other.frame.y - tol <= f.y + f.height / 2 && f.y + f.height / 2 <= other.frame.y + other.frame.height + tol
                && ScrollGeometry.intersection(other.frame, container) == nil
                && chromeBarMember(other, container: container, in: elements, screen: screen, joiningBars: false)
        }) { return true }
        let gap = bottomBand
            ? (screen.y + screen.height) - (f.y + f.height)
            : f.y - screen.y
        let allowance = bottomBand ? f.height : f.height * chromeTopBandGapFactor
        guard gap >= -tol, gap <= allowance else { return false }
        let sameHeightInside = elements.contains { other in
            other.ref != element.ref && other.depth == element.depth
                && abs(other.frame.height - f.height) <= tol
                && ScrollGeometry.intersection(other.frame, container) != nil
        }
        guard !sameHeightInside else { return false }
        // **画面の端に接して全幅に広がる**単独の物は、行ではなく常駐のバー・シート(下端のミニプレーヤー等)。
        // 同じ高さの仲間が容器の内側に居る行(上の判定)は既に除いてあり、行がちょうど画面の縁に全幅で接するのは
        // 容器がそこまで伸びているとき = 容器の外ではない。相棒のバーが居なくても(6)を待たない
        if gap <= tol, f.width >= screen.width - tol { return true }
        if topBand && followsAscendingRows(element, container: container, in: elements) { return true }
        return elements.contains { other in
            other.ref != element.ref && other.depth == element.depth
                && abs(other.frame.y - f.y) <= tol && abs(other.frame.height - f.height) <= tol
                && (other.frame.x + other.frame.width <= f.x + tol
                    || other.frame.x >= f.x + f.width - tol)
                && ScrollGeometry.intersection(other.frame, container) == nil
                && TapTargetGeometry.contains(screen, other.frame)
        }
    }

    /// (6) の代わり(上帯だけ): 容器の内側の同じ depth の兄弟(2件以上・y の昇順 = 反転していない並び)より
    /// **preorder で後ろ**に居る。上へ押し出された行は見えている行より前に並ぶので、後ろに来る上帯の要素は行ではない。
    /// 実機 Pixel 4a(E2EY-CMP 入れ子スクロール): 上部バーの入れ物が間引かれ、`#btn_back`(d10)と題名(d11)が
    /// 一覧(d9)の部分木の直後に来て一覧の子に再配線される。題名と depth が揃わず (6) の相棒が居ないので ghost と読まれ、
    /// DSL の tap が一覧を2回送ってから押していた。**反転した並び(チャット)は除く** —— 上へ押し出された行が後ろに並びうる。
    /// 下帯は対にしない(下部タブは中身の後ろに並ぶのが普通 = 順序が行と区別できない)
    private static func followsAscendingRows(_ element: ElementInfo, container: FTRect,
                                             in elements: [ElementInfo]) -> Bool {
        guard let index = elements.firstIndex(where: { $0.ref == element.ref }) else { return false }
        let inside = elements.enumerated().filter { _, other in
            other.ref != element.ref && other.depth == element.depth
                && ScrollGeometry.intersection(other.frame, container) != nil
        }
        guard inside.count >= 2, inside.allSatisfy({ $0.offset < index }) else { return false }
        let ys = inside.map(\.element.frame.y)
        return zip(ys, ys.dropFirst()).allSatisfy { $0 <= $1 }
    }

    /// chrome 判定の縁の丸め許容(pt/px)。`sameFrame`/`TapTargetGeometry.contains` と同じ
    /// オーダーの丸め差(1pt)を許す。根拠を持たない緩め値ではなく、**既存の許容と揃えた**もの
    static let chromePinnedEdgeTolerance: Double = 1

    /// 上帯(容器の上端側)の固定判定で許す隙間の倍率。iOS の safe-area 上端(status bar・
    /// Dynamic Island)は最大 59pt で nav bar は 44pt 以上 = 隙間/高さ ≈ 1.3、Android は
    /// status bar < app bar なので 1 未満。2 なら両方を含み、それより下がった要素は chrome ではない
    static let chromeTopBandGapFactor: Double = 2

    /// **報告された座標が壊れている要素**か(= 同じ場所に同じ深さの兄弟が積み上がっている)。
    ///
    /// フレームワークは**容器の可視域を外れた子孫の frame の原点を、容器の原点へクランプする**。
    /// XCUITest の `UITableView` では**実体化していない行のラベルまでツリーに載り**、
    /// 全部が容器の原点に積み上がる(実採取: 40 行のうち **32 個**が
    /// `(16,270 330x56)` に重なり、**すべて depth 8**)。これを掴むと:
    ///   - `tap("行 15")` が**先頭行をタップする**(実採取で再現。可視性ガードを通らないので沈黙)
    ///   - `exist("行 15")` が画面外なのに真を返す(「exist は非スクロール」の契約に反する)
    ///
    /// **判定に depth の一致が要る**(過去レポート 466 件へ当てて確認): frame だけで
    /// 判定すると `homepage_container > main_content > list_container > recycler_view` のような
    /// **入れ子の連鎖**(親子が同じ矩形を持つのは普通)を巻き込む。祖先と子孫は depth が違うので、
    /// 「同じ depth = 兄弟」を条件にすれば連鎖は残る。
    ///
    /// **「同じ場所に3つ」だけでは足りない**(症状で判定したら既存テスト 13 件が落ちた)。
    /// 同 depth の兄弟が同じ矩形を持つこと自体は珍しくない —— 重ねたオーバーレイや、
    /// 属性だけが違う要素群がそうなる。**機構そのもの**を条件にする:
    ///   「容器の**原点にちょうど固定**され、かつ容器より**小さい**要素が3つ以上重なっている」
    /// 実採取と一致する(容器 `#list_rows` (16,270.33 370x395.33) / 群 (16,270.33 **330x56**))。
    /// 全面に重ねた正当なオーバーレイは**容器と同じ大きさ**になるので、この条件では残る。
    ///
    /// 閾値3は `OcclusionSuspicion.isClampGhost` と同じ(親子2重で誤爆させない)。
    /// **あちらとは用途も条件も違う**ので統合しないこと —— あちらは「画面端に接する」ものを
    /// occluder の判定から外す話(FM を余計に呼ばないため)で、こちらは解決候補から外す話
    static func hasClampedCoordinates(_ element: ElementInfo, in elements: [ElementInfo],
                                      inferring enabled: Bool = ContainerGeometry.containerInferenceEnabled) -> Bool {
        guard enabled else { return false }
        let frame = element.frame
        var count = 0
        for other in elements
        where other.depth == element.depth && Self.sameFrame(other.frame, frame) {
            count += 1
            if count >= Self.clampedStackThreshold { break }
        }
        guard count >= Self.clampedStackThreshold else { return false }
        // クランプ先(= 原点を貸している祖先候補)が居るか。**同じ大きさなら別物**
        return elements.contains { container in
            container.depth < element.depth
                && abs(container.frame.x - frame.x) <= 0.5
                && abs(container.frame.y - frame.y) <= 0.5
                && container.frame.width >= frame.width && container.frame.height >= frame.height
                && (container.frame.width > frame.width + 0.5
                    || container.frame.height > frame.height + 0.5)
        }
    }

    /// 同じ場所に積み上がっているとみなす数(自分を含む)
    static let clampedStackThreshold = 3

    /// frame の同一判定。**丸めではなく許容差**で見る(実採取の値は 270.3333… のような
    /// 分数座標で、同じ木の中では同値だが、丸めると隣接する別要素と衝突し得る)
    static func sameFrame(_ a: FTRect, _ b: FTRect, tolerance: Double = 0.5) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    /// 容器のすぐ下の段の行(枠のあるもの・3つ以上)の起点(preorder の順)。3つ未満・容器が木に無ければ nil
    static func rowOrigins(of container: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool) -> [Double]? {
        guard let start = snapshot.elements.firstIndex(where: { $0.ref == container.ref }) else { return nil }
        var descendants: [ElementInfo] = []
        for e in snapshot.elements[(start + 1)...] {
            if e.depth <= container.depth { break }
            if e.frame.width > 0, e.frame.height > 0 { descendants.append(e) }
        }
        // ブリッジは入れ物を間引くので「直接の子」ではなく、容器の下で一番浅い段を行と見る
        guard let shallowest = descendants.map(\.depth).min() else { return nil }
        let rows = descendants.filter { $0.depth == shallowest }
        guard rows.count >= 3 else { return nil }
        return rows.map { vertical ? $0.frame.y : $0.frame.x }
    }
}

extension ContainerGeometry {
    /// 探索の救済(キーボードを閉じる・唯一の容器の中で払い直す)が使う「唯一の容器」。`uniqueScrollContainer` から入力欄を除いて数える
    /// (一覧と複数行の欄が並ぶ入力画面で「唯一」が決まらず、払い直しが撃たれなかった)。端の申告・失敗文の数え方は変えない
    public static func uniqueListContainer(in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        let found = scrollContainers(in: snapshot, vertical: vertical).filter { !TypeReadback.isTextInput($0) }
        return found.count == 1 ? found[0] : nil
    }

    /// 容器の候補が入力欄の枠そのものなら nil(書き手が scrollFrame で指したときは除く)。複数行の欄は自分でスクロールするので scroll の印が付くが、
    /// 中に要素を持たず探す容器にならない。一覧が丸ごとキーボードの下に隠れると見えている欄が容器に選ばれ、キーボードの救済の判定が外れた
    public static func unlessInputField(_ frame: FTRect?, step: FlowStep, in snapshot: SnapshotResponse) -> FTRect? {
        guard let frame, step.scrollFrame == nil, step.scrollFrameRect == nil else { return frame }
        return snapshot.elements.contains { $0.frame == frame && TypeReadback.isTextInput($0) } ? nil : frame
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
}

extension ContainerGeometry {
    /// 逆走査の相手: 動きを観測した容器、無ければ形から採った容器。**Android で木が送れる容器を申告しているなら、申告と包み合わない
    /// 容器は相手にしない**(ブラウザのツールバーが出入りして「動いた容器」になり、下へなぞってタブ一覧を開いた)
    /// `explicit` = 利用者が書いた scrollFrame の枠。**相手がその外へはみ出すなら `explicit` を相手にする**: 動いた容器は一覧と一緒に動く後ろの表示も拾う
    /// (Apple マップの経路一覧はページごとに後ろの地図も動き、画面全体が相手になって地図の上を 8 本なぞった = 一覧は1度も動かない)
    static func reverseSweepArea(scrolled: FTRect?, explicit: FTRect?, in snapshot: SnapshotResponse, isAndroid: Bool) -> FTRect? {
        guard let area = observedSweepArea(scrolled: scrolled, in: snapshot, isAndroid: isAndroid) else { return nil }
        guard let explicit, !TapTargetGeometry.frameContains(explicit, area) else { return area }
        return explicit
    }

    private static func observedSweepArea(scrolled: FTRect?, in snapshot: SnapshotResponse, isAndroid: Bool) -> FTRect? {
        let declared = isAndroid ? snapshot.elements.filter { $0.scrollable == true || $0.type == "webView" }.map(\.frame) : []
        func allowed(_ area: FTRect) -> Bool {
            declared.isEmpty || declared.contains {
                TapTargetGeometry.frameContains($0, area) || TapTargetGeometry.frameContains(area, $0)
            }
        }
        if let scrolled, allowed(scrolled) { return scrolled }
        return overflowingContainer(in: snapshot).flatMap { allowed($0) ? $0 : nil }
    }

    /// 探索の見切れの枠。容器推定(`ContainerGeometry.clippingContainer`)が選んだ枠を使うが、対象が**申告したスクロール容器の上に浮く物**
    /// (`ContainerGeometry.isFloatingOverDeclaredScroller` = タップの経路の ghost の判定と同じ1か所。仲間の行が並ぶ本物の容器の外の行は
    /// 浮く物にしない)なら、中心を含む最小の申告容器を枠にする。RN の木では一覧の上に浮く FAB が上の隠れるバーの子に並び、バーの枠で
    /// 「見切れ」と読んで逆へ送り戻し、バーごと FAB が隠れるのを繰り返した(E2EY-RN の iOS・既定の8本で not found、送り1本なら押せた)
    /// **タップの経路(`isOutsideContainer`)と同じ順**: 推定した枠と対象が重ならないときだけ浮く物かを見る(重なる・見切れた本物の中身・
    /// 推定が無い(nil = 画面全体)は従来どおり)。枠に使う容器は浮く物の判定が比べた容器と同じ(申告の祖先、無ければ中心を含む最小の申告容器)
    /// **載っているページ(webView)の下端より下に出た Web の要素は浮く物にしない**: ページの外は描かれない。仲間の行が画面の中に並ばない末尾の文字を
    /// 浮く物と読み、画面全体の容器で「見つかった」にした(実機 iPhone 13・CMP の xcuitest: ページの下端 762・文字 794 = タブ列の裏)。
    /// 上へ出た物は従来どおり(先頭のページで寄せると、引っ張って再読み込みになる)
    static func searchClipContainer(of element: ElementInfo, in elements: [ElementInfo], inferring: Bool) -> FTRect? {
        guard let inferred = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring),
              ScrollGeometry.intersection(inferred, element.frame) == nil,
              !isBelowItsWebPage(element, page: inferred, in: elements),
              ContainerGeometry.isFloatingOverDeclaredScroller(element, in: elements),
              let index = elements.firstIndex(where: { $0.ref == element.ref }),
              let holder = ContainerGeometry.nearestScrollableAncestor(of: element, at: index, in: elements)
                ?? ContainerGeometry.smallestDeclaredScroller(containingCentreOf: element, in: elements)
        else { return ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring) }
        return holder.frame
    }

    private static func isBelowItsWebPage(_ element: ElementInfo, page: FTRect, in elements: [ElementInfo]) -> Bool {
        element.frame.y >= page.y + page.height && TapTargetGeometry.ancestors(of: element, in: elements).contains {
            $0.type == "webView" && $0.frame == page && TapTargetGeometry.isKeptDescendant(element, of: $0, in: elements)
        }
    }
}
