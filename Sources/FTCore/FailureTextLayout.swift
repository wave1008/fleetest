import Foundation

/// 失敗文の形(DR-283): 1行目 = 事実だけ、対処は改行して次の行から。
/// 対処を持つ案内は「事実 + `remedyLine(…)`」の形で返し、呼び手は**対処を持つ案内を最後に**連結する
/// (対処の行の後ろへ事実を足すと、その事実が対処の行に載る)。
enum FailureTextLayout {
    /// 対処の行(先頭に改行を付ける。前の文の句点・空白は呼び手が付けない)
    static func remedyLine(_ remedy: String) -> String { "\n" + remedy }

    /// 1行目(最初の改行の前)の末尾へ事実の節を足す。対処の行を持つ文の後ろに、回ごとの記録等の事実を足すときに使う
    static func addingToFact(_ clause: String, to text: String) -> String {
        guard let newline = text.firstIndex(of: "\n") else { return text + clause }
        return String(text[..<newline]) + clause + String(text[newline...])
    }
}
