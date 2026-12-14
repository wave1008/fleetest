import Foundation

// `FocusWait` の本体は BridgeOperations.swift(XCUITest ランナーにもコンパイルされる)にあるので、FTCore の型を使う判定はこのファイルに置く
extension FocusWait {
    /// キー入力(Enter・改行で終わる type)を撃つ前の「焦点が立ったか」。MCP の ft_type と DSL の pressEnter / type が共有する
    public enum Verdict: Equatable, Sendable {
        /// 撃ってよい
        case reached
        /// 対象ではない別の要素が焦点を名乗っている(撃つと Enter が前の欄へ飛ぶ = Android で観測)
        case elsewhere
        /// 誰も焦点を名乗らず、キーボードも出ていない(焦点を報告しない経路か、まだ立っていない)。待つか抜けるかは呼び手が決める
        case unreported
    }

    /// `targetIsFocused`: 対象を今の木で引き直せたときのその `focused == true`。nil = 対象を指定しない(どこかに焦点があればよい)。
    /// 対象を指定したのに引き直せないときは false を渡す(nil にすると別の欄の焦点を reached と読む)。**誰も名乗らずキーボードが出ている木は reached**(Compose の iOS 等は焦点を報告しないが、キーボードはどれかの欄に
    /// 焦点がある印 = `KeyboardWait.isShown`。隠れたキーボードは出ていない側)
    public static func verdict(targetIsFocused: Bool?, in snapshot: SnapshotResponse) -> Verdict {
        if targetIsFocused == true { return .reached }
        if snapshot.elements.contains(where: { $0.focused == true }) {
            return targetIsFocused == nil ? .reached : .elsewhere
        }
        return KeyboardWait.isShown(snapshot) ? .reached : .unreported
    }
}
