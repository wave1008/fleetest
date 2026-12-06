// シナリオのレポート(.md)の書き手と読み手の形の取りこぼしをソース走査で落とす。
// ①読む側は箇条書きの項目を `ReportListItem` で判定する(字下げした入れ子の項目を `hasPrefix("- ")` で取りこぼさない)。見ているのは
//   レポートの型を参照するファイルの `hasPrefix` の直書きだけ(`starts(with:)`・正規表現の `^- ` は見ない = 書くなら ReportListItem を通す)
// ②書き手の1行(`ScenarioReportWriter.flatLine`)へ入れる利用者の文字列・それを引く理由・セレクタの要約は `markdownLiteral` を通す

import Foundation
import XCTest
@testable import FTDSL

final class ReportListItemScanTests: XCTestCase {

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func source(_ relative: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// シナリオのレポートを扱う Sources の Swift のファイル(本文がレポートの書き手・読み手・パッチの型を参照する。ファイル名では決められない =
    /// 名前に Report を含まない読み手もある)。ReportListItem 自身を除く
    private static func reportFiles() throws -> [String] {
        let sources = root.appendingPathComponent("Sources")
        guard let walker = FileManager.default.enumerator(atPath: sources.path) else { return [] }
        let markers = ["ScenarioReportWriter", "ResponseReportPatch", "ScenarioReportNotice", "ScenarioReportText"]
        return try walker.compactMap { $0 as? String }
            .filter { $0.hasSuffix(".swift") && !$0.hasSuffix("/ReportListItem.swift") }
            .filter { path in
                let text = try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8)
                return markers.contains { text.contains($0) }
            }
            .map { "Sources/\($0)" }
    }

    func testReportReadersUseReportListItemInsteadOfAListPrefix() throws {
        let files = try Self.reportFiles()
        XCTAssertGreaterThan(files.count, 3, "走査が空回りしていない")
        let offenders = try files.filter { try Self.source($0).contains(#"hasPrefix("- ")"#) || Self.source($0).contains(#"hasPrefix("  - ")"#) }
        XCTAssertEqual(offenders, [], "箇条書きの項目の判定は ReportListItem.isItem / isTopLevelItem を通す(字下げした入れ子の項目を取りこぼす)")
    }

    func testReportListItemReadsIndentedItems() {
        XCTAssertTrue(ReportListItem.isItem("    - 中"))
        XCTAssertTrue(ReportListItem.isItem("- 外"))
        XCTAssertFalse(ReportListItem.isItem("### action"))
        XCTAssertFalse(ReportListItem.isTopLevelItem("  - 中"))
    }
}

final class ReportWriterEscapeScanTests: XCTestCase {

    /// `flatLine` の本体
    static func flatLineBody(_ source: String) -> String? {
        guard let start = source.range(of: "private static func flatLine("),
              let end = source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex) else { return nil }
        return String(source[start.upperBound..<end.lowerBound])
    }

    /// `body` の中で、`tokens` のどれかが `markdownLiteral(` の括弧の外に現れた箇所(行の抜粋)
    static func unescapedUses(in body: String, tokens: [String]) -> [String] {
        let chars = Array(body)
        // 各文字が markdownLiteral( … ) の内側か
        var inside = [Bool](repeating: false, count: chars.count)
        let openers = ["markdownLiteral(", "markdownSubItems("].map(Array.init)  // どちらもエスケープを通す入口
        var i = 0
        while i < chars.count {
            if let opener = openers.first(where: { i + $0.count <= chars.count && Array(chars[i..<(i + $0.count)]) == $0 }) {
                var depth = 1, j = i + opener.count
                while j < chars.count, depth > 0 {
                    if chars[j] == "(" { depth += 1 } else if chars[j] == ")" { depth -= 1 }
                    if depth > 0 { inside[j] = true }
                    j += 1
                }
                i = j
            } else { i += 1 }
        }
        var found: [String] = []
        for token in tokens {
            guard let regex = try? NSRegularExpression(pattern: "(?<!let )(?<![A-Za-z0-9_.])" + NSRegularExpression.escapedPattern(for: token) + "(?![A-Za-z0-9_])")
            else { continue }
            for match in regex.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
                guard let range = Range(match.range, in: body) else { continue }
                let offset = body.distance(from: body.startIndex, to: range.lowerBound)
                if !inside[offset] {
                    let line = body[..<range.lowerBound].split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
                    found.append("\(token): …\(line.suffix(60))")
                }
            }
        }
        return found
    }

    static let userTextTokens = ["step.comment", "step.description", "reason", "locator.summary"]

    func testFlatLinePassesEveryUserTextThroughMarkdownLiteral() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/ScenarioReportWriter.swift"), encoding: .utf8)
        let body = try XCTUnwrap(Self.flatLineBody(source), "flatLine が見つからない(改名したらここも直す)")
        XCTAssertTrue(body.contains("markdownLiteral("), "走査が空回りしていない")
        XCTAssertEqual(Self.unescapedUses(in: body, tokens: Self.userTextTokens), [],
                       "レポートの1行へ入れる利用者の文字列・理由・セレクタの要約は markdownLiteral を通す(書式・HTML として消える)")
    }

    func testTheScanFlagsAnUnescapedUse() {
        let body = #"""
            let text = markdownLiteral(step.comment ?? step.description)
            case .failed(let reason):
                return "- \(text) ❌\n  - \(reason)\n"
            """#
        XCTAssertEqual(Self.unescapedUses(in: body, tokens: Self.userTextTokens).count, 1)
        XCTAssertEqual(Self.unescapedUses(in: body.replacingOccurrences(of: "\\(reason)", with: "\\(markdownLiteral(reason))"),
                                          tokens: Self.userTextTokens), [])
    }
}
