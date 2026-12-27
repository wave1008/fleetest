// inapp-boost モードで、in-app ブリッジの合成タップの直後に XCUITest の長押し・ダブルタップを送るときの間隔。
// ランナーも直前のタッチからの間隔を空ける(`CoordinatePinch.waitForSeparateTapRun`)が、in-app のタップを知らない

import FTCore
import Foundation

enum InAppTouchClock {
    /// タップの応答から次のタッチの要求までに空ける秒数。根拠(React Native・iPad Pro 11 / 13・iPhone Duo): 長押し → 合成タップ → 長押しの
    /// 最後が、間隔 約 0.54 秒以下は 18/18 でアプリの `onLongPress` を呼ばず(指は届いている)、約 0.64 秒以上は 6/6 で呼ばれた。余裕 0.1 秒。
    /// 尽きたとき(もっと長い間隔の要るアプリ)は長押しが効かず、「画面が変わらなかった」の注記が付く
    static let seconds = 0.75

    /// in-app のタップの応答を受けた時刻。プロセスに1つ(複数の端末を扱うプロセスでは余分に待つだけ)
    private static let lastTap = LockedValue<ContinuousClock.Instant?>(nil)

    static func noteTap() { lastTap.withLock { $0 = ContinuousClock().now } }

    static func separate() async {
        guard let last = lastTap.withLock({ $0 }) else { return }
        let wait = seconds - Double(DurationConversion.milliseconds(ContinuousClock().now - last)) / 1000
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
    }

    static func resetForTests() { lastTap.withLock { $0 = nil } }
}
