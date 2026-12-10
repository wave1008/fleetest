import CoreGraphics
import Foundation
import FTCore
@testable import FTFoundationModels
import ImageIO
import UniformTypeIdentifiers
import XCTest

/// FM に訊く前に答えずに返る出口が `visibility-no-verdict` に理由と寸法を残すこと(測る口)。
/// ここで扱う出口は FM を呼ぶ前に決まるので、FM の有無に依らず決定的
final class OcclusionNoVerdictTraceTests: XCTestCase {
    private func png(width: Int, height: Int) throws -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    private func noVerdictFacts(screenshot: Data, frame: FTRect, screen: FTRect) async -> [[String: String]] {
        let collected = await StepTraceSink.collecting {
            await OcclusionVerifier().verifyCropped(expectedText: "bottom=xyz", frame: frame, screen: screen,
                                                    screenshotPNG: screenshot)
        }
        XCTAssertNil(collected.result)
        return collected.items.filter { $0.stage == .visibilityNoVerdict }.map(\.facts)
    }

    /// 横向きの画面に縦長の絵が来た形(XCUITest の横向きの直後)
    func testPortraitImageForLandscapeScreenRecordsOrientationMismatch() async throws {
        let facts = await noVerdictFacts(screenshot: try png(width: 40, height: 80),
                                         frame: FTRect(x: 78, y: 181, width: 91, height: 20),
                                         screen: FTRect(x: 0, y: 0, width: 874, height: 402))
        XCTAssertEqual(facts.count, 1)
        XCTAssertEqual(facts.first?["reason"], "orientation-mismatch")
        XCTAssertEqual(facts.first?["image"], "40x80")
    }

    func testUnreadablePNGRecordsReasonWithoutImageSize() async {
        let facts = await noVerdictFacts(screenshot: Data([0x00, 0x01]),
                                         frame: FTRect(x: 0, y: 0, width: 10, height: 10),
                                         screen: FTRect(x: 0, y: 0, width: 100, height: 200))
        XCTAssertEqual(facts.count, 1)
        XCTAssertEqual(facts.first?["reason"], "png-unreadable")
        XCTAssertNil(facts.first?["image"])
    }

    /// 枠が絵の外 = 切り抜きが空
    func testFrameOutsideImageRecordsCropEmpty() async throws {
        let facts = await noVerdictFacts(screenshot: try png(width: 40, height: 80),
                                         frame: FTRect(x: 500, y: 900, width: 10, height: 10),
                                         screen: FTRect(x: 0, y: 0, width: 40, height: 80))
        XCTAssertEqual(facts.count, 1)
        XCTAssertEqual(facts.first?["reason"], "crop-empty")
    }
}
