// 申告(`modalScope`)を持たない木(XCUITest の木)で、モーダルのシートの暗幕(シートの外を覆い、触れるとシートを閉じる押せる面)を
// 幾何だけで見つける判定(純粋関数。DR-331)。名前・ラベルは見ない(Material 3 の「シートを閉じる」は OS の言語で変わる = DR-3)。
// 探索は始めに控え、払いの後の木から消えたら止める(`StepExecutor.modalClosedBySearchResult`)。**払う前に断る材料には使わない** ——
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
    static func find(in snapshot: SnapshotResponse) -> ElementInfo? {
        let screen = snapshot.screen
        guard screen.width > 0, screen.height > 0 else { return nil }
        let elements = snapshot.elements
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

    static func isPressable(_ e: ElementInfo) -> Bool {
        e.clickable == true || ElementInfo.normalizedType(e.type) == "button"
    }

    /// 左上の角が画面の角に揃う(上・左へはみ出した要素 = 送られて上へ流れた一覧の行・横へずれたページは暗幕でない)
    private static func atTopLeft(_ f: FTRect, _ screen: FTRect) -> Bool {
        abs(f.x - screen.x) <= edgeTolerance && abs(f.y - screen.y) <= edgeTolerance
    }

    private static func hasArea(_ e: ElementInfo) -> Bool { e.frame.width > 0 && e.frame.height > 0 }
}
