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

    /// 入力以外の手は伏せない(tap のセレクタ等はそのまま)
    func testNonTypeStepIsUntouched() throws {
        let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "home", raw: ["cmd": "home"]), platform: "ios", snapshot: nil, screen: screen))
        XCTAssertEqual(rendered.step.action, "home")
        XCTAssertNil(rendered.step.note)
    }

    func testActionResultAlwaysCarriesTheStepKey() throws {
        func json(_ step: FlowStep?) throws -> [String: Any] {
            let event = ApiLiveActionResultEvent(ok: true, error: nil, app: nil, dsl: nil, dslSelector: nil, step: step,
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
