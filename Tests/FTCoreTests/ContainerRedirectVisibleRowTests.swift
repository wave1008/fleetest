// 一覧の枠が画面全体と申告される木(XCUITest の Compose)で、払い直しの始点を見えている行へ移す。
// 破ると: 横向きの隠れるバーの画面で `scroll: .up` の払いが見出しに落ち、1本も動かず「見つからない」になる(E2EY-CMP)

import XCTest
@testable import FTCore

final class ContainerRedirectVisibleRowTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 874, height: 402)

    private func el(_ ref: Int, _ type: String, _ label: String?, _ f: FTRect, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true, frame: f,
                    depth: depth, scrollable: type == "scrollView" ? true : nil)
    }
    /// 失敗時の木の要る所。窓の外へ出た 40・41 は文字が消えている
    private func tree(list: FTRect? = nil, top: String? = nil, middle: String? = "行 H43") -> SnapshotResponse {
        let elements = [el(1, "scrollView", nil, list ?? screen, depth: 0),
                        el(2, "staticText", "hide=row_h_44", FTRect(x: 78, y: 90, width: 123, height: 24)),
                        el(3, "button", nil, FTRect(x: 62, y: -10, width: 750, height: 56)),
                        el(4, "button", top, FTRect(x: 62, y: 46, width: 750, height: 56)),
                        el(5, "button", "行 H42", FTRect(x: 62, y: 124, width: 750, height: 27)),
                        el(6, "button", middle, FTRect(x: 62, y: 151, width: 750, height: 56))]
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
    private let down = FTSwipePath(fromX: 437, fromY: 100.5, toX: 437, toY: 301.5)

    private func moved(_ path: FTSwipePath, _ snapshot: SnapshotResponse) -> FTSwipePath? {
        ContainerRedirect.startingOnVisibleRow(path, container: snapshot.elements[0], in: snapshot)
    }

    func testTheStartMovesToTheVisibleRowInTheMiddle() throws {
        let path = try XCTUnwrap(moved(down, tree()))
        XCTAssertEqual(path.fromY, 201)
        XCTAssertEqual(path.toY, 301.5)
    }

    func testItStaysWithoutMaterialInTheTree() {
        XCTAssertNil(moved(down, tree(top: "行 H41")), "始点に見えている行がある")
        XCTAssertNil(moved(down, tree(middle: nil)), "中ほどに見えている行が無い")
        XCTAssertNil(moved(down, tree(list: FTRect(x: 0, y: 125, width: 874, height: 277))), "枠が固定領域を除いている(SwiftUI・RN)")
        XCTAssertNil(moved(FTSwipePath(fromX: 100, fromY: 201, toX: 700, toY: 201), tree()), "横の払い")
    }
}
