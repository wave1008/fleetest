// repeatWhileCanSelect も ifCanSelect と同じく、モーダルの陰で見つからなかった読み(`outcome.behindModal`)を記録の notes に写す。
// 実機の読みは要るので、配線をソースで固定する(ifCanSelect の写しと同じ形が repeatWhileCanSelectImpl にもあること)

import XCTest

final class RepeatWhileCanSelectBehindModalTests: XCTestCase {
    func testRepeatWhileCanSelectCarriesTheBehindModalNote() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        guard let start = source.range(of: "private func repeatWhileCanSelectImpl("),
              let end = source.range(of: "// MARK: - 共通ステップ・ライフサイクル", range: start.upperBound..<source.endIndex) else {
            return XCTFail("repeatWhileCanSelectImpl が見つからない")
        }
        let body = String(source[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(body.contains("behindModal = outcome.behindModal"), "最後の読みの behindModal を控える")
        XCTAssertTrue(body.contains("[behindModal, onOtherApp].compactMap { $0 }"), "notes へ写す(`absence-behind-modal`)")
        XCTAssertTrue(body.contains("behindModal?.text"), "shownNote にも出す")
    }
}
