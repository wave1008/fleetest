import XCTest
@testable import FTCore

/// 画面の端からはみ出した対象でも、画面規模の容器を覆いと言わないこと(画面規模の門だけは画面に描かれている部分で包むかを見る)。
/// 座標は Apple マップの「時間とオプション」の実測(行 y=831..883 が画面 874 を越え、#Toolbar を覆いと名指しした)
final class OffscreenOverhangContainerTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func node(_ ref: Int, _ type: String, _ id: String?, _ label: String?,
                      _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: 5)
    }

    func testScreenScaleContainerIsNotAnOccluderOfARowOverhangingTheScreenBottom() {
        let row = node(2829, "button", "SingleSelectPickerPreferencesRow", "現金運賃", 16, 831, 370, 52)
        let toolbar = node(2834, "toolbar", "Toolbar", "ツールバー", 0, 62, 402, 812)
        XCTAssertNil(OcclusionGeometry.occluder(of: row, in: [row, toolbar], screen: screen))
    }

    /// 画面の中の部分を包まない相手(小さなバー)は、はみ出していても今までどおり覆い
    func testSmallBarOverTheDrawnPartStillCovers() {
        let row = node(2829, "button", "SingleSelectPickerPreferencesRow", "現金運賃", 16, 831, 370, 52)
        let bar = node(2834, "toolbar", "Toolbar", "ツールバー", 0, 840, 402, 34)
        XCTAssertEqual(OcclusionGeometry.occluder(of: row, in: [row, bar], screen: screen)?.ref, 2834)
    }

    /// 画面の中の部分を丸ごと包むタブバーでも、中に同じ帯を包む背景があっても覆い ——
    /// 外枠の推定(内側の入れ物)は行の矩形全体で見る(描かれた細い帯で見ると背景が内側の入れ物に化ける)
    func testTabBarWrappingOnlyTheDrawnPartStillCoversEvenWithAnInnerBackground() {
        let row = node(11, "button", "Row", "行", 16, 840, 370, 50)
        let tabBar = node(20, "tabBar", "TabBar", "タブバー", 0, 820, 402, 54)
        let background = node(21, "other", nil, nil, 0, 825, 402, 49)
        XCTAssertEqual(OcclusionGeometry.occluder(of: row, in: [row, tabBar, background], screen: screen)?.ref, 20)
    }

    /// 画面規模でも、画面の中の部分を包まない(下端が行の途中で切れる)相手は覆い —— 面積の門へ落とさない
    func testScreenScaleSheetCuttingAcrossTheDrawnPartStillCovers() {
        let row = node(2829, "button", "SingleSelectPickerPreferencesRow", "現金運賃", 16, 831, 370, 52)
        let sheet = node(2834, "other", "Sheet", "シート", 0, 0, 402, 860)
        XCTAssertEqual(OcclusionGeometry.occluder(of: row, in: [row, sheet], screen: screen)?.ref, 2834)
    }
}
