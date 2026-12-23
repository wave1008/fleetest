// BackGestureVerdict: 戻る身振りが「無い」と言うのは、仕組みが見つかって全部オフのときだけ(DR-294)。
// 事実の組は iOS 27.2 の E2EY の最初の画面と1画面進んだ後で lldb から読んだもの(BackGestureVerdict.swift の冒頭)

import XCTest
@testable import FTCore

final class BackGestureVerdictTests: XCTestCase {
    private typealias Facts = BackGestureFactsResponse

    func testComposeRecognizerDecidesBothWays() {
        // CMP: スタック無し・左端の自前の認識器だけ(根で enabled 0、進むと 1)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [], leftEdgeRecognizers: [.init(enabled: false, stack: nil)], flutterSurface: false)), .absent)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [], leftEdgeRecognizers: [.init(enabled: true, stack: nil)], flutterSurface: false)), .present)
    }

    func testNativeStackDepthDecidesEvenWithItsOwnEnabledRecognizers() {
        // RN(native-stack): スタックと同じ delegate の認識器は根でも enabled。深さで決まる
        let owned: [Facts.EdgeRecognizer] = [.init(enabled: true, stack: 0), .init(enabled: true, stack: 0)]
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 1, popEnabled: true)], leftEdgeRecognizers: owned, flutterSurface: false)), .absent)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 2, popEnabled: true)], leftEdgeRecognizers: owned, flutterSurface: false)), .present)
        // SwiftUI: スタックだけ
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 1, popEnabled: true)], leftEdgeRecognizers: [], flutterSurface: false)), .absent)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 2, popEnabled: true)], leftEdgeRecognizers: [], flutterSurface: false)), .present)
    }

    func testDisabledPopOnADeepStackIsNotAGesture() {
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 3, popEnabled: false)], leftEdgeRecognizers: [], flutterSurface: false)), .absent)
    }

    /// どれか1つでも戻れる仕組みがあれば present(根のスタックの横に、戻れる別のスタック・結び付かない有効な認識器)
    func testAnyLiveMechanismWins() {
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 1, popEnabled: true), .init(depth: 2, popEnabled: true)],
                                                      leftEdgeRecognizers: [], flutterSurface: false)), .present)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 1, popEnabled: true)],
                                                      leftEdgeRecognizers: [.init(enabled: true, stack: nil)], flutterSurface: false)), .present)
        // 範囲外の添字は結び付かない扱い
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 1, popEnabled: true)],
                                                      leftEdgeRecognizers: [.init(enabled: true, stack: 5)], flutterSurface: false)), .present)
    }

    /// 仕組みが見つからない・Flutter・申告なしは言えない(撃つ側)
    func testUnknownWithoutPositiveEvidence() {
        XCTAssertEqual(BackGestureVerdict.judge(nil), .unknown)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [], leftEdgeRecognizers: [], flutterSurface: false)), .unknown)
        XCTAssertEqual(BackGestureVerdict.judge(Facts(stacks: [.init(depth: 1, popEnabled: true)], leftEdgeRecognizers: [], flutterSurface: true)), .unknown)
    }

    func testStackRootNeedsAStackAndEveryStackAtDepthOne() {
        func facts(_ depths: [Int], flutter: Bool = false) -> BackGestureFactsResponse {
            BackGestureFactsResponse(stacks: depths.map { .init(depth: $0, popEnabled: false) },
                                     leftEdgeRecognizers: [], flutterSurface: flutter)
        }
        XCTAssertTrue(BackGestureVerdict.isAtStackRoot(facts([1])))
        XCTAssertTrue(BackGestureVerdict.isAtStackRoot(facts([1, 1])))
        XCTAssertFalse(BackGestureVerdict.isAtStackRoot(facts([1, 2])), "pop の身振りが無効でも戻るボタンは押せる")
        XCTAssertFalse(BackGestureVerdict.isAtStackRoot(facts([])), "積みが無い = 自前の戻るボタン")
        XCTAssertFalse(BackGestureVerdict.isAtStackRoot(facts([1], flutter: true)))
        XCTAssertFalse(BackGestureVerdict.isAtStackRoot(nil))
    }

    /// 根の画面に自前の BackButton を置くアプリでは押す(in-app の木にも在る)。読めていない木では「無い」と言わない
    func testLacksBackButtonReadsTheInAppTree() {
        func tree(_ elements: [(type: String, id: String)]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: elements.enumerated().map { index, e in
                                 ElementInfo(ref: index, type: e.type, identifier: e.id, label: nil, value: nil,
                                             placeholder: nil, enabled: true,
                                             frame: FTRect(x: 0, y: 50, width: 44, height: 44), depth: 1)
                             }, truncatedCount: 0)
        }
        XCTAssertTrue(BackGestureVerdict.lacksBackButton(tree([("button", "home")])))
        XCTAssertTrue(BackGestureVerdict.lacksBackButton(tree([("image", "BackButton")])))
        XCTAssertFalse(BackGestureVerdict.lacksBackButton(tree([("button", "home"), ("button", "BackButton")])))
        XCTAssertFalse(BackGestureVerdict.lacksBackButton(tree([])))
    }
}
