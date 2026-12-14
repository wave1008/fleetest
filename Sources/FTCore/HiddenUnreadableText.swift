/// `visibility: .hidden` が「判定できない」で終わるときの理由節と対処行。判定(設定が切れているか)は呼び手が渡す
/// 理由は今回の実行の事実だけ書く: 設定が両方 off なら off と言い、on のときは「読まない種類」を一般形で言う(要素の種類は
/// ここでは分からない = on なのに off と読ませない)
public enum HiddenUnreadableText {
    public static func reasonClause(textChecksOff: Bool) -> String {
        textChecksOff
            ? "ocrTextVisibilityCheck and fmTextVisibilityCheck are both off in this run, so no text is checked"
            : "visibility: .hidden passes only on a confirmed undrawn match; a match of a kind that is not read"
              + " (an image, a button, a description-only label, an input field with no text) cannot be confirmed"
    }

    public static let remedy = FailureTextLayout.remedyLine(
        "To check that it left the tree, use notExist; if how it is drawn does not matter, use visibility: .any.")
}
