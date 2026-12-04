// Android のジェスチャナビで、要素を押す点を画面下端のジェスチャ帯の外へ寄せる判定。
// DSL(StepExecutor の tap・長押し・doubleTap)と MCP(ft_tap / ft_long_press / ft_double_tap)が共有する
// (文言は呼び手ごと。座標で撃つ CLI・ライブ操作は人が点を選ぶので寄せない)。幾何は ScrollGeometry.tapYClearingBottomGestureBand

import Foundation

public enum BottomGestureBandTap {
    /// 帯の高さの上限の見積り(dp)。AOSP の 3 ボタンのバーの高さ = ジェスチャナビの帯(それ以下)の上限。
    /// 中心がこれより上の要素では帯を問い合わせない(1 回 30〜60ms・約 370KB の dumpsys。読めない端末では控えが
    /// 残らずタップのたびに払う)。`AndroidDriver` の帯のフォールバックも同じ値
    public static let maxBandHeightDp: Double = 48

    /// 密度が分からないときの px/dp。Android の標準の密度の段の最大(xxxhdpi = 640dpi = 4.0)。
    /// 前置きの篩い(`maxBandHeightPx`)は `pointScale` の 1 を「mdpi の端末」と「読めなかった」で区別できない(AndroidDriver は
    /// 読めなかった回に 1 を返す・控えない)ので、1 以下は広く取る(mdpi の端末は 192px まで問い合わせる = 問い合わせが少し
    /// 増えるだけで取りこぼさない)。帯の高さそのもののフォールバックは、AndroidDriver が読めなかった回だけにこの値を使う
    public static let unknownDensityScale: Double = 4

    /// 帯の高さの上限(px)。密度が 1 以下なら `unknownDensityScale` で見積もる
    public static func maxBandHeightPx(pointScale: Double) -> Double {
        maxBandHeightDp * (pointScale > 1 ? pointScale : unknownDensityScale)
    }

    /// 帯を問い合わせる価値があるか(y が下端から帯の高さの上限の内側)。払いの始点(`StepExecutor.clearingBottomGestureBand`)と共有する
    public static func mayLieInBand(y: Double, screen: FTRect, pointScale: Double) -> Bool {
        y >= screen.y + screen.height - maxBandHeightPx(pointScale: pointScale)
    }

    /// 押す点の帯に対する扱い
    public enum Placement: Equatable {
        /// 要素の帯より上に出ている部分の中心 y へ寄せる
        case moved(y: Double)
        /// 要素が丸ごと帯の中(寄せ先が無い = 中心を押す)。呼び手は注記だけ付ける(断らない)
        case entirelyInBand(bandTopY: Double)
    }

    /// 中心が帯の中にあるときの扱い。帯の外・iOS・帯の幅 0 は nil。`driver.pointScale` は px/dp(Android の木は px)
    public static func placement(for frame: FTRect, screen: FTRect, isAndroid: Bool, driver: AppDriver) async -> Placement? {
        guard isAndroid,
              mayLieInBand(y: frame.centerY, screen: screen, pointScale: driver.pointScale),
              let band = await driver.backGestureEdgeWidths(), band.bottom > 0 else { return nil }
        if let y = ScrollGeometry.tapYClearingBottomGestureBand(frame: frame, viewport: screen, bottom: band.bottom) {
            return .moved(y: y)
        }
        let limit = screen.y + screen.height - band.bottom
        return frame.centerY >= limit ? .entirelyInBand(bandTopY: limit) : nil
    }

    /// 押す y。寄せない(iOS・中心が帯の外・帯の幅 0)・寄せられない(要素が丸ごと帯の中 = `placement` が `.entirelyInBand`)なら nil
    public static func tapY(for frame: FTRect, screen: FTRect, isAndroid: Bool, driver: AppDriver) async -> Double? {
        if case .moved(let y)? = await placement(for: frame, screen: screen, isAndroid: isAndroid, driver: driver) { return y }
        return nil
    }
}
