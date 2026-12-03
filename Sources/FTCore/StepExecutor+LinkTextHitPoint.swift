import Foundation

// 折り返した文中リンクの押す点。木の子の枠は行ごとの矩形を持たず(2行なら外接矩形)、中心が行間に落ちて別の物を押す。
// XCTest が押す点(hitPoint)は字の上に来る(iOS の AX 文字サイズで実測: 中心は link=none・hitPoint は効いた。DR-257)
extension StepExecutor {
    static let linkHitPointNote = " (the point XCTest presses, away from the centre of its frame: the text may wrap over several lines)"
    static let linkCentreNote = " (the centre of its frame)"

    /// XCUITest に子の押す点を聞き、使える点だけ返す = 子の枠の中で、中心から離れている(中心と同じなら nil = 中心を押す)・
    /// 押せると答えた点。`elements` は `child` が属する XCUITest の木
    static func linkHitPoint(child: ElementInfo, in elements: [ElementInfo], via xcuitest: AppDriver) async -> (x: Double, y: Double)? {
        let detail = await xcuitest.hitTestWithPoint(query: HitTestQuery(child))
        return TapTargetGeometry.hitPointAwayFromCentre(detail, target: child, in: elements)
    }
}
