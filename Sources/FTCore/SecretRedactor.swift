// SecretRedactor.swift
// `account()` が返した値(パスワード等)を、このプロセスが書き出す全ての出口で `***` に置き換える登録簿。
// 出口: `FTDriveCore.recordStep`(ステップの説明・失敗の detail = レコードと NDJSON の両方)・
// `ConsoleOut` の文字列出力(NDJSON・テキストログ・stderr の最後の網)・`ScenarioReportWriter`(Markdown と
// 失敗時の要素一覧)。**塞げないもの**: 失敗時のスクリーンショット・ライブ操作の画面(画素の中の文字)。
//
// 登録簿は**プロセス大域**(1プロセス = 1シナリオ)。`ConsoleOut` は FTCore の静的な口なので、
// 呼び手から注入できない。登録が無いとき(fleetest 本体の親プロセス・全テスト)は `redact` は素通し。

import Foundation

public final class SecretRedactor: Sendable {
    public static let shared = SecretRedactor()

    /// これより短い値は登録しない。根拠: 1〜3 文字の値(`1234` 未満の PIN・`ab` 等)は無関係な文字列
    /// (ステップの説明・要素名・JSON のキー)にも一致して出力を壊す一方、秘密としての価値も低い。
    /// 4 は一般的な数字 PIN の最短長で、これ以上は伏せる側へ倒す。登録されなかったことは docs に書いてある
    public static let minimumLength = 4

    /// 置換後の文字列
    public static let mask = "***"

    /// 長い値から順に(ある値が別の値の一部のとき、長いほうを先に置換して断片を残さない)
    private let forms = LockedValue<[String]>([])
    /// 区切り・大文字小文字の違う形(`looseForms`)。アプリが整形して読み返した値(`4111 1111 1111 1111`・大文字化)は
    /// 完全一致では伏せられず、Android の注入器の注記(読み返しの値と書いた値を並べる)に平文で残った
    /// 英数字の数の降順(長い値の形を先に当てる = 前方一致する2つの値で、短いほうが先に当たって長いほうの末尾を平文で残さない)
    private let loosePatterns = LockedValue<[(length: Int, pattern: NSRegularExpression)]>([])

    public init() {}

    /// 値を登録する。`minimumLength` 未満は無視。**JSON の文字列としてエスケープした形も併せて登録する**
    /// (NDJSON の行では引用符・バックスラッシュ・制御文字が `\"` 等に変わる)
    public func register(_ value: String) {
        guard value.count >= Self.minimumLength else { return }
        var add = [value]
        if let escaped = Self.jsonEscaped(value), escaped != value { add.append(escaped) }
        forms.withLock { list in
            for form in add where !list.contains(form) { list.append(form) }
            list.sort { $0.count > $1.count }
        }
        if let loose = Self.looseForm(value) {
            let length = value.filter { $0.isLetter || $0.isNumber }.count
            loosePatterns.withLock { list in
                if !list.contains(where: { $0.pattern.pattern == loose.pattern }) { list.append((length, loose)) }
                list.sort { $0.length > $1.length }
            }
        }
    }

    /// 値の英数字の間に整形の区切り(空白・`-` `.` `/` `(` `)` を2つまで)を許し、大文字小文字を問わない形。
    /// 英数字が `minimumLength` 未満の値は作らない(短すぎると無関係な文字列に当たる)。引用符・`,`・`:` は区切りに含めない
    /// (JSON の行の構造をまたいで当たらないように)
    static func looseForm(_ value: String) -> NSRegularExpression? {
        let chars = value.filter { $0.isLetter || $0.isNumber }
        guard chars.count >= minimumLength else { return nil }
        let pattern = chars.map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: "[\\s\\-./()]{0,2}")
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    public func register(_ values: [String]) { values.forEach(register) }

    /// 子(シナリオのプロセス)から親(`ScenarioHost`)へ伏せる値を知らせるイベントの kind。値は `detail` に JSON の配列で入る。
    /// **親は生の行を書き出す前に横取りして自分の登録簿へ入れ、どこにも書き出さない**(子の `print()` の行は子の登録簿を
    /// 通らずに親へ届き、親の登録簿にはシナリオが読んだ値が無かったので平文で実行ログに残った)
    public static let hostAnnouncementKind = "secretValues"

    /// 子が値を登録し、同じ値を親へ知らせる。知らせの行は**伏せ字を通さないバイト列の口**で書く(文字列の口は
    /// 登録済みの値を `***` にするので、親が値を受け取れない)。登録より前に書くので、値を print した行より必ず先に届く
    public func registerAndAnnounceToHost(_ values: [String]) {
        let announced = values.filter { $0.count >= Self.minimumLength }
        if !announced.isEmpty, let line = Self.hostAnnouncementLine(announced) {
            ConsoleOut.out(Data((line + "\n").utf8))
        }
        register(values)
    }

    /// 知らせの1行(テスト・横取りの側と共有)。先頭の改行は `encodedChildLine` = 前の出力の続きになると平文のまま記録される
    public static func hostAnnouncementLine(_ values: [String]) -> String? {
        guard let data = try? JSONEncoder().encode(values), let detail = String(data: data, encoding: .utf8) else { return nil }
        var event = ScenarioEvent(kind: hostAnnouncementKind)
        event.detail = detail
        return event.encodedChildLine()
    }

    /// 親が子の stdout の生の1行を受けたときの処理。知らせなら登録して nil(どこにも書き出さない)、
    /// それ以外は登録簿で伏せた行を返す(`ScenarioHost` の取り込みの先頭で、生の行の記録より前に通す)
    public static func hostStdoutLine(_ rawLine: String, redactor: SecretRedactor = .shared) -> String? {
        if let announced = ScenarioEvent.decode(line: rawLine).flatMap(announcedValues) {
            redactor.register(announced)
            return nil
        }
        return redactor.redact(rawLine)
    }

    /// 横取りの側: 知らせのイベントなら値を返す(それ以外は nil)
    public static func announcedValues(_ event: ScenarioEvent) -> [String]? {
        guard event.kind == hostAnnouncementKind, let detail = event.detail,
              let values = try? JSONDecoder().decode([String].self, from: Data(detail.utf8)) else { return nil }
        return values
    }

    /// 登録済みの値を `***` へ。登録が無ければ入力をそのまま返す。
    /// イベントの JSON の行は**文字列の値の中だけ**を置換する(数値の欄に置換が当たると `4***` になって行が復号できず、
    /// ステップの記録や合否の報告が消える)
    public func redact(_ text: String) -> String {
        let list = forms.withLock { $0 }
        guard !list.isEmpty else { return text }
        guard Self.isEventLine(text) else { return replaced(text, forms: list) }
        return Self.mappingStringValues(text) { replaced($0, forms: list) }
    }

    private func replaced(_ text: String, forms list: [String]) -> String {
        var out = text
        for form in list where out.contains(form) { out = out.replacingOccurrences(of: form, with: Self.mask) }
        for (_, pattern) in loosePatterns.withLock({ $0 }) {
            let range = NSRange(out.startIndex..., in: out)
            guard pattern.firstMatch(in: out, range: range) != nil else { continue }
            out = pattern.stringByReplacingMatches(in: out, range: range, withTemplate: Self.mask)
        }
        return out
    }

    /// `kind` を持つ JSON のオブジェクト1つだけの行か(NDJSON のイベント)
    private static func isEventLine(_ text: String) -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.hasPrefix("{"), body.hasSuffix("}"),
              let object = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
        else { return false }
        return object["kind"] is String
    }

    /// 有効な JSON の文字列の値(キーは除く)の引用符の内側へ `transform` を掛ける。他の部分はそのまま
    private static func mappingStringValues(_ json: String, _ transform: (String) -> String) -> String {
        let bytes = Array(json.utf8)
        let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\"), colon = UInt8(ascii: ":")
        var out: [UInt8] = []
        var index = 0
        while index < bytes.count {
            guard bytes[index] == quote else { out.append(bytes[index]); index += 1; continue }
            var end = index + 1
            while end < bytes.count, bytes[end] != quote { end += bytes[end] == backslash ? 2 : 1 }
            guard end < bytes.count else { out += bytes[index...]; break }
            var next = end + 1
            while next < bytes.count, bytes[next] == UInt8(ascii: " ") { next += 1 }
            let inner = bytes[(index + 1)..<end]
            out.append(quote)
            if next < bytes.count, bytes[next] == colon {
                out += inner
            } else {
                out += Array(transform(String(decoding: inner, as: UTF8.self)).utf8)
            }
            out.append(quote)
            index = end + 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// テスト用: 登録を空にする
    public func removeAll() { forms.withLock { $0.removeAll() }; loosePatterns.withLock { $0.removeAll() } }

    /// JSON 文字列リテラルの中身(両端の引用符を除く)。`/` はエスケープしない(`encodedLine` と同じ書式)
    static func jsonEscaped(_ value: String) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8),
              text.count >= 2 else { return nil }
        return String(text.dropFirst().dropLast())
    }
}

public extension StepResult.Status {
    /// 理由の文字列(失敗・スキップ・結論なし)へ `transform` を掛けた同じ種類の状態
    func mappingReasons(_ transform: (String) -> String) -> StepResult.Status {
        switch self {
        case .failed(let reason): return .failed(transform(reason))
        case .skipped(let reason): return .skipped(transform(reason))
        case .inconclusive(let reason): return .inconclusive(transform(reason))
        case .passed, .passedViaFallback, .healed: return self
        }
    }
}
