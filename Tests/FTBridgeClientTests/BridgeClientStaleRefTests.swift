// ブリッジの「古い ref を撃たずに断る」応答(422 + reason)が型付きの DriverError.staleRef に写ることを固定する。
// 本文の文言ではなく構造化された reason で分岐する。

import XCTest
import FTCore
@testable import FTBridgeClient

final class BridgeClientStaleRefTests: XCTestCase {

    private func response(_ status: Int) -> URLResponse {
        HTTPURLResponse(url: URL(string: "http://127.0.0.1:8123/tap")!, statusCode: status,
                        httpVersion: nil, headerFields: nil)!
    }

    func testReasonMapsToStaleRef() throws {
        let body = try JSONEncoder().encode(ErrorResponse(error: "moved", reason: BridgeAPI.staleRefReason))
        XCTAssertThrowsError(try BridgeClient.check(response: response(422), data: body)) { error in
            guard case DriverError.staleRef(let detail)? = error as? DriverError else {
                return XCTFail("staleRef になっていない: \(error)")
            }
            XCTAssertEqual(detail, "moved")
        }
    }

    /// 押す前の当たり判定で何も押さずに断った in-app の 501 は、本文でなく reason で realTouchElsewhere に写る
    func testRealTouchElsewhereReasonMapsToItsCase() throws {
        let body = try JSONEncoder().encode(ErrorResponse(error: "lands on another view",
                                                          reason: BridgeAPI.realTouchElsewhereReason))
        XCTAssertThrowsError(try BridgeClient.check(response: response(501), data: body)) { error in
            guard case DriverError.realTouchElsewhere(let detail)? = error as? DriverError else {
                return XCTFail("realTouchElsewhere になっていない: \(error)")
            }
            XCTAssertEqual(detail, "lands on another view")
            XCTAssertFalse(DriverError.isBridgeIncapable(error), "501 でも不能の回し先(tapViaTypeDriver)へ流さない")
        }
    }

    /// 要求の値だけで撃つ前に断った 422(in-app の画面の外の座標)は argument-rejected = レーンの連続失敗に数えない
    func testInvalidArgumentReasonMapsToArgumentRejected() throws {
        let body = try JSONEncoder().encode(ErrorResponse(error: "the point (800, 300) is outside the screen",
                                                          reason: BridgeAPI.invalidArgumentReason))
        XCTAssertThrowsError(try BridgeClient.check(response: response(422), data: body)) { error in
            guard case DriverError.argumentRejected(let detail)? = error as? DriverError else {
                return XCTFail("argumentRejected になっていない: \(error)")
            }
            XCTAssertTrue(detail.contains("outside the screen"), detail)
            XCTAssertEqual(StepFailureKind.of(thrown: error), .argumentRejected)
        }
    }

    /// in-app の /pressEnter が「Flutter の欄のリターンキーは改行」と撃たずに断った 409 は returnKeyInsertsLine
    /// (入力系の 409 と同じく XCUITest へ回してよい = isTextInputFallback)
    func testReturnKeyInsertsLineReasonMapsToItsOwnCaseAndStillFallsBack() throws {
        let body = try JSONEncoder().encode(ErrorResponse(error: "did not press Enter", reason: BridgeAPI.returnKeyInsertsLineReason))
        XCTAssertThrowsError(try BridgeClient.check(response: response(409), data: body)) { error in
            guard case DriverError.returnKeyInsertsLine(let detail)? = error as? DriverError else {
                return XCTFail("returnKeyInsertsLine になっていない: \(error)")
            }
            XCTAssertEqual(detail, "did not press Enter")
            XCTAssertTrue(DriverError.isTextInputFallback(error))
        }
    }

    /// アプリへの ref の撃ち(/tap /type /clear /press)は控えた期待を添え、システム UI の /systemui/tap は添えない
    /// (システム UI の ref はアプリの ref と別の番号の振り方)
    func testAppRefRequestsCarryTheExpectationAndSystemUITapDoesNot() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTBridgeClient")
        let text = try ["BridgeClient+Gestures.swift", "BridgeClient+AppLifecycle.swift"]
            .map { try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }.joined(separator: "\n")
        XCTAssertTrue(text.contains(#"post("/tap", body: TapRequest(ref: ref, expect: refExpectations[ref],"#))
        XCTAssertTrue(text.contains(#"post("/press", body: PressRequest(ref: ref, duration: duration, expect: refExpectations[ref])"#))
        XCTAssertTrue(text.contains(#"post("/systemui/tap", body: TapRequest(ref: ref),"#))
    }

    /// 測定用のプローブは `FT_STALE_TAP_PROBE=1` のときだけ(既定は送らない = ランナーは撮り直さない)。
    /// 欄は省略時に JSON から消える(旧ブリッジにも新ブリッジにも既定のまま届く)
    func testStaleTapProbeIsOnlyForTheExplicitSwitch() throws {
        XCTAssertTrue(BridgeClient.staleTapProbeEnabled([BridgeClient.staleTapProbeKey: "1"]))
        for value in [nil, "0", "true", ""] as [String?] {
            let env = value.map { [BridgeClient.staleTapProbeKey: $0] } ?? [:]
            XCTAssertFalse(BridgeClient.staleTapProbeEnabled(env), "\(String(describing: value))")
        }
        let omitted = String(decoding: try JSONEncoder().encode(TapRequest(ref: 3)), as: UTF8.self)
        XCTAssertFalse(omitted.contains("probeStaleRef"), omitted)
        let sent = try JSONDecoder().decode(TapRequest.self,
                                            from: JSONEncoder().encode(TapRequest(ref: 3, probeStaleRef: true)))
        XCTAssertEqual(sent.probeStaleRef, true)
    }

    /// rotate の 501(iPad の in-app)は元の向きの控えを捨て、422(整定しない)は残す。
    /// 応答の写像(check)から通す = 実際に投げられる型で判定が効くことまで見る
    func testRotateKeepsTheOriginalOnlyWhenTheBridgeTriedToRotate() throws {
        let body = try JSONEncoder().encode(ErrorResponse(error: "rotate does not work via the in-app bridge on iPad"))
        XCTAssertThrowsError(try BridgeClient.check(response: response(501), data: body)) { error in
            XCTAssertFalse(BridgeClient.keepsOriginalOrientation(afterRotateError: error), "\(error)")
        }
        XCTAssertThrowsError(try BridgeClient.check(response: response(422), data: body)) { error in
            XCTAssertTrue(BridgeClient.keepsOriginalOrientation(afterRotateError: error), "\(error)")
        }
    }

    /// 理由の無い 422 は従来どおり badResponse(本文に stale-ref と書いてあっても写さない)
    func testPlain422StaysBadResponse() throws {
        let body = try JSONEncoder().encode(ErrorResponse(error: "stale-ref in the text only"))
        XCTAssertThrowsError(try BridgeClient.check(response: response(422), data: body)) { error in
            guard case DriverError.badResponse(let status, _)? = error as? DriverError else {
                return XCTFail("badResponse になっていない: \(error)")
            }
            XCTAssertEqual(status, 422)
        }
    }
}
