// リモート実行の打ち切り時間の見積りに渡す本数。確定しない指定は 0(上限を掛けない)

import XCTest
@testable import FTCore
@testable import fleetest

final class RemoteTimeoutScenarioCountTests: XCTestCase {
    private func count(_ scenarios: [String], folders: [String] = []) -> Int {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("NoSuchProject-\(UUID().uuidString)")
        return RemoteRunDispatcher.timeoutScenarioCount(
            project: TestProject(name: "P", rootURL: root), profile: "p", overrides: [:],
            scenarios: scenarios, folders: folders, variantNames: [])
    }

    func testOnlyExactScenarioIDsAreCounted() {
        XCTAssertEqual(count(["A.S0010", "A.S0020"]), 2)
        XCTAssertEqual(count(["A"]), 0, "クラス名は何本でも1語")
        XCTAssertEqual(count(["A.S0010", "B"]), 0)
        XCTAssertEqual(count(["A.S0010"], folders: ["smoke"]), 0)
        XCTAssertEqual(count([]), 0)
    }
}
