import Foundation

/// XCUITest の木で見つけた WebView の中の要素を、ページの別の部品が覆っているか。XCUITest の木は `position: sticky` / `fixed` の帯の
/// 下へ送られた要素も残し、押せるとも答える(E2EZ・iPhone Duo: 帯の下の「まとめて取り消す」が `exist` で緑・`tap` で帯を押した)。
/// DOM の読みは当たりを確かめた物だけを載せるので、同じ場所に別の文字の部品が載っていれば、そちらが見えている物
enum WebPageCover {
    /// 覆っている部品。WebView の外の要素・DOM を読めていない木・その場所に何も載っていない(DOM が拾わない描き方かもしれない)なら nil
    static func cover(of element: ElementInfo, in tree: [ElementInfo], page: [ElementInfo]) -> ElementInfo? {
        guard TapTargetGeometry.ancestors(of: element, in: tree).contains(where: { $0.type.lowercased() == "webview" }) else { return nil }
        let own = text(element)
        guard !own.isEmpty else { return nil }
        return page.first { other in
            guard other.web == true, other.frame.containsClosed(x: element.frame.centerX, y: element.frame.centerY) else { return false }
            let shown = text(other)
            // 文の全体とその一部は同じ物(まとめ方が2つの木で違う)
            return !shown.isEmpty && !shown.contains(own) && !own.contains(shown)
        }
    }

    private static func text(_ element: ElementInfo) -> String {
        FlowMatchMode.normalizeInvisibleCharacters(element.label ?? "").filter { !$0.isWhitespace }
    }
}
