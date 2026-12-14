// `StepExecutor` 自身の static の判定(値を返す・副作用の無い関数)を表 `frozen` に固定する(MN-57・.claude/rules/executor.md)。
// `StepExecutorExternalReferenceTests` は実行機の外からの参照しか見ないので、実行機の中に判定の static を足しても止まらなかった。
// **ラチェット式**: 表に無い判定の static を足すと落ちる(判定は FTCore の型へ置く)。FTCore の型へ移したら表から外す
// (残っていると落ちる)。表に足して通さない。
//
// 走査: Sources/FTCore の全ファイル(`extension StepExecutor` は StepExecutor で始まらないファイルにもある = BackEffect 等)を
// `StepExecutorExternalReferenceTests.codeOnly` で剥がし、波括弧の入れ子を追って `class StepExecutor` / `extension StepExecutor` の直下の
// `static func` / `class func`(修飾子の順は問わない)と計算型の `static var` だけを見る(入れ子の型の中は対象外)。
// 引数の括弧の中の `{`(クロージャの既定値)では宣言を切らない。
// 判定に数えない: 戻り値が無い・`String` / `String?` / `[String]` / `Error`(文言は呼び手ごとに持つ)・`async` / `throws`(ドライバに触る)・
// 定数(`static let`・格納型の `static var`)

import Foundation
import XCTest

final class StepExecutorStaticJudgmentTests: XCTestCase {

    /// 実行機の直下に残っている判定の static(移し終えるまでの凍結)。増やさない
    static let frozen: Set<String> = [
        "acceptsScrollArgument", "awaitsFirstFrame", "bypassOnLastAttempt", "confirmationSawNothing", "contentAbove", "contents",
        "coveredStopDropsDirectionAdvice", "coveredTouchAcceptsScroll", "coveringHintResult", "endWaitBudget", "endWaitStart",
        "entrancePlan", "frame", "hasScrollContainer", "hitTestRemedyStep", "injectionFacts", "isFindImageAction",
        "isRetryableStaleRef", "isSurfaceTarget", "isTransitionTwin", "isUndeliveredBySystemAlert", "matchFirst",
        "matchInsideScrollFrame", "ms", "multiAreaHintParts", "recoveryJump", "relocate", "relocateAfterClear", "repollBypassesCache",
        "sameElement", "sameStateForRetake", "scaledMargins", "scopeContainerIsChildless", "screenMatches", "scrollFrameUnresolved",
        "searchClipContainer", "searchStoppedWithoutLooking", "settleSleepMs", "shortenedNudge", "targetWasInTreeBeforeKeyboard",
        "topIdentifiedElement", "topmostElementY", "unchangedRoundsForEdge", "visibleDragArea", "visibleTapRect",
    ]

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private static let executorHeader = try! NSRegularExpression(
        pattern: "\\b(?:extension|class)\\s+StepExecutor\\s*(?::[^{]*)?$")
    private static let modifier = "(?:(?:private|fileprivate|internal|public|nonisolated|final|override|@[A-Za-z]+)\\s+)*"
    private static let staticFunc = try! NSRegularExpression(
        pattern: "\\b(?:static|class)\\s+" + modifier + "func\\s+([A-Za-z_][A-Za-z0-9_]*)")
    /// 計算型の `static var 名前: 型 {`(`=` を含む格納型・クロージャで初期化する形は数えない)。型は1行に限る —— 初期化子の無い
    /// Optional の格納型(`static var x: T?` = 既定 nil)の後に続く関数の見出しまで、改行をまたいで型として読まないため
    private static let computedStaticVar = try! NSRegularExpression(
        pattern: "\\b(?:static|class)\\s+" + modifier + "var\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*:\\s*([^={\\n]+?)\\s*$")
    private static let notJudgment: Set<String> = ["", "Void", "()", "String", "String?", "[String]", "Error"]

    /// 剥がしたコードから、`StepExecutor` の直下で宣言された判定の static の名前
    static func judgments(inCode code: String) -> Set<String> {
        enum Scope { case executor, other }
        var stack: [Scope] = []
        var header = ""
        var found: Set<String> = []
        var parenDepth = 0
        for ch in code {
            if ch == "(" { parenDepth += 1 } else if ch == ")" { parenDepth = max(0, parenDepth - 1) }
            if parenDepth > 0 {   // 引数の既定値のクロージャ等: 宣言の見出しの一部
                header.append(ch)
                continue
            }
            switch ch {
            case "{":
                let range = NSRange(header.startIndex..., in: header)
                let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines)
                if executorHeader.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil {
                    stack.append(.executor)
                } else {
                    if stack.last == .executor, let match = staticFunc.matches(in: header, range: range).last,
                       let nameRange = Range(match.range(at: 1), in: header),
                       let signatureStart = Range(match.range, in: header)?.upperBound,
                       isJudgment(signature: String(header[signatureStart...])) {
                        found.insert(String(header[nameRange]))
                    } else if stack.last == .executor, staticFunc.firstMatch(in: header, range: range) == nil,
                              let match = computedStaticVar.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
                              let nameRange = Range(match.range(at: 1), in: trimmed),
                              let typeRange = Range(match.range(at: 2), in: trimmed),
                              !notJudgment.contains(String(trimmed[typeRange])) {
                        found.insert(String(trimmed[nameRange]))
                    }
                    stack.append(.other)
                }
                header = ""
            case "}":
                if !stack.isEmpty { stack.removeLast() }
                header = ""
            default:
                header.append(ch)
            }
        }
        return found
    }

    /// 名前の後ろ(引数の括弧から `{` の手前まで)から、値を返し効果を持たない関数か
    static func isJudgment(signature: String) -> Bool {
        let chars = Array(signature)
        var depth = 0
        var closeOfParameters: Int?
        var arrow: Int?
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "(" || ch == "[" || ch == "<" { depth += 1 }
            else if ch == ")" || ch == "]" || (ch == ">" && (i == 0 || chars[i - 1] != "-")) {
                depth -= 1
                if depth == 0, ch == ")", closeOfParameters == nil { closeOfParameters = i }
            } else if ch == "-", i + 1 < chars.count, chars[i + 1] == ">", depth == 0, closeOfParameters != nil {
                arrow = i
                break
            }
            i += 1
        }
        guard let close = closeOfParameters else { return false }
        let effectsEnd = arrow ?? chars.count
        let effects = String(chars[(close + 1)..<effectsEnd])
        if effects.contains("async") || effects.contains("throws") { return false }
        guard let arrow else { return false }
        var returnType = String(chars[(arrow + 2)...])
        if let whereRange = returnType.range(of: " where ") { returnType = String(returnType[..<whereRange.lowerBound]) }
        return !notJudgment.contains(returnType.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func scan() throws -> (names: Set<String>, files: Int) {
        let root = repoRoot.appendingPathComponent("Sources/FTCore")
        var names: Set<String> = []
        var files = 0
        for name in try FileManager.default.contentsOfDirectory(atPath: root.path) where name.hasSuffix(".swift") {
            files += 1
            let code = StepExecutorExternalReferenceTests.codeOnly(
                try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8))
            names.formUnion(judgments(inCode: code))
        }
        return (names, files)
    }

    func testNoNewStaticJudgmentsInExecutor() throws {
        let (names, files) = try Self.scan()
        // 走査が届いていることの確認(0 件だと「常に緑」と区別できない)
        XCTAssertGreaterThanOrEqual(files, 300, "Sources/FTCore の .swift が見つからない —— 走査の前提が崩れた")
        let added = names.subtracting(Self.frozen).sorted()
        XCTAssertEqual(added, [], "\n" + added.joined(separator: "\n")
            + "\nStepExecutor の直下に判定の static が増えた。FTCore の型へ置き、実行機はそれを呼ぶ(frozen の表へ足して通さない)")
    }

    func testFrozenTableHasNoStaleEntries() throws {
        let (names, _) = try Self.scan()
        let stale = Self.frozen.subtracting(names).sorted()
        XCTAssertEqual(stale, [], "\n" + stale.joined(separator: "\n") + "\n移した・消した名前は frozen の表から外す")
    }

    /// 走査の自己検査(入れ子の型の中・文言・効果つき・戻り値なしは数えない。複数行の宣言・既定値つきの引数・where も読む)
    func testScopeAndSignatureClassification() {
        let sample = """
        import Foundation
        extension StepExecutor {
            static func judged(_ a: Int, b: [Int] = []) -> Bool { a > 0 }
            static func multiline(
                _ a: (Int) -> Int,
                b: Int
            ) -> (x: Double, y: Double)? { if b > 0 { return nil }; return (1, 2) }
            static func generic<T: Equatable>(_ a: T) -> T? where T: Hashable { nil }
            static func wording(_ a: Int) -> String { "\\(a)" }
            static func refusal() -> Error { NSError(domain: "", code: 0) }
            static func effect() async -> Bool { true }
            static func throwing() throws -> Int { 0 }
            static func nothing() { }
            func instance() -> Bool { true }
            struct Nested { static func inNested() -> Bool { true } }
            enum Plan { case a; static func inEnum() -> Int { 0 } }
            static private func reordered() -> Bool { true }
            class func classFunc() -> Int { 0 }
            static nonisolated func isolatedOrder(_ a: Int) -> Bool { a > 0 }
            static func closureDefault(_ f: () -> Bool = { true }, g: (Int) -> Int = { $0 }) -> Bool { f() }
            static var computed: Bool { true }
            static var computedText: String { "x" }
            static var stored: Bool = false
            static let constant = 4.0
            static var lazyLike: [Int] = { [1] }()
            nonisolated(unsafe) static var hook:
                ((String) -> Bool)?
            func afterOptionalStored() -> Bool { true }
        }
        struct Outside { static func outside() -> Bool { true } }
        public final class StepExecutor: Sendable {
            static func inClass() -> FTRect? { nil }
        }
        """
        let code = StepExecutorExternalReferenceTests.codeOnly(sample)
        XCTAssertEqual(Self.judgments(inCode: code),
                       ["judged", "multiline", "generic", "inClass", "reordered", "classFunc", "isolatedOrder", "closureDefault", "computed"])
    }
}
