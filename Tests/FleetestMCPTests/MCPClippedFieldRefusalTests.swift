// MCP の ft_type / ft_clear_input も、XCUITest が押せないと答えた欄(一覧の枠が画面の外へはみ出す形)は撃たずに断る(DSL の type と
// 同じ門 = DR-252)。除外も DSL と同じ: 焦点がすでにその欄にありキーボードが出ていれば聞かない・中心がキーボードの下の欄の false は断らない

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPClippedFieldRefusalTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let keyboard = FTRect(x: 0, y: 538, width: 402, height: 336)

    private func field(y: Double, focused: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: 2, type: "textField", identifier: "field_note", label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 15, y: y, width: 250, height: 42), depth: 1)
        e.focused = focused
        return e
    }

    private func refused(_ target: ElementInfo, answer: HitTestAnswer, keyboardShown: Bool, field isField: Bool = true,
                         listHeight: Double = 874) async -> (String?, FakeDriver) {
        let list = ElementInfo(ref: 1, type: "collectionView", identifier: nil, label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 15, y: 82, width: 250, height: listHeight), depth: 0, scrollable: true)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [list, target], truncatedCount: 0,
                                        keyboardShown: keyboardShown, keyboardFrame: keyboardShown ? keyboard : nil)
        let driver = FakeDriver()
        driver.hitTestQueryAnswer = answer
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        do {
            try await server.clippedRefTouchRefusal(target, in: snapshot, ref: 2, operation: "type", driver: driver,
                                                    args: ["platform": "ios"], field: isField, note: " (closed the keyboard)")
            return (nil, driver)
        } catch {
            return ("\(error)", driver)
        }
    }

    private func refusedWithFocusedInner() async -> (String?, FakeDriver) {
        let list = ElementInfo(ref: 1, type: "collectionView", identifier: nil, label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 15, y: 82, width: 250, height: 874), depth: 0, scrollable: true)
        let target = field(y: 400)
        var inner = ElementInfo(ref: 3, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 20, y: 404, width: 200, height: 34), depth: 2)
        inner.focused = true
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [list, target, inner], truncatedCount: 0,
                                        keyboardShown: true, keyboardFrame: keyboard)
        let driver = FakeDriver()
        driver.hitTestQueryAnswer = .hittable(false)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        do {
            try await server.clippedRefTouchRefusal(target, in: snapshot, ref: 2, operation: "type", driver: driver,
                                                    args: ["platform": "ios"], field: true)
            return (nil, driver)
        } catch {
            return ("\(error)", driver)
        }
    }

    func testNotHittableFieldIsRefusedWithoutAKeyboard() async {
        let (message, driver) = await refused(field(y: 400), answer: .hittable(false), keyboardShown: false)
        XCTAssertTrue(message?.contains("no part of") == true, message ?? "nil")
        XCTAssertTrue(message?.contains("ft_snapshot (closed the keyboard)") == true, "verifiedRef の注記を落とした: \(message ?? "nil")")
        XCTAssertEqual(driver.hitTestQueries.count, 1)
    }

    func testHittableOrInsideTheScreenIsNotRefused() async {
        let (hittable, _) = await refused(field(y: 400), answer: .hittable(true), keyboardShown: false)
        XCTAssertNil(hittable)
        let (closed, driver) = await refused(field(y: 400), answer: .hittable(false), keyboardShown: false, listHeight: 447)
        XCTAssertNil(closed)
        XCTAssertTrue(driver.hitTestQueries.isEmpty, "門が閉じているのに照会した")
    }

    /// 両方向: キーボードの下の欄の false は断らない / キーボードより上の欄の false は断る / 焦点のある欄は聞かない
    func testKeyboardExemptionsMatchTheDSL() async {
        let (under, _) = await refused(field(y: 600), answer: .hittable(false), keyboardShown: true)
        XCTAssertNil(under, "キーボードの下の欄の false を断った")
        let (above, _) = await refused(field(y: 400), answer: .hittable(false), keyboardShown: true)
        XCTAssertNotNil(above, "キーボードより上の欄の false を通した")
        let (focused, driver) = await refused(field(y: 400, focused: true), answer: .hittable(false), keyboardShown: true)
        XCTAssertNil(focused, "焦点のある欄を断った")
        XCTAssertTrue(driver.hitTestQueries.isEmpty, "焦点のある欄で照会した")
        // 焦点が欄の内側のノードに立つ形(Flutter・Compose)も焦点のある欄として聞かない(MCP のキーボードの門と同じ)
        let (inner, innerDriver) = await refusedWithFocusedInner()
        XCTAssertNil(inner, "内側に焦点のある欄を断った")
        XCTAssertTrue(innerDriver.hitTestQueries.isEmpty)
        // キーボードの申告が無くても、焦点のある欄は聞かない(触らずに打つ = MCP のキーボードの門と同じ)
        let (noKeyboard, noKeyboardDriver) = await refused(field(y: 400, focused: true), answer: .hittable(false), keyboardShown: false)
        XCTAssertNil(noKeyboard, "キーボードの申告が無い回に焦点のある欄を断った")
        XCTAssertTrue(noKeyboardDriver.hitTestQueries.isEmpty)
        // 欄でない操作(tap)はキーボードの除外を持たない
        let (tap, _) = await refused(field(y: 600), answer: .hittable(false), keyboardShown: true, field: false)
        XCTAssertNotNil(tap)
    }

    /// 配線: ft_type と ft_clear_input の ref の経路が `field: true` で門を通る(ソース走査 = 型では守れない呼び忘れ)
    func testTypeAndClearInputWireTheGate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let raw = try String(contentsOf: root.appendingPathComponent("Sources/fleetest-mcp/MCPServer+ScreenTools.swift"),
                             encoding: .utf8)
        // コメントを落としてから見る(doc に呼び出しの形を書いても素通りしない)
        let source = raw.components(separatedBy: "\n").map { line -> String in
            guard let range = line.range(of: "//") else { return line }
            return String(line[..<range.lowerBound])
        }.joined(separator: "\n")
        for operation in ["\"type\"", "\"clear input\""] {
            // 欄の case(`.textInput`)の中で呼ぶこと(容器の case へ動くと本物の欄を聞かなくなる)。引数に括弧を含むので幅で見る
            let pattern = "case \\.textInput:\\s*try await clippedRefTouchRefusal\\((?s:.){0,300}?operation: \(operation)(?s:.){0,200}?field: true"
            XCTAssertNotNil(source.range(of: pattern, options: .regularExpression), "\(operation) が欄の case で門を通らない")
        }
    }

    /// XCTest の押す点が中心から外れたとき(DR-252): 欄でなければその点を返して撃たせ、欄は中心で操作するので断る。
    /// 押せる子(文中のリンク)の上の点は使わない(nil = 中心で撃つ)
    func testShiftedPointIsUsedForATargetAndRefusedForAField() async throws {
        let list = ElementInfo(ref: 1, type: "collectionView", identifier: nil, label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 15, y: 82, width: 250, height: 874), depth: 0, scrollable: true)
        let item = ElementInfo(ref: 2, type: "button", identifier: nil, label: "項目 11", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 15, y: 512, width: 250, height: 42), depth: 1)
        let link = ElementInfo(ref: 3, type: "link", identifier: nil, label: "こちら", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 30, y: 514, width: 40, height: 10), depth: 2)
        func ask(_ target: ElementInfo, _ elements: [ElementInfo], field: Bool, point: (Double, Double) = (41, 516.5)) async -> (point: (x: Double, y: Double, note: String)?, error: String?) {
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
            let driver = FakeDriver()
            driver.hitTestQueryAnswer = .hittable(true)
            driver.hitTestQueryPoint = (x: point.0, y: point.1)
            let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
            do {
                return (try await server.clippedRefTouchRefusal(target, in: snapshot, ref: 2, operation: "tap", driver: driver,
                                                                args: ["platform": "ios"], field: field), nil)
            } catch { return (nil, "\(error)") }
        }
        let tapped = await ask(item, [list, item], field: false)
        XCTAssertEqual(tapped.point.map { [$0.x, $0.y] }, [41, 516.5])
        XCTAssertTrue(tapped.point?.note.contains("(41, 517)") == true, tapped.point?.note ?? "nil")
        let typed = await ask(field(y: 512), [list, field(y: 512)], field: true)
        XCTAssertTrue(typed.error?.contains("away from its centre") == true, typed.error ?? "nil")
        let onChild = await ask(item, [list, item, link], field: false)
        XCTAssertNil(onChild.point.map { [$0.x, $0.y] }, "押せる子の上の点を使った")
        XCTAssertNil(onChild.error)
        // 画面の外の点は送らない(上の外はステータスバーのタップになる)
        let cut = ElementInfo(ref: 2, type: "button", identifier: nil, label: "項目 11", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 15, y: -20, width: 250, height: 60), depth: 1)
        let outside = await ask(cut, [list, cut], field: false, point: (41, -4))
        XCTAssertNil(outside.point.map { [$0.x, $0.y] })
        XCTAssertTrue(outside.error?.contains("(41, -4) is outside the screen") == true, outside.error ?? "nil")
    }
}
