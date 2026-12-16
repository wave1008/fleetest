import FTCore

/// 1回の照合(撃つ前・着いた後の確かめ)の中で、同じ ref のヒットテストを2度聞かない。
/// クロムの下の確認(`hiddenUnderChromeWarning`)・木と画面の食い違いの確認(`treeDoesNotMatchScreenWarning`)・
/// `isReportedNotHittable` が同じ木の同じ要素を別々に聞いていた(実測 Simulator の設定の検索欄: 331ms + 313ms)。
/// **寿命は1回の照合だけ**(呼び出しを跨いで持つと画面が変わった後に古い答えを返す。跨ぐ使い回しは
/// 木の指紋を鍵にする `memoizedScreenProbe` の役)。**失敗(throw)は覚えない** —— 一時的な時間切れを覚えると、
/// 次の確認が聞き直さずに黙る(使い回す前は聞き直していた)
final class HitTestMemo {
    private let driver: AppDriver
    private var answers: [Int: HitTestAnswer] = [:]

    init(driver: AppDriver) { self.driver = driver }

    func answer(nativeRef: Int) async -> HitTestAnswer? {
        if let cached = answers[nativeRef] { return cached }
        guard let fresh = try? await driver.hitTest(ref: nativeRef) else { return nil }
        answers[nativeRef] = fresh
        return fresh
    }
}
