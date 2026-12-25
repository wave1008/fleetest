import Foundation

/// Android 静止画取得の唯一の実装。**ブリッジを経由しない**(`adb exec-out screencap -p` の直叩き)。
/// 観測(モニターのポーリング等)がここを通しても副作用でブリッジを起動することが無いのが目的
/// —— `AndroidDriver.screenshot()` は `ensureBridge()` を通るため、無ければ起動してしまう。
/// WebView 合成(CDP)が要る撮影は引き続き `AndroidDriver.screenshot()` を使うこと。
public enum AndroidScreencap {
    /// PNG の署名(8 バイト)
    static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    /// 出力から PNG を取り出す(署名が無ければ nil)。画面が2枚ある端末(折りたたみ)の screencap は、先頭に
    /// `[Warning] Multiple displays were found …` を混ぜる(exec-out は標準エラーも同じ流れに載せる)
    public static func png(fromOutput output: Data) -> Data? {
        guard let start = output.range(of: pngSignature)?.lowerBound else { return nil }
        return start == output.startIndex ? output : Data(output[start...])
    }

    /// `adb exec-out screencap -p` の PNG。失敗・PNG が無い出力なら nil。
    /// adb が刺さる(端末の抜き差し・スリープ)と EOF が来ないので、`timeout` で子孫ごと止める
    /// (呼び出し側が過渡的失敗として扱う)。
    public static func capturePNG(adb: String, serial: String, timeout: TimeInterval) -> Data? {
        guard let result = try? Shell.runData(
            [adb, "-s", serial, "exec-out", "screencap", "-p"], timeout: timeout),
              result.status == 0 else { return nil }
        return png(fromOutput: result.data)
    }
}
