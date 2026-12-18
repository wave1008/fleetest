// 止まった呼び出しの記録と、ft_status が FM を呼ばないこと(2026-10-11: ft_status が FM の実呼び出しで2分以上止まった)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class SlowCallWatchdogTests: XCTestCase {

    /// 記録し始めるまでの秒(正常な最長 25 秒の2倍強)。値はリテラルで固定する
    func testTheReportThresholdIsPinned() {
        XCTAssertEqual(SlowCallWatchdog.reportAfterSeconds, 60)
        XCTAssertEqual(SlowCallWatchdog.shortestReportedPhaseSeconds, 0.1)
    }

    /// 記録にはツール名・いまの段階が載り、呼び出しが終われば消える
    func testTheReportNamesTheToolAndThePhaseAndEndsWithTheCall() {
        let callID = 987_654
        let watchdog = SlowCallWatchdog.start(callID: callID, tool: "ft_status")
        MCPServer.$currentCallID.withValue(callID) {
            SlowCallWatchdog.mark("resolving the device's bridge")
        }
        let line = SlowCallWatchdog.report(callID: callID, now: Date().addingTimeInterval(61))
        XCTAssertTrue(line?.contains("ft_status") == true, line ?? "nil")
        XCTAssertTrue(line?.contains("phase: resolving the device's bridge") == true, line ?? "nil")
        XCTAssertTrue(line?.contains("bridge requests in flight") == true, line ?? "nil")
        watchdog.finish()
        XCTAssertNil(SlowCallWatchdog.report(callID: callID, now: Date()))
    }

    /// 入れ子の段階を抜けたら外側の段階へ戻る(ドライバの解決の後に「解決中」が残らない)
    func testANestedPhaseRestoresTheOuterOne() async {
        let callID = 987_655
        let watchdog = SlowCallWatchdog.start(callID: callID, tool: "ft_tap")
        defer { watchdog.finish() }
        await MCPServer.$currentCallID.withValue(callID) {
            SlowCallWatchdog.mark("running ft_tap")
            await SlowCallWatchdog.marking("resolving the device's bridge") {}
        }
        XCTAssertTrue(SlowCallWatchdog.report(callID: callID, now: Date())?.contains("phase: running ft_tap") == true)
    }

    /// 段の名前の差し替えは区切らない: 差し替える前からの所要ごと新しい名前に積み、古い名前は内訳に残らない
    func testRenamingTheCurrentPhaseCarriesItsTimeUnderTheNewName() {
        let callID = 987_656
        let watchdog = SlowCallWatchdog.start(callID: callID, tool: "ft_scroll_to")
        defer { watchdog.finish() }
        let phases = MCPServer.$currentCallID.withValue(callID) { () -> [String] in
            SlowCallWatchdog.mark("scroll search")
            SlowCallWatchdog.renameCurrentPhase("scroll search (3 swipes)")
            return SlowCallWatchdog.breakdown(now: Date().addingTimeInterval(1), minimumSeconds: 0).map(\.phase)
        }
        XCTAssertTrue(phases.contains("scroll search (3 swipes)"), "\(phases)")
        XCTAssertFalse(phases.contains("scroll search"), "\(phases)")
    }

    /// ft_scroll_to の段の名前にスワイプと逆走査のドラッグの本数を添える(読めない回は名前を変えない)
    func testScrollPhaseNameCarriesTheSwipeAndSlowDragCounts() {
        XCTAssertEqual(MCPServer.scrollPhaseName("sheet rescue: searching again",
                                                 StepOutcome(status: .failed("not found"), scrollSwipes: 7, slowDrags: 2)),
                       "sheet rescue: searching again (7 swipes, 2 slow drags)")
        XCTAssertEqual(MCPServer.scrollPhaseName("scroll search", StepOutcome(status: .passed, scrollSwipes: 1, slowDrags: 0)),
                       "scroll search (1 swipe)")
        XCTAssertEqual(MCPServer.scrollPhaseName("scroll search", StepOutcome(status: .passed)), "scroll search")
    }

    /// ft_scroll_to の2つの探索(最初の探索・シート救済の探し直し)は、どちらも実行の直後に本数を段の名前へ載せる
    /// (配線を外すと記録から本数が黙って消える。名前を作る関数の単体テストでは捕まらない)
    func testBothScrollSearchesPutTheirCountsIntoThePhaseName() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp/MCPServer+ScrollTools.swift")
        let code = try String(contentsOf: url, encoding: .utf8)
        for phase in ["scroll search", "sheet rescue: searching again"] {
            let mark = try XCTUnwrap(code.range(of: "SlowCallWatchdog.mark(\"\(phase)\")"), "段の印 \(phase) が見つからない")
            let rest = code[mark.upperBound...]
            let execute = try XCTUnwrap(rest.range(of: ".execute(step)"), "\(phase) の探索の実行が見つからない")
            let nextLine = rest[execute.upperBound...].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first ?? ""
            XCTAssertTrue(nextLine.contains("SlowCallWatchdog.renameCurrentPhase(Self.scrollPhaseName(\"\(phase)\", outcome))"),
                          "\(phase) の探索の直後に本数を段の名前へ載せていない: \(nextLine)")
        }
    }

    /// **ft_status は FM を呼ばない**(台帳を読むだけ)。MCP のソースに FM の実呼び出しの口が出たら落とす
    /// (ft_doctor は FMDoctor 経由で呼ぶ = 実呼び出しで確かめるのが役目)
    func testTheMCPServerNeverProbesFMOutsideTheDoctor() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 10, "走査が Sources/fleetest-mcp に届いていない")
        var offenders: [String] = []
        for file in files {
            let code = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            for line in code where line.contains("FMLivenessProbe.refresh") || line.contains("FMLivenessProbe.probeOnce") {
                offenders.append("\(file.lastPathComponent): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertEqual(offenders, [])
    }
}
