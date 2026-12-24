// 焦点の救済(`InputFocusRescue`)が、キーボードで押し上げられた画面でも別の欄を選ばないことと、
// IME アクション(改行)の後に叩いた欄へ戻らないこと、座標ドラッグの始点が左右の戻る帯を避けることの固定。

import XCTest
@testable import FTCore

final class FocusRescueRelocationTests: XCTestCase {

    private func element(ref: Int, type: String, id: String?, y: Double, focused: Bool? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 0, y: y, width: 1000, height: 140), depth: 1)
        e.focused = focused
        return e
    }

    /// Flutter: 叩いたのは容器(id 付き)。キーボードで一覧が 260 押し上がり、焦点のある姓は新しい枠の中。
    /// 叩いた時点の枠のままだと姓の中心が枠の外 =「焦点はよそ」となり、古い枠に入った隣の欄(名)を選んだ
    func testShiftedContainerKeepsFocusInsideAndPicksNoNeighbour() {
        let tapped = element(ref: 2, type: "other", id: "field_first", y: 1200)
        let shiftedContainer = element(ref: 12, type: "other", id: "field_first", y: 940)
        let shiftedField = element(ref: 13, type: "textField", id: nil, y: 940, focused: true)
        let neighbourInOldFrame = element(ref: 14, type: "textField", id: nil, y: 1200)
        let tree = [shiftedContainer, shiftedField, neighbourInOldFrame]

        XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: tapped, in: tree, before: nil),
                       "焦点は叩いた容器(新しい枠)の中にある")
        XCTAssertEqual(InputFocusRescue.fieldToType(after: tapped, in: tree, before: nil)?.ref, 13,
                       "新しい枠の中の欄を選ぶ(古い枠に入った隣の欄 14 ではない)")
    }

    /// 同じ id が2つあれば決められないので、叩いた時点の枠のまま(推測しない)
    func testAmbiguousIdFallsBackToTheTappedFrame() {
        let tapped = element(ref: 2, type: "other", id: "dup", y: 1200)
        let a = element(ref: 3, type: "other", id: "dup", y: 100)
        let b = element(ref: 4, type: "other", id: "dup", y: 500)
        XCTAssertEqual(InputFocusRescue.currentFrame(of: tapped, in: [a, b], before: nil)?.y, 1200)
    }

    /// inapp F7: 叩いた行(id 付き)が遷移後の木に居ない。焦点が無いとき、旧画面の枠に重なった無関係な欄を選ばない
    func testGoneTappedElementPicksNoFieldFromItsOldFrame() {
        let tapped = element(ref: 2, type: "button", id: "nav_inputs", y: 300)
        let unrelatedField = element(ref: 7, type: "textField", id: "field_auto", y: 300)
        XCTAssertNil(InputFocusRescue.currentFrame(of: tapped, in: [unrelatedField], before: nil))
        XCTAssertNil(InputFocusRescue.fieldToType(after: tapped, in: [unrelatedField], before: nil),
                     "叩いた要素が木に無い = 画面が変わった。旧い枠で入れ先を推測しない")
    }

    /// 叩いた要素が消え、別の欄に焦点があるなら、救済せずその焦点へ送る(検索ボタン → 検索欄の形)
    func testGoneTappedElementWithFocusElsewhereIsNotRescued() {
        let tapped = element(ref: 2, type: "button", id: "search_btn", y: 300)
        let focusedField = element(ref: 9, type: "textField", id: "search_field", y: 50, focused: true)
        XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: tapped, in: [focusedField], before: nil))
    }

    /// id の無い叩いた要素は従来どおり叩いた時点の枠で救済する(緑の普通の入力を赤にしない)
    /// 遷移の途中の木: 叩いた行と新しい画面の欄が同居する(inapp F7)。叩く前に無かった欄へは入れない
    func testFieldThatAppearedAfterTheTapIsNotRescued() {
        let tapped = element(ref: 1, type: "button", id: "nav_inputs", y: 100)
        let appeared = element(ref: 2, type: "textField", id: "field_second", y: 100)
        XCTAssertNil(InputFocusRescue.fieldToType(after: tapped, in: [tapped, appeared], before: [tapped]))
    }

    /// 容器の救済はそのまま: 欄は叩く前から中にあった(ref は木ごとに変わるので id で見る)
    func testFieldThatWasAlreadyInsideIsRescued() {
        let tapped = element(ref: 1, type: "other", id: "container", y: 100)
        let before = element(ref: 2, type: "textField", id: "field", y: 100)
        let after = element(ref: 9, type: "textField", id: "field", y: 100)
        XCTAssertEqual(InputFocusRescue.fieldToType(after: tapped, in: [tapped, after], before: [tapped, before])?.ref, 9)
    }

    func testTappedElementWithoutIdKeepsItsFrame() {
        let tapped = element(ref: 2, type: "other", id: nil, y: 300)
        let field = element(ref: 7, type: "textField", id: nil, y: 300)
        XCTAssertEqual(InputFocusRescue.fieldToType(after: tapped, in: [field], before: nil)?.ref, 7)
    }

    private func web(_ ref: Int, _ label: String?, y: Double, x: Double = 24, focused: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "textField", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: 240, height: 30), depth: 1, focused: focused)
    }

    private func form(_ names: [String?], from y: Double, focused: Int? = nil, base: Int = 0) -> [ElementInfo] {
        names.enumerated().map { web(base + $0.offset + 1, $0.element, y: y + 30 * Double($0.offset), focused: $0.offset == focused ? true : nil) }
    }

    /// 実機の WebView で採った形: 隙間なく並んだ id の無い欄が、キーボードで 16pt(30 = 欄1つ分ちょうどでも)上がる。
    /// 焦点は叩いた欄に立っているので救済しない。名前の無い欄・同じ名前の欄も同じ
    func testAMovedFieldWithoutAnIdIsNotMistakenForItsNeighbour() {
        for names in [["web1", "web2", "web3"], [nil, nil, nil], ["同じ", "同じ", "同じ"]] as [[String?]] {
            for shift in [16.0, 30.0] {
                let before = form(names, from: 44)
                let after = form(names, from: 44 - shift, focused: 0, base: 10)
                XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: before[0], in: after, before: before), "\(names) \(shift)")
                XCTAssertNotEqual(InputFocusRescue.fieldToType(after: before[0], in: after, before: before)?.ref, 12, "\(names) \(shift)")
            }
        }
    }

    /// 焦点が前の欄に残ったまま動いた回: 名前で決まる欄は、隣ではなく動いた後の叩いた欄へ入れ直す
    func testANamedFieldThatMovedIsRescuedAtItsNewPlace() {
        let names = ["web1", "web2", "web3"]
        let before = form(names, from: 44, focused: 2)
        let after = form(names, from: 28, focused: 2, base: 10)
        XCTAssertTrue(InputFocusRescue.focusIsElsewhere(from: before[0], in: after, before: before))
        XCTAssertEqual(InputFocusRescue.fieldToType(after: before[0], in: after, before: before)?.ref, 11)
        XCTAssertEqual(InputFocusRescue.fieldToType(after: before[0], in: after, before: nil)?.ref, 11, "叩く前の木が読めなくても名前で決まる")
    }

    /// 何も動いていない回は、名前の無い欄でも叩いた時点の枠で入れ直す
    func testANamelessFieldThatStayedIsStillRescued() {
        let before = form([nil, nil], from: 44, focused: 1)
        let after = form([nil, nil], from: 44, focused: 1, base: 10)
        XCTAssertTrue(InputFocusRescue.focusIsElsewhere(from: before[0], in: after, before: before))
        XCTAssertEqual(InputFocusRescue.fieldToType(after: before[0], in: after, before: before)?.ref, 11)
    }

    /// 居場所を言えない回は隣の欄を選ばない: 叩いた欄が木に無い・下の欄が消えて数が変わった・上端で消え下端で現れて数が同じ・プレースホルダーだけの欄
    func testNoFieldIsPickedWhenTheTappedFieldCannotBeLocated() {
        let named = form(["web1", "web2"], from: 44)
        XCTAssertNil(InputFocusRescue.fieldToType(after: named[0], in: [web(12, "web2", y: 44)], before: named))
        let three = form([nil, nil, nil], from: 44)
        XCTAssertNil(InputFocusRescue.fieldToType(after: three[0], in: form([nil, nil], from: 28, base: 10), before: three))

        let column = (0..<7).map { web($0 + 1, nil, y: 20 + 100 * Double($0)) }
        let scrolled = (0..<7).map { web($0 + 11, nil, y: 50 + 100 * Double($0), focused: $0 == 2 ? true : nil) }
        XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: column[3], in: scrolled, before: column))
        XCTAssertNil(InputFocusRescue.fieldToType(after: column[3], in: scrolled, before: column))

        func hinted(_ ref: Int, _ hint: String, y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: nil, label: nil, value: nil, placeholder: hint, enabled: true,
                        frame: FTRect(x: 24, y: y, width: 240, height: 34), depth: 1)
        }
        let hints = [hinted(1, "甲", y: 236), hinted(2, "乙", y: 270)]
        XCTAssertNil(InputFocusRescue.fieldToType(after: hints[0], in: [hinted(12, "乙", y: 246)], before: hints))
    }

    /// 欄1つ分ちょうど動いて上端と下端が入れ替わった列は、枠だけでは動いていないのと区別できない。焦点が新しく立っていれば焦点に従う。
    /// 名前があれば、叩いた位置に来た別の欄を選ばない
    func testAColumnThatMovedByExactlyOneRowIsNotReadAsUnmoved() {
        let before = form([nil, nil, nil], from: 44)
        XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: before[1], in: form([nil, nil, nil], from: 44, focused: 0, base: 10), before: before))
        let named = form(["甲", "乙", "丙"], from: 44)
        XCTAssertNil(InputFocusRescue.fieldToType(after: named[0], in: form(["乙", "丙", "丁"], from: 44, base: 10), before: named))
    }

    /// 名前で居場所が決まる欄は、アプリが別の欄へ焦点を立てた回も叩いた欄へ入れ直す(新しく立った焦点を優先しない)
    func testANamedFieldIsRescuedEvenWhenTheAppFocusedAnotherField() {
        let before = form(["甲", "乙"], from: 44)
        let after = form(["甲", "乙"], from: 28, focused: 0, base: 10)
        XCTAssertTrue(InputFocusRescue.focusIsElsewhere(from: before[1], in: after, before: before))
        XCTAssertEqual(InputFocusRescue.fieldToType(after: before[1], in: after, before: before)?.ref, 12)
    }

    /// 名前の無い行(中に欄が1つ)が行1つ分ちょうど上がった回も、新しく立った焦点に従う
    func testAnUnnamedRowThatMovedFollowsTheNewFocus() {
        func rows(from y: Double, focused: Int? = nil) -> [ElementInfo] {
            (0..<3).flatMap { i -> [ElementInfo] in
                let top = y + 44 * Double(i)
                return [ElementInfo(ref: i * 2 + 1, type: "cell", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 0, y: top, width: 400, height: 44), depth: 1),
                        web(i * 2 + 2, nil, y: top + 7, focused: focused == i ? true : nil)]
            }
        }
        let before = rows(from: 300)
        XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: before[0], in: rows(from: 256, focused: 0), before: before))
        let focusedElsewhere = rows(from: 300, focused: 2)
        XCTAssertTrue(InputFocusRescue.focusIsElsewhere(from: focusedElsewhere[0], in: focusedElsewhere, before: focusedElsewhere),
                      "叩く前からの焦点が残った回は今までどおり入れ直す")
    }

    /// 中身が入るとプレースホルダーが消える欄(SwiftUI の縦に伸びる欄): 打ってキーボードを閉じた後の追記も、動いていなければ叩いた欄へ入れ直す
    func testAFieldWhosePlaceholderVanishedIsStillRescuedWhereItStayed() {
        let before = form(["メモ", "題名"], from: 44)
        XCTAssertEqual(InputFocusRescue.fieldToType(after: before[0], in: form([nil, "題名"], from: 44, base: 10), before: before)?.ref, 11)
    }

    /// 居場所を言えなくても、焦点が叩く前と同じ id の別の欄に残っていれば「よそ」と言う(MCP が警告を出せる)
    func testFocusLeftOnAnIdentifiedFieldIsStillElsewhere() {
        func search(_ ref: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: "search", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 0, width: 300, height: 30), depth: 1, focused: true)
        }
        let before = form([nil, nil], from: 44), after = form([nil, nil], from: 28, base: 10)
        XCTAssertTrue(InputFocusRescue.focusIsElsewhere(from: before[0], in: after + [search(20)], before: before + [search(3)]))
        XCTAssertFalse(InputFocusRescue.focusIsElsewhere(from: before[0], in: after + [search(20)], before: before))
    }

    /// id の無い容器は、ほかの容器が動いても叩いた時点の枠で中の欄へ入れ直す
    func testAContainerWithoutAnIdKeepsItsFrameWhenOthersChange() {
        func box(_ ref: Int, y: Double, height: Double = 80) -> ElementInfo {
            ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 400, height: height), depth: 1)
        }
        let before = [box(1, y: 0, height: 56), box(2, y: 56), web(3, nil, y: 80, focused: true), box(4, y: 156), web(5, nil, y: 180), box(6, y: 600)]
        let after = [box(11, y: 0, height: 56), box(12, y: 56, height: 4), box(13, y: 56), web(14, nil, y: 80, focused: true),
                     box(15, y: 156), web(16, nil, y: 180)]
        XCTAssertTrue(InputFocusRescue.focusIsElsewhere(from: before[3], in: after, before: before))
        XCTAssertEqual(InputFocusRescue.fieldToType(after: before[3], in: after, before: before)?.ref, 16)
    }

    func testSideBandMovesStartInsideAndLeavesOthers() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2400)
        let left = ScrollGeometry.clearingSideGestureBand(x: 3, viewport: screen, left: 40, right: 40)
        XCTAssertEqual(left.x, 41); XCTAssertTrue(left.moved)
        let right = ScrollGeometry.clearingSideGestureBand(x: 1078, viewport: screen, left: 40, right: 40)
        XCTAssertEqual(right.x, 1039); XCTAssertTrue(right.moved)
        let middle = ScrollGeometry.clearingSideGestureBand(x: 500, viewport: screen, left: 40, right: 40)
        XCTAssertEqual(middle.x, 500); XCTAssertFalse(middle.moved)
        let off = ScrollGeometry.clearingSideGestureBand(x: 3, viewport: screen, left: 0, right: 0)
        XCTAssertEqual(off.x, 3); XCTAssertFalse(off.moved)
    }

    private final class Recording: AppDriver, @unchecked Sendable {
        let elements: [ElementInfo]
        private(set) var typedRefs: [Int?] = []
        var verifiesTypedText = true
        init(elements: [ElementInfo]) { self.elements = elements }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2400),
                             elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws { typedRefs.append(ref) }
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    /// IME アクション(改行)で焦点は次の欄へ移りうる: 改行入りの type の後のロケータなし type は、叩いた欄へ戻さない
    func testTypeWithNewlineForgetsTheTappedField() async throws {
        let container = element(ref: 8, type: "other", id: "first", y: 417)
        let field = element(ref: 9, type: "textField", id: "inner", y: 417)
        let driver = Recording(elements: [container, field])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "first"), timeout: 1))
        _ = await executor.execute(FlowStep(action: "type", text: "a\n"))
        _ = await executor.execute(FlowStep(action: "type", text: "b"))
        // 1本目: typeDriver の無い構成(Android・xcuitest モード)は改行入りでも叩いた欄(ref 9)へ打つ(焦点の残った前の欄へ入れない)
        XCTAssertEqual(driver.typedRefs.first, .some(9), "改行入りの1本目が叩いた欄へ打たれていない: \(driver.typedRefs)")
        XCTAssertEqual(driver.typedRefs.last, .some(nil), "2本目が叩いた欄(ref 9)へ回った: \(driver.typedRefs)")
    }
}
