import XCTest
@testable import FTBridgeClient
import FTCore

/// レポートの日本語の文(ScenarioReportText)が、英語の文と同じ事実の集合を持っていること
final class ScenarioReportTextTests: XCTestCase {
    func testEverySystemProcessHasAJapaneseRole() {
        XCTAssertEqual(Set(ScenarioReportText.systemProcessRole.keys),
                       Set(SimulatorCrashReport.screenSystemProcesses.map(\.file)),
                       "SimulatorCrashReport.screenSystemProcesses を足したら ScenarioReportText.systemProcessRole にも足す")
    }

    func testJapaneseSystemCrashNoticeCountsEachProcessAndSpansTheTimes() throws {
        let gmt = try XCTUnwrap(TimeZone(identifier: "GMT"))
        let crashes = [
            SimulatorCrashReport.SystemCrash(name: "SpringBoard", time: Date(timeIntervalSince1970: 0), path: "/a.ips"),
            SimulatorCrashReport.SystemCrash(name: "SpringBoard", time: Date(timeIntervalSince1970: 60), path: "/b.ips"),
        ]
        let notice = try XCTUnwrap(SimulatorCrashReport.systemCrashNoticeJapanese(crashes, timeZone: gmt))
        XCTAssertTrue(notice.contains("SpringBoard 2 回(起き直す間はアプリが背景に回る)"), notice)
        XCTAssertTrue(notice.contains("00:00:00〜00:01:00"), notice)
        XCTAssertTrue(notice.contains("最新の報告: /b.ips"), notice)
        XCTAssertNil(SimulatorCrashReport.systemCrashNoticeJapanese([]))
    }
}
