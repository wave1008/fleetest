// スナップショットの重複畳み(SnapshotDedupe)。
//
// 2026-08-06 の探索で iOS の AX ツリーが同じ物を2度出すことが分かった(Android は1つ)。
// 畳みすぎると**指せる要素が消える**ので、残す側の条件も一緒に固定する。

import XCTest
@testable import FTCore

final class SnapshotDedupeTests: XCTestCase {

    private func element(ref: Int, type: String = "Button", id: String? = nil,
                         label: String? = nil, value: String? = nil,
                         x: Double, y: Double, w: Double = 100, h: Double = 40,
                         scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: 1,
                    scrollable: scrollable)
    }

    /// UIKit の Switch。**幅が 2pt ずれる**ラッパと実体で、内側は id を持たない
    func testTheUnnamedTwinOfASwitchIsDropped() {
        let outer = element(ref: 1, type: "Switch", id: "sw_notify", value: "0",
                            x: 56, y: 130, w: 61, h: 28)
        let inner = element(ref: 2, type: "Switch", id: nil, value: "0",
                            x: 56, y: 130, w: 63, h: 28)
        XCTAssertTrue(SnapshotDedupe.isRedundant(inner, alreadyEmitted: [outer]))
    }

    /// UIAlertController のボタンは**同じ id・同じ frame**で2つ来る
    func testAnExactTwinIsDropped() {
        let first = element(ref: 1, id: "btn_dialog_ok", label: "OK", x: 205, y: 450, w: 140, h: 48)
        let second = element(ref: 2, id: "btn_dialog_ok", label: "OK", x: 205, y: 450, w: 140, h: 48)
        XCTAssertTrue(SnapshotDedupe.isRedundant(second, alreadyEmitted: [first]))
    }

    /// **内側が名前を持つ形は落とさない**。落とすと指せる要素が消える
    func testANodeThatAddsAnIdentifierIsKept() {
        let outer = element(ref: 1, type: "Other", id: nil, x: 16, y: 100)
        let inner = element(ref: 2, type: "Other", id: "btn_real", x: 16, y: 100)
        XCTAssertFalse(SnapshotDedupe.isRedundant(inner, alreadyEmitted: [outer]))
    }

    func testANodeThatAddsALabelIsKept() {
        let outer = element(ref: 1, id: "cell", label: nil, x: 16, y: 100)
        let inner = element(ref: 2, id: "cell", label: "行 01", x: 16, y: 100)
        XCTAssertFalse(SnapshotDedupe.isRedundant(inner, alreadyEmitted: [outer]))
    }

    /// **型が違えば別物**。容器と中身(Other と Button)は今までどおり両方出す
    func testAContainerAndItsChildAreBothKept() {
        let container = element(ref: 1, type: "Other", id: "wrap", x: 16, y: 100)
        let button = element(ref: 2, type: "Button", id: nil, x: 16, y: 100)
        XCTAssertFalse(SnapshotDedupe.isRedundant(button, alreadyEmitted: [container]))
    }

    /// **同じ矩形へクランプされた行は畳まない**。あれは重複ではなく「描かれていない残骸」で、
    /// 畳むと `行 09`〜`行 40` が一覧から消えて、そこに何があるのかすら分からなくなる
    /// (扱いは MCP 側の ⚠️scroll-leftover 警告)
    func testClampedRowsWithDifferentLabelsAreAllKept() {
        let first = element(ref: 1, type: "StaticText", label: "行 09", x: 16, y: 270, w: 330, h: 56)
        let second = element(ref: 2, type: "StaticText", label: "行 10", x: 16, y: 270, w: 330, h: 56)
        XCTAssertFalse(SnapshotDedupe.isRedundant(second, alreadyEmitted: [first]))
    }

    /// 許容の外(3pt ずれ)は別の要素として残す
    func testAnElementJustOutsideTheToleranceIsKept() {
        let first = element(ref: 1, id: "a", x: 10, y: 10)
        let apart = element(ref: 2, id: "a", x: 10, y: 13.1)
        XCTAssertFalse(SnapshotDedupe.isRedundant(apart, alreadyEmitted: [first]))
    }

    /// value が違えば別物(同じ位置に別の状態が並ぶことはないが、畳んで状態を失わない側に倒す)
    func testADifferentValueIsKept() {
        let off = element(ref: 1, type: "Switch", id: "sw", value: "0", x: 10, y: 10)
        let on = element(ref: 2, type: "Switch", id: "sw", value: "1", x: 10, y: 10)
        XCTAssertFalse(SnapshotDedupe.isRedundant(on, alreadyEmitted: [off]))
    }

    // MARK: - wrapperScrollMerge (RN のラッパー分離。2026-08-08 実測)

    /// xcuitest 実測形: id 付きの Other + 匿名 scrollView。型が昇格して1要素に畳まれる
    func testWrapperScrollMergeUpgradesTypeFromXCUITestShape() {
        let a = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let b = element(ref: 2, type: "ScrollView", id: nil, x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let merged = SnapshotDedupe.wrapperScrollMerge([a, b])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].identifier, "list_rows")
        XCTAssertEqual(merged[0].scrollable, true)
        XCTAssertEqual(merged[0].type, "scrollView")
    }

    /// in-app 実測形: 両方 Other。昇格する型が無いので type は変わらない
    func testWrapperScrollMergeKeepsTypeFromInAppShape() {
        let a = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let b = element(ref: 2, type: "Other", id: nil, x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let merged = SnapshotDedupe.wrapperScrollMerge([a, b])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].identifier, "list_rows")
        XCTAssertEqual(merged[0].scrollable, true)
        XCTAssertEqual(merged[0].type, "other")
    }

    /// スクロールの申告(広さ・向き)は中身(B)のもの。包み(A)へ写す(OI-448: 落とすと RN の in-app の木で軸の判定の材料が消えた)
    func testWrapperScrollMergeCarriesTheScrollExtentAndActions() {
        let a = element(ref: 1, type: "other", id: "shelf_0", x: 16, y: 180, w: 370, h: 120)
        var b = element(ref: 2, type: "other", id: nil, x: 16, y: 180, w: 370, h: 120, scrollable: true)
        b.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 740, contentHeight: 120, visibleWidth: 370, visibleHeight: 120)
        b.scrollActions = ["left", "right"]
        let merged = SnapshotDedupe.wrapperScrollMerge([a, b])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].scrollExtent?.contentWidth, 740)
        XCTAssertEqual(merged[0].scrollActions, ["left", "right"])
    }

    /// B にラベルがあると「別の情報を持つ要素」なので統合しない
    func testWrapperScrollMergeSkipsWhenBHasALabel() {
        let a = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let b = element(ref: 2, type: "Other", id: nil, label: "何か", x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let merged = SnapshotDedupe.wrapperScrollMerge([a, b])
        XCTAssertEqual(merged.count, 2)
    }

    /// frame が許容(2pt)を超えてずれていると統合しない
    func testWrapperScrollMergeSkipsWhenFrameDrifts() {
        let a = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let b = element(ref: 2, type: "Other", id: nil, x: 16, y: 254.1, w: 370, h: 431,
                        scrollable: true)
        let merged = SnapshotDedupe.wrapperScrollMerge([a, b])
        XCTAssertEqual(merged.count, 2)
    }

    /// A が既に scrollable なら A は候補から除外され、何も変わらない
    func testWrapperScrollMergeNoOpWhenAAlreadyScrollable() {
        let a = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let b = element(ref: 2, type: "Other", id: nil, x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let merged = SnapshotDedupe.wrapperScrollMerge([a, b])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].type, "other")
        XCTAssertEqual(merged[0].frame, a.frame)
    }

    /// 前後に無関係な要素があっても順序は保たれる(A はその場でミューテート、B だけ穴が空く)
    func testWrapperScrollMergePreservesOrder() {
        let x = element(ref: 1, type: "Button", id: "btn_before", x: 0, y: 0)
        let a = element(ref: 2, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let b = element(ref: 3, type: "Other", id: nil, x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let y = element(ref: 4, type: "Button", id: "btn_after", x: 0, y: 700)
        let merged = SnapshotDedupe.wrapperScrollMerge([x, a, b, y])
        XCTAssertEqual(merged.count, 3)
        XCTAssertEqual(merged[0].identifier, "btn_before")
        XCTAssertEqual(merged[1].identifier, "list_rows")
        XCTAssertEqual(merged[1].scrollable, true)
        XCTAssertEqual(merged[2].identifier, "btn_after")
    }

    private func k(_ e: ElementInfo, _ d: Int) -> ElementInfo { var e = e; e.keptDepth = d; return e }

    /// b が a の子なら b の部分木は1段下がり、keptDepth で引く本当の親が a になる。b の部分木の後の a の兄弟(keptDepth = b と同じ)は動かさない
    func testWrapperScrollMergeReparentsTheChildContentsToA() {
        let root = k(element(ref: 1, type: "other", id: "root", x: 0, y: 0, w: 400, h: 900), 0)
        let a = k(element(ref: 2, type: "other", id: "list", x: 0, y: 100, w: 400, h: 600), 1)
        let b = k(element(ref: 3, type: "other", x: 0, y: 100, w: 400, h: 600, scrollable: true), 2)
        let row = k(element(ref: 4, type: "button", id: "row", x: 0, y: 100), 3)
        let cell = k(element(ref: 5, type: "staticText", label: "t", x: 0, y: 100), 4)
        let aSibling = k(element(ref: 6, type: "button", id: "in_a", x: 0, y: 700), 2)
        let after = k(element(ref: 7, type: "button", id: "tab", x: 0, y: 800), 1)
        let merged = SnapshotDedupe.wrapperScrollMerge([root, a, b, row, cell, aSibling, after])
        XCTAssertEqual(merged.map(\.keptDepth), [0, 1, 2, 3, 2, 1])
        XCTAssertEqual(LocatorResolver.keptAncestors(of: merged[3], in: merged)?.map(\.ref), [4, 2, 1])
    }

    /// b が a(葉)の兄弟なら中身は既に a の子の深さ = 下げない(下げると a の兄弟になり容器を失う)
    func testWrapperScrollMergeKeepsTheContentsUnderASiblingWrapper() {
        let root = k(element(ref: 1, type: "other", id: "root", x: 0, y: 0, w: 400, h: 900), 0)
        let a = k(element(ref: 2, type: "other", id: "list", x: 0, y: 100, w: 400, h: 600), 1)
        let b = k(element(ref: 3, type: "other", x: 0, y: 100, w: 400, h: 600, scrollable: true), 1)
        let row = k(element(ref: 4, type: "button", id: "row", x: 0, y: 100), 2)
        let merged = SnapshotDedupe.wrapperScrollMerge([root, a, b, row])
        XCTAssertEqual(merged.map(\.keptDepth), [0, 1, 2])
        XCTAssertEqual(LocatorResolver.keptAncestors(of: merged[2], in: merged)?.map(\.ref), [2, 1])
    }

    /// 入れ子で外しても整合する(外側の b の部分木で下がった値のまま内側を比べる)
    func testWrapperScrollMergeNestedMergesStayConsistent() {
        let a1 = k(element(ref: 1, type: "other", id: "outer", x: 0, y: 0, w: 400, h: 900), 0)
        let b1 = k(element(ref: 2, type: "other", x: 0, y: 0, w: 400, h: 900, scrollable: true), 1)
        let a2 = k(element(ref: 3, type: "other", id: "inner", x: 0, y: 100, w: 400, h: 300), 2)
        let b2 = k(element(ref: 4, type: "other", x: 0, y: 100, w: 400, h: 300, scrollable: true), 3)
        let row = k(element(ref: 5, type: "button", id: "row", x: 0, y: 100), 4)
        let tail = k(element(ref: 6, type: "button", id: "tail", x: 0, y: 500), 2)
        let merged = SnapshotDedupe.wrapperScrollMerge([a1, b1, a2, b2, row, tail])
        XCTAssertEqual(merged.map(\.keptDepth), [0, 1, 2, 1])
        XCTAssertEqual(LocatorResolver.keptAncestors(of: merged[2], in: merged)?.map(\.ref), [3, 1])
        XCTAssertEqual(LocatorResolver.keptAncestors(of: merged[3], in: merged)?.map(\.ref), [1])
    }

    /// 重複の畳み・ボタン内の同ラベルの外しも、外した要素の子を外した要素の親へ付ける
    func testTwinRemovalsReparentTheChildren() {
        let outer = k(element(ref: 1, type: "Button", id: "btn_ok", x: 0, y: 0), 0)
        let twin = k(element(ref: 2, type: "Button", id: "btn_ok", x: 0, y: 0), 1)
        let text = k(element(ref: 3, type: "Image", id: "icon", x: 10, y: 10, w: 10, h: 10), 2)
        let dropped = SnapshotDedupe.droppingRedundantTwins([outer, twin, text])
        XCTAssertEqual(dropped.map(\.ref), [1, 3])
        XCTAssertEqual(LocatorResolver.keptAncestors(of: dropped[1], in: dropped)?.map(\.ref), [1])

        // 片割れが直前の同じ深さ(兄弟の形)なら子は片割れの下に残す
        let host = k(element(ref: 9, type: "Other", id: "host", x: 0, y: 0, w: 400, h: 400), 0)
        let siblingDropped = SnapshotDedupe.droppingRedundantTwins([host, k(outer, 1), k(twin, 1), text])
        XCTAssertEqual(siblingDropped.map(\.ref), [9, 1, 3])
        XCTAssertEqual(siblingDropped.map(\.keptDepth), [0, 1, 2])
        XCTAssertEqual(LocatorResolver.keptAncestors(of: siblingDropped[2], in: siblingDropped)?.map(\.ref), [1, 9])

        let button = k(element(ref: 1, type: "button", label: "OK", x: 0, y: 0), 0)
        let label = k(element(ref: 2, type: "staticText", label: "OK", x: 0, y: 0), 1)
        let inner = k(element(ref: 3, type: "image", id: "glyph", x: 10, y: 10, w: 10, h: 10), 2)
        let kept = SnapshotDedupe.dropLabelTwinsInsideButtons([button, label, inner])
        XCTAssertEqual(kept.map(\.ref), [1, 3])
        XCTAssertEqual(kept.map(\.keptDepth), [0, 1])
    }

    /// **隣接していない**同枠一致は統合しない(全画面 ScrollView と同寸の id 付きオーバーレイが
    /// 重なる形を誤結合しないため。RN のラッパー分離は常に隣接で出る)
    func testWrapperScrollMergeSkipsWhenBIsNotAdjacent() {
        let a = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let c = element(ref: 2, type: "Button", id: "btn_other", x: 0, y: 0)
        let b = element(ref: 3, type: "Other", id: nil, x: 16, y: 251, w: 370, h: 431,
                        scrollable: true)
        let merged = SnapshotDedupe.wrapperScrollMerge([a, c, b])
        XCTAssertEqual(merged.count, 3)
        XCTAssertNotEqual(merged[0].scrollable, true)
    }

    // MARK: - isRedundant の scrollable ガード

    /// earlier が **id 持ち**・candidate が同型同枠で scrollable なら畳まない
    /// (wrapperScrollMerge の統合材料。畳むとスクロール可能性の情報が失われる)
    func testIsRedundantKeepsAScrollableTwinOfANonScrollableIdentifiedEarlier() {
        let earlier = element(ref: 1, type: "Other", id: "list_rows", x: 16, y: 251, w: 370, h: 431)
        let candidate = element(ref: 2, type: "Other", x: 16, y: 251, w: 370, h: 431,
                                scrollable: true)
        XCTAssertFalse(SnapshotDedupe.isRedundant(candidate, alreadyEmitted: [earlier]))
    }

    // MARK: - dropLabelTwinsInsideButtons(RN Android の内側 Text 双子。2026-08-08 実測)

    /// RN の実測形: button と同ラベル・無 id・frame ごと内包される staticText は落ちる
    func testLabelTwinInsideButtonIsDropped() {
        let button = element(ref: 1, type: "button", id: "nav_selector", label: "セレクタ",
                             x: 42, y: 379, w: 996, h: 126)
        let twin = element(ref: 2, type: "staticText", label: "セレクタ",
                           x: 456, y: 411, w: 167, h: 62)
        let out = SnapshotDedupe.dropLabelTwinsInsideButtons([button, twin])
        XCTAssertEqual(out.map(\.ref), [1])
    }

    /// ラベルが違う内包テキストは別物なので残す(View/XML のカスタム行等)
    func testContainedTextWithDifferentLabelSurvives() {
        let button = element(ref: 1, type: "button", label: "行を開く", x: 0, y: 0, w: 996, h: 126)
        let detail = element(ref: 2, type: "staticText", label: "詳細", x: 40, y: 30, w: 100, h: 40)
        XCTAssertEqual(SnapshotDedupe.dropLabelTwinsInsideButtons([button, detail]).count, 2)
    }

    /// id を持つテキストは指せる資産なので、同ラベル内包でも落とさない
    func testContainedTextWithIdentifierSurvives() {
        let button = element(ref: 1, type: "button", label: "送信", x: 0, y: 0, w: 200, h: 100)
        let echo = element(ref: 2, type: "staticText", id: "txt_send", label: "送信",
                           x: 20, y: 20, w: 80, h: 40)
        XCTAssertEqual(SnapshotDedupe.dropLabelTwinsInsideButtons([button, echo]).count, 2)
    }

    /// button の枠外にある同ラベルテキストは残す(見出しとボタンの正当な同名)
    func testSameLabelTextOutsideButtonSurvives() {
        let button = element(ref: 1, type: "button", label: "設定", x: 0, y: 500, w: 200, h: 100)
        let heading = element(ref: 2, type: "staticText", label: "設定", x: 0, y: 0, w: 200, h: 40)
        XCTAssertEqual(SnapshotDedupe.dropLabelTwinsInsideButtons([button, heading]).count, 2)
    }

    /// **匿名どうし**の同枠 scroll 双子は従来どおり畳む(広く残すと既存 SUT の序数と
    /// 間引き枠がずれる。ガードは id 持ち = 統合材料の形だけに絞る)
    func testIsRedundantStillDropsAnAnonymousScrollableTwin() {
        let earlier = element(ref: 1, type: "Other", x: 16, y: 251, w: 370, h: 431)
        let candidate = element(ref: 2, type: "Other", x: 16, y: 251, w: 370, h: 431,
                                scrollable: true)
        XCTAssertTrue(SnapshotDedupe.isRedundant(candidate, alreadyEmitted: [earlier]))
    }

    // MARK: - RN のテキスト2重化(in-app のみ。回帰固定)

    /// id 付き staticText + 同 frame・同ラベル・id 無しの匿名双子。既存ルールで落ちるはず
    func testRNDuplicateTextTwinIsDropped() {
        let first = element(ref: 1, type: "StaticText", id: "lbl_greeting", label: "こんにちは",
                            x: 24, y: 120, w: 200, h: 24)
        let second = element(ref: 2, type: "StaticText", id: nil, label: "こんにちは",
                             x: 24, y: 120, w: 200, h: 24)
        XCTAssertTrue(SnapshotDedupe.isRedundant(second, alreadyEmitted: [first]))
    }
}

/// ホストがブリッジの木から要素を外す経路は `SnapshotDedupe.removing` を通す(keptDepth の整合を保つ)。ドライバの1行の間引き
/// (`.elements = ….filter / compactMap`)だけを落とす = 網羅ではない(ローカルを経る形・removeAll は見ない)
final class SnapshotKeptDepthRemovalTests: XCTestCase {
    func testDriversDoNotThinTheTreeOutsideTheSharedRemoval() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fm = FileManager.default
        var offenders: [String] = []
        for dir in ["Sources/FTBridgeClient", "Sources/FTAndroid"] {
            let url = root.appendingPathComponent(dir)
            for name in try fm.contentsOfDirectory(atPath: url.path) where name.hasSuffix(".swift") {
                let text = try String(contentsOf: url.appendingPathComponent(name), encoding: .utf8)
                for line in text.components(separatedBy: "\n")
                where line.range(of: #"\.elements\s*=\s*.*\.(filter|compactMap)\b"#, options: .regularExpression) != nil {
                    offenders.append("\(name): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertEqual(offenders, [])
    }
}
