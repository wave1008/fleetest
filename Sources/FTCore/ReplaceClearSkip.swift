// ReplaceClearSkip.swift
// 置き換え(replace: true)の前処理の消去を、打つ前に読んだ木で「欄が空」なら省く判定(DR-361)。純粋関数。
// DSL(StepExecutor)と MCP(ft_type)が共有する。消去の省略は誤ると連結(沈黙した誤り)になるので、**空と言い切れる形だけ**を空にする。

import Foundation

public enum ReplaceClearSkip {

    /// `fastReplace` の実効値。**プロファイルが false なら常に無効**(ステップは切る方向だけ効く)
    public static func effective(profile: Bool, step: Bool?) -> Bool { profile && (step ?? true) }

    /// **消去を省くか**の1箇所の判定(DSL のロケータ付き・ロケータ無しと MCP の `ft_type` が共有する)。
    /// 実効値が有効で、text が空でなく、**改行を含まず**、欄が空と読めるときだけ true。
    /// - **改行入りは省かない**: 1行の欄は "\n" を値に残さず(`holdsExtraContent` の包含判定が外れて誤った緑になる)、
    ///   仮に拾えても打ち直しは Enter(送信)を二重に撃つ = 届いたか分からない操作の撃ち直しになる
    public static func skipsClear(profile: Bool, step: Bool?, text: String, field: ElementInfo?) -> Bool {
        guard allows(profile: profile, step: step, text: text), let field else { return false }
        return fieldIsEmpty(field)
    }

    /// 欄を見る前の門(実効値・text が空でない・改行なし)。焦点の欄を後から引く経路(ロケータ無し)が先にこちらで絞る
    public static func allows(profile: Bool, step: Bool?, text: String) -> Bool {
        effective(profile: profile, step: step) && !text.isEmpty
            && !text.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" })
    }

    /// 消去を省いてよい欄か。入力欄の型で、**ブリッジが「文字が空」と申告した**(`ElementInfo.inputEmpty == true`)ときだけ true。
    /// - **`value` の nil / 空文字からは空と読まない**: 空の欄も「中身があっても value を出さない欄」も value は nil で、見分けられない
    ///   (省いた後も nil のまま安全網の読み返しが効かず、前の中身を残した緑になる)。申告するのは実物が読めるブリッジだけ
    ///   (iOS in-app の UITextField / UITextView・Android の view / compose の編集欄。XCUITest・Flutter・WebView は申告しない = 常に消す)
    /// - **申告があっても value が非空なら false**(申告と値が食い違う木は信じない)
    /// - **value が placeholder と同じでも、申告があれば true**: 申告は実物の文字が空の事実で、placeholder は別の欄(`placeholder`)の値。
    ///   `TypeReadback.normalizedValue` が同値を未入力と読む規則とは別の話(あちらは読み返しの目標を決める側)
    /// - **secure 欄は false**: 伏せ字しか読めず、省いた後の読み返し(`holdsExtraContent`)が成立しない = 省いた誤りが沈黙する
    /// - 入力欄でない型(容器・ボタン等)は false
    public static func fieldIsEmpty(_ element: ElementInfo) -> Bool {
        guard TypeReadback.isTextInput(element), !TypeReadback.isMaskedInput(element) else { return false }
        guard element.inputEmpty == true else { return false }
        return (element.value ?? "").isEmpty
    }

    /// 省いた回の打った後の読み返しが、打った文字列の**ほかに中身を持つ**(= 省いた判定が誤っていた)か。
    /// 値が打った文字列を含み、それより長いときだけ true。含まない値(自動修正・書式付け・打鍵の落ち)は読み返しの既存の規則に任せる。
    /// 不可視文字はそろえて比べる(`verifyTypedText` と同じ正規化)
    public static func holdsExtraContent(fieldValue: String, typed: String) -> Bool {
        let value = FlowMatchMode.normalizeInvisibleCharacters(fieldValue)
        let text = FlowMatchMode.normalizeInvisibleCharacters(typed)
        guard !text.isEmpty else { return false }
        return value.count > text.count && value.contains(text)
    }
}
