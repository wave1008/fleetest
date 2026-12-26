// XCUITest ランナーと FTCore の両方でコンパイルされる(Foundation だけ・他の FTCore の型を使わない)。
// 足す・消す・名前を変えるときは Runner の xcproj と BridgeSourceSet.xcuitest も同じコミットで。

import Foundation

/// iOS(XCUITest ランナー)のタップ・ダブルタップ・長押しの直前の待ち(DR-340):
/// ①XCTest の操作の前の待ちを上限 `threshold` で呼び、上限より前に「落ち着いた」と知らせが来たら撃つ。
/// ②来なければ「木の署名が `threshold` 秒以上変わっていない」なら撃ち、そうでなければ 0.1 秒ごとに木を読み直して
/// その状態になるまで待つ(`waitCapSeconds` で諦めて撃つ)。
/// ①の上限を閾値にする理由: Apple マップのように知らせを出さないアプリでは、上限 6 秒の待ちを毎回払っていた。
/// ①を先に聞く理由: 知らせはふだん 100ms 以内に来る(iOS の 3 スイート 597/625)ので、木だけで待つ(平均 349ms)より速い。
///
/// 待つ理由: UIKit はポップオーバー・シートの表示開始から約 0.6 秒のあいだタッチを受け付けないのに、
/// アクセシビリティの木は最初から最終位置を出している(木の整定では見張れない。XCTest はこの間の知らせを遅らせる =
/// OK の前で約 300ms 待った)。実測: ポップオーバーの OK への tap は、開いてから 596ms 以内だと飲まれ、603ms 以上だと届いた
/// (この Mac・古い M1 Max・負荷平均 約 42/24 コアで同じ)。木だけで待つ形でも、先に XCTest を聞く形でも、
/// iOS の全 SUT(E2E/E2EX/E2EY 153 本)が両機で通った。
public enum StableBeforeTouch {
    /// 既定の安定時間(秒)。根拠: 上の実測の境界 0.6 秒に余裕 0.05 秒(利用者の決定)
    public static let defaultSeconds: Double = 0.65
    /// プロファイルで置ける上限(秒)。待ちの上限 `waitCapSeconds` の下に余裕を残す
    public static let maxSeconds: Double = 2.0
    /// 待ちの総量の上限(秒)。尽きたら待たずに撃ち、応答に注記を付ける。
    /// 根拠: 実験で、絶えず動く画面のタップが 1 スイートあたり 3〜4 回この 3 秒に達してもシナリオは通った
    public static let waitCapSeconds: Double = 3.0
    /// 木を読み直す間隔(秒)
    public static let pollSeconds: Double = 0.1

    /// ヘッダの値を秒へ。nil・数値でない・0 以下は既定・`maxSeconds` を超えたら `maxSeconds`
    public static func seconds(fromHeader value: String?) -> Double {
        guard let value, let parsed = Double(value.trimmingCharacters(in: .whitespaces)),
              parsed.isFinite, parsed > 0 else { return defaultSeconds }
        return min(parsed, maxSeconds)
    }

    /// プロファイルの値の検査(0 を超え `maxSeconds` 以下)。NaN・無限大は範囲外
    public static func isValidProfileSeconds(_ value: Double) -> Bool { value > 0 && value <= maxSeconds }

    /// 範囲外の文言の後半(主語は呼び手が付ける)
    public static var rangeRule: String { "must be greater than 0 and at most \(maxSeconds) (seconds)" }

    /// 尽きたときに応答へ付ける注記
    public static let capNote = "the screen kept changing for \(Int(waitCapSeconds))s before the touch,"
        + " so it was touched without waiting further"

    /// 木の署名の履歴。
    /// `stableSince` は「署名が最後に変わった時刻」の下限: 変化はそれを初めて同じ値で読んだ時刻より前に起きている。
    /// したがって `stableFor` は実際の安定時間を多く言うことはない(少なく言うだけ = 待ちが長くなる側)
    public struct History: Sendable, Equatable {
        public private(set) var signature: String?
        public private(set) var stableSince: Date?

        public init() {}

        public mutating func observe(_ signature: String, at: Date) {
            if self.signature == signature, stableSince != nil { return }
            self.signature = signature
            stableSince = at
        }

        /// 履歴が空なら 0
        public func stableFor(now: Date) -> TimeInterval {
            guard let stableSince else { return 0 }
            return max(0, now.timeIntervalSince(stableSince))
        }
    }

    /// 撃ってよいか(純粋関数)
    public static func isStable(_ history: History, now: Date, threshold: Double) -> Bool {
        history.stableFor(now: now) >= threshold
    }

    /// 待ちを続けるか。`elapsed` は待ちに入ってからの秒
    public static func shouldKeepWaiting(_ history: History, now: Date, threshold: Double,
                                         elapsed: TimeInterval) -> Bool {
        !isStable(history, now: now, threshold: threshold) && elapsed < waitCapSeconds
    }
}

/// ダブルタップの前に、直前のタッチから空ける間隔(XCUITest ランナーの /doubletap)。
/// UIKit は離してから約 0.35 秒以内・近い位置の次のタッチを続きの打と数える(`UITouch.tapCount`)。直前の `tap` に続くと
/// ダブルタップの2打が 2・3 打目になり、SwiftUI の `TapGesture(count: 2)` はどの2打も認めない(アプリ側のタッチの記録で観測)
public enum DoubleTapSeparation {
    /// 空ける秒数。根拠: 離してから 0.33 秒以下は続きの打(0/20)・0.35 秒前後は割れる(9/20)・0.42 秒は数え直し(iOS 27.3)。
    /// 数え始めは送信の完了(離した後)なので、実際の間隔はこれより長くなる
    public static let seconds: TimeInterval = 0.35

    /// あと何秒待つか。直前のタッチが無い・時刻が戻っていれば 0
    public static func remaining(sinceLastTouchEnded elapsed: TimeInterval?) -> TimeInterval {
        guard let elapsed, elapsed >= 0 else { return 0 }
        return max(0, seconds - elapsed)
    }
}

/// `gesture` の指を、どの指も触れていない休みで分ける。XCTest は1つの record の中の休みを再生せず、次の指を前の指が離れた
/// 直後に置く(iOS 27.3 で実測: 0.4 秒・0.7 秒の休みが 0.01 秒)ので、組ごとに送り、間は送り手が待つ
public enum GestureIdleGaps {
    /// 入力は指ごとの(置く時刻, 離す時刻)。返すのは置く順の組(指の添字)と、組を始める時刻
    public static func groups(_ fingers: [(start: Double, end: Double)]) -> [(start: Double, fingers: [Int])] {
        var result: [(start: Double, fingers: [Int])] = []
        var end = 0.0
        for index in fingers.indices.sorted(by: { fingers[$0].start < fingers[$1].start }) {
            if let last = result.indices.last, fingers[index].start <= end {
                result[last].fingers.append(index)
            } else {
                result.append((fingers[index].start, [index]))
            }
            end = max(end, fingers[index].end)
        }
        return result
    }

    /// 組を送る前に待つ秒数。`elapsed` は最初の組を送り始めてからの経過。最初の組の `startSeconds` は待たない
    /// (その前に指が無い = 何からの休みでもない)
    public static func wait(start: Double, firstStart: Double, elapsed: Double) -> Double {
        start <= firstStart ? 0 : max(0, start - firstStart - elapsed)
    }

    /// 途中の組で失敗した断りの文。`cause` の「届いていない」は失敗した組のことで、gesture 全体のことではない
    public static func partlySentMessage(sentFingers: Int, cause: String) -> String {
        "the gesture stopped partway: the first \(sentFingers) finger(s) were already sent, so repeating the whole gesture"
            + " would send them twice. The next touch failed: \(cause)"
    }
}
