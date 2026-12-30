import CoreGraphics
import Foundation

/// `tap(sel, linkText:)`: 要素の**中の一部の文字列**(文中リンク)の位置を決める。
/// 決め方は 木 → OCR の順で、どちらでも見つからなければ呼び手が失敗にする(要素の中心へ黙って落とさない)。
/// DSL は iOS の inapp-boost でこの間にアプリの XCUITest の木を挟む(`StepExecutor+LinkText`・DR-253)。
/// OCR の読み取りは `RegionText.locateLink`(2つ目の OCR 実装を作らない)。
public enum LinkTextLocator {
    public enum Source: String, Sendable { case tree, ocr }

    /// OCR の撮影の回数(初回を含む)。**1文字も読めない絵 = 画面の切り替えの途中の撮影**(遅い Emulator で
    /// 文字が描かれる前の白い絵を撮り「OCR read no text」で落ちた。E2EY-CMP の Android・M1Ultra。
    /// 同じ画面の失敗時の絵では読めた)を、切り替えの所要(数百 ms)を越えて撮り直す
    public static let ocrShotAttempts = 3
    /// 撮り直しの間隔(3 回で約 1 秒 = 画面の切り替えのアニメーションより長い)
    public static let ocrReshotInterval: Duration = .milliseconds(500)
    /// 1回の OCR の予算。定常は 1 段 100〜300ms・段は最大 3 で 1 秒未満(コンパイルは先に `awaitModelCompile` で
    /// 済ませる)。これを超えるのは読みが固まった形(E2EY-Android で 120 秒のステップの時間切れまで返らなかった)。
    /// 尽きたら理由を言って失敗する(固まった読みは止めずに放す = `TaskBudget`)
    public static let ocrBudget: Duration = .seconds(10)

    /// 予算を使い切ったときの文(DSL と MCP で同じ)。モデルの準備を待ち切れなかった回は、読みが固まったとは言わない
    public static func ocrTimedOutText(afterCompileWait outcome: RegionText.ModelCompileWaitOutcome) -> String {
        if case .capped(let waited) = outcome {
            return "OCR did not finish within \(ocrBudget) (the OCR model was still being prepared after waiting \(waited.components.seconds)s;"
                + " this happens in the first runs after a rebuild)"
        }
        return "OCR did not finish within \(ocrBudget) (the text recognizer is stuck)"
    }

    /// **OCR の読み(全部の行をつないだもの)が要素のテキストと同じか**(NFKC・空白を除いて比べる)。iOS の in-app の木は行き先の枠を返すのに、
    /// 押し込みの遷移の途中の絵では枠の中に前の画面の文字と途中で切れた文が写る(34周目 iultra F1: 押し違い 12 件はどれも前の画面の
    /// 「スクロール」「チャット」が混ざるか行が切れていた・落ち着いた絵の 170 件は E2EY-iOS・E2EY-CMP の iOS とも全部一致)。
    /// 要素のテキストが無ければ材料が無いので true(撮り直さない)
    public static func readMatchesElement(lines: [String], elementTexts: [String]) -> Bool {
        let texts = elementTexts.map(normalizedForMatch).filter { !$0.isEmpty }
        guard !texts.isEmpty else { return true }
        return texts.contains(normalizedForMatch(lines.joined()))
    }

    static func normalizedForMatch(_ text: String) -> String {
        TextNormalization.text.apply(text).precomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
            .map(String.init).joined()
    }

    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let source: Source
    }

    /// 木: 要素の子孫のうち label / value が `linkText` に一致する最初のもの(ツリー順)の中心。文の部分(`sentencePart`)は、ほかに一致が無いときだけ。
    /// Flutter・RN・UITextView のリンクは子ノードとして出るのでこれで済む。
    /// 枠が潰れている(幅か高さが 0 以下)子孫は位置の根拠にならないので飛ばす
    public static func treePoint(linkText: String, element: ElementInfo, in elements: [ElementInfo]) -> Point? {
        treeChild(linkText: linkText, element: element, in: elements).map(centrePoint(of:))
    }

    /// `treePoint` が中心を取る子孫そのもの(押す点を XCTest へ聞き直す呼び手が要る)
    public static func treeChild(linkText: String, element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        let needle = TextNormalization.text.apply(linkText)
        guard !needle.isEmpty else { return nil }
        var part: ElementInfo?
        for child in LocatorResolver.descendants(of: element, in: elements)
        where child.frame.width > 0 && child.frame.height > 0 {
            let matches = [child.label, child.value].contains { $0.map { TextNormalization.text.apply($0) == needle } ?? false }
            guard matches else { continue }
            if child.sentencePart != true { return child }
            part = part ?? child
        }
        return part
    }

    public static func centrePoint(of child: ElementInfo) -> Point {
        Point(x: child.frame.centerX, y: child.frame.centerY, source: .tree)
    }

    /// 子の枠(pt)がこの高さを超えたら、折り返した外接矩形かもしれないので XCTest の押す点を聞く。
    /// 根拠: 木に行ごとの矩形・フォントの大きさは無く、1行か複数行かは枠の高さからしか言えない。最小の文字(約 14pt)でも
    /// 2 行は 28pt を超え、標準サイズの1行は約 20pt = 24pt を境にすれば複数行を取りこぼさない(大きな文字の1行は聞くだけで、
    /// 押す点が中心と同じなら従来どおり中心を押す)
    public static let wrapSuspectMinHeight = 24.0

    public static func maybeWrapped(_ child: ElementInfo) -> Bool { child.frame.height > wrapSuspectMinHeight }

    /// 折り返した子の枠(行をまたぐ外接矩形)の中で、この子の文字だけが描かれている点。XCTest の押す点が中心と同じときに使う
    /// (外接矩形の中心は行間や前後の片に落ちる)。同じ段落の前後の文字の片(文字を持つ子孫。この子の祖先・子孫は除く)の枠を引き、
    /// **残りのうち子の枠の上端に接する最も右の片**(1行目 = 最後の前の片の後ろから折り返しまでは必ずこの子の文字)の、
    /// **左端から1行の高さぶん**の中心を返す(片の右は外接矩形の右端まで伸び、1行目の字がそこまで届かないことがある)。左から右へ書く文字だけを想定する。
    /// **地の文が木に出ている証拠があるときだけ**使う(リンクだけを子に出す木では、片の左端が木に無い地の文の字になりうる):
    /// 片の直前の片(行の中で最も右に届く片)がリンクでない文字の片で、片の左が行の始まりから片で隙間なく埋まっていること。
    /// 直前に片が無い(リンクが行の始まり)なら、段落にリンクでない文字の片が1つはあること。
    /// 下の片は使わない(最後の行は、後ろに片が無いと字の後ろの空白まで残る)。行の高さは段落の文字の片の高さの最小(1行の片)。
    /// 前の片が折り返して1行目を丸ごと覆う形は上端に接する片が残らず nil。
    /// **重なり・隙間が床より薄いものは数えない**(片の枠は隣の行・隣の片と数 pt 重なる)。
    /// 当てはまらなければ nil = 呼び手は中心を押す。子の枠を丸ごと含む相手(入れ物)は引かない。
    /// 床は `TapTargetGeometry.minimumVisibleTapExtent` × scale(木の単位へ換算。新しい定数は置かない・scale に既定値を置かない)
    public static func uncoveredPoint(of child: ElementInfo, paragraph: ElementInfo, in elements: [ElementInfo], scale: Double) -> Point? {
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        let lineage = TapTargetGeometry.lineage(of: child, in: elements)
        let texts = LocatorResolver.scopeDescendants(of: paragraph, in: elements).filter { other in
            // 文の部分は地の文が木に出ている証拠にならない(間の文字は載らない)ので、片に数えない
            !lineage.contains(other.ref) && other.sentencePart != true && other.frame.width > 0 && other.frame.height > 0
                && [other.label, other.value].contains { !($0 ?? "").isEmpty }
                && !TapTargetGeometry.contains(other.frame, child.frame)
        }
        let spans = texts.filter { ScrollGeometry.intersection($0.frame, child.frame).map { min($0.width, $0.height) >= floor } == true }
        guard !spans.isEmpty, let lineHeight = texts.map(\.frame.height).min() else { return nil }
        var pieces = [child.frame]
        for span in spans { pieces = pieces.flatMap { TapTargetGeometry.subtract(span.frame, from: $0) } }
        guard let best = pieces.filter({ $0.y - child.frame.y < floor && min($0.width, $0.height) >= floor })
            .max(by: { $0.x < $1.x }) else { return nil }
        let side = min(best.height, lineHeight)
        // 片の行(1行目の帯)で、左にある文字の片が行の始まりから片の左端まで隙間なく続くか
        let band = (top: best.y, bottom: best.y + side)
        let onLine = texts.filter { min($0.frame.y + $0.frame.height, band.bottom) - max($0.frame.y, band.top) >= floor && $0.frame.x < best.x }
        let lineStart = min(child.frame.x, onLine.map(\.frame.x).min() ?? child.frame.x)
        var reach = lineStart
        for span in onLine.sorted(by: { $0.frame.x < $1.frame.x }) {
            guard span.frame.x - reach < floor else { return nil }
            reach = max(reach, span.frame.x + span.frame.width)
        }
        guard best.x - reach < floor else { return nil }
        let isPlainText = { (e: ElementInfo) in e.type != "link" }
        if let before = onLine.max(by: { $0.frame.x + $0.frame.width < $1.frame.x + $1.frame.width }) {
            guard isPlainText(before) else { return nil }
        } else {
            guard texts.contains(where: isPlainText) else { return nil }
        }
        return Point(x: best.x + min(best.width, side) / 2, y: best.y + side / 2, source: .tree)
    }

    /// Android の折り返したリンクを押す点(nil = 中心のまま)。XCTest のような押す点の照会が無いので、折り返しうる高さなら段落の他の片を引いた残りを使う
    /// (Flutter の子の枠は2行の外接矩形で、中心は行の境目に落ちた。DSL と MCP が共有する)
    public static func androidWrappedPoint(of child: ElementInfo, paragraph: ElementInfo, in elements: [ElementInfo], scale: Double) -> Point? {
        guard child.frame.height > wrapSuspectMinHeight * scale else { return nil }
        return uncoveredPoint(of: child, paragraph: paragraph, in: elements, scale: scale)
    }

    /// 直接押すリンクが折り返していて、枠の中心が同じ段落の別の文字の上に落ちる形(Android の Flutter)なら、その段落。
    /// 判定は `linkText:` が押す点を直せる形(`androidWrappedPoint`)に限る = 案内した書き方で必ず別の点になる。
    /// 撃ち方は変えない(注記だけ)。DSL と MCP が共有し、文言は呼び手が書く
    public static func androidParagraphOfMissedLink(_ link: ElementInfo, in elements: [ElementInfo], scale: Double) -> ElementInfo? {
        guard link.type == "button" || link.type == "link", !(link.label ?? "").isEmpty,
              let paragraph = LocatorResolver.keptAncestors(of: link, in: elements)?.first,
              androidWrappedPoint(of: link, paragraph: paragraph, in: elements, scale: scale) != nil else { return nil }
        let inside = Set(LocatorResolver.scopeDescendants(of: link, in: elements).map(\.ref) + [link.ref])
        let covered = LocatorResolver.scopeDescendants(of: paragraph, in: elements).contains {
            !inside.contains($0.ref) && !($0.label ?? "").isEmpty && !TapTargetGeometry.contains($0.frame, link.frame)
                && $0.frame.containsClosed(x: link.frame.centerX, y: link.frame.centerY)
        }
        return covered ? paragraph : nil
    }

    /// `text` の中で `linkText` が最初に現れる範囲。OCR の候補文字列の添字を返すので、**正規化した文字列では
    /// なく原文で探す**(`boundingBox(for:)` は候補の添字を要る)。大小・全半角の違いは吸う
    public static func range(of linkText: String, in text: String) -> Range<String.Index>? {
        // 探す語は木の経路と同じ正規化(見えない文字を外す)。原文(text)側は添字が要るので触らない
        let needle = TextNormalization.text.apply(linkText)
        guard !TextNormalization.isBlank(needle) else { return nil }
        return text.range(of: needle, options: [.caseInsensitive, .widthInsensitive])
    }

    /// 行を跨いだ一致。`range(of:)` が1行の中で見つからなかったときだけ使う(文字を大きくした段落の折り返しでリンクの語が2行に割れる)。
    public struct CrossLineMatch: Equatable, Sendable {
        /// `lines` の添字(押す側の行)
        public let lineIndex: Int
        /// その行の文字列の中の、リンクの片(UTF-16 の範囲)
        public let utf16Range: Range<Int>
    }

    /// 縦に連なる隣り合う2行を繋いだ文字列で `linkText` を探し、語の割れ目を跨ぐ一致の**長い方の片**(同じ長さなら1行目側)を返す。
    /// - `lines`: OCR の行(文字列・Vision 座標 = 原点左下の正規化矩形)。並びは問わない(上から下へ並べ直す)
    /// - 繋ぐのは行間(上の行の下端と下の行の上端の隙間)が上の行の高さ以下の対だけ = 別の段落の行末と次の段落の行頭は繋がない
    /// - 横並びの行(縦に重なる)・箱の無い行(`.zero`)・横の範囲が重ならない行は繋がない
    /// - 繋ぎ目は空白なし(和文の折り返し)と空白1つ(欧文)の両方を試す
    /// - 3行以上に跨る語は扱わない(nil)
    public static func crossLineMatch(of linkText: String, lines: [(text: String, box: CGRect)]) -> CrossLineMatch? {
        let needle = TextNormalization.text.apply(linkText)
        guard !TextNormalization.isBlank(needle) else { return nil }
        let order = lines.indices.sorted { lines[$0].box.maxY > lines[$1].box.maxY }
        for (a, b) in zip(order, order.dropFirst()) {
            let upper = lines[a], lower = lines[b]
            // 箱の無い行(`.zero`)は位置が言えないので繋がない。下の行は上の行の下にある(縦に重ならない)・2行の横の範囲が重なる
            guard upper.box != .zero, lower.box != .zero,
                  upper.box.minY >= lower.box.maxY,
                  upper.box.minX < lower.box.maxX, lower.box.minX < upper.box.maxX,
                  upper.box.minY - lower.box.maxY <= upper.box.height else { continue }
            for separator in ["", " "] {
                let joined = upper.text + separator + lower.text
                guard let range = joined.range(of: needle, options: [.caseInsensitive, .widthInsensitive]) else { continue }
                let lo = joined.utf16.distance(from: joined.startIndex, to: range.lowerBound)
                let hi = joined.utf16.distance(from: joined.startIndex, to: range.upperBound)
                let upperEnd = upper.text.utf16.count
                let lowerStart = upperEnd + separator.utf16.count
                // 割れ目を跨ぐ一致だけ(片方に収まる一致は1行ずつの探索の仕事)
                guard lo < upperEnd, hi > lowerStart else { continue }
                let upperPiece = lo..<upperEnd
                let lowerPiece = 0..<(hi - lowerStart)
                return upperPiece.count >= lowerPiece.count
                    ? CrossLineMatch(lineIndex: a, utf16Range: upperPiece)
                    : CrossLineMatch(lineIndex: b, utf16Range: lowerPiece)
            }
        }
        return nil
    }

    /// クロップ内の正規化矩形(Vision の座標系 = 原点は左下・0...1)の中心を画面座標へ写す純粋関数。
    /// - `crop`: 元スクリーンショット内のクロップ矩形(px・`OcclusionCrop.rect` の戻り値)
    /// - 拡大(`upscale`)は縦横同率なので正規化座標には効かない(引数に取らない)
    /// - 画面座標は snapshot の screen と同じ系(iOS = pt / Android = px)。
    ///   換算は `OcclusionCrop.rect` と同じ(`imageWidth / screen.width`)
    public static func screenPoint(normalizedBox box: CGRect, crop: CGRect,
                                   imageWidth: Int, imageHeight: Int, screen: FTRect) -> (x: Double, y: Double)? {
        guard imageWidth > 0, imageHeight > 0, crop.width > 0, crop.height > 0 else { return nil }
        let scaleX = Double(imageWidth) / (screen.width == 0 ? Double(imageWidth) : screen.width)
        let scaleY = Double(imageHeight) / (screen.height == 0 ? Double(imageHeight) : screen.height)
        let pxX = Double(crop.minX) + Double(box.midX) * Double(crop.width)
        let pxY = Double(crop.minY) + (1 - Double(box.midY)) * Double(crop.height)
        return (pxX / scaleX, pxY / scaleY)
    }
}
