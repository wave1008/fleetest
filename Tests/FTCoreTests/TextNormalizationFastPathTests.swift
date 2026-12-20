// `TextNormalization.apply` の速い経路(`passesThrough` が真ならクラスタに分けずに返す)が、遅い経路(`slowApply`)と同じ答えを返すこと。
// 破ると: 見えない文字・空白の種類を含むラベルで、セレクタの一致・テキストの比較が遅い経路と割れる(誤った赤・誤った緑)
import XCTest
@testable import FTCore

final class TextNormalizationFastPathTests: XCTestCase {
    /// 規則に掛かる文字を1つずつ含む形と、掛からない形(結合文字・ASCII の記号・日本語)
    private let handPicked = [
        "", " ", "  A  B ", "A\tB", "A\r\nB", "\u{00A0} 埼京線", "中央線\u{200D}\u{FEFF}\u{2060}", "👨\u{200D}👩", "❤\u{FE0F}", "7\u{FE0E}",
        "1\u{FE0F}\u{20E3}", "葛\u{E0100}", "A\u{034F}B", "e\u{0301}", " \u{0301}x", "全角\u{3000}空白", "thin\u{2009}space", "\u{200B}",
        "Settings", "a  b", "東京駅 → 新宿駅", "¥1,200", "~!@#$%^&*()_+{}|:\"<>?", "\u{7F}", "\u{85}NEL", "\u{2028}",
        "🇯🇵", "\u{1100}\u{1161}", "👍\u{1F3FD}", "1\u{20E3}", "\u{3164}", "x\u{E0041}",
    ]

    func testTheFastPathAgreesWithTheSlowPathOnTheCorpusAndTheEdgeCases() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 40, "コーパスに届いていない")
        var strings = handPicked
        for file in files {
            let snap = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for e in snap.elements { strings += [e.label, e.value, e.identifier].compactMap { $0 } }
        }
        var fast = 0, slow = 0, diffs: [String] = []
        for s in strings {
            TextNormalization.passesThrough(s) ? (fast += 1) : (slow += 1)
            // スカラ列で比べる(String の `==` は正準等価 = NFC/NFD の書き換えを見逃す)
            for mode in [TextNormalization.selector, .text] where Array(mode.apply(s).unicodeScalars) != Array(mode.slowApply(s).unicodeScalars) {
                diffs.append("\(mode) \(s.unicodeScalars.map { String($0.value, radix: 16) })")
            }
        }
        XCTAssertEqual(diffs, [], diffs.joined(separator: "\n"))
        // 両方の経路を通していること(片方だけだと等価を見ていない)
        XCTAssertGreaterThan(fast, 1000)
        XCTAssertGreaterThan(slow, 20)
    }
}
