import Foundation
import ImageIO

/// clearInput の事後検証が「消え残り」と読んだ欄が、絵の上で本当に空かの判定(純粋関数)。
/// value が入力を映さない欄(M3 SearchBar の iOS は固定の案内文を value に出す)では、空になった欄の value も
/// 消す前と同じで、木だけでは消え残りと区別できない。OCR は呼び手が撮る(`ClearResidualCheck.read`)。
/// **残った value が描かれているかを見るのではない** —— この種の欄の value は中身ではないので、消し損ねた入力("bx")が
/// 描かれていても value の文字は描かれず、それを「空」の証拠にすると誤った緑になる。見るのは「木が言う飾りの文字の他に、
/// 欄の中に1行でも読めたか」で、読めたら(何であれ)消え残り = 赤のまま
public enum ClearResidualDrawn {
    /// 1行も読めない細い・短い消え残りは見逃す(OCR の限界。読み手の故障は呼び手が `OCRReaderFact.unusable` で分ける)。
    /// 空 = 絵の上では空(緑の材料)・1行でも残れば消え残りの疑い(赤のまま)
    /// 飾りの文字を除いて残った行(赤の失敗文に事実として添える)
    public static func remainingLines(ocrLines: [String], treeTexts: [String]) -> [String] {
        let known = Set(treeTexts.map(squeeze).filter { !$0.isEmpty })
        return ocrLines.filter { line in
            let s = squeeze(line)
            return !s.isEmpty && !known.contains(s)
        }
    }

    /// placeholder・欄の枠の中にある staticText のラベル。**欄自身のラベルは入れない** —— 入力を
    /// ラベルへ畳む構成("bx, Search")では、消し損ねた入力そのものを飾りとして除いてしまう。
    /// 枠の中の staticText は M3 SearchBar の iOS のプレースホルダ("検索")の出どころ。入力を枠の中の staticText として
    /// 出す構成なら消し残りも飾りに数える(見逃し。今の SUT に例は無い)
    public static func treeTexts(field: ElementInfo, in elements: [ElementInfo]) -> [String] {
        var texts: [String] = []
        if let placeholder = field.placeholder { texts.append(placeholder) }
        for e in elements where e.ref != field.ref && e.type == "staticText" && field.frame.contains(e.frame) {
            if let label = e.label { texts.append(label) }
        }
        return texts
    }

    /// 「1行も読めない = 描かれていない」と言えない短さの理由(nil = 言える)。1文字だけの残りは描かれていても OCR が行として
    /// 返さないことがある(E2E-Flutter の "\nc")。value が入力を映さない欄の案内文は1文字ではないので、救う形は減らない
    public static func tooShortReason(residual: String) -> String? {
        squeeze(residual).count != 1 ? nil : "a single remaining character is too short for OCR to rule out"
    }

    /// この高さ(pt/dp)以下の欄は、値があっても文字が描かれないことがある = 「1行も読めない」を証拠にしない。
    /// 根拠: 高さ 15 の CMP の欄は空の箱・高さ 40 の CMP の欄(上下に余白)は欄も文字も描かれなかった(iPhone Duo の横向き)
    static let undrawnTextFieldHeightCeiling = 40.0

    /// 欄の絵を OCR に頼めない理由(nil = 頼める)。伏せ字・画面に収まらない・キーボードと重なる欄は絵が欄の全体を映さない。
    /// 低く潰れた欄は、値があっても文字が描かれない(`undrawnTextFieldHeightCeiling`)= 「1行も読めない」が「消えた」の証拠にならない
    public static func unreadableReason(field: ElementInfo, screen: FTRect, keyboard: FTRect?, pointScale: Double) -> String? {
        if TypeReadback.isMaskedInput(field) { return "the field is masked" }
        let f = field.frame
        if f.height > 0, f.height <= undrawnTextFieldHeightCeiling * pointScale {
            return "the field is only \(Int(saturating: f.height)) high, too low to be sure its text is drawn, so an empty-looking field proves nothing"
        }
        // 全体が収まるかを見る(`FTRect.contains` は中心点の判定で意味が違う)
        guard f.width > 0, f.height > 0,
              f.x >= screen.x, f.y >= screen.y,
              f.x + f.width <= screen.x + screen.width, f.y + f.height <= screen.y + screen.height else {
            return "the field is not fully on the screen"
        }
        if let k = keyboard, k.width > 0, k.height > 0,
           f.x < k.x + k.width, k.x < f.x + f.width, f.y < k.y + k.height, k.y < f.y + f.height {
            return "the keyboard overlaps the field"
        }
        return nil
    }

    /// 絵と木の向きが合わず欄の切り出しを `OcclusionCrop` が断る形の理由(nil = 切り出せる)。断られると OCR は読みを返さない。
    /// 判定は `OcclusionCrop.orientationMatches` と同じ(別に持たない)
    public static func orientationReason(imageWidth: Int, imageHeight: Int, screen: FTRect) -> String? {
        guard imageWidth > 0, imageHeight > 0,
              !OcclusionCrop.orientationMatches(imageWidth: imageWidth, imageHeight: imageHeight, screen: screen) else { return nil }
        return "the screenshot (\(imageWidth)x\(imageHeight) px) and the screen tree (\(Int(saturating: screen.width))x\(Int(saturating: screen.height))) are in"
            + " different orientations, so the field's area could not be cut out of the screenshot"
    }

    /// PNG の画素数(読めなければ nil)。`RegionText.read` が切り出しに使う寸法と同じ(向きの変換をかけない生の画素)
    public static func pixelSize(png: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    private static func squeeze(_ s: String) -> String { s.filter { !$0.isWhitespace } }
}
