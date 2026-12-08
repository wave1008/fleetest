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
}
