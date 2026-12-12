import XCTest
@testable import fleetest
import FTCore

/// actionResult の `step`(操作記録の永続用 FlowStep)と、type の値の伏せ。デバイス不要
final class LiveOperationStepTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    /// 入力した文字は、どの欄・どの木でも永続する step に残さない(パスワード欄は型で見分けられない = DR-314)。表示の行は変えない
    func testRenderedStepNeverKeepsTheTypedValue() throws {
        let field = ElementInfo(ref: 1, type: "textField", identifier: "user", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 10, y: 100, width: 200, height: 40), depth: 1, focused: true)
        for snapshot in [SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: [field], truncatedCount: 0), nil] {
            let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
                for: ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "hunter2"]),
                platform: "ios", snapshot: snapshot, screen: screen))
            XCTAssertTrue(rendered.line.contains("hunter2"), "表示の行は変えない")
            XCTAssertEqual(rendered.step.text, "")
            XCTAssertEqual(rendered.step.note, LiveOperationDSL.typedValueNote)
            let encoded = String(decoding: try JSONEncoder().encode(rendered.step), as: UTF8.self)
            XCTAssertFalse(encoded.contains("hunter2"), encoded)
        }
    }

    /// 「入力をマスクする」(masked: true)で打った回は、表示の行(操作記録の DSL の列・コピー)からも値を消す
    func testMaskedTypeHidesTheValueFromTheLineToo() throws {
        let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "hunter2", "masked": true]),
            platform: "ios", snapshot: nil, screen: screen))
        XCTAssertFalse(rendered.line.contains("hunter2"), rendered.line)
        XCTAssertTrue(rendered.line.contains(LiveOperationDSL.typedValueNote), rendered.line)
        XCTAssertEqual(rendered.step.text, "")
        XCTAssertEqual(rendered.step.note, LiveOperationDSL.typedValueNote)
        let unmasked = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "hunter2", "masked": false]),
            platform: "ios", snapshot: nil, screen: screen))
        XCTAssertTrue(unmasked.line.contains("hunter2"), "OFF の行は変えない")
    }

    /// masked は真偽値だけを受ける(文字列の "true" 等は撃たずに断る)
    func testMaskedMustBeABoolean() {
        XCTAssertEqual(ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "a", "masked": true]).masked, true)
        XCTAssertNil(ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "a"]).masked)
        let wrong = ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "a", "masked": "true"])
        XCTAssertNil(wrong.masked)
        XCTAssertNotNil(wrong.decodeError)
        XCTAssertNotNil(ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "a", "masked": 1]).decodeError)
        // serve が読む形(JSONSerialization)では数値も NSNumber で来て `as? Bool` を通る = 真偽値かは isJSONBoolean で見る
        let json = try? JSONSerialization.jsonObject(with: Data(#"{"cmd":"type","text":"a","masked":1}"#.utf8)) as? [String: Any]
        let numeric = ApiLiveServeCommand(cmd: "type", raw: json ?? [:])
        XCTAssertNil(numeric.masked)
        XCTAssertNotNil(numeric.decodeError, "JSON の 1 を true と読まない")
    }

    /// 入力以外の手は伏せない(tap のセレクタ等はそのまま)
    func testNonTypeStepIsUntouched() throws {
        let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "home", raw: ["cmd": "home"]), platform: "ios", snapshot: nil, screen: screen))
        XCTAssertEqual(rendered.step.action, "home")
        XCTAssertNil(rendered.step.note)
    }

    /// 行末コメントの但し書きは種類(dslNotes)とコメントの無い行(dslCode)でも運ぶ。英語の行 = dslCode + "  // " + 英語の文の連結
    /// (拡張は日本語のとき、同じ dslCode に訳した文を足す。行と種類が割れると訳が別の但し書きになる)
    func testRenderedLineCarriesTheCodeAndTheNoteKinds() throws {
        let commands: [[String: Any]] = [
            ["cmd": "tap", "x": 246.84, "y": 830.0],
            ["cmd": "drag", "fromX": 10, "fromY": 20, "toX": 30, "toY": 400],
            ["cmd": "type", "text": "secret", "masked": true],
            ["cmd": "type", "text": "alice"],
            ["cmd": "home"],
        ]
        var kinds: [[LiveDSLNote]] = []
        for raw in commands {
            let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
                for: ApiLiveServeCommand(cmd: raw["cmd"] as! String, raw: raw), platform: "ios", snapshot: nil, screen: screen))
            let english = LiveDSLNote.english(rendered.notes)
            XCTAssertEqual(rendered.line, english.map { "\(rendered.code)  // \($0)" } ?? rendered.code)
            kinds.append(rendered.notes)
        }
        XCTAssertEqual(kinds, [[.coordinates], [.coordinates], [.typedValue], [], []])

        // 点の下にセレクタが書けて、その中心と押した点が違う = 但し書き(押した点)。行と種類が揃う
        let field = ElementInfo(ref: 1, type: "button", identifier: nil, label: "OK", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 1)
        let tree = SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: [field], truncatedCount: 0)
        let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "tap", raw: ["cmd": "tap", "x": 12.34, "y": 56.78]),
            platform: "ios", snapshot: tree, screen: screen))
        XCTAssertEqual(rendered.line, LiveDSLNote.english(rendered.notes).map { "\(rendered.code)  // \($0)" } ?? rendered.code)
        XCTAssertEqual(rendered.step.note, LiveDSLNote.english(rendered.notes))
    }

    /// dslNotes のワイヤ形(拡張の liveModel.ts の読み手と揃える)
    func testNoteWireShape() throws {
        let event = ApiLiveActionResultEvent(ok: true, error: nil, app: nil, dsl: "tap(x: 1, y: 2)  // …", dslSelector: nil,
                                             dslCode: "tap(x: 1, y: 2)",
                                             dslNotes: [.coordinates, .pressedPoint(x: 12.34, y: 5.06), .indexedSelector,
                                                        .relativeSelector, .typedValue],
                                             step: nil, bridgeStarting: false, deliveryUnknown: false)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        XCTAssertEqual(object["dslCode"] as? String, "tap(x: 1, y: 2)")
        let notes = try XCTUnwrap(object["dslNotes"] as? [[String: Any]])
        XCTAssertEqual(notes.map { $0["kind"] as? String },
                       ["coordinates", "pressedPoint", "indexedSelector", "relativeSelector", "typedValue"])
        XCTAssertEqual(notes[1]["x"] as? Double, 12.3)
        XCTAssertEqual(notes[1]["y"] as? Double, 5.1)
        XCTAssertNil(notes[0]["x"])
        let empty = ApiLiveActionResultEvent(ok: false, error: "x", app: nil, dsl: nil, dslSelector: nil, dslCode: nil,
                                             dslNotes: nil, step: nil, bridgeStarting: false, deliveryUnknown: false)
        let emptyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(empty)) as? [String: Any])
        XCTAssertTrue(emptyObject["dslCode"] is NSNull)
        XCTAssertTrue(emptyObject["dslNotes"] is NSNull)
    }

    /// 拡張の訳の表(live.ts の live.dslNote.<kind>)は serve の kind を全部持ち、英語の文は serve と同じ
    /// (kind を足して訳を足し忘れると、その但し書きの行は日本語でも英語のまま出る = 拡張の displayedDsl)
    func testExtensionTranslatesEveryNoteKind() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("vscode-fleetest/src/i18n/strings/live.ts")
        let table = try String(contentsOf: url, encoding: .utf8)
        let notes: [(kind: String, note: LiveDSLNote)] = [
            ("coordinates", .coordinates), ("pressedPoint", .pressedPoint(x: 1, y: 2)), ("indexedSelector", .indexedSelector),
            ("relativeSelector", .relativeSelector), ("typedValue", .typedValue),
        ]
        for (kind, note) in notes {
            let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(note)) as? [String: Any])
            XCTAssertEqual(encoded["kind"] as? String, kind)
            XCTAssertTrue(table.contains("\"live.dslNote.\(kind)\""), "live.ts に live.dslNote.\(kind) が無い")
            let english = note.english.replacingOccurrences(of: "(1, 2)", with: "({x}, {y})")
            XCTAssertTrue(table.contains("en: \"\(english)\""), "live.ts の英語が serve と違う: \(english)")
        }
    }

    func testActionResultAlwaysCarriesTheStepKey() throws {
        func json(_ step: FlowStep?) throws -> [String: Any] {
            let event = ApiLiveActionResultEvent(ok: true, error: nil, app: nil, dsl: nil, dslSelector: nil,
                                                 dslCode: nil, dslNotes: nil, step: step,
                                                 bridgeStarting: false, deliveryUnknown: false)
            let data = try JSONEncoder().encode(event)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let none = try json(nil)
        XCTAssertTrue(none.keys.contains("step"))
        XCTAssertTrue(none["step"] is NSNull)
        let some = try json(FlowStep(action: "restartApp", text: "com.example.app"))
        let object = try XCTUnwrap(some["step"] as? [String: Any])
        XCTAssertEqual(object["action"] as? String, "restartApp")
        XCTAssertEqual(object["text"] as? String, "com.example.app")
    }
}
