// Android のジェスチャナビで、要素を押す点を画面下端のジェスチャ帯の外へ寄せる判定。
// DSL(StepExecutor の tap・長押し・doubleTap)と MCP(ft_tap / ft_long_press / ft_double_tap)が共有する
// (文言は呼び手ごと。座標で撃つ CLI・ライブ操作は人が点を選ぶので寄せない)。幾何は ScrollGeometry.tapYClearingBottomGestureBand

import Foundation

public enum BottomGestureBandTap {
    /// 帯の高さの上限の見積り(dp)。AOSP の 3 ボタンのバーの高さ = ジェスチャナビの帯(それ以下)の上限。
    /// 中心がこれより上の要素では帯を問い合わせない(1 回 30〜60ms・約 370KB の dumpsys。読めない端末では控えが
    /// 残らずタップのたびに払う)。`AndroidDriver` の帯のフォールバックも同じ値
    public static let maxBandHeightDp: Double = 48

    /// 密度が 1 以下と読めた回に代わりに使う px/dp。Android の標準の密度の段の最大(xxxhdpi = 640dpi = 4.0)。
    /// AndroidDriver は密度が読めなかった回に 1 を返す(控えない)ので、1 は「mdpi の端末」と「読めなかった」を区別できない。
    /// 読めなかった側で 48px に細めると実際の帯(Pixel 3a で 88px)の中の点を素通しする = 最大の段で広く取る(mdpi の端末は
    /// 帯の上限が 48px なのに 192px まで問い合わせる = 問い合わせが少し増えるだけで、取りこぼしはしない)
    public static let unknownDensityScale: Double = 4

    /// 帯の高さの上限(px)。密度が 1 以下なら `unknownDensityScale` で見積もる
    public static func maxBandHeightPx(pointScale: Double) -> Double {
        maxBandHeightDp * (pointScale > 1 ? pointScale : unknownDensityScale)
    }

    /// 帯を問い合わせる価値があるか(y が下端から帯の高さの上限の内側)。払いの始点(`StepExecutor.clearingBottomGestureBand`)と共有する
    public static func mayLieInBand(y: Double, screen: FTRect, pointScale: Double) -> Bool {
        y >= screen.y + screen.height - maxBandHeightPx(pointScale: pointScale)
    }

    /// 押す y。寄せない(iOS・中心が帯の外・帯の幅 0)・寄せられない(要素が帯より上に出ていない)なら nil。
    /// `driver.pointScale` は px/dp(Android の木は px)
    public static func tapY(for frame: FTRect, screen: FTRect, isAndroid: Bool, driver: AppDriver) async -> Double? {
        guard isAndroid,
              mayLieInBand(y: frame.centerY, screen: screen, pointScale: driver.pointScale),
              let band = await driver.backGestureEdgeWidths(), band.bottom > 0 else { return nil }
        return ScrollGeometry.tapYClearingBottomGestureBand(frame: frame, viewport: screen, bottom: band.bottom)
    }
}
