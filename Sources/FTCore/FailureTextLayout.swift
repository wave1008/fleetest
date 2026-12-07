import Foundation

/// 失敗文の形(DR-283): 1行目 = 事実だけ、対処は改行して次の行から。
/// 対処を持つ案内は「事実 + `remedyLine(…)`」の形で返す。複数の案内を足す呼び手は `composed` を通す
/// (素の `+` で対処の行の後ろへ事実を足すと、その事実が対処の行に載る)。
public enum FailureTextLayout {
    /// 対処の行(先頭に改行を付ける。前の文の句点・空白は呼び手が付けない)
    public static func remedyLine(_ remedy: String) -> String { "\n" + remedy }

    /// 1行目(最初の改行の前)の末尾へ事実の節を足す。対処の行を持つ文の後ろに、回ごとの記録等の事実を足すときに使う
    public static func addingToFact(_ clause: String, to text: String) -> String {
        guard let newline = text.firstIndex(of: "\n") else { return text + clause }
        return String(text[..<newline]) + clause + String(text[newline...])
    }

    /// 事実の行と対処の行を持つ案内(`事実 + remedyLine(…)`)を、既にある文の後ろへ足す。案内の事実は文の1行目の末尾へ、
    /// 案内の対処の行は文の末尾(= 既にある対処の行の後ろ)へ載る
    public static func appending(_ advice: String, to text: String) -> String {
        guard let newline = advice.firstIndex(of: "\n") else { return addingToFact(advice, to: text) }
        return addingToFact(String(advice[..<newline]), to: text) + String(advice[newline...])
    }

    /// 先頭の文へ、事実+対処の案内を順に足す(`appending` の畳み込み)。案内の並びに依らず、事実は1行目・対処は後ろの行に集まる
    public static func composed(_ base: String, _ advices: String...) -> String {
        advices.reduce(base) { appending($1, to: $0) }
    }

    /// 先頭の語が小文字の対処(動詞で始まる案内文)を、先頭を大文字にして対処の行にする
    public static func remedyLineCapitalizing(_ remedy: String) -> String {
        remedyLine(remedy.prefix(1).uppercased() + remedy.dropFirst())
    }

    /// 事実の文(最初の改行の前)と、対処の行(改行から後ろ。無ければ空)に分ける
    public static func splitRemedy(_ text: String) -> (fact: String, remedyLines: String) {
        guard let newline = text.firstIndex(of: "\n") else { return (text, "") }
        return (String(text[..<newline]), String(text[newline...]))
    }
}
