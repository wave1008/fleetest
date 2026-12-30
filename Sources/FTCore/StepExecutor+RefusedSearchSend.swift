// StepExecutor+RefusedSearchSend.swift
// 探索の枠つきの送りを in-app ブリッジの容器が断った回(アクセシビリティの scroll が false)を、打ち切る前に本物の指で確かめる。
// 容器は途中でも断ることがある(Flutter の縮むヘッダの下の一覧・横向き)ので、断りだけでは端と言えない

import Foundation

extension StepExecutor {
    /// 断られた送りの軌跡と、その枠を持つステップ(動いたかはこの枠の中で比べる)。
    /// `redirectedTo` = 枠なしの探索が払い直した先の容器(指で動いたら以降の探索の枠にする)
    struct RefusedSearchSend {
        let path: FTSwipePath
        let step: FlowStep
        var redirectedTo: ElementInfo?
    }

    /// 直前の払いが断られ、指で確かめてよい形ならその控え。**指を上へ動かす向きだけ** —— 先頭側の端を指で引くと、引っ張って更新が走る。
    /// タッチの遊び以下の軌跡は指ではタップになるので確かめない。端送りの同じ確かめは `sendToEdge` の `askedByFinger`
    func refusedSearchSend(_ path: FTSwipePath?, finger: FTSwipeDirection, viaXCUITest: Bool, step: FlowStep,
                           redirectedTo: ElementInfo? = nil) -> RefusedSearchSend? {
        guard let path, finger == .up, typeDriver != nil, driver.reachedEdgeOnLastSwipe == true,
              framedSwipeUsesInAppAccessibilityScroll(viaXCUITest: viaXCUITest),
              path.distance > ScrollGeometry.flutterTouchSlopPt else { return nil }
        return RefusedSearchSend(path: path, step: step, redirectedTo: redirectedTo)
    }

    /// 断られたのと同じ軌跡を XCUITest の指で1本払い、中身が動いたかを返す。**動いた回は `pathSwipeFallbackLatched` を立てたまま返す**
    /// (残りの探索も指で送る。呼び手が探索の終わりに戻す = 以後のステップの枠つきの払いへ残さない)
    func confirmRefusedSendByFinger(_ refused: RefusedSearchSend, finger: FTSwipeDirection, in snapshot: SnapshotResponse,
                                    phase: inout PhaseAccumulator) async throws -> (moved: Bool, after: SnapshotResponse) {
        pathSwipeFallbackLatched = true
        var moved = false
        defer { if !moved { pathSwipeFallbackLatched = false } }
        _ = try await swipeWithFallback(finger, intent: .search, path: refused.path, guardingKeyboardIn: snapshot, phase: &phase)
        let after = try await settledSignature(phase: &phase).snapshot
        moved = !SearchContentRegion.sameContent(refused.step, snapshot, after)
        return (moved, after)
    }
}
