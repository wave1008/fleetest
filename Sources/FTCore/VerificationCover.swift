// 覆いの候補と、要素が画面に描く文字(文字を読む側は StepExecutor+VisibilityPipeline の coverDrawnOver)
enum VerificationCover {
    /// 重なる要素の文字(ラベル、無ければ値)。オートコンプリートの候補に重なる欄はラベルを持たず値だけを持つ(Flutter の Android)
    static func drawnText(of element: ElementInfo) -> String? {
        if let label = element.label, !label.isEmpty { return label }
        if let value = element.value, !value.isEmpty { return value }
        return nil
    }

    /// 候補の枠を読んだ結果から、候補が対象より手前に描かれていると言えるか。条件は2つ:
    /// - 読めた行がどれも候補の文字を含む(対象の文字・化けた行が混じる回は決めない)
    /// - その文字の中心が対象の枠の中(対象が手前で塗られていれば、そこにある文字は隠れて全文は読めない)。対象の外で読めた文字は、
    ///   裏にある部品のはみ出した部分でも読めるので根拠にしない
    static func isDrawnInFront(coverText: String, cover: FTRect, target: FTRect, lines: [String],
                               textCentre: (x: Double, y: Double)?) -> Bool {
        guard let textCentre, !lines.isEmpty, let overlap = ScrollGeometry.intersection(cover, target),
              overlap.containsClosed(x: textCentre.x, y: textCentre.y) else { return false }
        return lines.allSatisfy { RegionText.readable(expected: coverText, lines: [$0]) }
    }

    /// 検証でだけ足す覆いの候補: 足切り(V9)が文字を読まずに通す押せる行・ボタンの枠の**中**に中心がある、木の上で親子でない要素。
    /// 中心の一致だけでは、見出し・下部バーの文字が行の中心を外れる形(実測: Flutter の貼り付く見出しは文字だけの 250px の枠・下部バーは
    /// 左右のボタンだけがラベルを持つ)を拾えない。枠の包含では親子と見分けられないので木の親子で除く。
    /// 一方の文字が他方に含まれる組(結合したラベルの一部)は除く。同じ label の文字の子がある行は後の段がその子を読む
    static func candidates(for target: ElementInfo, ownText: String, in elements: [ElementInfo],
                           screen: FTRect) -> [(element: ElementInfo, text: String)] {
        guard !OcclusionEligibility.isTextType(target.type), TapTargetGeometry.isOperableCover(target),
              OcclusionEligibility.sameLabelTextDescendant(of: target, expectedText: ownText, isUserText: false, in: elements) == nil
        else { return [] }
        let own = TranscriptMatch.normalize(ownText)
        let inside = Set(LocatorResolver.descendants(of: target, in: elements).map(\.ref))
        return elements.compactMap { other in
            guard other.ref != target.ref, !inside.contains(other.ref), let text = drawnText(of: other) else { return nil }
            let normalized = TranscriptMatch.normalize(text)
            guard !normalized.isEmpty, !own.contains(normalized), !normalized.contains(own),
                  target.frame.containsClosed(x: other.frame.centerX, y: other.frame.centerY),
                  !LocatorResolver.descendants(of: other, in: elements).contains(where: { $0.ref == target.ref }),
                  !ElementCorrespondence.isTransitionTwin(other, of: target, screen: screen) else { return nil }
            return (other, text)
        }
    }
}
