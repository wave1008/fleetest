// 起動前の検査で「入っていない」と確定した失敗が、結果 JSON で `app-not-installed` になること。
// **checkFailed は名乗らない** —— 入っているか分からない状態を「入っていない」と書くと、
// 読み手が「端末の準備の問題」と断定してしまう。

import XCTest
@testable import FTBridgeClient
import FTCore

final class LaunchPreflightKindTests: XCTestCase {

    func testNotInstalledDeclaresItsKind() {
        let error = LaunchPreflightError.appNotInstalled(bundleID: "com.example", udid: "UDID")
        XCTAssertEqual(StepFailureKind.of(thrown: error), .appNotInstalled)
    }

    /// 検査そのものが失敗したときは**言えない**(nil)
    func testCheckFailureIsNotClassified() {
        let error = LaunchPreflightError.checkFailed(bundleID: "com.example", detail: "xcrun missing")
        XCTAssertNil(StepFailureKind.of(thrown: error))
    }
}
