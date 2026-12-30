// 払う前の木の申告から「この払いが当たる容器」と「既に端か」を決める判定(scrollToEdge・探索の上端の近道・Android の端送りが共有する)。
// 判定は StepExecutor の static に置かない(.claude/rules/executor.md)= 実行機はここを呼ぶだけ

import Foundation

public enum DeclaredScrollEdge {
    /// 名指しの容器(`scrollFrame:` / 枠)がブリッジの申告で払う軸(`vertical`)と別の軸にしか動かないなら、その容器(`ContainerGeometry.declaresOnlyOtherAxis`)。
    /// 撃つと指が容器の高さの中で項目の上から出ず、Android の View・CMP・RN はその項目の click にする(E2E の横のカルーセルの項目が選ばれた)。
    /// 枠なし・申告の無い容器(iOS・in-app)は nil = 従来どおり撃つ。断りの文は `StepExecutor.declaredOtherAxisRefusal`
    static func namedContainerOnOtherAxis(step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil,
              snapshot.truncatedCount == 0,  // 間引かれた木は中の払う軸の容器を落としうる = 「中に無い」と言えない
              let container = scrollContainerElement(step: step, in: snapshot, vertical: vertical),
              container.type != "webView",  // ページの中身は自前のタッチで別の軸へ動きうる(JS のカルーセル)= 申告の軸で断らない
              ContainerGeometry.declaresOnlyOtherAxis(container, in: snapshot.elements, vertical: vertical) else { return nil }
        return container
    }

    /// `scrollContainer` と同じ解決規則で、rect ではなく**この swipe が当たる要素そのもの**を返す
    /// (`ElementInfo.scrollActions` を読むため。scrollToEdge の空振り回避に使う)。
    /// **未指定(scrollFrame も rect も無い)は、画面中央を含む scrollable の最小のもの**(0個なら nil = 呼び手は今までどおり撃って確かめる)
    /// `vertical`(払う軸)を渡すと、**軸の違う向きだけを申告した容器を外す**(同じ枠に横のページャと縦の一覧が
    /// 重なる画面で、ページャの申告「forward・right」を縦の端と読み、scrollToTop が1本も払わずに終わった。
    /// E2EY-CMP の折りたたみヘッダ)。Android の `scrollAxis` が別の軸の容器も外す。軸を申告しない容器(nil・汎用の backward/forward だけ)は残す。
    /// 同期相手: AndroidRunner の BridgeRouter.smallestScrollableOnAxis(あちらは軸の分からない容器も外す)
    static func scrollContainerElement(step: FlowStep, in snapshot: SnapshotResponse,
                                       vertical: Bool? = nil) -> ElementInfo? {
        if let rect = step.scrollFrameRect {
            let same = snapshot.elements.filter { $0.scrollable == true && ContainerGeometry.sameFrame($0.frame, rect) }
            // 同じ枠が複数(横のページャと縦の一覧)なら払う軸を申告する方 → 別の軸だけを申告しない方の順(先頭で軸を誤らない)
            guard let vertical, same.count > 1 else { return same.first }
            return same.first { ScrollActionsAxis.declares($0.scrollActions, vertical: vertical) || $0.scrollAxis == (vertical ? "vertical" : "horizontal") }
                ?? same.first { !ScrollActionsAxis.declaresOnlyOtherAxis($0.scrollActions, vertical: vertical) && $0.scrollAxis.map { $0 == (vertical ? "vertical" : "horizontal") } ?? true }
                ?? same.first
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
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: screen)
        return snapshot.elements
            .filter { element in
                element.scrollable == true && !keyboard.isKeyboardChrome(element)  // 横向きのキーボードは画面の中心を覆う = 自動入力バーを容器にしない
                    && element.frame.containsClosed(x: screen.centerX, y: screen.centerY)
                    && !(vertical.map { ScrollActionsAxis.declaresOnlyOtherAxis(element.scrollActions, vertical: $0)
                        || element.scrollAxis == ($0 ? "horizontal" : "vertical") } ?? false)  // Android の申告(`scrollAxis`)も見る = 汎用の forward だけの横の RecyclerView
            }
            .min { a, b in
                let areaA = a.frame.width * a.frame.height, areaB = b.frame.width * b.frame.height
                if areaA != areaB { return areaA < areaB }
                // **同じ大きさなら払う軸の向きを申告している容器を採る**(RN の collapsible-tab-view: 同じ枠に
                // 汎用の forward だけの容器が2つと up/down を申告する一覧。先頭を採ると縦の端と読み、
                // scrollToTop が1本も払わずに終わった)
                guard let vertical else { return false }
                let wanted = vertical ? "vertical" : "horizontal"
                func onAxis(_ e: ElementInfo) -> Bool { ScrollActionsAxis.declares(e.scrollActions, vertical: vertical) || e.scrollAxis == wanted }
                return onAxis(a) && !onAxis(b)
            }
    }

    /// 飛び越しの後の切り替え先(DR-263)。`scrollContainerElement`(画面の中央を含む容器)を基本に、直前の払いで中身が動いた
    /// 容器(`moved`)がその**内側**の縦に送れる容器なら内側を採る(中央を含まない内側の一覧を外すと、外側へ送って動かず端と読む)。
    /// **前の読みに居なかった容器は、送られて現れた中身**であって送った容器ではない: 外側の、前からある容器を採る。無ければ nil = 切り替えない
    /// (Web の頁を送って画面の中央に現れた会話の枠へ切り替え、枠の中だけを送って「端に着いた」と赤にした。E2EZ・iPhone Duo)
    static func skippedSearchContainer(step: FlowStep, before: SnapshotResponse, in snapshot: SnapshotResponse, moved: FTRect?) -> ElementInfo? {
        guard var outer = scrollContainerElement(step: step, in: snapshot, vertical: true) else { return nil }
        // 縮むヘッダの下の一覧は枠の縦が変わる = 縦の位置と高さは比べない。Web の枠はページと一緒に動き、id も無いことが多い(同じ幅の別の枠と
        // 見分けられない)ので、縦も同じ = ページが動いていないときだけ同じ枠とする
        func wasThere(_ e: ElementInfo) -> Bool {
            before.elements.contains { $0.scrollable == true && $0.type == e.type && $0.identifier == e.identifier
                && abs($0.frame.x - e.frame.x) < 1 && abs($0.frame.width - e.frame.width) < 1
                && (e.web != true || ContainerGeometry.sameFrame($0.frame, e.frame)) }
        }
        if !wasThere(outer) {
            guard let around = ContainerGeometry.scrollContainers(in: snapshot, vertical: true)
                .filter({ TapTargetGeometry.contains($0.frame, outer.frame) && wasThere($0) })
                .min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return nil }
            outer = around
        }
        guard let moved, let inner = ContainerGeometry.scrollContainers(in: snapshot, vertical: true)
                  .first(where: { ContainerGeometry.sameFrame($0.frame, moved) }),
              !ContainerGeometry.sameFrame(inner.frame, outer.frame), wasThere(inner),
              TapTargetGeometry.contains(outer.frame, inner.frame),
              inner.scrollAxis != "horizontal", !TypeReadback.isTextInput(inner),
              !ContainerGeometry.runsOtherAxis(inner, in: snapshot.elements, vertical: true) else { return outer }
        return inner
    }

    /// 画面で切った枠が `window`(`ScrollTravel.movedRowsWindow` の答え)の、前の読みから同じ枠で居た縦の容器。無ければ nil
    static func containerWithWindow(_ window: FTRect?, before: SnapshotResponse, in snapshot: SnapshotResponse) -> ElementInfo? {
        guard let window else { return nil }
        return ContainerGeometry.scrollContainers(in: snapshot, vertical: true).first { area in
            ScrollGeometry.intersection(area.frame, snapshot.screen).map { ContainerGeometry.sameFrame($0, window) } == true
                && before.elements.contains { $0.scrollable == true && $0.type == area.type && ContainerGeometry.sameFrame($0.frame, area.frame) }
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
        // 両方とも近道を使わない(代償は端の確かめの1本)。DOM から作った枠(`web`)は逆並び・裏返しも読んで画面の向きで申告するので信じる
        // (信じずに端で払うと、Chrome がページを引っ張って再読み込みし、最初の位置へ戻る)
        if element.web != true, rowsRunAgainstAxis(of: element, in: snapshot, vertical: vertical) { return false }
        guard ScrollActionAvailability.atEdge(
            container: element,
            enclosing: enclosingScrollables(of: element, step: step, in: snapshot),
            forSwipe: finger) else { return false }
        return !nestedScrollableMoves(inside: element, in: snapshot, finger: finger, vertical: vertical)
    }

    /// 名指しの枠が Web ページの中の枠で、`finger` へはもう送れないと DOM が答えたか。ここで払うとブラウザは送りを外側へ伝え、
    /// 名指した枠のほうが画面の外へ出る(E2EZ の枠の中の枠。Flutter の iOS で毎回)。ページ全体(`webView`)は外側が無いので従来どおり払う
    static func namedWebAreaAtEnd(step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> Bool {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil,
              let area = scrollContainerElement(step: step, in: snapshot, vertical: finger == .up || finger == .down),
              area.web == true, area.type != "webView" else { return false }
        return declaredAtEdge(step: step, in: snapshot, finger: finger)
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

    /// 容器のすぐ下の段の行(枠のあるもの・3つ以上)の起点が、preorder で払う軸に沿って狭義に減っていくか
    static func rowsRunAgainstAxis(of container: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool) -> Bool {
        ContainerGeometry.rowOrigins(of: container, in: snapshot, vertical: vertical).map { o in zip(o, o.dropFirst()).allSatisfy { $0 > $1 } } ?? false
    }

    /// 端と申告した容器の**内側**に、同じ列(縦の送りなら容器の中央の x を含む)で同じ軸の、その向きへ送れると申告する
    /// scrollable があるか。あれば端ではない: 外側の ScrollView が [forward] だけでも、バーが戻った後の内側の一覧は
    /// backward を持ち、ブリッジの /scrollAction はその一覧を送る(11/4 の探索 = 12周目の所見 ⑧。同期相手: AndroidRunner の
    /// BridgeRouter.nestedSenderInColumn)。軸は向きの名前(up/down・left/right)か子の並び(`ContainerGeometry.directChildrenFlow`)で
    /// 決まるものだけ数え、決まらない内側は数えない(分からないものを「送れる」の根拠にしない)。
    /// **例外は末尾側(指を上へ)の汎用の forward だけ**: 軸が分からなくても端と言わず、払って確かめる(Flutter の縮むヘッダの下の
    /// 一覧が横向きで2行しか見えず軸が決まらない)。直下の子が縦に2つ以上並ぶか、低い行が1つだけ見えるもの(容器の高さを満たす子1つ = 頁が1つのページャは縦に払わない)。指を下へは、払うと引っ張って更新が走りうるので例外にしない。
    /// ピッカー(`pickerWheel`)は指の払いで値が回るので数えない。対: BridgeRouter.hasUnknownAxisForwardSender(並びを見ない =
    /// ここで端と言わなかった回は、頁が1つのページャの上でも指の払いで確かめる。縦の払いで横のページャは動かない)
    static func nestedScrollableMoves(inside container: ElementInfo, in snapshot: SnapshotResponse,
                                      finger: FTSwipeDirection, vertical: Bool) -> Bool {
        guard let start = snapshot.elements.firstIndex(where: { $0.ref == container.ref }) else { return false }
        let column = vertical ? container.frame.x + container.frame.width / 2 : container.frame.y + container.frame.height / 2
        for candidate in snapshot.elements[(start + 1)...] {
            guard candidate.depth > container.depth else { break }
            guard candidate.scrollable == true, candidate.type != "pickerWheel", let actions = candidate.scrollActions,
                  !ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: finger) else { continue }
            let lo = vertical ? candidate.frame.x : candidate.frame.y
            let hi = lo + (vertical ? candidate.frame.width : candidate.frame.height)
            guard column >= lo, column < hi else { continue }
            let named = actions.contains { vertical ? ($0 == "up" || $0 == "down") : ($0 == "left" || $0 == "right") }
            // 並びは**直接の子**(preorder で一段深い要素)だけで見る。枠の中の全要素で見ると、一覧の上に浮かぶ FAB や
            // 下のバーまで数えて列が揃わず nil になった(E2EY-Android の横向き・FAB が x=2640)
            let flow = ContainerGeometry.directChildrenFlow(of: candidate, in: snapshot.elements)
            if named || flow == (vertical ? .alongY : .alongX) { return true }
            if finger == .up, flow == nil, candidate.scrollAxis == nil,
               ContainerGeometry.stacksDirectChildren(of: candidate, in: snapshot.elements)
                || ContainerGeometry.showsOneShortRow(candidate, in: snapshot.elements),
               actions.contains("forward"), !actions.contains(where: { ["up", "down", "left", "right"].contains($0) }) {
                return true
            }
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
}

/// Web の頁の端の申告が古いと分かる控え。Android の Chrome は、送った後も WebView の `scrollActions` を更新せず「上へは動かせない」と言い続ける
/// (中身が変わるまで)。**端から離れる送りの後の画面が、今の画面とそのまま同じ**なら、そこは端ではない = 申告は信じられない。
/// 一致は完全一致だけ = 画面の切り替え・起動し直し・中身の変化はどれも一致しなくなり、従来どおり申告に従う。例外は**枠の高さだけが
/// 変わった**(送りの直後にツールバーが縮む)回で、控えた行がすべて同じ高さに残っていれば同じ画面と見る(`sameAfterResize`)。
/// 端の側へ戻る送りは、まだ動いていれば控えを今の画面へ付け替え(端かは未確認)、**もう動かない回か、最初に離れた画面へ戻った回**で外す。
/// Web の頁に限る(ネイティブの申告は送るたびに更新される)。食い違う回に払わないのは scrollToEdge・notExist・select だけ
/// (本当に端に居たら端の外への払いが頁を再読み込みする)。対象を探す手は払う
public struct DeclaredEdgeDeparture {
    public init() {}

    /// キーは「その端ではもう効かない」指の向き。`left` = 端の外に居ると分かっている画面・`origin` = 離れる前の画面
    private var left: [FTSwipeDirection: Screen] = [:]
    /// 端を申告しない一覧(iOS)の行の位置の控え(こちらは Web に限らない)
    var scrolledContent = ScrolledContentMemory()
    private var origin: [FTSwipeDirection: Screen] = [:]
    /// `left` を控えた読みの容器の枠と要素数(食い違いを測る口。判定には使わない)
    private var leftShape: [FTSwipeDirection: String] = [:]

    /// 控えた画面。`rows` = 名前がその木で1つの行の y
    private struct Screen {
        let signature: String
        let container: FTRect
        let rows: [String: Double]
    }

    public mutating func record(step: FlowStep, before: SnapshotResponse, after: SnapshotResponse, finger: FTSwipeDirection) {
        let opposite: FTSwipeDirection
        switch finger {
        case .up: opposite = .down
        case .down: opposite = .up
        case .left, .right: return
        }
        scrolledContent.record(before: before, after: after)
        guard let old = Self.screen(step: step, before), let new = Self.screen(step: step, after) else { return }
        let moved = Self.contentMoved(step: step, before: before, after: after)
        if Self.same(left[finger], step: step, before) {
            if moved && !Self.same(origin[finger], step: step, after) {
                remember(new, finger, step: step, after)
            } else if moved || Self.innerSignature(step: step, before) == Self.innerSignature(step: step, after) {
                // 内側の枠の中が変わった回は、指が枠に落ちたかもしれずページが端に着いたとは言えないので控えを残す
                confirm(finger)
            }
        }
        if moved {
            // 控えの続きでない画面から離れた(別の頁)なら、戻り先も取り直す
            if !Self.same(left[opposite], step: step, before) { origin[opposite] = old }
            remember(new, opposite, step: step, after)
        }
    }

    private mutating func remember(_ screen: Screen, _ finger: FTSwipeDirection, step: FlowStep, _ snapshot: SnapshotResponse) {
        left[finger] = screen
        leftShape[finger] = Self.shape(step: step, snapshot)
    }

    private static func screen(step: FlowStep, _ snapshot: SnapshotResponse) -> Screen? {
        guard let signature = signature(step: step, snapshot), let container = container(step: step, snapshot) else { return nil }
        return Screen(signature: signature, container: container.frame, rows: uniqueRows(container, snapshot).mapValues(\.y))
    }

    /// 控えた画面と同じか(完全一致、または枠の高さだけの違い)。記録と照合が同じ判定を使う
    private static func same(_ recorded: Screen?, step: FlowStep, _ snapshot: SnapshotResponse) -> Bool {
        guard let recorded else { return false }
        return signature(step: step, snapshot) == recorded.signature || sameAfterResize(recorded, step: step, snapshot)
    }

    /// 容器の高さだけが控えと違い、控えた行が1つ残らず同じ y に在るか(中身は送られていない = まだ端の外)
    private static func sameAfterResize(_ recorded: Screen, step: FlowStep, _ snapshot: SnapshotResponse) -> Bool {
        guard !recorded.rows.isEmpty, let container = container(step: step, snapshot) else { return false }
        let a = recorded.container, b = container.frame
        guard a.x == b.x, a.y == b.y, a.width == b.width, a.height != b.height else { return false }
        // 今の木の側は1つに限らない: 枠が伸びると同じ名前の行(「カートに入れる」)が増える
        let now = namedRows(container, snapshot)
        return recorded.rows.allSatisfy { key, y in now[key]?.contains { abs($0.y - y) <= 1 } ?? false }
    }

    /// `finger` の端に居ると確かめた(送っても動かない)
    mutating func confirm(_ finger: FTSwipeDirection) {
        left[finger] = nil
        origin[finger] = nil
        leftShape[finger] = nil
    }

    /// 控えがあるのに画面が一致しなかった回の事実(控えた読みと今の読みの容器の枠・要素数)。控えが無い・一致した回は nil
    func mismatch(step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> String? {
        guard left[finger] != nil, !contradicts(step: step, in: snapshot, finger: finger) else { return nil }
        return "recorded \(leftShape[finger] ?? "none") / now \(Self.shape(step: step, snapshot) ?? "none")"
    }

    private static func shape(step: FlowStep, _ snapshot: SnapshotResponse) -> String? {
        guard let container = container(step: step, snapshot) else { return nil }
        let f = container.frame
        let n = SearchContentRegion.contentElements(f, snapshot.elements).count
        return "\(StepTraceFormat.number(f.x)),\(StepTraceFormat.number(f.y)) \(StepTraceFormat.number(f.width))x\(StepTraceFormat.number(f.height)) n=\(n)"
    }

    /// `finger` の端に居るという申告が、控えと食い違うか
    func contradicts(step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> Bool {
        Self.same(left[finger], step: step, snapshot)
    }

    private static func container(step: FlowStep, _ snapshot: SnapshotResponse) -> ElementInfo? {
        guard let container = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true),
              container.type == "webView" else { return nil }
        return container
    }

    private static func signature(step: FlowStep, _ snapshot: SnapshotResponse) -> String? {
        guard let container = container(step: step, snapshot) else { return nil }
        return ContentSignature.of(pageContent(container, snapshot))
    }

    /// ページ自身の動きを言う要素。ページの内側の縦に送れる枠の中身は外す = 枠の中だけを送った回を、ページが端から離れたと控えない。
    /// 外すと何も残らないページ(中身が全部1つの枠の中)は外さない
    private static func pageContent(_ container: ElementInfo, _ snapshot: SnapshotResponse) -> [ElementInfo] {
        let all = SearchContentRegion.contentElements(container.frame, snapshot.elements)
        var inner: Set<Int> = []
        for area in LocatorResolver.descendants(of: container, in: snapshot.elements)
        where area.scrollable == true && area.scrollAxis != "horizontal" && !inner.contains(area.ref) {
            inner.formUnion(LocatorResolver.descendants(of: area, in: snapshot.elements).map(\.ref))
        }
        guard !inner.isEmpty else { return all }
        let own = all.filter { !inner.contains($0.ref) }
        return own.contains { $0.ref != container.ref && !($0.label ?? "").isEmpty } ? own : all
    }

    /// `pageContent` が外した、内側の枠の中身
    private static func innerSignature(step: FlowStep, _ snapshot: SnapshotResponse) -> String? {
        guard let container = container(step: step, snapshot) else { return nil }
        let page = Set(pageContent(container, snapshot).map(\.ref))
        return ContentSignature.of(SearchContentRegion.contentElements(container.frame, snapshot.elements).filter { !page.contains($0.ref) })
    }

    /// 容器の中の、名前(id・ラベル)がその木で1つの要素
    private static func uniqueRows(_ container: ElementInfo, _ snapshot: SnapshotResponse) -> [String: (type: String, y: Double)] {
        namedRows(container, snapshot).compactMapValues { $0.count == 1 ? $0[0] : nil }
    }

    private static func namedRows(_ container: ElementInfo, _ snapshot: SnapshotResponse) -> [String: [(type: String, y: Double)]] {
        var found: [String: [(type: String, y: Double)]] = [:]
        for element in pageContent(container, snapshot) where element.ref != container.ref {
            let name = (element.identifier ?? "") + "\u{1}" + (element.label ?? "")
            guard name != "\u{1}" else { continue }
            found[element.type + "\u{1}" + name, default: []].append((element.type, element.frame.y))
        }
        return found
    }

    /// 中身が縦に送れたか = 両方に居る要素(型・id・ラベルがその木で1つ)のどれかがずれたか、両方に居る要素が1つも無いか、
    /// 動かない共通の要素(固定ヘッダ等)の外で2つ以上の要素が別の要素へ入れ替わった。
    /// 署名の違いだけでは言わない(文字の書き換え・割り込みを閉じた変化)。Web の行は id を持たないのでラベルで組む
    private static func contentMoved(step: FlowStep, before: SnapshotResponse, after: SnapshotResponse) -> Bool {
        func rows(_ snapshot: SnapshotResponse) -> [String: (type: String, y: Double)] {
            container(step: step, snapshot).map { uniqueRows($0, snapshot) } ?? [:]
        }
        let a = rows(before), b = rows(after)
        guard !a.isEmpty, !b.isEmpty else { return false }
        let shared = a.keys.filter { b[$0] != nil }
        if shared.isEmpty || shared.contains(where: { abs((b[$0]?.y ?? 0) - (a[$0]?.y ?? 0)) > 1 }) { return true }
        // 同じ型が同じ高さに現れた分は文字の書き換え(幅は文字で変わるので見ない)
        func replaced(_ from: [String: (type: String, y: Double)], _ to: [String: (type: String, y: Double)]) -> [Double] {
            let fresh = to.filter { from[$0.key] == nil }.map(\.value)
            return from.filter { gone in to[gone.key] == nil && !fresh.contains { $0.type == gone.value.type && abs($0.y - gone.value.y) <= 1 } }
                .map(\.value.y)
        }
        let gone = replaced(a, b), came = replaced(b, a)
        guard gone.count >= 2, came.count >= 2, let top = gone.min(), let bottom = gone.max() else { return false }
        return !shared.contains { key in (a[key]?.y ?? 0) > top && (a[key]?.y ?? 0) < bottom }
    }

    static func staleNote(finger: FTSwipeDirection) -> String {
        let edge = finger == .down ? "top" : "bottom"
        let command = finger == .down ? "scrollUp()" : "scrollDown()"
        return "no swipe was sent: the web page reports it is at its \(edge), but this run scrolled it away from there and has not seen it"
            + " get back, so this may be a stale report — it may NOT be at the \(edge). Repeat \(command) until the screen no longer moves"
            + " (a swipe past the real \(edge) can reload the page)"
    }
}
