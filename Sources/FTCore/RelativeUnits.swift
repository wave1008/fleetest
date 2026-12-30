// RelativeUnits.swift
// 相対セレクタの候補(`LocatorResolver.directionalCandidates` が方向と距離で並べた列)を、画面に見える単位に直す。
// 木では、ボタンとその中の文字・シートとその裏の一覧が別々の要素として並ぶ。

import Foundation

enum RelativeUnits {
    /// 1. 基準の中にある、基準自身の文字は隣ではない(`isOwnText`)。ほかの子孫は残す
    ///    (`通知:rightSwitch` の基準がスイッチごと包む押せる行のことも、行の題名の `:below` で中の説明文を読むこともある)
    /// 2. 裏に隠れた候補は最後(`isBehindTheAnchorsLayer`・`isUnderItsRow`・`isBackdrop`)。`:left` / `:right` では基準の入れ物(`isHolder`)を見えている候補の後
    /// 3. 同じラベルの親子は1つと数え、先に並んだほうを残す(1番目に選ぶ要素は変えない)
    static func arranged(_ ordered: [ElementInfo], anchor: ElementInfo, direction: FlowDirection, in pool: [ElementInfo], screen: FTRect?) -> [ElementInfo] {
        let others = ordered.filter { !isOwnText($0, of: anchor, in: pool) }
        let hidden = Set(others.filter {
            isBehindTheAnchorsLayer($0, anchor: anchor, candidates: others, in: pool, screen: screen) || isUnderItsRow($0, candidates: others, in: pool)
                || isBackdrop($0, of: anchor, candidates: others, in: pool, screen: screen)
        }.map(\.ref))
        let shown = others.filter { !hidden.contains($0.ref) }
        let holders = direction == .left || direction == .right ? Set(shown.filter { isHolder($0, of: anchor, in: pool) }.map(\.ref)) : []
        let arranged = shown.filter { !holders.contains($0.ref) } + shown.filter { holders.contains($0.ref) }
            + others.filter { hidden.contains($0.ref) }
        var units: [ElementInfo] = []
        for candidate in arranged where !units.contains(where: {
            isSameUnitInside(candidate, of: $0, in: pool) || isSameUnitInside($0, of: candidate, in: pool)
        }) { units.append(candidate) }
        return units
    }

    /// 画面の大きさを知らない呼び手のための見積もり = 原点から、一覧の中身を除いた要素の右下の端まで(送られた行は画面の外の枠で並ぶので数えない。
    /// 要素の左上の端で囲むと、上の空いたシートの面が画面いっぱいの暗幕に見える)
    static func fixedExtent(of tree: [ElementInfo]) -> FTRect? {
        var listDepth: Int?
        var extent: (width: Double, height: Double)?
        for element in tree {
            if let depth = listDepth {
                if element.keptDepth ?? element.depth > depth { continue }
                listDepth = nil
            }
            if element.scrollable == true { listDepth = element.keptDepth ?? element.depth }
            let frame = element.frame
            guard frame.width > 0, frame.height > 0 else { continue }
            extent = (max(extent?.width ?? 0, frame.x + frame.width), max(extent?.height ?? 0, frame.y + frame.height))
        }
        return extent.map { FTRect(x: 0, y: 0, width: $0.width, height: $0.height) }
    }

    /// 暗幕と読む面の大きさ(画面に対する比)。0.9 = 上のバーやノッチの分だけ短い作りを許す割合
    private static let backdropRatio = 0.9

    private static func coversTheScreen(_ frame: FTRect, screen: FTRect?, ratio: Double) -> Bool {
        guard let screen else { return false }
        return frame.width >= screen.width * ratio && frame.height >= screen.height * ratio
    }

    /// 基準と同じラベルの子孫(文字か、基準とほぼ同じ物 = Android のチップの `switch > button`)か、ラベルの無い基準(`#id` で指したタブ・入力欄)が中に持つ唯一の要素の文字
    static func isOwnText(_ inner: ElementInfo, of anchor: ElementInfo, in pool: [ElementInfo]) -> Bool {
        // 行と同じラベルを持つ行の中のスイッチは隣として残す(`ダークモード:rightSwitch`)。行の中の部品は行の半分に満たない
        let isText = inner.type == "staticText"
        let isWholeAnchor = inner.frame.width * inner.frame.height * 2 >= anchor.frame.width * anchor.frame.height
        if isText || isWholeAnchor, isSameUnitInside(inner, of: anchor, in: pool) { return true }
        guard (anchor.label ?? "").isEmpty, inner.type == "staticText" else { return false }
        let inside = LocatorResolver.scopeDescendants(of: anchor, in: pool).filter { $0.sentencePart != true && (!($0.label ?? "").isEmpty || $0.type != "other") }
        return inside.count == 1 && inside[0].ref == inner.ref
    }

    /// 基準の文字だけを中に持つ押せる部品(Compose の選択中の区分は `switch`(ラベル無し)と中の文字に分かれ、枠の中心が文字からずれる)= 隣ではなく基準自身。
    /// **候補から除かず後ろへ回す**: 行ごと切り替わる部品(`switch` の中の文字「通知」)を `通知:rightSwitch` で指す書き方は、ほかに候補が無いので今までどおり選べる。
    /// **`:above` / `:below` では回さない**: 文字が1つだけの行を `住所:above(.clickable)` で指す書き方が、隣の行へずれる。
    /// **入力欄は入れ物に数えない**: 枠の中に見出しの文字だけを持つ欄を `メール:rightInput` で指す書き方が、次の欄へずれる
    static func isHolder(_ candidate: ElementInfo, of anchor: ElementInfo, in pool: [ElementInfo]) -> Bool {
        !FlowTypeAlias.matches("input", candidate, in: pool) && candidate.type != "textView" && isOwnText(anchor, of: candidate, in: pool)
    }

    static func isSameUnitInside(_ inner: ElementInfo, of outer: ElementInfo, in pool: [ElementInfo]) -> Bool {
        guard let label = outer.label, !label.isEmpty, inner.label == label, inner.ref != outer.ref else { return false }
        return LocatorResolver.scopeDescendants(of: outer, in: pool).contains { $0.ref == inner.ref }
    }

    /// 半分のシートの行を基準にしたとき、シートの裏の一覧の行。次のすべてを満たすものだけ:
    /// 中心が手前の別の候補に覆われている・基準より奥に描かれている・候補の載ったスクロール領域に基準が入っていない。
    /// **最後の条件を外さない**: 同じ一覧の中では、固定のタブやバーに隠れた行のほうが書き手の指した行で、覆っているタブを選ぶと別の物を押す
    static func isBehindTheAnchorsLayer(_ candidate: ElementInfo, anchor: ElementInfo, candidates: [ElementInfo],
                                        in pool: [ElementInfo], screen: FTRect?) -> Bool {
        guard PaintOrder.drawnAbove(anchor, candidate) else { return false }
        let covering = candidates.filter {
            $0.ref != candidate.ref && PaintOrder.drawnAbove($0, candidate)
                && $0.frame.x <= candidate.frame.centerX && candidate.frame.centerX <= $0.frame.x + $0.frame.width
                && $0.frame.y <= candidate.frame.centerY && candidate.frame.centerY <= $0.frame.y + $0.frame.height
        }
        let list = scrollingAncestor(of: candidate, in: pool)
        if isUnderTheAnchorsPanel(candidate, anchor: anchor, list: list, in: pool, screen: screen) { return true }
        guard !covering.isEmpty, let list else { return false }
        let inList = Set(LocatorResolver.scopeDescendants(of: list, in: pool).map(\.ref))
        return !inList.contains(anchor.ref) && covering.contains { !inList.contains($0.ref) }
    }

    /// 基準を載せた面(ミニプレーヤー・メニューの台・基準の行そのもの)が候補の中心を覆っている。面は候補ではないことが多いので木の全体から探す。
    /// 基準と候補が同じ一覧の中なら言わない(上の「最後の条件」と同じ)
    /// 一覧そのものは面に数えない(上に重なって隠れるバーの文字より、下の一覧のほうが手前の順に並ぶ木がある)
    /// 画面と同じ大きさの面も数えない(全画面の透明な層の裏は見えている)。広げたシート(画面の9割ほど)は面なので、暗幕の比を使わない
    private static func isUnderTheAnchorsPanel(_ candidate: ElementInfo, anchor: ElementInfo, list: ElementInfo?, in pool: [ElementInfo],
                                               screen: FTRect?) -> Bool {
        let inside = Set(LocatorResolver.scopeDescendants(of: list ?? candidate, in: pool).map(\.ref) + [candidate.ref])
        guard !inside.contains(anchor.ref) else { return false }
        return pool.contains {
            !inside.contains($0.ref) && $0.scrollable != true && !coversTheScreen($0.frame, screen: screen, ratio: 0.999)
                && TapTargetGeometry.contains($0.frame, anchor.frame)
                && $0.frame.containsClosed(x: candidate.frame.centerX, y: candidate.frame.centerY)
                && !TapTargetGeometry.contains(candidate.frame, $0.frame) && PaintOrder.drawnAbove($0, candidate)
        }
    }

    /// シートやダイアログの後ろに敷かれた暗幕: 基準を囲むのに木では基準の親でなく、ほかの候補(基準を囲まない物)も囲む。
    /// 基準の載った行・カードは木の親なので当たらない(`住所:above(.clickable)` は行を指す)
    /// 画像や押せる面の上に文字とアイコンを兄弟で重ねたカードも木では同じ形なので、画面をほぼ覆う、一覧の外の、画像でない物だけを暗幕と読む
    static func isBackdrop(_ candidate: ElementInfo, of anchor: ElementInfo, candidates: [ElementInfo], in pool: [ElementInfo],
                           screen: FTRect?) -> Bool {
        guard candidate.type != "image", coversTheScreen(candidate.frame, screen: screen, ratio: backdropRatio), scrollingAncestor(of: candidate, in: pool) == nil,
              TapTargetGeometry.contains(candidate.frame, anchor.frame), PaintOrder.drawnAbove(anchor, candidate) else { return false }
        let inside = Set(LocatorResolver.scopeDescendants(of: candidate, in: pool).map(\.ref))
        return !inside.contains(anchor.ref) && candidates.contains {
            $0.ref != candidate.ref && !inside.contains($0.ref) && PaintOrder.drawnAbove($0, candidate)
                && TapTargetGeometry.contains(candidate.frame, $0.frame) && !TapTargetGeometry.contains($0.frame, anchor.frame)
        }
    }

    /// 払うと出るボタンの、払う前(行の下に敷かれている)。同じ一覧の中の、手前に描かれた別の候補の枠にすっかり収まる物 = 送っても出てこない。
    /// 文字は外す(押せる面が文字の上に重なる作りでは、文字は見えている)
    static func isUnderItsRow(_ candidate: ElementInfo, candidates: [ElementInfo], in pool: [ElementInfo]) -> Bool {
        guard candidate.type != "staticText" else { return false }
        let covers = candidates.filter {
            $0.ref != candidate.ref && TapTargetGeometry.contains($0.frame, candidate.frame) && !TapTargetGeometry.contains(candidate.frame, $0.frame)
                && PaintOrder.drawnAbove($0, candidate)
        }
        guard !covers.isEmpty, let list = scrollingAncestor(of: candidate, in: pool) else { return false }
        let inside = Set(LocatorResolver.scopeDescendants(of: candidate, in: pool).map(\.ref))
        return covers.contains { !inside.contains($0.ref) && scrollingAncestor(of: $0, in: pool)?.ref == list.ref }
    }

    private static func scrollingAncestor(of element: ElementInfo, in pool: [ElementInfo]) -> ElementInfo? {
        (LocatorResolver.keptAncestors(of: element, in: pool) ?? TapTargetGeometry.ancestors(of: element, in: pool)).first { $0.scrollable == true }
    }
}
