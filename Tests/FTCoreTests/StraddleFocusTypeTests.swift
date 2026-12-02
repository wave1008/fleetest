// 縁またぎを危険と言うのは、焦点で中身が動く文字の欄か、中心が容器の外の形だけ(`TapTargetGeometry.focusShiftTypes`)。
// 焦点を取らない部品は、中心が容器の中なら中心のタップがその部品に届く(Apple マップの地図モードのボタンが 2pt はみ出すだけで警告と空振りの寄せが出た)

import XCTest
@testable import FTCore

final class StraddleFocusTypeTests: XCTestCase {
    private let picker = FTRect(x: 8, y: 709, width: 386, height: 153)

    private func tree(_ type: String, _ frame: FTRect) -> (ElementInfo, [ElementInfo]) {
        var container = ElementInfo(ref: 1, type: "scrollView", identifier: "MapStylePicker", label: nil, value: nil,
                                    placeholder: nil, enabled: true, frame: picker, depth: 1)
        container.scrollable = true
        let target = ElementInfo(ref: 2, type: type, identifier: nil, label: "航空写真", value: nil,
                                 placeholder: nil, enabled: true, frame: frame, depth: 2)
        return (target, [container, target])
    }

    /// 実測の形: ボタンが右へ 2pt・上へ 1pt はみ出し、中心は容器の奥
    func testButtonWithItsCentreInsideIsNotStraddling() {
        let (button, elements) = tree("button", FTRect(x: 278, y: 708, width: 118, height: 106))
        XCTAssertNil(TapTargetGeometry.straddlingContainerEdge(button, in: elements))
        XCTAssertNil(TapTargetGeometry.straddleAdvisory(for: button, in: elements, operation: "tap"))
    }

    /// 同じ位置でも文字の欄は焦点で中身が動くので従来どおり
    func testTextFieldAtTheSameSpotStillStraddles() {
        let (field, elements) = tree("textView", FTRect(x: 278, y: 690, width: 118, height: 106))
        XCTAssertNotNil(TapTargetGeometry.straddlingContainerEdge(field, in: elements))
    }

    /// 焦点を取らない部品でも、中心が容器の外なら従来どおり
    func testButtonWithItsCentreOutsideStillStraddles() {
        let (button, elements) = tree("button", FTRect(x: 278, y: 640, width: 118, height: 106))
        XCTAssertNotNil(TapTargetGeometry.straddlingContainerEdge(button, in: elements))
    }

    func testFocusShiftTypesArePinned() {
        XCTAssertEqual(TapTargetGeometry.focusShiftTypes, ["textField", "secureTextField", "searchField", "textView"])
    }
}
