// アプリの上に浮くシステムの窓(着信中の通知・コピー直後の小窓・音量の操作盤など)を、常設のバーと幕から幾何だけで分ける。
// 窓の名前は見ない(a11y の title は空のことがある)

public enum FloatingSystemWindows {
    /// 浮いた窓の触れる範囲。常設の扱いで外すのは、窓の外接矩形が①システムバー・切り欠きの帯に収まる
    /// ②画面の端に接して幅か高さがいっぱい(バー・展開した通知の幕)のどちらか。外接矩形で判定し、返すのは region の矩形
    public static func frames(_ report: SystemWindowReport?, screen: FTRect) -> [FTRect] {
        guard let report, screen.width > 0, screen.height > 0 else { return [] }
        return report.windows.flatMap { window -> [FTRect] in
            let rects = window.filter { $0.width > 0 && $0.height > 0 }
            guard let first = rects.first else { return [] }
            var minX = first.x, minY = first.y, maxX = first.x + first.width, maxY = first.y + first.height
            for rect in rects.dropFirst() {
                minX = min(minX, rect.x)
                minY = min(minY, rect.y)
                maxX = max(maxX, rect.x + rect.width)
                maxY = max(maxY, rect.y + rect.height)
            }
            let right = screen.x + screen.width, bottom = screen.y + screen.height
            if let bars = report.barInsets,
               (bars.top > 0 && maxY <= screen.y + bars.top) || (bars.bottom > 0 && minY >= bottom - bars.bottom)
                || (bars.left > 0 && maxX <= screen.x + bars.left) || (bars.right > 0 && minX >= right - bars.right) {
                return []
            }
            if maxX - minX >= screen.width, minY <= screen.y || maxY >= bottom { return [] }
            if maxY - minY >= screen.height, minX <= screen.x || maxX >= right { return [] }
            return rects
        }
    }
}
