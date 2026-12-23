// `screenshot()` の生の絵は、XCUITest の横向きでは画素が縦のまま向きだけを持つ。要素の枠で画素を読む呼び手は
// `ImageDownscale.displayOriented…` を通す(通さないと別の場所を読む・「読めない」に倒れる)。
// 呼び出しを1つずつ表にして固定する = 新しい呼び出しは、向きを直すか理由を書くまで落ちる

import XCTest

final class RawScreenshotCropScanTests: XCTestCase {

    /// ドライバを使う側のモジュール(ドライバとブリッジの実装は対象外)
    private let roots = ["Sources/FTCore", "Sources/FTDSL", "Sources/FTScenarioRunner", "Sources/fleetest-mcp", "Sources/fleetest"]

    /// 画素を枠で読むファイル = 呼び出しの数だけ同じファイルで向きを直している
    private let oriented: [String: Int] = [
        "Sources/FTCore/ClearResidualCheck.swift": 1,
        "Sources/FTCore/StepExecutor+JudgmentCapture.swift": 2,
        "Sources/FTCore/StepExecutor+RenderCollapse.swift": 1,
        "Sources/FTCore/StepExecutor+TypeClear.swift": 1,
        "Sources/FTCore/StepExecutor+XCUITestTreeConsult.swift": 1,
        "Sources/fleetest-mcp/MCPServer+LinkText.swift": 1,
    ]

    /// 直さなくてよいファイル(呼び出しの数と理由)
    private let exempt: [String: (calls: Int, reason: String)] = [
        "Sources/FTCore/ActionCountingDriver.swift": (1, "転送だけ"),
        "Sources/FTCore/BlankWorkerTriage.swift": (2, "画面全体の一色を見るだけ"),
        "Sources/FTCore/RunOrchestrator+Supervision.swift": (1, "画面全体の一色を見るだけ"),
        "Sources/FTCore/StepExecutor.swift": (1, "絵のハッシュだけ(Android)"),
        "Sources/FTDSL/FTRuntime+FailureEvidence.swift": (2, "レポートの絵(FailureEvidenceImage が向きを直す)"),
        "Sources/FTDSL/FTRuntime+PerformCustom.swift": (3, "録画の静止画とレポートの添付(切り抜かない)"),
        "Sources/fleetest-mcp/MCPServer+ScreenTools.swift": (3, "全面の一色の注記・返す絵(向きを直して返す)・VisionClassifier.crop(中で直す)"),
        "Sources/fleetest/ApiLiveCommand.swift": (1, "縮小して表示する(切り抜かない)"),
        "Sources/fleetest/ApiMonitorCommand+DeviceState.swift": (1, "モニターの絵(切り抜かない)"),
        "Sources/fleetest/ManualDriveCommands.swift": (1, "ファイルへ保存するだけ"),
        "Sources/fleetest/VisionCommands.swift": (1, "VisionClassifier.crop(中で直す)"),
    ]

    private func count(_ pattern: String, in text: String) -> Int {
        text.components(separatedBy: pattern).count - 1
    }

    func testEveryRawScreenshotCallIsOrientedOrExplained() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var found: [String: Int] = [:]
        var sources: [String: String] = [:]
        for directory in roots {
            let files = try XCTUnwrap(FileManager.default.enumerator(atPath: root.appendingPathComponent(directory).path))
            for case let name as String in files where name.hasSuffix(".swift") {
                let path = "\(directory)/\(name)"
                let code = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
                    .split(separator: "\n", omittingEmptySubsequences: false)
                    .map { line in line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? String(line) }
                    .joined(separator: "\n")
                let calls = count(".screenshot()", in: code)
                if calls > 0 {
                    found[path] = calls
                    sources[path] = code
                }
            }
        }
        var expected = oriented
        for (path, entry) in exempt { expected[path] = entry.calls }
        XCTAssertEqual(found, expected,
                       "screenshot() の呼び出しが増減した。要素の枠で画素を読むなら ImageDownscale.displayOrientedPNG を通して oriented へ、"
                        + "読まないなら理由を付けて exempt へ")
        for (path, calls) in oriented {
            XCTAssertGreaterThanOrEqual(count("ImageDownscale.displayOrientedPNG(", in: sources[path] ?? ""), calls,
                                        "\(path) の screenshot() の絵が向きを直さずに使われている")
        }
    }
}
