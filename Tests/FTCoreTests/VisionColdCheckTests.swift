// 新しいプロセスでの特徴量の確かめ(`VisionColdCheck`)の、子の出力の読み方を固定する。
// 判定が取れないときは死と言わず unavailable(呼び手はこのプロセスで確かめ直す)
import XCTest
@testable import FTCore

final class VisionColdCheckTests: XCTestCase {
    func testAliveVerdictRoundTripsAsExplicitNull() {
        let line = VisionColdCheck.encode(.init(failure: nil))
        XCTAssertEqual(line, #"{"failure":null}"#, "nil も鍵を残して書く(欠けた出力と区別する)")
        XCTAssertEqual(VisionColdCheck.decode(status: 0, output: line + "\n"), .verdict(nil))
    }

    func testDeadVerdictCarriesTheFailure() {
        let line = VisionColdCheck.encode(.init(failure: "two different images produced identical feature prints (distance 0)"))
        XCTAssertEqual(VisionColdCheck.decode(status: 0, output: "noise\n" + line),
                       .verdict("two different images produced identical feature prints (distance 0)"))
    }

    func testNonZeroExitIsUnavailableNotDead() {
        XCTAssertEqual(VisionColdCheck.decode(status: 6, output: #"{"failure":null}"#),
                       .unavailable("the check process exited with status 6"))
    }

    func testOutputWithoutTheVerdictIsUnavailable() {
        XCTAssertEqual(VisionColdCheck.decode(status: 0, output: ""), .unavailable("the check process printed no verdict"))
        XCTAssertEqual(VisionColdCheck.decode(status: 0, output: #"{"other":1}"#),
                       .unavailable("the check process printed no verdict"))
    }

    func testOnlyFleetestStartsTheChild() async {
        XCTAssertTrue(VisionColdCheck.shouldRun(executableName: "fleetest"))
        XCTAssertFalse(VisionColdCheck.shouldRun(executableName: "xctest"))
        XCTAssertFalse(VisionColdCheck.shouldRun(executableName: nil))
        let outcome = await VisionColdCheck.run(executable: URL(fileURLWithPath: "/usr/bin/true"))
        XCTAssertEqual(outcome, .unavailable("not running as fleetest"))
    }
}
