// ブラウザの数値の欄(AndroidWebNumberField)。名前を値と読まない規則と、ページ側で打つ経路の配線

import FTCore
import XCTest
@testable import FTAndroid

final class AndroidWebNumberFieldTests: XCTestCase {

    private func field(id: String? = "n", value: String?, label: String? = nil, webNumber: Bool? = true) -> ElementInfo {
        ElementInfo(ref: 1, type: "textField", identifier: id, label: label, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1, webNumber: webNumber)
    }

    func testTheFieldNameIsNotItsValue() {
        let named = AndroidWebNumberField.withoutNameAsValue(field(value: "同行する人数"), known: [])
        XCTAssertNil(named.value)
        XCTAssertEqual(named.label, "同行する人数", "文字で選んでいた欄を見失う")
        XCTAssertEqual(AndroidWebNumberField.withoutNameAsValue(field(value: "人数", label: "説明"), known: []).label, "説明")
    }

    func testAValueThatCanBeANumberStaysUntilThePageSaysItIsTheName() {
        for value in ["0", "-1.5e3", "1,234", "٣", ""] {
            XCTAssertEqual(AndroidWebNumberField.withoutNameAsValue(field(value: value), known: []).value, value)
        }
        let known: Set = [AndroidWebNumberField.Name(identifier: "n", text: "0")]
        let fixed = AndroidWebNumberField.withoutNameAsValue(field(value: "0"), known: known)
        XCTAssertNil(fixed.value)
        XCTAssertEqual(fixed.placeholder, "0")
        XCTAssertEqual(AndroidWebNumberField.withoutNameAsValue(field(value: "3"), known: known).value, "3")
        XCTAssertEqual(AndroidWebNumberField.withoutNameAsValue(field(id: "other", value: "0"), known: known).value, "0")
    }

    func testOtherFieldsAreUntouched() {
        XCTAssertEqual(AndroidWebNumberField.withoutNameAsValue(field(value: "人数", webNumber: nil), known: []).value, "人数")
    }

    func testOnlyATouchedNumberFieldIsAccepted() {
        let tapped = AndroidWebNumberField.focusedJavaScript(tapped: true)
        XCTAssertTrue(tapped.contains(#"a.type !== "number""#))
        XCTAssertTrue(tapped.contains("if (true) { if (!state || state.field !== a) return \"no\"; }"))
        XCTAssertTrue(AndroidWebNumberField.focusedJavaScript(tapped: false).contains("if (false)"))
        XCTAssertTrue(AndroidWebNumberField.armJavaScript.contains("!e.isTrusted"))
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// 数値の欄だと確かめる前に打つと、別の欄へ入るか、ブリッジの入力と二重になる
    func testNothingIsSentBeforeThePageConfirmsTheField() throws {
        let host = try source("Sources/FTAndroid/AndroidWebNumberField.swift")
        let gate = try XCTUnwrap(host.range(of: #"guard state == "empty" || state == "filled" else { return (.unavailable, false) }"#))
        let send = try XCTUnwrap(host.range(of: "await send(text, tab: tab)"))
        XCTAssertLessThan(gate.lowerBound, send.lowerBound)
        XCTAssertEqual(host.components(separatedBy: "await send(").count - 1, 1)
        XCTAssertTrue(host.contains("appWebViewDOMEnabled: false) else { return nil }"), "アプリの WebView はブリッジで打てている")
    }

    /// 「受理されたが読めない」はブリッジの目印がある回だけ。目印は両側で同じ
    func testTheUnreadMarkerMatchesTheBridge() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/WebNumberField.java")
        XCTAssertTrue(java.contains("UNREAD_MARKER = \" \(AndroidWebNumberField.unreadMarker)\""))
        XCTAssertTrue(java.contains("return accepted > 0 && sent != null && !sent.isEmpty() && canBeNumber(sent) && lastRead != null && lastRead.isEmpty()"))
        XCTAssertTrue(java.contains(#""+-.,eE".indexOf(c)"#))
        let injector = try source("AndroidRunner/src/com/example/ftbridge/InputInjector.java")
        XCTAssertEqual(injector.components(separatedBy: "WebNumberField.unread(pinned, accepted, lastRead, combined)").count - 1, 2,
                       "ref あり・なしの2経路")
        XCTAssertEqual(injector.components(separatedBy: "= WebNumberField.content(").count - 1, 4, "入力と消去の読みが名前を中身と読む")
        let driver = try source("Sources/FTAndroid/AndroidDriver+TextInput.swift")
        XCTAssertEqual(driver.components(separatedBy: "try await acceptingUnreadNumber {").count - 1, 2, "末尾の改行の有無の2経路")
        XCTAssertTrue(try source("AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java")
            .contains(#"if (isInput && WebNumberField.matches(node.source)) info.put("webNumber", true);"#))
    }
}
