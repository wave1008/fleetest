import XCTest
@testable import fleetest

/// プロファイルなしの Android の run は、実行ログの見出し `▶ <シナリオ> [<label>]` で端末を言う。
/// serial が無いときは端末を言えないので "android" のまま(欄の中身を推測で埋めない = DR-1)
final class DirectAndroidWorkerLabelTests: XCTestCase {
    func testLabelNamesTheSerial() {
        XCTAssertEqual(RunScenarios.directAndroidLabel(serial: "14141JEC204922"), "android:14141JEC204922")
    }

    func testLabelWithoutSerialStaysPlatform() {
        XCTAssertEqual(RunScenarios.directAndroidLabel(serial: nil), "android")
    }

    /// 2つの組み立て箇所(逐次・並列)が両方この関数を通る。片方だけ "android" の直書きに戻ると、その経路の見出しが端末を言わなくなる
    func testBothDirectWorkerSitesUseTheLabel() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/fleetest/Fleetest.swift").standardized
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "directAndroidLabel(serial: serial)").count - 1, 2)
        XCTAssertFalse(source.contains("workers.append(RunWorker(label: \"android\""))
    }
}
