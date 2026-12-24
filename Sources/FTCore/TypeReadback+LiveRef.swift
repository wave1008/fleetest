// TypeReadback.value(of:in:) が読む要素そのもの(ホスト側だけで使う)。**TypeReadback.swift はブリッジの入力**
// (BridgeSourceSet・ランナーと in-app が共有)なので、ホストだけの関数はこのファイルに置く(触ると版上げが要る)。
// 突き合わせの規則は value(of:in:) と同じでなければならない(TypeReadbackLiveRefTests が等価を固定する)

import Foundation

extension TypeReadback {
    /// 撮り直した木の中の同じ欄(identifier が空でなければ identifier、無ければ frame で1つに決まるときだけ)。
    /// **撮り直した後に撃つ ref はこれの ref**(ブリッジは撮るたびに ref の表を作り直す)
    public static func match(of target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        let matches = elements.filter { sameField(target, $0) }
        return matches.count == 1 ? matches.first : nil
    }

    /// 入力欄でない対象と同じ枠で重なる入力欄(Flutter は id を外側の other に載せる)。ちょうど1つのときだけ。
    /// `nonInputTypeTargetNote` は内側(深い要素)を見るので同じ深さで並ぶこの形に当たらない
    public static func sameFrameInput(of target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        let inputs = elements.filter { isTextInput($0) && $0.frame == target.frame }
        return inputs.count == 1 ? inputs.first : nil
    }

    /// 入力欄でない対象(id を載せた包み)の中の入力欄。同じ枠の欄(`sameFrameInput`)→ 子孫のちょうど1つ
    /// (`TapTargetGeometry.nonInputTypeTargetNote` と同じ「ちょうど1つ」)。type が包みから欄へ解決する規律と
    /// valueIs 等の値の読みで共有する
    public static func enclosedInput(of target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard !isTextInput(target) else { return nil }
        if let field = sameFrameInput(of: target, in: elements) { return field }
        guard let index = elements.firstIndex(where: { $0.ref == target.ref }) else { return nil }
        var inner: [ElementInfo] = []
        var cursor = elements.index(after: index)
        while cursor < elements.endIndex, elements[cursor].depth > target.depth {
            if isTextInput(elements[cursor]) { inner.append(elements[cursor]) }
            cursor = elements.index(after: cursor)
        }
        return inner.count == 1 ? inner.first : nil
    }

    /// value* の検証が読む値。要素自身が値を持たないとき、包みの中の唯一の入力欄の値。入力欄が無ければ、中の唯一のスライダーの値
    /// (Flutter の Android は `other#id` の中の slider がラベルに値を出す。setSliderValue と同じ `SliderTarget.resolve` で読む)
    public static func assertedValue(of element: ElementInfo, in elements: [ElementInfo]) -> String? {
        if element.value != nil { return element.value }
        if let field = enclosedInput(of: element, in: elements) { return field.value }
        let area = element.frame
        // 入力欄を抱える入れ物(フォーム)の値を、たまたま中にあるスライダーの値と読まない
        guard !isTextInput(element),
              !elements.contains(where: { isTextInput($0) && area.contains($0.frame) }),
              case .target(let slider) = SliderTarget.resolve(element, in: elements),
              slider.ref != element.ref, slider.type == "slider" else { return nil }
        return SliderTarget.currentValue(slider)
    }

    /// value* の検証が読む値(`assertedValue`)の出どころ。包みの中の唯一の入力欄の値を読む回はその欄、ほかは要素自身。
    /// 伏せ字の欄か(`isMaskedInput`)は包みでなくこちらで見る
    static func assertedValueSource(of element: ElementInfo, in elements: [ElementInfo]) -> ElementInfo {
        element.value != nil ? element : enclosedInput(of: element, in: elements) ?? element
    }

    /// 撮り直した木の同じ欄(`match`。包みなら中の欄)が焦点を持つと申告しているときだけ、その欄
    public static func focusedInput(matching field: ElementInfo, in elements: [ElementInfo]) -> ElementInfo? {
        guard let found = match(of: field, in: elements) else { return nil }
        let input = isTextInput(found) ? found : enclosedInput(of: found, in: elements)
        return input?.focused == true ? input : nil
    }

    /// replace の消去が中身を消した後の失敗文に、消した事実を足す(対処の行より前 = 1行目の末尾)
    public static func notingClearedContent(_ message: String) -> String {
        let fact = " (replace: true had already cleared the field's previous content)"
        guard let newline = message.firstIndex(of: "\n") else { return message + fact }
        return String(message[..<newline]) + fact + String(message[newline...])
    }
}
