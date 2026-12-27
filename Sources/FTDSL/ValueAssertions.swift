// 任意の値に対する検証(Shirates の thisIs 系。`Any?` の拡張として同じ名前・同じ意味で提供する)。
// デバイスに触れないので**素の Swift の値**(API 応答・memo・計算結果)をシナリオの中で検証できる。
// 失敗はステップとして記録され、シナリオを中断する(DSL コマンドと同じ失敗セマンティクス)。

import Foundation
import FTCore

extension Optional where Wrapped == Any {
    /// 検証を1ステップとして記録する共通経路。**表示は実際の値**(nil は "nil")。
    /// 失敗後のスキップと dry-run の扱いは DSL コマンド(performCustom)と同じにする
    /// — ここだけ素通りすると、失敗後に検証だけが走り、dry-run のステップ列挙に ❌ が出る
    /// `failureReason`: 不成立の理由を言える呼び手(不正な正規表現)だけが渡す。nil なら「did not hold」
    fileprivate func record(_ verb: String, _ detail: String, _ passed: Bool, failureReason: String? = nil,
                            file: StaticString, line: UInt) {
        let core = FTRuntime.requireCore(command: verb)
        // 1ステップ = 1行(実行ログ・失敗の文が値の改行で割れると、続きが別の行として読まれる)
        let description = "\(verb) \(detail)".replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
        // verify() のブロック内アサーション数を数える(perform() 側の同種フックと対になる)
        core.noteAssertion()
        core.debugCheckpoint(description: description, file: core.relativePath("\(file)"), line: Int(line))
        if core.scenarioAborted {
            core.recordStep(description: description, status: .skipped(core.skipReason),
                            file: "\(file)", line: Int(line), command: verb)
            return
        }
        if core.dryRun {
            // 比べた結果では赤にしない(DR-211)が、一致しなかったことは注記で残す
            core.recordStep(description: description, status: .passed,
                            file: "\(file)", line: Int(line), notes: passed ? [] : [.dryRunNotCompared], command: verb)
            return
        }
        let reason = failureReason.map { "\(description) did not hold — \($0)" } ?? "\(description) did not hold"
        core.recordStep(description: description,
                        status: passed ? .passed : .failed(reason),
                        file: "\(file)", line: Int(line), command: verb)
        if !passed { core.handleFailure(stepDescription: description, reason: reason) }
    }

    /// 比べる前の値(画面の文字・期待値と同じ規則 = 見えない書式文字・制御文字を除外。`thisIs` の既定と同じ `TextNormalization.text`)
    /// 含む・前方・後方一致の期待値が空(`TextNormalization.isBlank`)なら比べずに失敗にする(要素の検証の
    /// `EmptyExpectation.refusal` と同じ規則 = ユーザー決定)。戻り値 true = 断った
    fileprivate func rejectEmptyExpectation(_ verb: String, _ expected: String, file: StaticString, line: UInt) -> Bool {
        guard let reason = EmptyExpectation.refusal(verb, expected: expected) else { return false }
        let core = FTRuntime.requireCore(command: verb)
        let description = "\(verb) \"\(stringValue ?? "nil")\" ~ \"\(expected)\""
        core.noteAssertion()
        if core.scenarioAborted {
            core.recordStep(description: description, status: .skipped(core.skipReason), file: "\(file)", line: Int(line), command: verb)
            return true
        }
        // dry-run では断らない(DR-211。画面から読んだ値・run メモが空になるので、正しいシナリオが dry-run だけ赤になる)。
        // 要素の検証と同じ注記 dry-run-empty-expected を残す(`FTDriveCore.dryRunEmptyValueNotes`)
        if core.dryRun {
            core.recordStep(description: description, status: .passed, file: "\(file)", line: Int(line),
                            notes: [.dryRunEmptyExpected], command: verb)
            return true
        }
        core.recordStep(description: description, status: .failed(reason), file: "\(file)", line: Int(line), command: verb)
        core.handleFailure(stepDescription: description, reason: reason)
        return true
    }

    fileprivate var normalizedValue: String { TextNormalization.text.apply(stringValue ?? "") }

    fileprivate var stringValue: String? {
        guard let self else { return nil }
        if let text = self as? String { return text }
        return String(describing: self)
    }
}

public extension Optional where Wrapped == Any {

    /// 掴んだ値と期待値の比較。**他のテキスト比較と同じ正規化を通す** ——
    /// ここだけ素の `==` だったため、実データに紛れたゼロ幅1文字で落ちる一方、
    /// 同じ文字列のセレクタは当たる、という経路ごとに答えの違う状態だった。
    /// `strict: true` で一切正規化しない(textIs 等と同じ引数)
    func thisIs(_ expected: Any?, strict: Bool = false,
                file: StaticString = #filePath, line: UInt = #line) {
        let actual = stringValue
        let expectedText = Self.text(expected)
        // **nil 同士は一致**(表示は "nil" だが文字列比較には掛けない = "nil" というラベルと混ぜない)
        let matched = Self.valueMatches(actual: actual, expected: expected, expectedText: expectedText, strict: strict)
        record("thisIs", "\"\(actual ?? "nil")\" == \"\(expectedText)\""
               + (matched ? "" : LocatorResolver.normalizationVerdict(
                   actual: actual, expected: expectedText, assert: "textEquals")),
               matched, file: file, line: line)
    }

    func thisIsNot(_ expected: Any?, strict: Bool = false,
                   file: StaticString = #filePath, line: UInt = #line) {
        let actual = stringValue
        let expectedText = Self.text(expected)
        let matched = Self.valueMatches(actual: actual, expected: expected, expectedText: expectedText, strict: strict)
        record("thisIsNot", "\"\(actual ?? "nil")\" != \"\(expectedText)\"",
               !matched, file: file, line: line)
    }

    func thisIsTrue(file: StaticString = #filePath, line: UInt = #line) {
        record("thisIsTrue", "\(stringValue ?? "nil")", (self as? Bool) == true, file: file, line: line)
    }

    func thisIsFalse(file: StaticString = #filePath, line: UInt = #line) {
        record("thisIsFalse", "\(stringValue ?? "nil")", (self as? Bool) == false, file: file, line: line)
    }

    func thisIsEmpty(file: StaticString = #filePath, line: UInt = #line) {
        record("thisIsEmpty", "\"\(stringValue ?? "nil")\"", TextNormalization.text.apply(stringValue ?? "").isEmpty,
               file: file, line: line)
    }

    func thisIsNotEmpty(file: StaticString = #filePath, line: UInt = #line) {
        record("thisIsNotEmpty", "\"\(stringValue ?? "nil")\"", !TextNormalization.text.apply(stringValue ?? "").isEmpty,
               file: file, line: line)
    }

    /// 空白文字だけか(Shirates の thisIsBlank。空文字も blank に含む)
    func thisIsBlank(file: StaticString = #filePath, line: UInt = #line) {
        let text = stringValue ?? ""
        record("thisIsBlank", "\"\(text)\"",
               TextNormalization.isBlank(text), file: file, line: line)
    }

    func thisIsNotBlank(file: StaticString = #filePath, line: UInt = #line) {
        let text = stringValue ?? ""
        record("thisIsNotBlank", "\"\(text)\"",
               !TextNormalization.isBlank(text), file: file, line: line)
    }

    func thisContains(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisContains", expected, file: file, line: line) { return }
        record("thisContains", "\"\(stringValue ?? "nil")\" ~ \"\(expected)\"",
               TextContainment.contains(normalizedValue, TextNormalization.text.apply(expected)), file: file, line: line)
    }

    func thisContainsNot(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisContainsNot", expected, file: file, line: line) { return }
        record("thisContainsNot", "\"\(stringValue ?? "nil")\" !~ \"\(expected)\"",
               !TextContainment.contains(normalizedValue, TextNormalization.text.apply(expected)), file: file, line: line)
    }

    func thisStartsWith(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisStartsWith", expected, file: file, line: line) { return }
        record("thisStartsWith", "\"\(stringValue ?? "nil")\" ~ \"\(expected)\"",
               normalizedValue.hasPrefix(TextNormalization.text.apply(expected)), file: file, line: line)
    }

    func thisStartsWithNot(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisStartsWithNot", expected, file: file, line: line) { return }
        record("thisStartsWithNot", "\"\(stringValue ?? "nil")\" !~ \"\(expected)\"",
               !normalizedValue.hasPrefix(TextNormalization.text.apply(expected)), file: file, line: line)
    }

    func thisEndsWith(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisEndsWith", expected, file: file, line: line) { return }
        record("thisEndsWith", "\"\(stringValue ?? "nil")\" ~ \"\(expected)\"",
               normalizedValue.hasSuffix(TextNormalization.text.apply(expected)), file: file, line: line)
    }

    func thisEndsWithNot(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisEndsWithNot", expected, file: file, line: line) { return }
        record("thisEndsWithNot", "\"\(stringValue ?? "nil")\" !~ \"\(expected)\"",
               !normalizedValue.hasSuffix(TextNormalization.text.apply(expected)), file: file, line: line)
    }

    // `String.range(of:options:.regularExpression)` は不正なパターンで throw せず nil を返すだけ
    // なので、`isValid` を先に畳んで否定形と AND する —— これが無いと `thisMatchesNot` は
    // 閉じ忘れの括弧1つで**永久に緑**になる(RegexValidation 参照)。不正なら常に不成立にする
    // (肯定形も否定形も、値がたまたま一致/不一致に見えることを理由に通してはいけない)

    func thisMatches(_ pattern: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisMatches", pattern, file: file, line: line) { return }
        let invalid = RegexValidation.error(for: pattern)
        record("thisMatches", "\"\(stringValue ?? "nil")\" ~ \"\(pattern)\"",
               invalid == nil && TextNormalization.regexMatch(stringValue ?? "", pattern: pattern, under: .text) != nil,
               failureReason: invalid, file: file, line: line)
    }

    func thisMatchesNot(_ pattern: String, file: StaticString = #filePath, line: UInt = #line) {
        if rejectEmptyExpectation("thisMatchesNot", pattern, file: file, line: line) { return }
        let invalid = RegexValidation.error(for: pattern)
        record("thisMatchesNot", "\"\(stringValue ?? "nil")\" !~ \"\(pattern)\"",
               invalid == nil && TextNormalization.regexMatch(stringValue ?? "", pattern: pattern, under: .text) == nil,
               failureReason: invalid, file: file, line: line)
    }

    /// 日付書式(`yyyy/MM/dd` 等)に一致するか。書式は DateFormatter の記法
    func thisMatchesDateFormat(_ format: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        record("thisMatchesDateFormat", "\"\(stringValue ?? "nil")\" ~ \"\(format)\"",
               LocatorResolver.matchesDateFormat(stringValue ?? "", format: format), file: file, line: line)
    }

    /// 数値比較(Shirates の thisIsGreaterThan 等)。数値に解釈できなければ失敗
    func thisIsGreaterThan(_ other: Double, file: StaticString = #filePath, line: UInt = #line) {
        compare("thisIsGreaterThan", other, file: file, line: line) { $0 > $1 }
    }

    func thisIsGreaterThanOrEqual(_ other: Double,
                                  file: StaticString = #filePath, line: UInt = #line) {
        compare("thisIsGreaterThanOrEqual", other, file: file, line: line) { $0 >= $1 }
    }

    func thisIsLessThan(_ other: Double, file: StaticString = #filePath, line: UInt = #line) {
        compare("thisIsLessThan", other, file: file, line: line) { $0 < $1 }
    }

    func thisIsLessThanOrEqual(_ other: Double,
                               file: StaticString = #filePath, line: UInt = #line) {
        compare("thisIsLessThanOrEqual", other, file: file, line: line) { $0 <= $1 }
    }

    private func compare(_ verb: String, _ other: Double, file: StaticString, line: UInt,
                         _ test: (Double, Double) -> Bool) {
        let number = (self as? Double) ?? (self as? Int).map(Double.init)
            ?? Double(stringValue ?? "")
        record(verb, "\(stringValue ?? "nil") vs \(other)",
               number.map { test($0, other) } ?? false, file: file, line: line)
    }

    /// 期待値 nil は「実際の値も nil」のときだけ一致する(文字列 "nil" とは混ぜない)。
    /// 表示用の `text(nil)` = "nil" を比較へ流すと、実際の値が文字列 "nil" のときに一致してしまう
    static func valueMatches(actual: String?, expected: Any?, expectedText: String, strict: Bool) -> Bool {
        if expected == nil { return actual == nil }
        return FlowMatchMode.exact.matches(actual, expectedText, normalization: strict ? .strict : .text)
    }

    private static func text(_ value: Any?) -> String {
        guard let value else { return "nil" }
        if let text = value as? String { return text }
        return String(describing: value)
    }
}

// MARK: - 素の値へ生やす(Swift 固有の事情)

/// `thisIs` 系を呼べる値。**Shirates は `Any?` の拡張だが、Swift は非 Optional の値に
/// Optional の拡張が生えない**(`"abc".thisIs(...)` が型解決できない)。利用者に
/// `let v: Any? = …` を書かせないため、素の値はこのプロトコル経由で同じ API を持つ。
/// 実装は上の `Optional where Wrapped == Any` にだけ置き、ここは転送のみ
public protocol FTValue {
    /// `Any?` へ畳んだ値。**Optional は自分で畳む**(既定の `self` を Optional に当てると
    /// ジェネリック経由で `Optional<Any>.some(.none)` に包まれ、nil が文字列 "nil" として
    /// 判定される = `String?` の nil に `thisIsNotEmpty()` が緑になる)
    var ftAnyValue: Any? { get }
}
public extension FTValue {
    var ftAnyValue: Any? { self }
}

extension String: FTValue {}
extension Substring: FTValue {}
extension Int: FTValue {}
extension Double: FTValue {}
extension Bool: FTValue {}
/// `String?` / `Int?` 等。`Any?` は Any が準拠できないので上の拡張が直接受ける
extension Optional: FTValue where Wrapped: FTValue {
    public var ftAnyValue: Any? { self?.ftAnyValue }
}

public extension FTValue {
    private var anyValue: Any? { ftAnyValue }

    // **strict: も転送する**(索引・docs は `value.thisIs(expected, strict:)` を案内する。落とすと素の値でだけ書けない)
    func thisIs(_ expected: Any?, strict: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIs(expected, strict: strict, file: file, line: line)
    }

    func thisIsNot(_ expected: Any?, strict: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsNot(expected, strict: strict, file: file, line: line)
    }

    func thisIsTrue(file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsTrue(file: file, line: line)
    }

    func thisIsFalse(file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsFalse(file: file, line: line)
    }

    func thisIsEmpty(file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsEmpty(file: file, line: line)
    }

    func thisIsNotEmpty(file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsNotEmpty(file: file, line: line)
    }

    func thisIsBlank(file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsBlank(file: file, line: line)
    }

    func thisIsNotBlank(file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsNotBlank(file: file, line: line)
    }

    func thisContains(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisContains(expected, file: file, line: line)
    }

    func thisContainsNot(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisContainsNot(expected, file: file, line: line)
    }

    func thisStartsWith(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisStartsWith(expected, file: file, line: line)
    }

    func thisStartsWithNot(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisStartsWithNot(expected, file: file, line: line)
    }

    func thisEndsWith(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisEndsWith(expected, file: file, line: line)
    }

    func thisEndsWithNot(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisEndsWithNot(expected, file: file, line: line)
    }

    func thisMatches(_ pattern: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisMatches(pattern, file: file, line: line)
    }

    func thisMatchesNot(_ pattern: String, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisMatchesNot(pattern, file: file, line: line)
    }

    func thisMatchesDateFormat(_ format: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisMatchesDateFormat(format, file: file, line: line)
    }

    func thisIsGreaterThan(_ other: Double, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsGreaterThan(other, file: file, line: line)
    }

    func thisIsGreaterThanOrEqual(_ other: Double,
                              file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsGreaterThanOrEqual(other, file: file, line: line)
    }

    func thisIsLessThan(_ other: Double, file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsLessThan(other, file: file, line: line)
    }

    func thisIsLessThanOrEqual(_ other: Double,
                              file: StaticString = #filePath, line: UInt = #line) {
        anyValue.thisIsLessThanOrEqual(other, file: file, line: line)
    }
}
