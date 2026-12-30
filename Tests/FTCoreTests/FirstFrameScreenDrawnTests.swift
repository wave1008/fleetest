// 起動直後の門(DS-24.4): 対象の切り抜きが無地でも、画面のほかの文字が描けていれば起動画面と数えない
import CoreGraphics
import XCTest
@testable import FTCore

final class FirstFrameScreenDrawnTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
    private let target = FTRect(x: 20, y: 100, width: 200, height: 30)
    private let rows = (0..<4).map { FTRect(x: 20, y: 200 + Double($0) * 60, width: 200, height: 30) }

    private func elements(rows: [FTRect]) -> [ElementInfo] {
        ([target] + rows).enumerated().map { index, frame in
            ElementInfo(ref: index + 1, type: "staticText", identifier: index == 0 ? "msg" : "row_\(index)",
                        label: "見出し \(index)", value: nil, placeholder: nil, enabled: true, frame: frame, depth: 0)
        }
    }

    /// 白地に、`inked` の枠だけ縦縞を描いた 400x800 の絵
    private func png(inked: [FTRect]) throws -> Data {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 800))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for frame in inked {
            for x in stride(from: frame.x, to: frame.x + frame.width, by: 8) {
                ctx.fill(CGRect(x: x, y: 800 - frame.y - frame.height, width: 4, height: frame.height))   // CGContext は左下が原点
            }
        }
        return CheckStateClassifierTests.png(try XCTUnwrap(ctx.makeImage()))
    }

    private func mostDrawn(_ inked: [FTRect], rows: [FTRect]? = nil) throws -> Bool? {
        RenderCollapse.mostTextIsDrawn(pngData: try png(inked: inked), elements: elements(rows: rows ?? self.rows), screen: screen,
                                       keyboard: nil, inkThreshold: 10, minimum: RenderCollapse.minimumTextElements)
    }

    func testMajorityOfTheTextDecides() throws {
        XCTAssertEqual(try mostDrawn(rows), true)
        XCTAssertEqual(try mostDrawn([]), false)
        XCTAssertEqual(try mostDrawn([rows[0], rows[1]]), false, "起動画面のロゴが一部の文字に重なる形")
    }

    func testFewTextElementsSayNothing() throws {
        XCTAssertNil(try mostDrawn([rows[0]], rows: [rows[0]]))
    }

    private func stepNotes(inked: [FTRect], rows: [FTRect]? = nil) async throws -> [StepNote] {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements(rows: rows ?? self.rows)],
                                   screenshots: [try png(inked: inked)])
        let executor = StepExecutor(driver: driver, delegate: FakeVisibilityDelegate(visible: false),
                                    occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.noteAppLaunched()
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "msg"), timeout: 0, occlusionGuard: true))
        guard case .failed = outcome.status else {
            XCTFail("文字の無い対象は赤のまま: \(outcome.status)")
            return outcome.notes
        }
        return outcome.notes
    }

    func testABlankTargetOnADrawnScreenIsNotTheLaunchScreen() async throws {
        let notes = try await stepNotes(inked: rows)
        XCTAssertFalse(notes.contains(.firstFramePending), "\(notes)")
        XCTAssertFalse(notes.contains(.firstFrameTimeout), "\(notes)")
    }

    func testALaunchScreenStillGetsTheGrace() async throws {
        let blank = try await stepNotes(inked: [])
        XCTAssertTrue(blank.contains(.firstFramePending), "\(blank)")
        let logo = try await stepNotes(inked: [rows[1]])
        XCTAssertTrue(logo.contains(.firstFramePending), "\(logo)")
        let fewTexts = try await stepNotes(inked: [rows[0]], rows: [rows[0]])
        XCTAssertTrue(fewTexts.contains(.firstFramePending), "\(fewTexts)")
    }
}
