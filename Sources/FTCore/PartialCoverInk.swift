// 手前の要素が枠の一部に重なる形で、重なりの外の残りに何か描かれているかを測る(可視性検証の赤の文言だけに使う。合否には使わない)。
// 呼び手は塗り順が本物の木でだけ呼ぶ(`PaintOrder.isReal`)

import CoreGraphics
import Foundation

enum PartialCoverInk {
    /// 「模様が無い」と言う上限(灰色の値の幅・0〜255)。根拠: 手前の面が落とす影は辺に沿った濃淡で、辺と平行な線の中の
    /// ばらつきは実測 4(iOS の RN のメニュー)。その2倍。これより薄い字は人にも見えない
    static let lineSpreadTolerance = 8

    /// `element` の枠の一部に手前の要素が重なるとき、最前面の1つと、重なりを除いた残りの矩形。重なりが無い・残りが無い(全面)は nil
    static func partialCover(of element: ElementInfo, in elements: [ElementInfo],
                             screen: FTRect) -> (over: ElementInfo, rest: [FTRect])? {
        let covers = OcclusionSuspicion.coverings(element: element, in: elements, screen: screen,
                                                  overlapFraction: .leastNonzeroMagnitude)
        guard var front = covers.first else { return nil }
        for other in covers.dropFirst() where PaintOrder.drawnAbove(other, front) { front = other }
        let rest = covers.reduce([element.frame]) { pieces, cover in pieces.flatMap { subtract(cover.frame, from: $0) } }
            // 1pt 未満の切れ端は座標の丸めの差
            .filter { $0.width >= 1 && $0.height >= 1 }
        return rest.isEmpty ? nil : (front, rest)
    }

    /// どの矩形も、全部の列か全部の行がそれぞれ一様(地の色・辺に沿った影)。字は列の中でも行の中でも濃淡が変わる。
    /// 測れない絵は false(模様が無いと言わない)
    static func isBlank(pngData: Data, rects: [FTRect], screen: FTRect) -> Bool {
        guard !rects.isEmpty, screen.width > 0, screen.height > 0, let image = RegionInk.decode(pngData) else { return false }
        let sx = Double(image.width) / screen.width, sy = Double(image.height) / screen.height
        return rects.allSatisfy { frame in
            let rect = CGRect(x: frame.x * sx, y: frame.y * sy, width: frame.width * sx, height: frame.height * sy)
                .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard !rect.isNull, rect.width >= 1, rect.height >= 1, let crop = image.cropping(to: rect.integral) else { return false }
            let width = crop.width, height = crop.height
            var gray = [UInt8](repeating: 0, count: width * height)
            guard let context = CGContext(data: &gray, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            func isFlat(_ indices: StrideTo<Int>) -> Bool {
                var low = UInt8.max, high = UInt8.min
                for index in indices {
                    low = min(low, gray[index])
                    high = max(high, gray[index])
                }
                return Int(high) - Int(low) <= lineSpreadTolerance
            }
            return (0..<width).allSatisfy { isFlat(stride(from: $0, to: width * height, by: width)) }
                || (0..<height).allSatisfy { isFlat(stride(from: $0 * width, to: ($0 + 1) * width, by: 1)) }
        }
    }

    private static func subtract(_ cover: FTRect, from rect: FTRect) -> [FTRect] {
        guard let hit = ScrollGeometry.intersection(rect, cover), hit.width > 0, hit.height > 0 else { return [rect] }
        let right = rect.x + rect.width, bottom = rect.y + rect.height
        let hitRight = hit.x + hit.width, hitBottom = hit.y + hit.height
        return [
            FTRect(x: rect.x, y: rect.y, width: rect.width, height: hit.y - rect.y),
            FTRect(x: rect.x, y: hitBottom, width: rect.width, height: bottom - hitBottom),
            FTRect(x: rect.x, y: hit.y, width: hit.x - rect.x, height: hit.height),
            FTRect(x: hitRight, y: hit.y, width: right - hitRight, height: hit.height),
        ].filter { $0.width > 0 && $0.height > 0 }
    }
}
