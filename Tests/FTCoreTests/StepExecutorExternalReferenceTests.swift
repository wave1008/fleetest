// 判定の型・MCP・DSL が `StepExecutor` の static の判定を呼ぶと依存の向きが逆転する(MN-57)。
// 外から呼んでよい `StepExecutor.<member>` を表 `allowed` に固定し、表に無い参照を足すと落ちる。
// **判定を足すなら FTCore の型に置く**(`ContentSignature` / `OwnDialogWindows` 等。呼び手は中核を呼ぶ)。
//
// 走査: Sources 配下の .swift(Generated/ と、Sources/FTCore の名前が `StepExecutor` で始まるファイル = 実行機の自分自身を除く)から、
// コメントと文字列リテラルの中身を外した上で(補間の中はコードとして残す = `codeOnly`)`StepExecutor.<小文字始まりの名前>` を集める
// (`StepExecutor.InterruptHandler` のような型名は対象外)。表に残っているのに参照が無い名前も落とす = 表を締めておく。
// `StepExecutor` で始まるファイルは丸ごと除くので、その中に置いた最上位の型は参照を見られない —— その型の集合を `executorFileTypes` に
// 固定し、増えたら落とす(判定の型は `StepExecutor` で始まらないファイルに置く)
// 見えない形: `StepExecutor` で始まらないファイルの中の `extension StepExecutor` からの `Self.<member>`(実行機の拡張 = 自分自身として扱う)

import Foundation
import XCTest

final class StepExecutorExternalReferenceTests: XCTestCase {

    /// 実行機の外から参照してよい `StepExecutor.<member>`(実行機の入口・定数・実行機の状態を読む口)。判定は入れない
    static let allowed: Set<String> = [
        "branchConditionAbsenceSubject", "defaultLocatorRetryAttempts", "halfOpenSheetHint",
        "maxInterruptDismissalsPerStep", "noVMServiceReason",
        "openURLSentWithoutPackageText", "readClearResidual", "renderCollapseEveryAssertionKey",
        "renderCollapseInjectionKey", "runnerEmptyRefusalPrefix", "screenFact"
    ]

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private static let reference = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9_])StepExecutor\\.([a-z_][A-Za-z0-9_]*)")

    /// コードの部分だけを残す(コメント・文字列リテラルの中身を落とし、**文字列の補間 `\\( … )` の中はコードとして残す**)。
    /// 正規表現で順に剥がすと、文字列の中の `/*` が偽のコメントを開いて後の行を丸ごと隠し、補間の中の参照も消える
    /// (どちらも実在した形)。入れ子のブロックコメント・`"""`・raw 文字列(`#"…"#`)も扱う。改行は残す
    static func codeOnly(_ text: String) -> String {
        enum Frame { case code(depth: Int, interpolation: Bool), string(multiline: Bool, hashes: Int) }
        let c = Array(text)
        var out: [Character] = []
        out.reserveCapacity(c.count)
        var stack: [Frame] = [.code(depth: 0, interpolation: false)]
        var i = 0
        func at(_ k: Int) -> Character? { k < c.count ? c[k] : nil }
        func hashes(from k: Int, count: Int) -> Bool { (0..<count).allSatisfy { at(k + $0) == "#" } }
        while i < c.count {
            switch stack[stack.count - 1] {
            case .code(let depth, let interpolation):
                let ch = c[i]
                if ch == "/", at(i + 1) == "/" {
                    while i < c.count, c[i] != "\n" { i += 1 }
                } else if ch == "/", at(i + 1) == "*" {
                    var nest = 1
                    i += 2
                    while i < c.count, nest > 0 {
                        if c[i] == "/", at(i + 1) == "*" { nest += 1; i += 2 }
                        else if c[i] == "*", at(i + 1) == "/" { nest -= 1; i += 2 }
                        else { if c[i] == "\n" { out.append("\n") }; i += 1 }
                    }
                } else if ch == "#" || ch == "\"" {
                    var h = 0
                    while at(i + h) == "#" { h += 1 }
                    guard at(i + h) == "\"" else { out.append(ch); i += 1; continue }
                    let multiline = at(i + h + 1) == "\"" && at(i + h + 2) == "\""
                    stack.append(.string(multiline: multiline, hashes: h))
                    out.append(contentsOf: "\"\"")
                    i += h + (multiline ? 3 : 1)
                } else if ch == "(" {
                    stack[stack.count - 1] = .code(depth: depth + 1, interpolation: interpolation)
                    out.append(ch); i += 1
                } else if ch == ")" {
                    if interpolation, depth == 0 { stack.removeLast(); i += 1; continue }
                    stack[stack.count - 1] = .code(depth: max(0, depth - 1), interpolation: interpolation)
                    out.append(ch); i += 1
                } else {
                    out.append(ch); i += 1
                }
            case .string(let multiline, let h):
                let ch = c[i]
                if ch == "\\", hashes(from: i + 1, count: h) {
                    let next = i + 1 + h
                    if at(next) == "(" {
                        out.append(" ")
                        stack.append(.code(depth: 0, interpolation: true))
                        i = next + 1
                    } else {
                        if at(next) == "\n" { out.append("\n") }  // 複数行の文字列の行継ぎ(`\` + 改行)も改行の数を保つ
                        i = next + 1
                    }
                } else if ch == "\"", (!multiline || (at(i + 1) == "\"" && at(i + 2) == "\"")),
                          hashes(from: i + (multiline ? 3 : 1), count: h) {
                    stack.removeLast()
                    i += (multiline ? 3 : 1) + h
                } else {
                    if ch == "\n" { out.append("\n") }
                    i += 1
                }
            }
        }
        return String(out)
    }

    /// 参照している名前 → 参照しているファイル(リポジトリ相対)と、走査したファイル数
    private static func scan() throws -> (references: [String: Set<String>], files: Int) {
        let root = repoRoot
        let sources = root.appendingPathComponent("Sources")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var references: [String: Set<String>] = [:]
        var files = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            if relative.contains("/Generated/") || relative.hasPrefix("Sources/FTCore/StepExecutor") { continue }
            files += 1
            let stripped = codeOnly(try String(contentsOf: url, encoding: .utf8))
            for match in reference.matches(in: stripped, range: NSRange(stripped.startIndex..., in: stripped)) {
                guard let range = Range(match.range(at: 1), in: stripped) else { continue }
                references[String(stripped[range]), default: []].insert(relative)
            }
        }
        return (references, files)
    }

    func testNoNewStaticReferencesToStepExecutor() throws {
        let (references, files) = try Self.scan()
        // 走査が Sources に届いていることの確認(0 件だと「常に緑」と区別できない)
        XCTAssertGreaterThanOrEqual(files, 300, "Sources の .swift が見つからない —— 走査の前提が崩れた")
        let added = references.keys.filter { !Self.allowed.contains($0) }.sorted()
        let detail = added.map { "StepExecutor.\($0) ← \(references[$0]!.sorted().joined(separator: ", "))" }
        XCTAssertEqual(added, [], "\n" + detail.joined(separator: "\n")
            + "\n判定なら FTCore の型へ置く(呼び手は中核を呼ぶ)。実行機の入口や定数なら allowed の表へ足す")
    }

    func testAllowedTableHasNoStaleEntries() throws {
        let (references, _) = try Self.scan()
        let stale = Self.allowed.filter { references[$0] == nil }.sorted()
        XCTAssertEqual(stale, [], "\n" + stale.joined(separator: "\n") + "\nもう参照されていない名前は allowed の表から外す")
    }

    /// 剥がし方の自己検査(補間の中の参照は残す・文字列の中の `/*` でコメントを開かない・コメントと文字列の中身は落とす)
    func testCodeOnlyKeepsInterpolationAndIgnoresCommentMarkersInStrings() {
        let sample = ##"""
        let a = "\(x) \(StepExecutor.inInterpolation(y))"
        let b = "Edit(~/.config/**)" ; StepExecutor.afterSlashStarString()
        let c = "TestProjects/*/reports/"
        // StepExecutor.inLineComment()
        /* StepExecutor.inBlock() /* nested */ StepExecutor.stillInBlock() */
        let d = "StepExecutor.inString()"
        let e = #"raw \(StepExecutor.notInterpolated) "# ; let f = #"\#(StepExecutor.rawInterpolation)"#
        let g = """
            StepExecutor.inMultiline()
            \(StepExecutor.multilineInterpolation)
            """
        StepExecutor.plainCode(f(g(1)))
        """##
        let code = Self.codeOnly(sample)
        let names = Self.reference.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap {
            Range($0.range(at: 1), in: code).map { String(code[$0]) }
        }
        XCTAssertEqual(names, ["inInterpolation", "afterSlashStarString", "rawInterpolation", "multilineInterpolation", "plainCode"])
        XCTAssertEqual(code.components(separatedBy: "\n").count, sample.components(separatedBy: "\n").count, "改行の数を保つ")
    }

    /// `StepExecutor` で始まるファイルに置いてよい最上位の型(実行機の結果・状態・その場の入れ物)。判定の型は足さず別ファイルへ置く
    static let executorFileTypes: Set<String> = [
        "AssertFreshRetry", "EvidenceImageSource", "FirstFrameGateUse", "ModalGateState", "ReplayDelegate",
        "ScrollSwipeInBottomGestureBand", "SearchGestureEntry", "SearchGestureLogLimits", "SearchGestureLogState", "SelectChoice",
        "SnapshotFreshness", "StepExecutor", "StepOutcome", "StepResult", "StepTiming", "TouchLandsAsked", "VisibilityEvalFacts",
        "VisibilityEvidence", "VisibilityFailureCrop", "VisibilityStage", "VisibilityStageOutcome", "VisibilityVerdict",
    ]

    private static let topLevelType = try! NSRegularExpression(
        pattern: "^(?:@\\w+(?:\\([^)]*\\))? +)*(?:[a-z]+ +)*(?:struct|enum|class|actor|protocol) +([A-Z][A-Za-z0-9_]*)",
        options: [.anchorsMatchLines])

    func testExecutorFilesDeclareNoNewTopLevelTypes() throws {
        let root = Self.repoRoot.appendingPathComponent("Sources/FTCore")
        var found: Set<String> = []
        for name in try FileManager.default.contentsOfDirectory(atPath: root.path)
        where name.hasPrefix("StepExecutor") && name.hasSuffix(".swift") {
            let code = Self.codeOnly(try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8))
            for match in Self.topLevelType.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                if let range = Range(match.range(at: 1), in: code) { found.insert(String(code[range])) }
            }
        }
        XCTAssertTrue(found.contains("StepExecutor"), "StepExecutor の宣言が見つからない —— 走査の前提が崩れた")
        XCTAssertEqual(found.subtracting(Self.executorFileTypes).sorted(), [],
                       "StepExecutor で始まるファイルに最上位の型が増えた。判定の型なら別ファイルへ置く(このテストの参照の走査が見ない)")
        XCTAssertEqual(Self.executorFileTypes.subtracting(found).sorted(), [], "もう無い型は executorFileTypes の表から外す")
    }
}
