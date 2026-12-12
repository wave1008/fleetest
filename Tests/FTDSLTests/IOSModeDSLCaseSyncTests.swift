import FTCore
import FTDSL
import XCTest

/// DSL の `FTIOSMode`(マクロがケース名をソースから読む)と FTCore の正本 `IOSMode.dslCaseNames` の一致。
/// 割れると、書けるのにマクロが断る・別の値へ写す(マクロ側の表は DeviceRequirementMacroPinTests が正本と突き合わせる。FTDSL をリンクするのはこのターゲットだけ)
final class IOSModeDSLCaseSyncTests: XCTestCase {
    func testDSLCasesMatchTheCoreTable() {
        let dsl = Dictionary(uniqueKeysWithValues: FTIOSMode.allCases.map { ("\($0)", $0.rawValue) })
        XCTAssertEqual(dsl, IOSMode.dslCaseNames)
        XCTAssertEqual(Set(IOSMode.dslCaseNames.values), IOSMode.all)
    }
}
