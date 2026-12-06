// `fleetest api steps` の一覧のコメント。group の中のステップは実行ログ用に comment が group の名前へ置き換わるので、
// 一覧はステップ自身のコメント(ownComment)を出す(全部 group の名前になると、どの手か見分けられない)

import XCTest
import FTCore
@testable import fleetest

final class ApiStepRowsCommentTests: XCTestCase {
    private func step(_ index: Int, _ description: String, comment: String? = nil,
                      group: String? = nil, own: String? = nil) -> ScenarioEvent {
        var e = ScenarioEvent(kind: "step")
        e.index = index; e.description = description; e.comment = comment
        e.group = group; e.ownComment = own
        return e
    }

    func testGroupedStepsShowTheirOwnCommentNotTheGroupName() {
        let rows = ApiSteps.stepRows(from: [
            step(1, ##"tap "#user""##, comment: "ログインする", group: "ログインする", own: "ユーザー欄をタップする"),
            step(2, ##"type "#user" "a""##, comment: "ログインする", group: "ログインする"),
            step(3, ##"tap "#ok""##, comment: "OK をタップする"),
        ], packageRoot: nil)
        XCTAssertEqual(rows.map(\.comment), ["ユーザー欄をタップする", nil, "OK をタップする"])
        XCTAssertNotNil(rows[1].generatedComment, "自身のコメントが無ければ生成した説明で補う")
    }
}
