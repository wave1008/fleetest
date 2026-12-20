// occlusion-guard: FM 視覚照合に回してよい要素かの足切り(ツリーのみ・安価)。
// 実機計測(sut-ec-mobile)で、a11y label が実描画と一致しない要素
// (アイコン/画像=label は説明文、絵文字単体、結合セマンティクス=label に `, ` 区切り)に
// FM を当てると約50%が誤反転すると判明。これらを FM 前に除外し、
// 「label が verbatim にテキスト描画される要素」だけを対象にする。省略(…)は verifier 側で許容する。

import Foundation

public enum OcclusionEligibility {
    public struct Verdict { public let ok: Bool; public let reason: String }

    private static let textTypes = ["staticText", "text", "textView", "label", "searchField", "textField"]

    /// 文字の型か。接尾辞照合は大小無視(`secureTextField` が `textField` を、ベンダ接頭辞付きの型が素の型を含む)
    public static func isTextType(_ type: String) -> Bool {
        let lowered = type.lowercased()
        return textTypes.contains { lowered == $0.lowercased() || lowered.hasSuffix($0.lowercased()) }
    }

    /// 文字の型でない要素(行の clickable・ボタン)の可視性検証の対象。**期待文字列と同じ label の文字の型の子孫を
    /// ちょうど1つ持つとき、その子**(ラベルは子の文字から畳まれたもの = 描かれる文字は子の枠にある)。
    /// 子が無い・複数・label が違う・子が足切りに掛かる(`eligible` が false)ときは nil = 従来どおり素通し
    /// (アイコンのボタンの a11y ラベルは描かれないので、子の無い要素へ広げると誤った赤が出る)。
    /// 要素自身が文字の型のときも nil(呼び手はそのまま使う)。DSL の `occlusionFlip` が唯一の呼び手
    /// (MCP に同じ検証の口は無い。ref ガードは幾何で別軸)
    public static func sameLabelTextDescendant(of element: ElementInfo, expectedText: String,
                                               isUserText: Bool, in elements: [ElementInfo]) -> ElementInfo? {
        guard !isTextType(element.type) else { return nil }
        let matches = LocatorResolver.descendants(of: element, in: elements).filter {
            isTextType($0.type) && $0.label == expectedText
        }
        guard matches.count == 1, let child = matches.first,
              eligible(type: child.type, label: expectedText, isUserText: isUserText,
                       value: child.value, placeholder: child.placeholder, web: child.web).ok
        else { return nil }
        return child
    }

    /// 文字の型でないボタンが、期待文字列をタイトルとして描いているとブリッジが申告したか(`ElementInfo.drawnTitle`。
    /// iOS の in-app の UIKit・RN だけ)。true なら足切りの型を文字として扱い、既存の可視性検証にそのまま乗せる。
    /// 申告が無い(SwiftUI・CMP・Flutter・xcuitest・Android)は false = 従来どおり対象外。DSL の `occlusionFlip` が唯一の呼び手
    public static func drawsOwnTitle(_ element: ElementInfo, expectedText: String) -> Bool {
        !isTextType(element.type) && !expectedText.isEmpty && element.drawnTitle == expectedText
    }

    /// 押せる要素(文字の型でない)で、見えている幅か高さが「文字を1字も描けない」ほど小さいときの (見えている短辺, 床)。nil = その形ではない。
    /// 床は `TapTargetGeometry.minimumVisibleTapExtent`(8 pt/dp ≒ 1.25mm = 人が見て読める最小の幅の目安)× `scale`(`AppDriver.pointScale`。
    /// iOS=1・Android=密度。木の単位へ換算する = px の木へ pt の値をそのまま当てない)。新しい定数は置かない。
    /// **Web(DOM)の要素は対象外**。呼び手は Android だけに使う(iOS の画像地図のリンクは元から数 pt で、文字は別の場所に描かれる = 固定コーパスの天気の地図の9件)。
    /// 尽きたとき(床未満)は「在る」と言わず赤(DR-231)。**文字の型は対象外**(ink・OCR の段が読む)。**押せない要素も対象外**
    /// (細い進捗バー・区切り線は元から細い。押せる要素の細さは枠で切られた結果)
    public static func unreadableSliver(_ element: ElementInfo, scale: Double) -> (visible: Double, floor: Double)? {
        guard !isTextType(element.type), element.web != true, TapTargetGeometry.isOperableCover(element),
              element.frame.width > 0, element.frame.height > 0 else { return nil }
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        let visible = min(element.frame.width, element.frame.height)
        return visible < floor ? (visible, floor) : nil
    }

    /// iOS の要素で、枠の高さが文字を1行も描けないほど低いときの (高さ, 床)。nil = その形ではない。
    /// 床は `unreadableSliver` と同じ `minimumVisibleTapExtent` × `scale`(人が読める最小の目安。新しい定数は置かない)。
    /// **高さだけを見る** —— 横書きの1〜2字は幅 7pt でも描ける(固定コーパスの天気の表の "--" 7x19)。高さ 8pt 未満で文字が描かれた
    /// 要素は iOS の固定コーパスに無い(あるのは画像地図のリンク = 文字は枠の外)。**呼び手は iOS だけ**(Android の枠は可視域で切られる =
    /// 低いのは切られた結果で、`unreadableSliver` の赤が受ける)。**Web(DOM)の要素は対象外**
    public static func tooShortForText(_ element: ElementInfo, scale: Double) -> (height: Double, floor: Double)? {
        guard element.web != true, element.frame.width > 0, element.frame.height > 0 else { return nil }
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        return element.frame.height < floor ? (element.frame.height, floor) : nil
    }

    /// 足切り(`eligible` の型)で文字を読まずに通す、**押せる文字の型でない要素**(ボタン・clickable)が、スクロール容器の縁・画面の端で
    /// 切れているか。切れた枠の中に描かれた文字は読まれていない(ボタンに畳まれた文字・Android は枠が可視域で切られて元の高さが木に無い)ので、
    /// **合否は変えず注記だけ**(`StepNote.edgeCutLabelNotChecked`)。条件は幾何だけ:
    /// ①押せる(`isOperableCover`)・文字の型でない・Web(DOM)でない・期待文字列が描かれうる文字を含む(`eligible` のラベルの規則)
    /// ②`touchesScrollEdge`(容器の縁に接する・またぐ)か、画面の端に枠がまたがり見えている面積が半分以下。
    /// 縁に接しているだけでも真になる(先頭・末尾まで送った行も接する)ので「切れている疑い」までしか言わない。DSL の可視性検証の足切りが唯一の呼び手
    public static func isClippedAtEdgeUnread(_ element: ElementInfo, expectedText: String, isUserText: Bool,
                                             in elements: [ElementInfo], screen: FTRect) -> Bool {
        guard !isTextType(element.type), element.web != true, TapTargetGeometry.isOperableCover(element),
              element.frame.width > 0, element.frame.height > 0,
              eligible(type: "staticText", label: expectedText, isUserText: isUserText,
                       value: nil, placeholder: nil, web: nil).ok
        else { return false }
        if OcclusionSuspicion.touchesScrollEdge(element: element, in: elements) { return true }
        let f = element.frame
        let visibleWidth = max(0, min(f.x + f.width, screen.x + screen.width) - max(f.x, screen.x))
        let visibleHeight = max(0, min(f.y + f.height, screen.y + screen.height) - max(f.y, screen.y))
        let visibleFraction = visibleWidth * visibleHeight / (f.width * f.height)
        return visibleFraction < 1 && visibleFraction <= 0.5
    }

    /// 行(セル)の型。iOS の in-app の木は UITableView のセルを `clickable`、XCUITest 経由は `cell` で出す
    /// (実測 `clickable "行 08"`)。`button`・アイコンのボタンは描かれない a11y ラベルを持つので含めない
    private static let rowTypes: Set<String> = ["clickable", "cell"]

    /// 期待文字列と同じ label を持ち、**文字の型の子孫を1つも持たない**行(セル)か。iOS の in-app の木は行の文字を
    /// 子に出さないので `sameLabelTextDescendant` が届かない。この行は枠で可視性を OCR の段だけで読ませ、見えていなければ赤
    /// (注記 `StepNote.rowLabelNotRead`)。DSL の `occlusionFlip` が唯一の呼び手
    public static func isLabelledRowWithoutText(_ element: ElementInfo, expectedText: String,
                                                in elements: [ElementInfo]) -> Bool {
        guard rowTypes.contains(element.type), element.label == expectedText, !expectedText.isEmpty else { return false }
        // 同じ label の非文字の子(画像)は、ラベルが画像の説明文である印なので行として読まない
        return !LocatorResolver.descendants(of: element, in: elements).contains {
            isTextType($0.type) || $0.label == expectedText
        }
    }

    /// FM occlusion 照合の対象にしてよいか。ok=false の要素はガードを素通りする(pass のまま)。
    /// isUserText: label が textEquals/valueEquals の**ユーザー期待値**(リテラル)か。true のときは
    /// 結合セマンティクスの `, ` 規則を当てない(ユーザーが句読点入りテキストを意図的に検証し得るため。
    /// この規則は exist の実 a11y label=結合コンテナ検出のためのもの)。
    /// value/placeholder: 同じ要素の入力値/プレースホルダ文字列(ElementInfo からそのまま)。
    /// **placeholder は値が入ると描画されなくなる** —— 期待文字列が placeholder と一致し、
    /// かつ非空の value がそれと異なる(=値で置き換わって隠れている)ときは対象外にする。
    /// value が空(placeholder が現に描画されている)のときはこの規則を当てない。
    /// web: ElementInfo.web(DOM から読んだ Web コンテンツか)。**DOM 経路の入力欄
    /// (textField/secureTextField/textView)は label を常に aria-label にする**
    /// (WebViewDOMSnapshot.swift の JS)。aria-label は画面には一切描画されない
    /// 支援技術専用の属性なので対象外にする。
    /// **ただし期待文字列(この関数の `label` 引数)が非空の value に含まれているときは除外しない**
    /// —— その形は呼び出し元(StepExecutor+Assert.swift の valueIs/valueContains 経路)が
    /// `element.value` 由来の期待文字列を渡しており、aria-label ではなく**現に画面へ描画されている
    /// 値そのもの**を検証している。ここまで除外すると「入力した値が実際に見えているか」の
    /// 正当な検証がガードごと消える。
    /// **Web の staticText 等はここで捕まえない** —— それらの label は実際に描画された本文
    /// (labelOf の textContent フォールバック)で、placeholder 規則とは別の経路を守っている。
    public static func eligible(type: String, label: String, isUserText: Bool = false,
                                 value: String?, placeholder: String?, web: Bool?) -> Verdict {
        // テキスト系の型のみ(Compose iOS/XCUITest とも本文テキストは "staticText")。
        // 型はホスト側で先頭小文字に正規化済み(ElementInfo.normalizedType)
        // image/button/cell/other 等はアイコン・画像でラベルが説明文になりがち。
        let lowered = type.lowercased()
        guard isTextType(type) else {
            return Verdict(ok: false, reason: "non-text type: \(type)")
        }
        // Web(DOM)経路の入力欄は label が常に aria-label(WebViewDOMSnapshot.swift の
        // `role === "textField" || "secureTextField" || "textView"` 分岐)で、aria-label は
        // 画面に描画されない。**ただし期待文字列が非空の value に含まれているなら別**
        // (valueIs/valueContains 経路は element.value 由来の期待文字列を渡してくる = 現に
        // 描画されている値そのものを見ている。等号ではなく包含: valueContains は部分一致)。
        let webInputTypes: Set<String> = ["textfield", "securetextfield", "textview"]
        if web == true, webInputTypes.contains(lowered) {
            let renderedAsValue = value.map { !$0.isEmpty && $0.contains(label) } ?? false
            if !renderedAsValue {
                return Verdict(ok: false, reason: "web input label is aria-label (never rendered)")
            }
        }
        // 結合セマンティクス(コンテナが子を連結した label)。`, ` 区切りは複数要素の合成。
        // ユーザー期待値(textEquals)には当てない(正当な句読点を誤除外するため)。
        if !isUserText, label.contains(", ") {
            return Verdict(ok: false, reason: "merged label")
        }
        // 記号/絵文字のみ(判読すべき「文字」が無い)。文字=Unicode の letter か number を1つ以上要求。
        let hasWordChar = label.unicodeScalars.contains {
            CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)
        }
        if !hasWordChar {
            return Verdict(ok: false, reason: "no text (emoji/symbols)")
        }
        // 期待文字列が placeholder 由来で、値が入って隠れている(=画面には描画されていない)。
        // 値が空なら placeholder は現に描画されているのでこの規則は当てない。
        if let placeholder, placeholder == label, let value, !value.isEmpty, value != label {
            return Verdict(ok: false, reason: "placeholder hidden by value")
        }
        return Verdict(ok: true, reason: "")
    }
}
