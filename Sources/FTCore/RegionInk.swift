// occlusion-guard: FM を呼ぶ前の安価な事前フィルタ(ピクセルのみ・FM 非依存)。
// 「ツリーはテキスト存在を主張するが、その frame 領域に実際にインク(高周波の濃淡)があるか」を
// 輝度標準偏差で測る。テキストがあれば中〜高、ベタ覆い/空白/減光では低い。
// これで「明らかにインクがある=見えている」assert を FM 抜きで pass させ、低インク(=疑い)だけを
// FM に回す。覆う要素がツリーに載るか否かに依らず効く(生描画レイヤも検知できる)のが利点。

import CoreGraphics
import Foundation
import ImageIO

public enum RegionInk {
    /// frame(pt)領域の輝度標準偏差(0〜約128)。nil = 画像/領域が不正。
    /// screen(pt)からスクショ(px)へのスケールを求めて px 領域を切り出す(Retina 対応)。
    public static func luminanceStdDev(pngData: Data, frame: FTRect, screen: FTRect) -> Double? {
        decode(pngData).flatMap { luminanceStdDev(image: $0, frame: frame, screen: screen) }
    }

    /// 同じ絵の何か所も測る呼び手が復号を1回で済ませるための口。復号は最初の描画まで遅れ、同じ CGImage の2回目からは払わない
    static func decode(_ pngData: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(pngData as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func luminanceStdDev(image img: CGImage, frame: FTRect, screen: FTRect) -> Double? {
        let sx = Double(img.width) / (screen.width == 0 ? Double(img.width) : screen.width)
        let sy = Double(img.height) / (screen.height == 0 ? Double(img.height) : screen.height)
        let rect = CGRect(x: frame.x * sx, y: frame.y * sy,
                          width: frame.width * sx, height: frame.height * sy)
            .intersection(CGRect(x: 0, y: 0, width: img.width, height: img.height))
        guard !rect.isNull, rect.width >= 1, rect.height >= 1,
              let crop = img.cropping(to: rect.integral) else { return nil }
        let w = crop.width, h = crop.height
        guard w * h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0, sumSq = 0.0
        for v in buf { let d = Double(v); sum += d; sumSq += d * d }
        let n = Double(buf.count)
        let mean = sum / n
        return max(0, sumSq / n - mean * mean).squareRoot()
    }

    /// 文字が人に読めないほど薄いと言う上限(未満なら低い)。根拠は WCAG 2.x の大きい文字の最低コントラスト 3:1(SC 1.4.3)。
    /// 合否には使わない(可視性検証の赤の理由に事実を添えるだけ。白地にほぼ白の字 1.02:1 を OCR が「単 → 单」と読み違えた)
    public static let lowTextContrastRatio = 3.0

    /// 字の色として数える値の下限(背景と違う画素のうちの割合)。背景と違う画素の中で1値だけ紛れた点(縁の1画素・圧縮の揺れ)を字と読まない。
    /// 割合は「背景と違う画素」の中で取るので要素の広さに依らない(要素全体の割合で取ると、広い要素の短い字で字の値が数えられず 1:1 と誤った)
    public static let inkShareFloor = 0.01

    /// 領域の文字が低いコントラストで描かれているなら、その比(`lowTextContrastRatio` 未満)。読めない・低くないなら nil
    public static func lowTextContrast(pngData: Data, frame: FTRect, screen: FTRect) -> Double? {
        guard let ratio = contrastRatio(pngData: pngData, frame: frame, screen: screen), ratio < lowTextContrastRatio else { return nil }
        return ratio
    }

    /// frame(pt)領域の「背景と字」のコントラスト比(WCAG の式 (L1+0.05)/(L2+0.05)・1〜21)。nil = 画像/領域が不正、または背景以外の画素が無い。
    /// 背景 = 最頻の灰色値。字 = 背景と違う画素のうち、背景から輝度がいちばん遠い値(背景と違う画素の 1% 以上が持つ値だけ = 縁の1画素の
    /// 黒・白やノイズに引っ張られない)。**領域全体の百分位で両端を取らない**: 幅広い要素の短い文字は字の画素が 2% に届かず、
    /// 両端が背景になって 1:1 = 偽の「薄い」になる。1% は背景と違う画素の中での割合なので、要素の広さに依らない。
    /// 輝度は灰色の値を sRGB から線形へ戻して求める
    public static func contrastRatio(pngData: Data, frame: FTRect, screen: FTRect) -> Double? {
        guard let src = CGImageSourceCreateWithData(pngData as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let sx = Double(img.width) / (screen.width == 0 ? Double(img.width) : screen.width)
        let sy = Double(img.height) / (screen.height == 0 ? Double(img.height) : screen.height)
        let rect = CGRect(x: frame.x * sx, y: frame.y * sy,
                          width: frame.width * sx, height: frame.height * sy)
            .intersection(CGRect(x: 0, y: 0, width: img.width, height: img.height))
        guard !rect.isNull, rect.width >= 1, rect.height >= 1,
              let crop = img.cropping(to: rect.integral) else { return nil }
        let w = crop.width, h = crop.height
        guard w * h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        func luminance(_ v: Int) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        var histogram = [Int](repeating: 0, count: 256)
        for v in buf { histogram[Int(v)] += 1 }
        guard let background = histogram.indices.max(by: { histogram[$0] < histogram[$1] }) else { return nil }
        let inkPixels = buf.count - histogram[background]
        guard inkPixels > 0 else { return nil }
        let minCount = max(1, Int((Double(inkPixels) * inkShareFloor).rounded(.down)))
        let backgroundLuminance = luminance(background)
        var farthest = backgroundLuminance
        for v in histogram.indices where v != background && histogram[v] >= minCount {
            let l = luminance(v)
            if abs(l - backgroundLuminance) > abs(farthest - backgroundLuminance) { farthest = l }
        }
        let (light, dark) = (max(farthest, backgroundLuminance), min(farthest, backgroundLuminance))
        return (light + 0.05) / (dark + 0.05)
    }
}
