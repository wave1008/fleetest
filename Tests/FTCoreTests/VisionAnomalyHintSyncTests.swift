// テストの実行スクリプト(Scripts/unit-tests.py・source-scan-tests.py)が「Vision の縮退(機械の状態)」と案内する印と、
// その印の定義元(FindImage の degeneratePrints / inconsistentPrints の文言)の同期を固定する。
// 文言だけ変えると案内が黙って出なくなり、赤が push を止めた理由をまた手で切り分けることになる
import XCTest

final class VisionAnomalyHintSyncTests: XCTestCase {
    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    func testEveryMarkerInTheTestScriptsIsAPrefixOfAFindImageError() throws {
        let script = try String(contentsOf: Self.repoRoot.appendingPathComponent("Scripts/unit-tests.py"), encoding: .utf8)
        let source = try String(contentsOf: Self.repoRoot.appendingPathComponent("Sources/FTCore/FindImage.swift"), encoding: .utf8)
        let block = try XCTUnwrap(script.range(of: "VISION_ANOMALY_MARKERS = (").map { script[$0.upperBound...] }
            .flatMap { rest in rest.range(of: ")").map { rest[..<$0.lowerBound] } }, "VISION_ANOMALY_MARKERS が見つからない")
        let markers = block.split(separator: "\n").compactMap { line -> String? in
            guard let open = line.firstIndex(of: "\""), let close = line.lastIndex(of: "\""), open < close else { return nil }
            return String(line[line.index(after: open)..<close])
        }
        XCTAssertEqual(markers.count, 2, "印が読めていない —— 走査の前提が崩れた: \(markers)")
        for marker in markers {
            XCTAssertTrue(source.contains("return \"\(marker)"),
                          "Scripts/unit-tests.py の印 \"\(marker)\" が FindImage.swift の縮退の文言の先頭に無い —— 文言を変えたら印も合わせる")
        }
    }
}
