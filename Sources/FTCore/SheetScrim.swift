// 申告(`modalScope`)を持たない木(XCUITest の木)で、モーダルのシートの暗幕(シートの外を覆い、触れるとシートを閉じる押せる面)を
// 幾何だけで見つける判定(純粋関数。DR-331)。名前・ラベルは見ない(Material 3 の「シートを閉じる」は OS の言語で変わる = DR-3)。
// 探索は始めに控え、払いの後の木から消えたら止める(`StepExecutor.modalClosedBySearchResult`)。払いの始点を面の上へ移す
// (`openPanelRegion`)。**払う前に断る材料には使わない** ——
// CMP の木はモーダルの裏の要素を外すので、対象が木に無いだけではシートの中か裏かを言えない(シートの中の折り返しの下の行を断る誤った赤)

import Foundation

enum SheetScrim {
    /// 縦の形の高さの下限(画面の高さに対する比)。上端のバー(高さ1割未満)の幅いっぱいの押せる要素を外す。
    /// 実測の暗幕は 368〜608pt / 874pt(E2EX-CMP のシート。中を払って広がっても 368)。尽きたとき(中の払いでシートが全開近くまで広がった)は
    /// 払いの後の読みで「消えた」と読んで止める = 誤った赤(未観測。SUT に全開まで広がるモーダルのシートが無い)。下限を外すと画面の上へはみ出した行が当たる(失敗の記録で +35 件)
    static let minimumHeightRatio = 0.2
    /// 枠の縁の丸め差(pt / px)
    static let edgeTolerance = 1.0

    /// 暗幕の要素。無ければ nil。押せる(button の型・clickable)・送れる容器でない要素のうち次のどちらか:
    /// 形A(縦)= 左端・上端が画面の縁・画面の幅いっぱい・高さが下限以上で画面全体より低く、枠の中に他の要素が無く、それを包む入れ物を除く
    /// 他の要素が全部その下端より下から始まる(暗幕の下にシートの中身。下端より下へ続く行の並びが上へはみ出した分は数えない = `continuesBelow`)。
    /// 形B(横)= 画面全体を覆い、木の順で後ろにその枠の中の要素が無い(子が無い。シートの中身は木の順で前に並び、暗幕の枠の中に重なる)。
    /// 反例の確かめ: フィクスチャ 84 枚と全 SUT・両 OS・両モードの失敗の記録の要素一覧 4304 枚で、当たり 72 件は全部本物の暗幕・閉じる幕
    static func find(in snapshot: SnapshotResponse) -> ElementInfo? { find(in: snapshot.elements, screen: snapshot.screen) }

    static func find(in elements: [ElementInfo], screen: FTRect) -> ElementInfo? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        let tol = edgeTolerance
        for (index, e) in elements.enumerated() {
            guard isPressable(e), e.scrollable != true else { continue }
            let f = e.frame
            guard atTopLeft(f, screen), f.width >= screen.width - 2 * tol else { continue }
            if f.height >= screen.height - 2 * tol {
                let laterInside = elements[(index + 1)...].contains { hasArea($0) && TapTargetGeometry.contains(f, $0.frame) }
                if !laterInside { return e }
                continue
            }
            guard f.height >= screen.height * minimumHeightRatio else { continue }
            let others = elements.enumerated().filter { $0.offset != index && hasArea($0.element) }.map(\.element)
            if others.contains(where: { $0.frame != f && TapTargetGeometry.contains(f, $0.frame) }) { continue }
            let rest = others.filter { !TapTargetGeometry.contains($0.frame, f) }
            let bottom = f.y + f.height
            guard !rest.isEmpty, rest.allSatisfy({ $0.frame.y >= bottom - tol || continuesBelow($0, in: rest, bottom: bottom) }) else { continue }
            return e
        }
        return nil
    }

    /// 探索の始めに見つけた暗幕 `start` が、払いの後の木にまだあるか。形A・B の判定に加え、同じ型・同じラベル(空でない)の押せる要素が
    /// 左端・上端の縁から画面の幅いっぱいに残っていればある(高さは問わない)。**形だけで見直すと崩れる**: シートの中の一覧を送ると、一覧の上へ流れた
    /// 行が切り取られない枠で木に残り暗幕の下端より上から始まる(xcuitest の E2EX-CMP で `row_sheet_08` 16,319 が暗幕 0,0 402x368 の下端より上)。
    /// 同じ要素かは前後の読みの突き合わせで、特定の語は見ない(DR-3)。ラベルの無い暗幕は形だけで見る
    static func persists(_ start: ElementInfo, in snapshot: SnapshotResponse) -> Bool {
        if find(in: snapshot) != nil { return true }
        guard let label = start.label, !label.isEmpty else { return false }
        let screen = snapshot.screen
        let type = ElementInfo.normalizedType(start.type)
        return snapshot.elements.contains { e in
            e.label == label && ElementInfo.normalizedType(e.type) == type && isPressable(e) && e.scrollable != true
                && atTopLeft(e.frame, screen)
                && e.frame.width >= screen.width - 2 * edgeTolerance && e.frame.height > 0
        }
    }

    /// `element` が、下端 `bottom` より下から始まる行まで隙間なく続く同じ型・x・幅・高さの並びの一部か。
    /// シートの中の一覧を送ると、切り取られない行が暗幕の下端より上から始まって木に残る
    private static func continuesBelow(_ element: ElementInfo, in others: [ElementInfo], bottom: Double) -> Bool {
        var current = element
        while current.frame.y < bottom - edgeTolerance {
            let f = current.frame
            guard f.height > edgeTolerance, let next = others.first(where: {
                $0.type == current.type && abs($0.frame.x - f.x) <= edgeTolerance && abs($0.frame.width - f.width) <= edgeTolerance
                    && abs($0.frame.height - f.height) <= edgeTolerance && abs($0.frame.y - (f.y + f.height)) <= edgeTolerance
            }) else { return false }
            current = next
        }
        return true
    }

    /// 枠なしの縦の探索の払い(iOS の既定の始点 = 縦向きは画面の中心)が、開いた面の外の幕の上から始まるときの、面の側の範囲。幕の上から払うと面が閉じる。
    /// nil = 幕が無い・既定の始点が面の上(電話の幅のシート・ドロワー)・面の側が狭い(`minimumRegionRatio`)。面 = 幕(形A・B)を除く要素の外接矩形
    /// (画面の外へはみ出した分は切る)/ 横から出る面は側の幕(`sideScrim`)の反対側
    static func openPanelRegion(in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> FTRect? {
        let screen = snapshot.screen
        guard finger == .up || finger == .down, screen.width > 0, screen.height > 0 else { return nil }
        let region: FTRect
        if let scrim = find(in: snapshot) {
            let content = snapshot.elements.filter {
                $0.ref != scrim.ref && hasArea($0) && !TapTargetGeometry.contains($0.frame, scrim.frame)
            }
            guard let first = content.first?.frame,
                  let visible = ScrollGeometry.intersection(content.dropFirst().reduce(first) { union($0, $1.frame) }, screen) else { return nil }
            region = visible
        } else if let side = sideScrim(in: snapshot) {
            let left = side.frame.x - screen.x
            region = left > edgeTolerance
                ? FTRect(x: screen.x, y: side.frame.y, width: left, height: side.frame.height)
                : FTRect(x: side.frame.x + side.frame.width, y: side.frame.y,
                         width: screen.width - side.frame.width, height: side.frame.height)
        } else {
            return nil
        }
        guard region.width >= screen.width * minimumRegionRatio, region.height >= screen.height * minimumRegionRatio,
              ContainerRedirect.searchStartMissed(region, screen: screen, finger: finger) else { return nil }
        return region
    }

    /// 面の側の幅・高さの下限(画面に対する比)。全面のキャンバスと下のタブバー(高さ1割前後)の形で、払いをバーへ移さない。
    /// 実測の面は高さ 0.36(iPad Pro 13 の半分のシート)・幅 0.35(同じくドロワー)。尽きたとき(もっと小さい面)は既定の払いのまま = 面が閉じて止まる
    static let minimumRegionRatio = 0.2

    /// 木に残る中身が画面の内側の島だけ(四辺とも画面の縁から離れる)のときの、その外接矩形。CMP のダイアログの形: XCUITest の木は
    /// 裏の要素も幕も外し、画面いっぱいの入れ物と中身だけを出すので、幕からは引けない。島の外から払うとダイアログが閉じる。
    /// 中身の少ない普通の画面も当たる(見分ける材料が無い)= **払う前に断る・閉じたと言う材料には使わない**。始点を画面の中央の側へ移すだけに使う
    static func contentIsland(in snapshot: SnapshotResponse) -> FTRect? {
        let screen = snapshot.screen
        guard screen.width > 0, screen.height > 0 else { return nil }
        let content = snapshot.elements.filter { hasArea($0) && !TapTargetGeometry.contains($0.frame, screen) }
        guard let first = content.first?.frame else { return nil }
        let r = content.dropFirst().reduce(first) { union($0, $1.frame) }
        let tol = edgeTolerance
        guard r.x > screen.x + tol, r.y > screen.y + tol, r.x + r.width < screen.x + screen.width - tol,
              r.y + r.height < screen.y + screen.height - tol else { return nil }
        return r
    }

    /// 縦の払い `full`(画面全体の軌跡)の始点を、島の中にある画面の中央へ置いた軌跡。終点は変えない(実測 = CMP のダイアログ・iPhone 18 Pro:
    /// ブリッジ既定の払いは閉じる・中央からの座標のドラッグは終点が外でも閉じない・島の外からのドラッグは閉じる)。
    /// nil = 横向き(既定の払いが別の経路で、閉じない)・中央が島の外(端に付くメニュー等)・`full` の始点がもう島の中(大きな島)・
    /// 終点が島の中(メニューの項目の上で離すと選ぶ)
    static func startingInsideIsland(_ full: FTSwipePath, island: FTRect, screen: FTRect) -> FTSwipePath? {
        let x = screen.x + screen.width / 2, y = screen.y + screen.height / 2
        guard screen.height > screen.width, island.containsClosed(x: x, y: y),
              !island.containsClosed(x: full.fromX, y: full.fromY), !island.containsClosed(x: x, y: full.toY) else { return nil }
        return FTSwipePath(fromX: x, fromY: y, toX: x, toY: full.toY)
    }

    /// 画面の中央を含まない島で、中身が押せる項目だけ(項目の中の文字・絵は可)のときの項目 = 端に付くメニューの形(CMP の DropdownMenu)。
    /// 見出し等の押せない中身がある画面は外す = 中身の少ない普通の画面で始点をボタンへ移さない
    static func edgeMenuItems(in snapshot: SnapshotResponse) -> (island: FTRect, items: [ElementInfo])? {
        let screen = snapshot.screen
        guard screen.height > screen.width, let island = contentIsland(in: snapshot),
              !island.containsClosed(x: screen.x + screen.width / 2, y: screen.y + screen.height / 2) else { return nil }
        let content = snapshot.elements.filter { hasArea($0) && !TapTargetGeometry.contains($0.frame, screen) }
        let items = content.filter { isPressable($0) && $0.scrollable != true }
        guard !items.isEmpty, content.allSatisfy({ e in
            e.scrollable == true || items.contains { TapTargetGeometry.contains($0.frame, e.frame) }
        }) else { return nil }
        return (island, items)
    }

    /// 縦の払い `full` を、既定の始点に最も近い項目の上から始めて島の外で離す軌跡へ移す(実測 = CMP の DropdownMenu・iPhone 18 Pro:
    /// 島の外から始めると閉じる・項目の上から始めれば残り、何も選ばれない)
    static func startingOnMenuItem(_ full: FTSwipePath, menu: (island: FTRect, items: [ElementInfo])) -> FTSwipePath? {
        guard let start = menu.items.min(by: { abs($0.frame.centerY - full.fromY) < abs($1.frame.centerY - full.fromY) })?.frame else { return nil }
        let island = menu.island
        let up = full.toY < full.fromY
        // 項目の上で離すと選ぶ作りがあるので、離す点は島の縁より項目の高さの半分だけ外
        let toY = up ? min(full.toY, island.y - start.height / 2) : max(full.toY, island.y + island.height + start.height / 2)
        return FTSwipePath(fromX: start.centerX, fromY: start.centerY, toX: start.centerX, toY: toY)
    }

    /// 横から出る面(ドロワー)の外の幕。無ければ nil。押せる・送れる容器でない・中に要素が無い・左右の片方の縁に揃う・高さが画面の8割以上で、
    /// 他の要素(幕を包む入れ物を除く)が全部その反対側に収まる
    static func sideScrim(in snapshot: SnapshotResponse) -> ElementInfo? {
        let screen = snapshot.screen
        let tol = edgeTolerance
        let elements = snapshot.elements.filter(hasArea)
        return elements.first { e in
            let f = e.frame
            guard isPressable(e), e.scrollable != true, f.height >= screen.height * sideMinimumHeightRatio else { return false }
            let atLeft = abs(f.x - screen.x) <= tol, atRight = abs(f.x + f.width - screen.x - screen.width) <= tol
            guard atLeft != atRight else { return false }
            let others = elements.filter { $0.ref != e.ref && !TapTargetGeometry.contains($0.frame, f) }
            return !others.isEmpty && others.allSatisfy {
                atRight ? $0.frame.x + $0.frame.width <= f.x + tol : $0.frame.x >= f.x + f.width - tol
            }
        }
    }

    /// 側の幕の高さの下限(画面に対する比)。安全領域を除いた枠で来る(iPad Pro 13 の E2EX-CMP で 1260 / 1376 = 0.92)
    static let sideMinimumHeightRatio = 0.8

    private static func union(_ a: FTRect, _ b: FTRect) -> FTRect {
        let x = min(a.x, b.x), y = min(a.y, b.y)
        return FTRect(x: x, y: y, width: max(a.x + a.width, b.x + b.width) - x, height: max(a.y + a.height, b.y + b.height) - y)
    }

    static func isPressable(_ e: ElementInfo) -> Bool {
        e.clickable == true || ElementInfo.normalizedType(e.type) == "button"
    }

    /// 左上の角が画面の角に揃う(上・左へはみ出した要素 = 送られて上へ流れた一覧の行・横へずれたページは暗幕でない)
    private static func atTopLeft(_ f: FTRect, _ screen: FTRect) -> Bool {
        abs(f.x - screen.x) <= edgeTolerance && abs(f.y - screen.y) <= edgeTolerance
    }

    private static func hasArea(_ e: ElementInfo) -> Bool { e.frame.width > 0 && e.frame.height > 0 }
}
