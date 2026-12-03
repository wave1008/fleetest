// 各シナリオの前の準備(prepareBeforeScenario)として、ソフトキーボードを縮めない設定を書き直す(XCUITest の Return で iOS が true に戻すため。
// ProfileWorkerFactory.keepSoftwareKeyboardShown の doc)。run の入口の2経路の両方が呼ぶこと

import XCTest

final class KeepSoftwareKeyboardWiringTests: XCTestCase {

    func testBothRunPathsReassertTheSoftwareKeyboardBeforeEachScenario() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest")
        for name in ["ProfileRunOrchestrator.swift", "Fleetest.swift"] {
            let source = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
            let start = try XCTUnwrap(source.range(of: "prepareBeforeScenario: { worker in"), name)
            let hook = source[start.upperBound..<(try XCTUnwrap(source.range(of: "},", range: start.upperBound..<source.endIndex), name)).lowerBound]
            XCTAssertTrue(hook.contains("ProfileWorkerFactory.keepSoftwareKeyboardShown(worker: worker)"),
                          "\(name) の各シナリオ前の準備の口がソフトキーボードの設定を書き直していない")
            // 片付けの口に残すと、準備と直列に戻って合間が延びる
            let clear = try XCTUnwrap(source.range(of: "clearResidualSystemAlert: { worker in"), name)
            let clearEnd = try XCTUnwrap(source.range(of: "},", range: clear.upperBound..<source.endIndex), name)
            XCTAssertFalse(source[clear.upperBound..<clearEnd.lowerBound].contains("keepSoftwareKeyboardShown"),
                           "\(name) の clearResidualSystemAlert の口にキーボードの書き直しが残っている")
        }
    }
}
