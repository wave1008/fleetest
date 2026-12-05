// DeclaredVisibleFrame(XCUITest ランナーが申告する祖先で切った可視域)の読み方と、最後の手段の矩形と、ランナーが送るかの決め方。
// 値は iOS 27.2 Simulator の xcuitest モードで採った生の木(E2EX-CMP のホーム・横向きのメニュー・SUT Store の住所の保存の形)

import XCTest
@testable import FTCore

final class DeclaredVisibleFrameTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func el(_ ref: Int, _ type: String, _ id: String?, _ f: FTRect, depth: Int, visible: FTRect? = nil,
                    scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: f, depth: depth, scrollable: scrollable, visibleFrame: visible)
    }

    /// XCUITest の CMP の形: 容器は全画面の scrollView だけ
    private func cmpTree(_ target: ElementInfo) -> [ElementInfo] {
        [el(1, "scrollView", nil, screen, depth: 0, scrollable: true), target]
    }

    // MARK: - partial

    func testPartialIsNilWithoutDeclarationOrWhenFullyClipped() {
        XCTAssertNil(DeclaredVisibleFrame.partial(el(2, "button", "a", FTRect(x: 0, y: 798, width: 402, height: 48), depth: 1)))
        XCTAssertNil(DeclaredVisibleFrame.partial(el(2, "button", "a", FTRect(x: 0, y: 854, width: 402, height: 56), depth: 1,
                                                     visible: FTRect(x: 0, y: 854, width: 0, height: 0))))
        XCTAssertNil(DeclaredVisibleFrame.partial(el(2, "button", "a", FTRect(x: 0, y: 102, width: 402, height: 24), depth: 1,
                                                     visible: FTRect(x: 0, y: 126, width: 402, height: 0))))
    }

    // MARK: - lastResortTapRect(中心を押すしかなくなったときだけ)

    /// 中心が可視域の外(保存ボタンの下半分が容器の下端で切れた形)= 可視域
    func testLastResortFiresWhenCentreIsOutsideTheDeclaredVisiblePart() {
        let save = el(2, "button", "btn_save", FTRect(x: 16, y: 789, width: 370, height: 48), depth: 1,
                      visible: FTRect(x: 16, y: 789, width: 370, height: 17))
        XCTAssertEqual(DeclaredVisibleFrame.lastResortTapRect(for: save, scale: 1), FTRect(x: 16, y: 789, width: 370, height: 17))
        XCTAssertNil(DeclaredVisibleFrame.lastResortTapRect(for: save, scale: 3), "床は木の単位へ換算(Android の px)")
    }

    /// 中心が可視域の中(`#nav_chips` 48 → 42)・申告なし・床未満の帯(切り取らない親からはみ出したバッジもこう見える)・丸ごと切られた = nil
    func testLastResortStaysSilentOtherwise() {
        let chips = el(2, "button", "nav_chips", FTRect(x: 0, y: 798, width: 402, height: 48), depth: 1,
                       visible: FTRect(x: 0, y: 798, width: 402, height: 42))
        XCTAssertNil(DeclaredVisibleFrame.lastResortTapRect(for: chips, scale: 1))
        XCTAssertNil(DeclaredVisibleFrame.lastResortTapRect(
            for: el(2, "button", "a", FTRect(x: 16, y: 789, width: 370, height: 48), depth: 1), scale: 1))
        let badge = el(2, "button", "badge", FTRect(x: 300, y: 96, width: 24, height: 24), depth: 1,
                       visible: FTRect(x: 300, y: 116, width: 24, height: 4))
        XCTAssertNil(DeclaredVisibleFrame.lastResortTapRect(for: badge, scale: 1))
        let gone = el(2, "button", "nav_search", FTRect(x: 0, y: 854, width: 402, height: 56), depth: 1,
                      visible: FTRect(x: 0, y: 854, width: 0, height: 0))
        XCTAssertNil(DeclaredVisibleFrame.lastResortTapRect(for: gone, scale: 1))
    }

    /// 容器の推測(`visibleTapRect` / `thinVisibleSliver`)は申告を読まない = 覆いと当たり点の確かめの門を申告で動かさない
    func testInferenceIgnoresTheDeclaration() {
        let save = el(2, "button", "btn_save", FTRect(x: 16, y: 789, width: 370, height: 48), depth: 1,
                      visible: FTRect(x: 16, y: 789, width: 370, height: 17))
        XCTAssertNil(TapTargetGeometry.visibleTapRect(for: save, in: cmpTree(save)))
        let sliver = el(2, "button", "btn_save", FTRect(x: 16, y: 789, width: 370, height: 48), depth: 1,
                        visible: FTRect(x: 16, y: 789, width: 370, height: 4))
        XCTAssertNil(TapTargetGeometry.thinVisibleSliver(for: sliver, in: cmpTree(sliver)))
    }

    // MARK: - ランナーが送るか(RunnerVisibleFrame)

    func testToleranceIsPinned() {
        XCTAssertEqual(BridgeCoordinateTapTarget.clipTolerance, 0.5)
    }

    func testRunnerReportsOnlyAncestorClipsBeyondTheTolerance() {
        let scr = CGRect(x: 0, y: 0, width: 402, height: 874)
        let f = CGRect(x: 0, y: 798, width: 402, height: 48)
        // 祖先で切れた = 送る
        XCTAssertEqual(RunnerVisibleFrame.report(read: CGRect(x: 0, y: 798, width: 402, height: 42), frame: f, screen: scr),
                       FTRect(x: 0, y: 798, width: 402, height: 42))
        // 閾値以内の差・同じ枠 = 送らない
        XCTAssertNil(RunnerVisibleFrame.report(read: CGRect(x: 0, y: 798, width: 402, height: 47.6), frame: f, screen: scr))
        XCTAssertNil(RunnerVisibleFrame.report(read: f, frame: f, screen: scr))
        XCTAssertNotNil(RunnerVisibleFrame.report(read: CGRect(x: 0, y: 798, width: 402, height: 47.4), frame: f, screen: scr))
        // 画面の縁だけで切れた(可視域 = 画面で切った枠)= 送らない
        let past = CGRect(x: 0, y: 850, width: 402, height: 48)
        XCTAssertNil(RunnerVisibleFrame.report(read: CGRect(x: 0, y: 850, width: 402, height: 24), frame: past, screen: scr))
        // 画面の外まで含めて返されても画面で切ってから比べ・送る(祖先で上端が切れ、下は画面の外へはみ出す行)
        XCTAssertEqual(RunnerVisibleFrame.report(read: CGRect(x: 0, y: 860, width: 402, height: 38), frame: past, screen: scr),
                       FTRect(x: 0, y: 860, width: 402, height: 14))
        XCTAssertNil(RunnerVisibleFrame.report(read: past, frame: past, screen: scr), "画面の縁だけ = 送らない")
        // 丸ごと切られた(空・null・無限)= 大きさ 0
        let zero = FTRect(x: 0, y: 798, width: 0, height: 0)
        XCTAssertEqual(RunnerVisibleFrame.report(read: .zero, frame: f, screen: scr), zero)
        XCTAssertEqual(RunnerVisibleFrame.report(read: .null, frame: f, screen: scr), zero)
        XCTAssertEqual(RunnerVisibleFrame.report(read: .infinite, frame: f, screen: scr), zero)
        // 大きさ 0 の要素・読めない・画面の外 = 送らない
        XCTAssertNil(RunnerVisibleFrame.report(read: .zero, frame: CGRect(x: 0, y: 300, width: 402, height: 0), screen: scr))
        XCTAssertNil(RunnerVisibleFrame.report(read: nil, frame: f, screen: scr))
        XCTAssertNil(RunnerVisibleFrame.report(read: .zero, frame: CGRect(x: 0, y: 900, width: 402, height: 48), screen: scr))
        XCTAssertNil(RunnerVisibleFrame.report(read: .zero, frame: CGRect(x: 0, y: 874, width: 402, height: 48), screen: scr),
                     "画面の縁に触れるだけ = 画面で切れた分")
    }

    // MARK: - wire

    func testVisibleFrameRoundTripsAndIsOptional() throws {
        let e = el(2, "button", "a", FTRect(x: 0, y: 1, width: 2, height: 3), depth: 1, visible: FTRect(x: 0, y: 1, width: 2, height: 1))
        let decoded = try JSONDecoder().decode(ElementInfo.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(decoded.visibleFrame, FTRect(x: 0, y: 1, width: 2, height: 1))
        let plain = try JSONDecoder().decode(ElementInfo.self, from: JSONEncoder().encode(
            el(2, "button", "a", FTRect(x: 0, y: 1, width: 2, height: 3), depth: 1)))
        XCTAssertNil(plain.visibleFrame)
    }
}
