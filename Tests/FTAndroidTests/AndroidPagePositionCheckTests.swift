// 送った直後の要素一覧は位置が古いまま続けて読める(Chrome のページの中の一覧)。撃つ前にページへ聞く判定・式・配線

import FTCore
import JavaScriptCore
import XCTest
@testable import FTAndroid

final class AndroidPagePositionCheckTests: XCTestCase {
    private typealias Check = AndroidPagePositionCheck

    /// 画面の (0, 300) に置かれた 1000x1500 の一覧。ページの原点は画面の y=200
    private let area = FTRect(x: 0, y: 300, width: 1000, height: 1500)
    private func row(_ y: Double, area: [Double] = [0, 100, 1000, 1500]) -> Check.Match {
        Check.Match(target: [20, y, 900, 190], area: area)
    }
    /// 要素一覧の側の枠(中心の y で渡す)
    private func verdict(_ y: Double, _ first: [Check.Match], _ second: [Check.Match]? = nil, areas: [FTRect]? = nil,
                         height: Double = 190) -> Check.Verdict {
        Check.verdict(frame: FTRect(x: 20, y: y - height / 2, width: 900, height: height), pressX: 470, y,
                      areas: areas ?? [area], first: first, second: second ?? first)
    }

    func testTheNeighbouringRowIsNotPressed() {
        XCTAssertEqual(verdict(995, [row(700)]), .agrees, "ページの 700〜890 = 画面の 900〜1090")
        XCTAssertEqual(verdict(1185, [row(700)]), .stale, "一覧の側が1行ぶん古い")
        XCTAssertEqual(verdict(995, [row(700)], height: 40), .agrees, "文字だけの枠でも、同じ名前が1つならその中に当たればよい")
    }

    /// 行ごとに同じ名前の部品: 点が別の行の部品に当たるだけでは一致と言わない
    func testAnotherRowsPartWithTheSameNameIsNotAgreement() {
        let rows = [row(300), row(700), row(1100)]
        XCTAssertEqual(verdict(995, rows), .agrees)
        XCTAssertEqual(verdict(1055, rows), .stale, "点は 700 の行の中だが、枠が 60px ずれている")
        XCTAssertEqual(verdict(1205, rows), .stale, "どの行にも当たらない")
        XCTAssertEqual(verdict(995, rows, height: 40), .unknown, "枠の取り方が違うと、どの行か言えない")
        XCTAssertEqual(verdict(995, [row(700), Check.Match(target: [40, 720, 200, 60], area: [0, 100, 1000, 1500])]), .agrees, "ボタンと中の文字")
        // 一覧の下端(画面の 1800)で切れた行
        XCTAssertEqual(verdict(1750, [row(300), row(1500)], height: 100), .agrees)
    }

    func testARowStillMovingIsNotPressed() {
        XCTAssertEqual(verdict(995, [row(740)], [row(700)]), .stale)
        XCTAssertEqual(verdict(995, [row(740), row(100)], [row(700)]), .agrees, "数が変わった = 動いたとは言えない")
    }

    func testWithoutAnAnchorNothingIsClaimed() {
        XCTAssertEqual(verdict(1185, []), .unknown)
        XCTAssertEqual(verdict(1185, [row(700)], areas: []), .unknown)
        XCTAssertEqual(verdict(1185, [row(700, area: [0, 100, 800, 1500])]), .unknown, "別の枠")
        XCTAssertEqual(verdict(1185, [row(700, area: [0, 100, 1000, 1700])]), .stale, "下が切れた枠は左上で合わせる")
        XCTAssertEqual(verdict(1185, [row(700, area: [0, -100, 1000, 1700])]), .unknown, "上が切れた枠は合わせられない")
    }

    /// ページ全体の枠(WebView)と一覧の枠が同じ幅で並ぶ形。`areas` は近い順
    func testThePageFrameIsNotMistakenForTheListsFrame() {
        let page = FTRect(x: 0, y: 200, width: 1000, height: 1600)
        XCTAssertEqual(verdict(995, [row(700)], areas: [area, page]), .agrees, "ぴったり合う枠を先に採る")
        XCTAssertEqual(verdict(995, [row(700)], areas: [page, area]), .agrees)
        // 画面より高い一覧: 要素一覧ではどちらの枠も低く、どちらに当たるか決められない
        let tall = row(700, area: [0, 100, 1000, 4000])
        XCTAssertEqual(verdict(995, [tall], areas: [area, page]), .unknown)
        XCTAssertEqual(verdict(1185, [tall], areas: [area, page]), .unknown)
    }

    func testTheTargetIsFoundWithItsScrollArea() {
        func element(_ ref: Int, _ label: String?, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: frame, depth: depth, scrollable: scrollable)
        }
        let tree = [element(1, "page", FTRect(x: 0, y: 200, width: 1000, height: 2000), depth: 0),
                    element(2, nil, area, depth: 1, scrollable: true),
                    element(3, "Row 3 s", FTRect(x: 20, y: 900, width: 900, height: 190), depth: 2),
                    element(4, "outside", FTRect(x: 0, y: 1900, width: 1000, height: 100), depth: 1)]
        XCTAssertEqual(Check.element(at: 470, 995, in: tree)?.ref, 3)
        XCTAssertEqual(Check.name(of: tree[2]), "Row3s")
        XCTAssertNil(Check.name(of: tree[1]))
        XCTAssertEqual(Check.scrollAreas(around: tree[2], in: tree), [area])
        XCTAssertEqual(Check.scrollAreas(around: tree[3], in: tree), [])
        var nested = tree
        nested[0].scrollable = true
        XCTAssertEqual(Check.scrollAreas(around: tree[2], in: nested), [area, tree[0].frame], "近い順")
    }

    // MARK: - ページの式(本番の JS を JavaScriptCore で評価する)

    private func ask(_ name: String, rows: [String], overflow: String = "auto", visibility: String = "visible",
                     id: String = "", setup: String = "") throws -> String? {
        let context = try XCTUnwrap(JSContext())
        let list = String(data: try JSONEncoder().encode(rows), encoding: .utf8) ?? "[]"
        context.evaluateScript("""
        function box(text, parent, t, h, room, overflow) {
          return { textContent: text, parentElement: parent, overflow: overflow || "visible", clientHeight: h, scrollHeight: h + (room || 0), clientWidth: 100, scrollWidth: 100,
                   getAttribute: function () { return null; },
                   getBoundingClientRect: function () { return { left: 0, top: t, width: 100, height: h }; } };
        }
        var root = box("", null, 0, 100), body = box("", root, 0, 100), list = box("", body, 10, 60, 500, "\(overflow)");
        var rows = \(list).map(function (n, i) { return box(n, list, 10 + 20 * i, 20); });
        var window = { devicePixelRatio: 2, visualViewport: { scale: 1 }, getComputedStyle: function (e) { return { overflowY: e.overflow, overflowX: "visible" }; } };
        var document = { visibilityState: "\(visibility)", documentElement: root, scrollingElement: root, body: body,
                         querySelectorAll: function () { return [root, body, list].concat(rows); } };
        \(setup)
        """)
        let value = context.evaluateScript(try XCTUnwrap(Check.javaScript(name: name, id: id)))
        XCTAssertNil(context.exception)
        return value?.isString == true ? value?.toString() : nil
    }

    func testThePageAnswersWhereTheNamedRowIs() throws {
        func targets(_ name: String, _ rows: [String], overflow: String = "auto") throws -> [[Double]] {
            try XCTUnwrap(Check.matches(XCTUnwrap(ask(name, rows: rows, overflow: overflow)))).map(\.target)
        }
        XCTAssertEqual(try targets("b", ["a", " b\n", "c"]), [[0, 60, 200, 40]])
        XCTAssertEqual(try targets("a\"b\\", ["a\"b\\"]), [[0, 20, 200, 40]], "引用符の入った名前")
        XCTAssertEqual(try targets("b3秒前", ["a 4秒前", "b 5秒前"]), [[0, 60, 200, 40]], "数字だけが動いた行")
        XCTAssertEqual(try targets("row2", ["row 1", "row 2"]), [[0, 60, 200, 40]], "完全に一致する行があれば数字を無視しない")
        XCTAssertEqual(try targets("b", ["a", "b"], overflow: "visible"), [], "送れる枠の無いページは答えない")
        XCTAssertEqual(try ask("b", rows: ["b"], visibility: "hidden"), "hidden")
        XCTAssertEqual(try Check.matches(XCTUnwrap(ask("a", rows: ["a"])))?.first?.area, [0, 20, 200, 120])
    }

    /// 全部は見られなかった答えからは何も言わない(対象が後ろに在るのに「違う位置に在る」と断る)
    func testACutAnswerClaimsNothing() throws {
        XCTAssertEqual(try Check.matches(XCTUnwrap(ask("add", rows: Array(repeating: "add", count: 200))))?.count, 200)
        XCTAssertNil(try Check.matches(XCTUnwrap(ask("add", rows: Array(repeating: "add", count: 201)))))
        XCTAssertNil(try Check.matches(XCTUnwrap(ask("add", rows: ["add"] + Array(repeating: "x", count: 2000)))))
        XCTAssertEqual(try Check.matches(XCTUnwrap(ask("add", rows: Array(repeating: "add", count: 2100), id: "last",
                                                        setup: "rows[2099].id = 'last';")))?.count, 1, "id が1つだけなら数に関係なく引ける")
        XCTAssertNil(Check.matches("[]"))
    }

    func testAFieldIsFoundByItsIdPlaceholderOrLabel() throws {
        func tops(_ name: String, id: String = "", setup: String) throws -> [Double] {
            try XCTUnwrap(Check.matches(XCTUnwrap(ask(name, rows: ["", "", "x"], id: id, setup: setup)))).map { $0.target[1] }
        }
        XCTAssertEqual(try tops("", id: "qty", setup: "rows[1].id = 'qty';"), [60])
        XCTAssertEqual(try tops("x", id: "row", setup: "rows.forEach(function (r) { r.id = 'row'; });"), [100], "使い回しの id は名前で引く")
        XCTAssertEqual(try tops("数量", setup: "rows[1].getAttribute = function (n) { return n === 'placeholder' ? '数 量' : null; };"), [60])
        XCTAssertEqual(try tops("数量", setup: "rows[0].labels = [{ textContent: '数量' }];"), [20])
        XCTAssertEqual(try tops("", setup: ""), [], "名前も id も無ければ探さない")
    }

    func testTheDefaultsArePinned() {
        XCTAssertEqual(Check.tolerance, 6)
        XCTAssertEqual(Check.motionProbeSeconds, 0.05)
        XCTAssertEqual(Check.longestLag, .seconds(1))
    }

    // MARK: - 配線

    private func body(of signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), signature)
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex), signature)
        return String(source[start.lowerBound..<end.lowerBound])
    }

    func testTouchesAskBeforeFiringAndScrollsArmTheQuestion() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTAndroid")
        let driver = try String(contentsOf: directory.appendingPathComponent("AndroidDriver.swift"), encoding: .utf8)
        for (signature, fire) in [("public func tap(ref: Int)", "guardedTouch"), ("public func tap(x: Double", "withBridge"),
                                  ("public func doubleTap(x: Double", "withBridge"), ("public func press(ref: Int", "try await guardedTouch"),
                                  ("public func press(x: Double", "EmulatorControl.longPress")] {
            let code = try body(of: signature, in: driver)
            let ask = try XCTUnwrap(code.range(of: "try await refuseIfThePageMovedTheTarget("), signature)
            XCTAssertLessThan(ask.lowerBound, try XCTUnwrap(code.range(of: fire), signature).lowerBound, signature)
        }
        for signature in ["public func swipe(_ direction: FTSwipeDirection) async", "public func swipe(_ direction: FTSwipeDirection, intent:",
                          "public func drag(fromX", "public func gesture("] {
            let code = try body(of: signature, in: driver)
            let armed = try XCTUnwrap(code.range(of: "notePageMayMove()"), signature)
            XCTAssertLessThan(armed.lowerBound, try XCTUnwrap(code.range(of: "await "), signature).lowerBound, signature)
        }
        let text = try String(contentsOf: directory.appendingPathComponent("AndroidDriver+TextInput.swift"), encoding: .utf8)
        for signature in ["public func type(ref: Int?", "public func clearInput(ref: Int?"] {
            let code = try body(of: signature, in: text)
            let ask = try XCTUnwrap(code.range(of: "let ref = try await confirmedFieldRef(ref)"), signature)
            for fire in ["bridgeRef(ref)", "typedIntoBrowserPage(ref: ref", "typedIntoNumberField(ref: ref", "withBridge {"] {
                XCTAssertLessThan(ask.lowerBound, try XCTUnwrap(code.range(of: fire), signature).lowerBound, "\(signature): \(fire)")
            }
        }
        let check = try String(contentsOf: directory.appendingPathComponent("AndroidPagePositionCheck.swift"), encoding: .utf8)
        XCTAssertTrue(try body(of: "func notePageMayMove()", in: check).contains("forgetPageElements()"), "座標の手を送る前の一覧と比べる")
        let field = try body(of: "func confirmedFieldRef(", in: check)
        XCTAssertTrue(field.contains("where RefExpectationScope.expected == nil"), "撃ち直しを持たない呼び手だけ、ここで撮り直す")
        XCTAssertTrue(field.contains("pagePositionUnconfirmed = false\n        return current"), "通った後の入力でもう一度断る")
        let refusal = try body(of: "func refuseIfThePageMovedTheTarget(", in: check)
        XCTAssertTrue(refusal.contains("nextSnapshotBypassesCache = true\n        throw DriverError.staleRef("), "引き直しがキャッシュの古い位置を読む")
        XCTAssertTrue(refusal.contains("now - since < AndroidPagePositionCheck.longestLag"), "食い違いが続くページで押せなくなる")
    }
}
