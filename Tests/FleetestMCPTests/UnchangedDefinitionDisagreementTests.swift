// ft_batch の「画面が変わらなかった」の2定義(`ContentSignature.same` / `looksUnchanged` の要素部分)が
// 食い違った前後の木の組を記録する行(`MCPServer.unchangedDefinitionDisagreement`)。

import XCTest
import FTCore
@testable import fleetest_mcp

private func element(ref: Int, enabled: Bool = true,
                     frame: FTRect = FTRect(x: 0, y: 0, width: 100, height: 40)) -> ElementInfo {
    ElementInfo(ref: ref, type: "button", identifier: "ok", label: "OK", value: nil,
                placeholder: nil, enabled: enabled, frame: frame, depth: 1)
}

final class UnchangedDefinitionDisagreementTests: XCTestCase {
    func testAgreementWritesNothing() {
        let tree = [element(ref: 1)]
        XCTAssertNil(MCPServer.unchangedDefinitionDisagreement(step: 1, before: tree, after: tree))
        XCTAssertNil(MCPServer.unchangedDefinitionDisagreement(
            step: 1, before: tree, after: [element(ref: 1, frame: FTRect(x: 0, y: 0, width: 100, height: 99))]))
    }

    /// 番号の振り直しだけの違いは食い違いではない(他の違いがあれば ref が違っていても記録する)
    func testRenumberedRefsAloneWriteNothing() throws {
        XCTAssertNil(MCPServer.unchangedDefinitionDisagreement(
            step: 1, before: [element(ref: 1)], after: [element(ref: 101)]))
        let line = try XCTUnwrap(MCPServer.unchangedDefinitionDisagreement(
            step: 1, before: [element(ref: 1)], after: [element(ref: 101, enabled: false)]))
        XCTAssertTrue(line.contains("ContentSignature.same=false looksUnchanged(elements)=true"), line)
    }

    /// enabled だけが変わった: `ContentSignature` は変化、`looksUnchanged` は enabled を見ないので同じ
    func testEnabledOnlyChangeIsRecorded() throws {
        let line = try XCTUnwrap(MCPServer.unchangedDefinitionDisagreement(
            step: 3, before: [element(ref: 1)], after: [element(ref: 1, enabled: false)]))
        XCTAssertTrue(line.contains("step 3"), line)
        XCTAssertTrue(line.contains("ContentSignature.same=false looksUnchanged(elements)=true"), line)
        XCTAssertTrue(line.contains("before=1@"), line)
    }

    /// 1pt 未満の frame の揺れ: `ContentSignature` は整数に丸めて同じ、`looksUnchanged` は変化
    func testSubPointFrameJitterIsRecorded() throws {
        let line = try XCTUnwrap(MCPServer.unchangedDefinitionDisagreement(
            step: 2, before: [element(ref: 1)],
            after: [element(ref: 1, frame: FTRect(x: 0.4, y: 0, width: 100, height: 40))]))
        XCTAssertTrue(line.contains("ContentSignature.same=true looksUnchanged(elements)=false"), line)
    }
}
