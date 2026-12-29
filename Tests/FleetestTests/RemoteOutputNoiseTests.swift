// ssh の出力は stderr 混じり(設定の警告などの行が前に付く)。`echo $HOME` の出力を丸ごとパスにしない
// (ssh が要るのでソースで固定する。行の選び方そのものは FTCoreTests の RemoteDispatchTests)

import XCTest

final class RemoteOutputNoiseTests: XCTestCase {
    func testEveryHomeProbeTakesTheHomeLine() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest")
        var probes = 0
        for file in try FileManager.default.contentsOfDirectory(atPath: directory.path) where file.hasSuffix(".swift") {
            let text = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
            let count = text.components(separatedBy: "\"echo $HOME\"").count - 1
            guard count > 0 else { continue }
            probes += count
            XCTAssertGreaterThanOrEqual(text.components(separatedBy: "RemoteProbe.homeLine(").count - 1, count,
                                        "\(file): take the $HOME line with RemoteProbe.homeLine")
        }
        XCTAssertGreaterThanOrEqual(probes, 2)
    }
}
