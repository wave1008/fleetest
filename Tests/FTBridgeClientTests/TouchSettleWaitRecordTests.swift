// ランナーが申告する「押す前に画面が止まるのを待った時間」(OKResponse.stableWaitMs)を、ステップの足跡へ写すこと

import FTCore
import XCTest
@testable import FTBridgeClient

final class TouchSettleWaitRecordTests: XCTestCase {
    func testTheReportedWaitBecomesATraceEntry() async throws {
        let waited = try JSONDecoder().decode(OKResponse.self, from: Data(#"{"ok":true,"stableWaitMs":1240}"#.utf8))
        let plain = try JSONDecoder().decode(OKResponse.self, from: Data(#"{"ok":true}"#.utf8))
        let entries = await StepTraceSink.collecting {
            BridgeClient.recordSettleWait(waited)
            BridgeClient.recordSettleWait(plain)
        }.items
        XCTAssertEqual(entries.map(\.stage), [.touchSettleWait])
        XCTAssertEqual(entries.first?.facts["ms"], "1240")
    }

    /// 押す操作(タップの ref・座標、ダブルタップ、長押しの ref・座標)が全部写す
    func testEveryTouchRecordsIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/BridgeClient+Gestures.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "Self.recordSettleWait(res)").count - 1, 5)
    }
}
