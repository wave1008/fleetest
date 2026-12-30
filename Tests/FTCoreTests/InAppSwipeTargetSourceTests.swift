// in-app の払いの宛先の選び方(dylib は swift test でリンクされないので、順序だけをソース走査で守る)

import XCTest

final class InAppSwipeTargetSourceTests: XCTestCase {

    private func targetBody() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let start = try XCTUnwrap(src.range(of: "private static func target(_ scrollViews: [UIScrollView]"))
        return String(src[start.upperBound...].prefix(3000))
    }

    /// 指の点の鎖(hitTest の祖先)にスクロールビューが居れば、鎖の外の余地のある容器(シートの裏の一覧)へ回さない
    func testSwipeStaysOnTheHitChainWhenItHasAScrollView() throws {
        let body = try targetBody()
        let hit = try XCTUnwrap(body.range(of: "window.hitTest(point, with: nil)"))
        let stop = try XCTUnwrap(body.range(of: "if chainHasScrollView { return nil }"), "鎖の中に余地が無いとき端と言わず鎖の外へ回している")
        let fallback = try XCTUnwrap(body.range(of: "return containing.min("))
        XCTAssertLessThan(hit.lowerBound, stop.lowerBound)
        XCTAssertLessThan(stop.lowerBound, fallback.lowerBound, "最小の面積へ落ちる前に鎖で止める")
    }

    /// 書いた位置が戻されて何も動かなかった払いは 200 の no-op でなく 501(XCUITest へ)。
    /// 余地の無い払い(端)は 200 のまま・他が動いた回は回さない
    func testRejectedOffsetWriteIsHandedToXCUITestOnlyWhenNothingMoved() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppBridge.swift"), encoding: .utf8)
        let noTarget = try XCTUnwrap(src.range(of: "guard let scrollView = Self.target(scrollViews"))
        let write = try XCTUnwrap(src.range(of: "Self.scroll(scrollView, direction: req.direction",
                                            range: noTarget.upperBound..<src.endIndex))
        let check = try XCTUnwrap(src.range(
            of: "if scrollView.contentOffset == offsetBefore, Self.scrollGeometry(in: window) == geometryBefore {",
            range: write.upperBound..<src.endIndex), "戻された書き込みの確かめが無い、または他の動きを見ていない")
        XCTAssertTrue(src[check.upperBound...].prefix(120).contains("throw InAppError(501"))
        // 余地の無い払いの枝(guard の else)だけを見る。枝の後の 501 は、余地のある払いを動かす前に指へ回すもの
        let edge = try XCTUnwrap(src.range(of: "\n                return false\n            }\n", range: noTarget.upperBound..<write.lowerBound))
        let branch = src[noTarget.upperBound..<edge.lowerBound]
        XCTAssertFalse(branch.contains("InAppError"), "余地の無い払い(端)を断っている")
        XCTAssertTrue(branch.contains("atEdge = req.edge == true"))
        // 逆の向きに動く一覧がある(= 端に着いている)回は、どの理由でも断らない
        XCTAssertEqual(branch.components(separatedBy: "throw ").count, branch.components(separatedBy: "if ended == nil, let ").count,
                       "端に着いているだけの払いを断っている")
        let finger = try XCTUnwrap(src.range(of: "if SwiftUIScrollFinger.isRequired(", range: noTarget.upperBound..<src.endIndex))
        XCTAssertGreaterThan(finger.lowerBound, edge.lowerBound, "余地を見る前に指へ回している")
        XCTAssertLessThan(finger.lowerBound, write.lowerBound, "動かした後に指へ回している")
    }
}
