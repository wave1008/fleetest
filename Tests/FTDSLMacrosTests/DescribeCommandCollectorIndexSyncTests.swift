// 収集器が持つ DSL のコマンドの名前(表示の行の候補。マクロは FTCore を引かない)が、コマンドの索引と一致するか(DR-275)

import FTCore
import XCTest
@testable import FTDSLMacros

final class DescribeCommandCollectorIndexSyncTests: XCTestCase {
    func testCommandNamesMatchTheCommandIndex() {
        // `TestLog.directoryForLog` のような型の静的メンバーは文の呼び出しの名前にならない
        let index = Set(DSLCommandIndex.all.map(\.name).filter { !$0.contains(".") })
        XCTAssertGreaterThan(index.count, 100, "索引が空でない")
        XCTAssertEqual(DescribeCommandCollector.commandNames.subtracting(index).sorted(), [], "索引に無い名前(消した・改名したコマンド)")
        XCTAssertEqual(index.subtracting(DescribeCommandCollector.commandNames).sorted(), [], "収集器に無い名前(足したコマンド = 表示の行の候補に載らない)")
    }
}
