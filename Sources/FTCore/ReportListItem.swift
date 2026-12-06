// シナリオのレポート(.md)の箇条書きの項目の行の判定。書き手(FTDSL の ScenarioReportWriter)はブロックの中のステップを1段2字で字下げした
// 入れ子の項目で出す(DR-274)= 読む側が `hasPrefix("- ")` を直に書くと字下げした行を項目と読まない。レポートを読む側はここを通す
// (`ReportListItemScanTests` が直書きを落とす)

import Foundation

public enum ReportListItem {
    /// 字下げを問わず項目の行か(ステップの行・失敗の理由の行)
    public static func isItem(_ line: some StringProtocol) -> Bool {
        line.drop(while: { $0 == " " }).hasPrefix("- ")
    }

    /// 字下げの無い項目の行か(題名の直後のシナリオの情報の並び = 字下げしない)
    public static func isTopLevelItem(_ line: some StringProtocol) -> Bool {
        line.hasPrefix("- ")
    }
}
