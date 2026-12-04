// OI-552 の測る口: 足跡 `stale-frame` の `rescue` が、救済(staleFrameShowsExpectedText)を撃たなかった理由を事実で残すこと。

import Foundation
import XCTest
@testable import FTCore

final class StaleFrameRescueFactTests: XCTestCase {

    private let element = ElementInfo(ref: 1, type: "staticText", identifier: "msg", label: "x", value: nil,
                                      placeholder: nil, enabled: true,
                                      frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 0)
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func rescueFact(mode: RegionTextGateMode) async -> StepExecutor.StaleRescue {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element]])
        let executor = StepExecutor(driver: driver, delegate: nil, occlusionInkThreshold: 1000,
                                    isAndroid: false, tunables: RunTunables())
        executor.occlusionOCRMode = mode
        var phase = StepExecutor.PhaseAccumulator()
        // 門で断る経路は絵を読まない(空の Data で足りる)
        return await executor.staleFrameShowsExpectedText(Data(), expectedText: "x", element: element,
                                                          screen: screen, phase: &phase)
    }

    func testRefusalReasonsAreRecordedAsFacts() async {
        let off = await rescueFact(mode: .off)
        XCTAssertEqual(off, StepExecutor.StaleRescue(shown: false, fact: "off"))

        RegionText.modelReadyOverrideForTesting = false
        defer { RegionText.modelReadyOverrideForTesting = nil }
        let notReady = await rescueFact(mode: .on)
        XCTAssertEqual(notReady, StepExecutor.StaleRescue(shown: false, fact: "not-ready"))
    }

    func testRefusalOrderAndAbandonedInFlight() {
        XCTAssertEqual(RegionText.shortcutRefusal(mode: .off, ready: false, abandonedInFlight: 1), .off)
        XCTAssertEqual(RegionText.shortcutRefusal(mode: .on, ready: false, abandonedInFlight: 1), .notReady)
        XCTAssertEqual(RegionText.shortcutRefusal(mode: .on, ready: true, abandonedInFlight: 1), .abandonedInFlight)
        XCTAssertEqual(RegionText.ShortcutRefusal.abandonedInFlight.rawValue, "abandoned-in-flight")
        XCTAssertNil(RegionText.shortcutRefusal(mode: .measure, ready: true, abandonedInFlight: 0))
    }

    /// 両方の `stale-frame` の記録点が `rescue` を書く(書き忘れ = 測る口が黙って消える)
    func testBothStaleFrameTraceSitesWriteTheRescueFact() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore/StepExecutor+VisibilityPipeline.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let sites = text.components(separatedBy: "trace(.staleFrame, facts: [\"at\": \"").dropFirst()
        XCTAssertEqual(sites.count, 2)
        for site in sites { XCTAssertTrue(String(site.prefix(300)).contains("\"rescue\": rescue.fact")) }
    }
}
