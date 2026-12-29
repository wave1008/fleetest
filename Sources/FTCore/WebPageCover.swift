import Foundation

/// XCUITest の木で見つけた WebView の中の要素を、ページの別の部品が覆っているか。XCUITest の木は `position: sticky` / `fixed` の帯の
/// 下へ送られた要素も残し、押せるとも答える(E2EZ・iPhone Duo: 帯の下の「まとめて取り消す」が `exist` で緑・`tap` で帯を押した)。
/// DOM の読みは当たりを確かめた物だけを載せるので、同じ場所に別の文字の部品が載っていれば、そちらが見えている物。
/// 文字の無い暗幕の下は載っている部品が無いので、読みが「塗る物の下なので外した」と申告した文字(`coveredWebTexts`)で見る
enum WebPageCover {
    /// 覆っている部品、または申告で塗る物の下にある対象自身の文字(文字を描く型だけ。欄・つまみ・絵は、読みに載らない文字を自分で描くことがある)。WebView の外の要素・その場所に何も
    /// 載っていない(DOM が拾わない描き方かもしれない)・読めない部分があると申告した読み(`note` = 閉じた影の木・別オリジンの iframe)なら nil。
    /// 覆いの文字が対象の文字を含む形(「予約へ進む」の裏の「予約」)は、文の全体と見分けられず覆いと言わない
    /// `usesReport: false` = 申告(`coveredWebTexts`)では決めない(検証。薄い膜の下でも文字は読めるので、画素で決める)
    static func cover(of element: ElementInfo, in tree: [ElementInfo], page: SnapshotResponse, usesReport: Bool = true) -> ElementInfo? {
        guard TapTargetGeometry.ancestors(of: element, in: tree).contains(where: { $0.type.lowercased() == "webview" }) else { return nil }
        let own = text(element)
        // 名前の無い欄は placeholder で、欄の申告(手前の窓に覆われた欄 = `InAppSnapshot.droppingCovered`)とだけ比べる。ページの中の覆いの申告は常に staticText
        let reported = own.isEmpty ? (element.placeholder ?? "").filter { !$0.isWhitespace } : own
        guard !reported.isEmpty else { return nil }
        let centre = (x: element.frame.centerX, y: element.frame.centerY)
        let under = !usesReport ? nil : (page.coveredWebTexts ?? []).first { other in
            let hidden = text(other)
            guard !own.isEmpty || other.type.lowercased() != "statictext" else { return false }
            return other.frame.containsClosed(x: centre.x, y: centre.y) && !hidden.isEmpty && (hidden.contains(reported) || reported.contains(hidden))
        }
        // 同じ場所に同じ文字が見えてもいる(手前の面にも同じ文字がある)なら、対象はそちら
        if let under, !page.elements.contains(where: { other in
            let shown = text(other)
            return other.web == true && other.frame.containsClosed(x: centre.x, y: centre.y)
                && !shown.isEmpty && (shown.contains(reported) || reported.contains(shown))
        }) {
            return under
        }
        guard page.note == nil, !own.isEmpty else { return nil }
        return page.elements.first { other in
            guard other.web == true, ["statictext", "button", "link"].contains(other.type.lowercased()), other.frame.containsClosed(x: element.frame.centerX, y: element.frame.centerY) else { return false }
            let shown = text(other)
            // 文の全体とその一部は同じ物(まとめ方が2つの木で違う)
            return !shown.isEmpty && !shown.contains(own) && !own.contains(shown)
        }
    }

    private static func text(_ element: ElementInfo) -> String {
        FlowMatchMode.normalizeInvisibleCharacters(element.label ?? "").filter { !$0.isWhitespace }
    }
}
