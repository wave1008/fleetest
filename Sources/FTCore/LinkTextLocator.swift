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

    /// 木: 要素の子孫のうち label / value が `linkText` に一致する最初のもの(ツリー順)の中心。
    /// Flutter・RN・UITextView のリンクは子ノードとして出るのでこれで済む。
    /// 枠が潰れている(幅か高さが 0 以下)子孫は位置の根拠にならないので飛ばす
    public static func treePoint(linkText: String, element: ElementInfo, in elements: [ElementInfo]) -> Point? {
        treeChild(linkText: linkText, element: element, in: elements).map(centrePoint(of:))
    }

    /// `treePoint` が中心を取る子孫そのもの(押す点を XCTest へ聞き直す呼び手が要る)
    public static func treeChild(linkText: String, element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        let needle = TextNormalization.text.apply(linkText)
        guard !needle.isEmpty else { return nil }
        for child in LocatorResolver.descendants(of: element, in: elements)
        where child.frame.width > 0 && child.frame.height > 0 {
            let matches = [child.label, child.value].contains { $0.map { TextNormalization.text.apply($0) == needle } ?? false }
            if matches { return child }
        }
        return nil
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

    /// `text` の中で `linkText` が最初に現れる範囲。OCR の候補文字列の添字を返すので、**正規化した文字列では
    /// なく原文で探す**(`boundingBox(for:)` は候補の添字を要る)。大小・全半角の違いは吸う
    public static func range(of linkText: String, in text: String) -> Range<String.Index>? {
        // 探す語は木の経路と同じ正規化(見えない文字を外す)。原文(text)側は添字が要るので触らない
        let needle = TextNormalization.text.apply(linkText)
        guard !TextNormalization.isBlank(needle) else { return nil }
        return text.range(of: needle, options: [.caseInsensitive, .widthInsensitive])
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
