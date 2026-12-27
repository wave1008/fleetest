// replace の消去の後に、消した欄を木から引き直す判定(DSL の `relocateAfterClear`(下の extension)と MCP の ft_type が共有する)。
// 判定は実行器に置かない(CLAUDE.md「判定の関数を StepExecutor の static に置かない」)

public enum ClearedFieldRelocation {
    /// 同じ identifier の入力欄を引き直す。型が同じものを先に、無ければ入力欄どうし(Flutter の textField ⇄ secureTextField は
    /// 焦点で型が変わる)。どちらも1つに決まらなければ nil(別の欄に打たない)
    public static func byIdentifier(_ element: ElementInfo, id: String, in elements: [ElementInfo]) -> ElementInfo? {
        func only(_ matches: [ElementInfo]) -> ElementInfo? { matches.count == 1 ? matches[0] : nil }
        let sameId = elements.filter { $0.identifier == id }
        let sameType = sameId.filter { $0.type == element.type }
        if let same = only(sameType) { return same }
        // **同じ id の欄が複数あれば、消した欄と同じ枠のものが1つだけのときに採る**(実測: Android の時刻ピッカーは時と分が
        // どちらも `numberpicker_input` で、消去の後に「1つに決まらない」で諦め、同じ枠に残った時の欄を見失った)
        if sameType.count > 1, let same = only(sameType.filter { $0.frame == element.frame }) { return same }
        guard TypeReadback.isTextInput(element) else { return nil }
        return only(sameId.filter { TypeReadback.isTextInput($0) })
    }

    /// 消去の後の木で、消した欄と**同じ欄**を引き直す(nil = 撃たない)。DSL(`relocateAfterClear`)と MCP(ft_type)が
    /// 同じ順で引く: ①空でない identifier(`byIdentifier`)②`locate`(DSL はロケータの解決結果。型が同じときだけ採る ——
    /// ラベル・値で指したロケータは、欄を空にすると現れるヒントの文字に当たりうる。MCP は ref 指定なので nil)
    /// ③型と枠が同じ要素が1つ ④型と空でない placeholder / ラベルが同じ要素が1つ(id の無い欄がキーボードで動いた形 = アラートの入力欄。
    /// 横の位置と幅が同じものだけ = 縦の移動に限る)⑤その型の欄が木に1つだけで同じ列。**「焦点のある同じ型の要素」では引かない** —— 縦に並んだフォームは欄の x と幅が
    /// そろうので「同じ列」は区別にならず、消去で焦点が次の欄へ移った画面で別の欄に打つ(引けなければ呼び手は撃たずに失敗)
    public static func relocate(_ element: ElementInfo, in elements: [ElementInfo],
                                locate: (() -> ElementInfo?)? = nil) -> ElementInfo? {
        func only(_ matches: [ElementInfo]) -> ElementInfo? { matches.count == 1 ? matches[0] : nil }
        if let id = element.identifier, !id.isEmpty { return byIdentifier(element, id: id, in: elements) }
        if let found = locate?(), found.type == element.type { return found }
        if let same = only(elements.filter { $0.type == element.type && $0.frame == element.frame }) { return same }
        // ③b 型・左上の位置・高さが同じで、幅だけ変わった要素が1つ(編集を始めると欄の右に付属のボタンが出て欄が縮む = 標準アプリの
        // リマインダーの題名の欄 332 → 298pt)。同じ位置を別の欄が占めることは無いので、別の欄に打つことにならない
        if let same = only(elements.filter {
            $0.type == element.type && $0.frame.x == element.frame.x && $0.frame.y == element.frame.y
                && $0.frame.height == element.frame.height
        }) { return same }
        // ④は推測の段なので、キーボードが動かす向き(縦)だけの移動に限る = 横の位置と幅が消した欄と同じものだけ
        func sameColumn(_ other: ElementInfo) -> Bool { other.frame.x == element.frame.x && other.frame.width == element.frame.width }
        if let hint = [element.placeholder, element.label].compactMap({ $0 }).first(where: { !$0.isEmpty }),
           let same = only(elements.filter { $0.type == element.type && sameColumn($0) && ($0.placeholder == hint || $0.label == hint) }) {
            return same
        }
        // ⑤その型の欄が木に1つだけで同じ列(id も placeholder も無いアラートの入力欄がキーボードで動いた形)。焦点では引かない
        return only(elements.filter { $0.type == element.type }).flatMap { sameColumn($0) ? $0 : nil }
    }

    /// 消した欄が木から消え、キーボードを閉じて出すこともできなかったときに、欄を指定せず焦点のある欄へそのまま打ってよいか。
    /// 焦点は消去が欄に立てたばかりで、キーボードが出たまま・木の入力欄のどれも焦点を申告しない = 焦点は木から消えた欄に残っている
    /// (実測: iPhone SE3 の横向きの Compose。キーボードの上に残る中身が 24pt で、欄はその外へ送られて木から落ちる)。
    /// 打った文字を自分で読み返すか断るドライバだけ(焦点が無ければブリッジが何も送らずに断る)
    public static func keepsFocusOffTree(_ tree: SnapshotResponse, driver: AppDriver) -> Bool {
        driver.verifiesTypedText && KeyboardWait.isShown(tree) && !tree.elements.contains { $0.focused == true }
    }
    public static let typedOffTreeNote = "typed into the field that still had focus — it was not on the screen while the keyboard was up,"
        + " so the text was not read back"

    /// ロケータ無しの消去で覚えた欄を、確かめの木で identifier 優先・無ければ frame 一致で引き直す。
    /// **空の identifier は「無い」扱い**(空どうしで一致させると、id を持たない最初の要素を欄と取り違える)
    public static func matchFocused(_ before: ElementInfo, in snapshot: SnapshotResponse) -> ElementInfo? {
        if let identifier = before.identifier, !identifier.isEmpty { return snapshot.elements.first { $0.identifier == identifier } }
        return snapshot.elements.first { $0.frame == before.frame }
    }
}

extension ClearedFieldRelocation {
    /// 消去の後の木で、消した欄と**同じ欄**を引き直す(nil = 撃たない)。判定は MCP と共有(`ClearedFieldRelocation.relocate`)
    static func relocateAfterClear(_ element: ElementInfo, step: FlowStep, in snapshot: SnapshotResponse) -> ElementInfo? {
        ClearedFieldRelocation.relocate(element, in: snapshot.elements,
                                        locate: { LocatorResolver.resolve(step: step, in: snapshot)?.0 })
    }
}
