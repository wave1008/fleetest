// 撮れなかった絵(ブリッジが 200 で返す空・途中で切れた PNG)を、撮れた絵として渡さない。
import CoreGraphics
import FTCore
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import FTBridgeClient

final class UnreadableScreenshotTests: XCTestCase {
    private func png() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let out = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return out as Data
    }

    func testOnlyACompletePNGPasses() throws {
        let whole = try png()
        XCTAssertEqual(try UnreadableScreenshot.validated(whole), whole)
        for broken in [Data(), whole.dropLast(20), whole.dropFirst(4), Data("{\"ok\":true}".utf8)] {
            XCTAssertThrowsError(try UnreadableScreenshot.validated(Data(broken))) {
                XCTAssertEqual($0 as? UnreadableScreenshot, UnreadableScreenshot(byteCount: broken.count))
            }
        }
    }

    /// ブリッジの境界で落とす(ここを素通りすると 0 バイトの png がレポートに残る)
    func testTheClientRefusesAnEmptyScreenshot() async throws {
        let stub = try RecordingStubServer()
        defer { stub.stop() }
        let status = StatusResponse(ready: true, device: "iPhone", osVersion: "iOS", sessionBundleID: nil)
        stub.setResponse(status: 200, body: String(decoding: try JSONEncoder().encode(status), as: UTF8.self),
                         for: "GET /status")
        stub.setResponse(status: 200, body: "", for: "GET /screenshot")
        do {
            _ = try await BridgeClient(port: stub.port, interactionTimeout: 5, sessionTimeout: 5).screenshot()
            XCTFail("空の絵を撮れた絵として返した")
        } catch let error as UnreadableScreenshot {
            XCTAssertEqual(error.byteCount, 0)
        }
    }
}
