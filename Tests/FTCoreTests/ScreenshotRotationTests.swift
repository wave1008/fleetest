import CoreGraphics
import FTCore
import ImageIO
import UniformTypeIdentifiers
import XCTest

final class ScreenshotRotationTests: XCTestCase {

    /// 黒地 40×60 の保存の画素の (5,10) に 8×4 の白を置き、向きを申告した PNG
    private let storedMark = FTRect(x: 5, y: 10, width: 8, height: 4)

    private func markedPNG(orientation: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 60, bitsPerComponent: 8, bytesPerRow: 40,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
        context.setFillColor(gray: 1, alpha: 1)
        // CGContext の原点は左下
        context.fill(CGRect(x: storedMark.x, y: 60 - storedMark.y - storedMark.height,
                            width: storedMark.width, height: storedMark.height))
        let image = try XCTUnwrap(context.makeImage())
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let properties = CGImageSourceCopyPropertiesAtIndex(
            try XCTUnwrap(CGImageSourceCreateWithData(out as CFData, nil)), 0, nil) as? [CFString: Any]
        try XCTSkipUnless((properties?[kCGImagePropertyOrientation] as? Int) ?? 1 == orientation,
                          "この環境の ImageIO は PNG に向きを書かない")
        return out as Data
    }

    /// 白い画素の外接矩形(左上原点)
    private func whiteRect(_ image: CGImage) throws -> FTRect {
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let white = pixels.indices.filter { pixels[$0] > 128 }
        let xs = white.map { $0 % w }, ys = white.map { $0 / w }
        let (minX, minY) = (try XCTUnwrap(xs.min()), try XCTUnwrap(ys.min()))
        let (maxX, maxY) = (try XCTUnwrap(xs.max()), try XCTUnwrap(ys.max()))
        return FTRect(x: Double(minX), y: Double(minY), width: Double(maxX - minX + 1), height: Double(maxY - minY + 1))
    }

    /// 回し方は、PNG の向きの申告で回す部品(ImageDownscale.displayOriented)と同じ場所を指す
    func testRectsAgreeWithTheDisplayOrientedPicture() throws {
        // EXIF の向き: 1 = そのまま・3 = 180°・6 = 時計回り 90°(UIImage の right)・8 = 反時計回り 90°(left)
        let cases: [(Int, ScreenshotRotation.Declared)] = [(1, .up), (3, .down), (6, .right), (8, .left)]
        for (exif, declared) in cases {
            let shown = try XCTUnwrap(ImageDownscale.displayOriented(png: try markedPNG(orientation: exif)))
            let found = try whiteRect(shown)
            let rotation = try XCTUnwrap(ScreenshotRotation(
                declared: declared, storedWidth: 40, storedHeight: 60,
                displayWidth: Double(shown.width), displayHeight: Double(shown.height), windowIsLandscape: false))
            XCTAssertEqual(rotation.storedRect(fromDisplay: found), storedMark, "exif \(exif)")
            XCTAssertEqual(rotation.displayRect(fromStored: storedMark), found, "exif \(exif)")
        }
    }

    private func rotation(_ declared: ScreenshotRotation.Declared?, display: (Double, Double),
                          window: Bool?) -> ScreenshotRotation? {
        ScreenshotRotation(declared: declared, storedWidth: 1206, storedHeight: 2622,
                           displayWidth: display.0, displayHeight: display.1, windowIsLandscape: window)
    }

    func testAcceptsOrientationsThatMatchTheDisplaySize() {
        XCTAssertNotNil(rotation(.right, display: (2622, 1206), window: true))
        XCTAssertNotNil(rotation(.left, display: (2622, 1206), window: true))
        XCTAssertNotNil(rotation(.up, display: (1206, 2622), window: false))
        XCTAssertNotNil(rotation(.right, display: (2622, 1206), window: false))
        // 窓が縦長なら縦長の絵は正しい(端末だけが横の縦専用の画面)。窓の向きが読めないときも断らない
        XCTAssertNotNil(rotation(.up, display: (1206, 2622), window: nil))
    }

    func testRefusesWhenTheOrientationCannotBeTrusted() {
        XCTAssertNil(rotation(nil, display: (1206, 2622), window: false), "申告が無い")
        XCTAssertNil(rotation(.up, display: (2622, 1206), window: true), "回さない申告なのに表示は横長")
        XCTAssertNil(rotation(.right, display: (1206, 2622), window: false), "回す申告なのに表示は縦長")
        XCTAssertNil(rotation(.up, display: (1206, 2622), window: true), "アプリの窓は横長なのに表示は縦長")
    }
}
