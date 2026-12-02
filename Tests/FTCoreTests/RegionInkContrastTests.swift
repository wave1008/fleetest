import CoreGraphics
import FTCore
import ImageIO
import UniformTypeIdentifiers
import XCTest

// 可視性検証の赤に「字が薄い」事実を添える判定
final class RegionInkContrastTests: XCTestCase {

    func testThresholdIsPinnedToTheLargeTextMinimum() {
        XCTAssertEqual(RegionInk.lowTextContrastRatio, 3.0)
        XCTAssertEqual(RegionInk.inkShareFloor, 0.01)
    }

    // 実測の形: 白地にほぼ白の字(輝度 0.98 前後)= 1.02:1
    func testNearWhiteTextOnWhiteIsLowContrast() throws {
        let png = Self.textLikePNG(background: 1.0, ink: 0.985)
        let ratio = try XCTUnwrap(RegionInk.lowTextContrast(pngData: png, frame: Self.area, screen: Self.screen))
        XCTAssertLessThan(ratio, 1.1)
    }

    func testBlackTextOnWhiteIsNotLowContrast() {
        let png = Self.textLikePNG(background: 1.0, ink: 0.0)
        XCTAssertNil(RegionInk.lowTextContrast(pngData: png, frame: Self.area, screen: Self.screen))
        XCTAssertGreaterThan(RegionInk.contrastRatio(pngData: png, frame: Self.area, screen: Self.screen) ?? 0, 15)
    }

    // 灰色の字(輝度比が 3:1 を少し上回る)は低いと言わない = 境界の内側
    func testMidGreyTextAboveTheThresholdIsNotLow() {
        let png = Self.textLikePNG(background: 1.0, ink: 0.4)
        XCTAssertNil(RegionInk.lowTextContrast(pngData: png, frame: Self.area, screen: Self.screen))
    }

    // 幅広い要素の短い文字(字の画素が領域の約 1%)。領域全体の百分位だと両端が背景になって 1:1 = 偽の「薄い」だった
    func testShortDarkTextInAWideFrameIsNotLow() {
        let png = Self.smallInkPNG(ink: 0.0)
        XCTAssertNil(RegionInk.lowTextContrast(pngData: png, frame: Self.area, screen: Self.screen))
        XCTAssertGreaterThan(RegionInk.contrastRatio(pngData: png, frame: Self.area, screen: Self.screen) ?? 0, 15)
    }

    func testShortNearWhiteTextInAWideFrameIsStillLow() throws {
        let png = Self.smallInkPNG(ink: 0.985)
        let ratio = try XCTUnwrap(RegionInk.lowTextContrast(pngData: png, frame: Self.area, screen: Self.screen))
        XCTAssertLessThan(ratio, 1.1)
    }

    func testBlankRegionSaysNothing() {
        let png = Self.smallInkPNG(ink: 1.0)
        XCTAssertNil(RegionInk.contrastRatio(pngData: png, frame: Self.area, screen: Self.screen))
    }

    private static let screen = FTRect(x: 0, y: 0, width: 200, height: 100)
    private static let area = FTRect(x: 0, y: 0, width: 200, height: 100)

    /// 20x10 の字の代わりの塊 1 つ(200x100 の 1%)
    private static func smallInkPNG(ink: CGFloat) -> Data {
        let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        context.setFillColor(CGColor(red: ink, green: ink, blue: ink, alpha: 1))
        context.fill(CGRect(x: 90, y: 45, width: 20, height: 10))
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    /// 背景の中に字の代わりの縦棒を並べる(画素の 2% / 98% 点が字と背景に掛かる量)
    private static func textLikePNG(background: CGFloat, ink: CGFloat) -> Data {
        let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: background, green: background, blue: background, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        context.setFillColor(CGColor(red: ink, green: ink, blue: ink, alpha: 1))
        for x in stride(from: 20, to: 180, by: 12) { context.fill(CGRect(x: x, y: 30, width: 4, height: 40)) }
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }
}
