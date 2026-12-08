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
}
