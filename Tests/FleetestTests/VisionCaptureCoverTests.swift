// `fleetest vision capture` は覆われた要素を見本にしない(MCP の ft_capture_element と同じ判定)

import FTCore
import XCTest
@testable import fleetest

final class VisionCaptureCoverTests: XCTestCase {
    private func element(_ ref: Int, _ id: String, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: 17)
    }

    func testACoveredElementIsRefused() {
        let screen = FTRect(x: 0, y: 0, width: 390, height: 844)
        let target = element(1, "target", FTRect(x: 20, y: 700, width: 100, height: 40))
        let cover = element(2, "cover", FTRect(x: 0, y: 600, width: 390, height: 244))
        XCTAssertNotNil(VisionCapture.coverRefusal(selector: "#target", subject: target, in: [target, cover],
                                                   screen: screen, isAndroid: false))
        XCTAssertNil(VisionCapture.coverRefusal(selector: "#target", subject: target, in: [target],
                                                screen: screen, isAndroid: false))
    }

    func testCaptureChecksTheCoverAndCropsTheSharedPart() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/fleetest/VisionCommands.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("Self.coverRefusal(selector: selector, subject: parts.subject"))
        XCTAssertTrue(source.contains("frame: parts.crop.frame"))
    }
}
