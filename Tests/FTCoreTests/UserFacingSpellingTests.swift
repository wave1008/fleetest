// 利用者向けの面(user-docs の日本語・README・拡張の i18n と package.nls.ja.json)の表記ゆれを落とす。
// 規則の本文はこのファイルの `rules` / `insiderTerms` の表(CLAUDE.md §用語(利用者向けの表記)はここを指すだけ)。長音の規則は i18n のコメントにも掛かる・「機械」は i18n では `ja:` 文字列だけを見る。
// 寄せる先は件数の多い側(サーバーだけはユーザー決定で長音付き): サーバー・ドライバ・フォルダ・インストーラ・モニター(macOS のアプリ名「アクティビティモニタ」は固有名詞)。
// 機械そのものは「マシン」(用語集の「マシン名」「マシン設定」と揃える。機械的・機械可読・機械向け・機械作業・機械判定は別の語)。
// 「受け手」は保守者の語なので user-docs に書かない(スキルはエージェントが読むので対象外)。
// 保守者の内輪の語(木・撃つ・容器・指紋 等)も書かない(DR-182。insiderTerms)。
// user-docs/images/ の図を描くスクリプトは描いた画像と食い違うので走査しない(拡張子で外れる)。

import Foundation
import XCTest
import FTCore
import FTTestSupport

final class UserFacingSpellingTests: XCTestCase {

    private struct Rule: Sendable {
        let pattern: String
        let replacement: String
        /// 対象のファイル(リポジトリ相対)
        let applies: @Sendable (String) -> Bool
        /// true = i18n の `ja: "…"` の行だけを見る(コメントは保守者向け)
        let jaStringsOnly: Bool
    }

    private static func isUserDocJa(_ p: String) -> Bool {
        p.hasPrefix("docs/user-docs/") && p.hasSuffix("_ja.md")
    }
    private static func isI18n(_ p: String) -> Bool {
        p.hasPrefix("vscode-fleetest/src/i18n/") && p.hasSuffix(".ts")
    }
    private static func isNlsJa(_ p: String) -> Bool { p == "vscode-fleetest/package.nls.ja.json" }
    private static func isUserFacing(_ p: String) -> Bool {
        isUserDocJa(p) || isI18n(p) || isNlsJa(p) || p == "README.md" || p == "README_ja.md" || p == "vscode-fleetest/README.md"
    }

    private static let rules: [Rule] = [
        Rule(pattern: "サーバ(?!ー)", replacement: "サーバー", applies: isUserFacing, jaStringsOnly: false),
        Rule(pattern: "ドライバー", replacement: "ドライバ", applies: isUserFacing, jaStringsOnly: false),
        Rule(pattern: "フォルダー", replacement: "フォルダ", applies: isUserFacing, jaStringsOnly: false),
        Rule(pattern: "インストーラー", replacement: "インストーラ", applies: isUserFacing, jaStringsOnly: false),
        Rule(pattern: "(?<!アクティビティ)モニタ(?![ーリ])", replacement: "モニター", applies: isUserFacing, jaStringsOnly: false),
        Rule(pattern: "機械(?!的|可読|向け|作業|判定)", replacement: "マシン", applies: { isUserDocJa($0) || isNlsJa($0) }, jaStringsOnly: false),
        Rule(pattern: "機械(?!的|可読|向け|作業|判定)", replacement: "マシン", applies: isI18n, jaStringsOnly: true),
        Rule(pattern: "受け手", replacement: "あなた / 利用者", applies: isUserDocJa, jaStringsOnly: false),
    ] + insiderTermRules

    /// 保守者の内輪の語(DR-182)。user-docs の日本語・package.nls.ja.json は全行、i18n は `ja:` 文字列だけ。
    /// デバイスの「凍結」・「整定」・マクロ以外の「印」は対象外(概念として定義済み・別の意味)。
    private static let insiderTerms: [(pattern: String, replacement: String)] = [
        ("木(?!曜)", "ツリー"), ("掴", "取得する / 見つかる"), ("容器", "コンテナ"),
        ("(?<![攻打衝目反射狙直])撃", "実行する / 送る / 再試行する"), ("振り直", "再実行"),
        ("吸[わうっ]", "遮られる"), ("払[うっ]", "スワイプする / フリックする"),
        ("(?<!引き|書き)起こ[すしせさ]", "起動する"), ("不定(?!期)", "決まっていない"),
        ("指紋", "フィンガープリント"), ("混んで", "負荷が高い"), ("画素", "ピクセル"),
        ("見本", "テンプレート画像 / 学習用画像"), ("折り返しの下", "画面外"), ("関門", "ゲート"),
        ("配布口", "配布元"), ("後始末", "後処理"),
        ("(?<![判中診遮横決])断わ?[らりるれろっ]", "失敗にする / 受け付けない / 実行しない"), ("名指(?!定)", "名前を挙げる / 指定する"),
        ("(?<!API[ 　]?を)叩[いかきくけこ]", "タップする"),
        ("確かめ", "確認する"), ("焦点", "フォーカス"), ("絵(?!文字)", "画像 / スクリーンショット"), ("縮退", "切り替わる"),
        ("(?<!言)葉", "要素"), ("(?<![存現所不])在[るりら]", "ある"), ("割れ", "分かれる / 変わる"),
        ("素通り", "スキップ / 検証されずに通る"), ("黙[っらりるれ]", "警告なしに / 知らせずに"), ("撮り足", "追加で撮る"),
        // 折りたたみ端末を畳む(畳み・畳む・畳んで)は残す。まとめる意味の形(畳まれる・畳める・畳み込み)だけ
        ("畳(?:[まめ]|み込)", "まとめる / 折りたたむ"),
        // 打ち切り・打ち消し・頭打ち・打鍵は別の意味。testbases の「打ち込・」は雛形を作る照合語(ScenarioDraftCodeGen)の引用
        ("打(?:つ|っ[たて]|た[なずせれ]|ち(?:直|ま|込(?!・)))", "入力する"),
        ("(?<![重主必概需])要[るりら]", "必要"),
    ]
    private static let insiderTermRules: [Rule] = insiderTerms.flatMap { term in [
        Rule(pattern: term.pattern, replacement: term.replacement, applies: { isUserDocJa($0) || isNlsJa($0) }, jaStringsOnly: false),
        Rule(pattern: term.pattern, replacement: term.replacement, applies: isI18n, jaStringsOnly: true),
    ] }

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private static func scan() throws -> (hits: [String], scanned: Set<String>) {
        let root = repoRoot
        let compiled = try rules.map { ($0, try NSRegularExpression(pattern: $0.pattern)) }
        var hits: [String] = []
        var scanned: Set<String> = []
        for relative in try GitListedFiles.list(in: root) where isUserFacing(relative) {
            guard let text = try? String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
            else { continue }
            scanned.insert(relative)
            for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let line = String(line)
                let range = NSRange(line.startIndex..., in: line)
                for (rule, regex) in compiled where rule.applies(relative) {
                    if rule.jaStringsOnly && !line.contains("ja: \"") { continue }
                    if regex.firstMatch(in: line, range: range) != nil {
                        hits.append("\(relative):\(index + 1): 「\(rule.pattern)」→「\(rule.replacement)」: "
                                    + line.trimmingCharacters(in: .whitespaces))
                    }
                }
            }
        }
        return (hits, scanned)
    }

    func testUserFacingSpellingIsUnified() throws {
        XCTAssertEqual(try Self.scan().hits, [], "利用者向けの面の表記を揃える")
    }

    /// 走査が利用者向けの面へ届いていること(対象を外す変更で常に空を返す形を落とす)
    func testScanReachesUserFacingSurfaces() throws {
        let scanned = try Self.scan().scanned
        for path in ["docs/user-docs/overview/glossary_ja.md", "docs/user-docs/quick-start_ja.md",
                     "vscode-fleetest/src/i18n/strings/deviceOps.ts", "vscode-fleetest/package.nls.ja.json", "README.md", "README_ja.md"] {
            XCTAssertTrue(scanned.contains(path), "走査が届いていない: \(path)")
        }
        XCTAssertGreaterThan(scanned.count, 100, "走査が利用者向けの面に届いていない")
        let monitor = try NSRegularExpression(pattern: Self.rules[4].pattern)
        for (sample, banned) in [("モニタ停止中", true), ("アクティビティモニタ", false), ("モニタリング", false)] {
            let found = monitor.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
            XCTAssertEqual(found, banned, sample)
        }
        let shoot = try NSRegularExpression(pattern: Self.insiderTerms[3].pattern)
        for (sample, banned) in [("タップを撃つ", true), ("攻撃面", false)] {
            let found = shoot.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
            XCTAssertEqual(found, banned, sample)
        }
        let refuse = try NSRegularExpression(pattern: try XCTUnwrap(Self.insiderTerms.first { $0.pattern.contains("断") }).pattern)
        for (sample, banned) in [("起動が断られます", true), ("コマンドが断ります", true), ("断わられます", true), ("断って", true),
                                 ("判断する", false), ("中断された", false), ("遮断する", false), ("診断の結果", false), ("断片", false),
                                 // 断の後が送り仮名の文字でも、前の字で外す(後読みの否定を通す見本)
                                 ("判断って", false), ("中断った", false), ("遮断られる", false), ("決断ら", false)] {
            let found = refuse.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
            XCTAssertEqual(found, banned, sample)
        }
        let knock = try NSRegularExpression(pattern: try XCTUnwrap(Self.insiderTerms.first { $0.pattern.contains("叩") }).pattern)
        for (sample, banned) in [("ボタンを叩く", true), ("叩き直す", true), ("ボタンを叩こう", true),
                                 ("外部の API を叩く", false), ("外部のAPIを叩く", false), ("外部の API　を叩く", false)] {
            let found = knock.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
            XCTAssertEqual(found, banned, sample)
        }
        for (prefix, samples) in [
            ("畳", [("1行に畳まれる", true), ("1コマンドに畳める", true), ("この畳み込みは", true),
                   ("折りたたみ端末の畳み・開き", false), ("手で畳んでください", false), ("端末を畳む/開く", false)]),
            ("打", [("文字を打つ", true), ("打った後に", true), ("打たずに失敗", true), ("打ち直します", true), ("全文を打ちます", true),
                   ("探索を打ち切ります", false), ("打ち消し", false), ("0.9 で頭打ち。", false), ("打鍵の読み返し", false), ("入力・記入・打ち込・type", false)]),
            ("絵", [("画面の絵が古い", true), ("絵文字", false)]),
            ("(?<![存", [("在ることを保証", true), ("存在する", false), ("現在、", false)]),
            ("(?<![重", [("人の手が要る", true), ("要りません", true), ("必要です", false), ("重要らしい", false)]),
        ] as [(String, [(String, Bool)])] {
            let regex = try NSRegularExpression(pattern: try XCTUnwrap(Self.insiderTerms.first { $0.pattern.hasPrefix(prefix) }).pattern)
            for (sample, banned) in samples {
                XCTAssertEqual(regex.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil, banned, sample)
            }
        }
        let name = try NSRegularExpression(pattern: try XCTUnwrap(Self.insiderTerms.first { $0.pattern.hasPrefix("名指") }).pattern)
        for (sample, banned) in [("名指しします", true), ("理由を名指す", true), ("クラス名指定の一括実行", false)] {
            let found = name.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
            XCTAssertEqual(found, banned, sample)
        }
    }
}
