// SelectorLint.swift
// シナリオ(.swift)の "#id" セレクタと SUT 契約書(ui-contract.md)のドリフト検査。
// 対象は #id のみ(ラベルはローカライズで揺れるため対象外)。CLI 側は
// Sources/fleetest/ProjectCommands.swift の LintSelectors(`fleetest project lint-selectors`)。

import Foundation

public enum SelectorLint {

    /// id として読む文字の並び。区切り(`-` `.` `:` `/`)は語の間だけ(文末の「#id.」の点を含めない)
    private static let idPattern = "[\\p{L}\\p{N}_]+(?:[-.:/][\\p{L}\\p{N}_]+)*"
    /// 契約側。`/` と `:` は「#a/b/c」「#a:above」のような並べ書きに使うので、Android の `:id/` の形だけ id に含める
    private static let contractIDPattern = "[\\p{L}\\p{N}_]+(?:(?:[-.]|:id/)[\\p{L}\\p{N}_]+)*"
    /// 契約の地の文は id の直後に日本語が続くので ASCII だけで切る(日本語の id はバッククォートの中だけ読む)
    private static let asciiIDPattern = "[A-Za-z0-9_]+(?:(?:[-.]|:id/)[A-Za-z0-9_]+)*"

    /// Swift ソースから "#id" 形式のセレクタリテラルを (id, 行番号[1始まり]) で抽出する。
    /// 各行はまず先頭の "//" 以降を単純な文字列検索で除去してからマッチさせる(ブロックコメント
    /// /* */ は対象外・文字列リテラル中の "//" も切り落とされ得るが DSL の実際の書き方では実害なし)。
    /// 既知の取りこぼし: 文字列補間("\(prefix)#id")・複合セレクタの一部("#a >> #b" はクォート
    /// 全体が #id と一致しないため拾えない)。DSL は tap("#id") のように単独クォート文字列で
    /// 渡すのが通常のため、これらは意図的に非対応。
    public static func selectorsInSwiftSource(_ source: String) -> [(id: String, line: Int)] {
        guard let regex = try? NSRegularExpression(pattern: "\"#(\(idPattern))\"") else {
            return []
        }
        var results: [(id: String, line: Int)] = []
        for (index, rawLine) in source.components(separatedBy: "\n").enumerated() {
            let line: String
            if let commentRange = rawLine.range(of: "//") {
                line = String(rawLine[rawLine.startIndex..<commentRange.lowerBound])
            } else {
                line = rawLine
            }
            let nsRange = NSRange(line.startIndex..., in: line)
            for match in regex.matches(in: line, range: nsRange) {
                guard let idRange = Range(match.range(at: 1), in: line) else { continue }
                // `#row:below` / `#txt:rightButton` は相対セレクタ = id は手前だけ(`com.example:id/ok` は方向名でないので全体が id)
                results.append((id: FTSelector.splitRelativeChain(String(line[idRange])).base, line: index + 1))
            }
        }
        return results
    }

    /// 契約 Markdown 全文から "#id" トークンを抽出する(バッククォート内外・"内外は問わない)。
    /// 見出し "# 見出し" は # 直後が空白のため通常マッチしない
    public static func idsInContract(_ markdown: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: "`#\(contractIDPattern)`|#\(asciiIDPattern)") else {
            return []
        }
        let nsRange = NSRange(markdown.startIndex..., in: markdown)
        var ids: Set<String> = []
        for match in regex.matches(in: markdown, range: nsRange) {
            guard let range = Range(match.range, in: markdown) else { continue }
            ids.insert(markdown[range].trimmingCharacters(in: CharacterSet(charactersIn: "`#")))
        }
        return ids
    }

    /// バッククォート全体が1つの id の形をしているもの(`home/list`・`cell:3`)。並べ書き(`#a/b/c`)と形では区別できないので、
    /// 使う側の id と全体が一致したときに既知と扱うためだけに使う(契約の id の一覧には数えない)
    public static func wholeTokensInContract(_ markdown: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: "`#(\(idPattern))`") else { return [] }
        return Set(regex.matches(in: markdown, range: NSRange(markdown.startIndex..., in: markdown)).compactMap {
            Range($0.range(at: 1), in: markdown).map { String(markdown[$0]) }
        })
    }

    /// usedIDs(シナリオ側)と contractIDs(契約書側)の差分。
    /// unknown = 契約に無いのに使われている id(壊れる/壊れているおそれ)。
    /// unusedContractIDs = 契約にあるがどのシナリオからも参照されていない id(情報表示のみ)
    public static func drift(usedIDs: Set<String>, contractIDs: Set<String>, wholeTokens: Set<String>)
        -> (unknown: Set<String>, unusedContractIDs: Set<String>) {
        (unknown: usedIDs.subtracting(contractIDs).subtracting(wholeTokens),
         unusedContractIDs: contractIDs.subtracting(usedIDs))
    }
}
