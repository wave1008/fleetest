// EmptyExpectation.swift
// 空の期待値で何にでも一致・不一致になる assert を比べる前に断る判定(純粋関数)。DSL の assert と MCP の検証が共有する

import Foundation

public enum EmptyExpectation {

    /// 含む・前方・後方一致(と否定形)の期待値が空(空文字・空白だけ・見えない文字だけ = `TextNormalization.isBlank`)なら比べる前に断る
    /// (ユーザー決定)。空は何にでも「含まれる」ので、肯定形は何に対しても緑・否定形は何に対しても赤になる
    static let containmentAsserts: Set<String> = [
        "thisContains", "thisStartsWith", "thisEndsWith", "thisContainsNot", "thisStartsWithNot", "thisEndsWithNot",
        "textContains", "textStartsWith", "textEndsWith", "textContainsNot", "textStartsWithNot", "textEndsWithNot",
        "valueContains", "valueStartsWith", "valueEndsWith", "valueContainsNot", "valueStartsWithNot", "valueEndsWithNot",
    ]

    /// 正規表現の検証(と否定形)の空のパターン。空の正規表現は何にでも一致する(肯定形は常に緑・否定形は常に赤。セレクタ側の
    /// `textMatches=` が空なのを断るのと揃える)
    static let regexAsserts: Set<String> = [
        "thisMatches", "thisMatchesNot", "textMatches", "textMatchesNot", "valueMatches", "valueMatchesNot",
    ]

    public static func refusal(_ assert: String, expected: String?) -> String? {
        guard let expected, TextNormalization.isBlank(expected) else { return nil }
        if containmentAsserts.contains(assert) {
            return "\(assert): the expected value is empty (blank, or only invisible characters such as a zero-width space)"
                + " — it would hold for any text. Write the text you expect"
        }
        if regexAsserts.contains(assert) {
            return "\(assert): the regular expression is empty (blank, or only invisible characters such as a zero-width space)"
                + " — an empty pattern matches any text. Write the pattern you expect"
        }
        return nil
    }
}
