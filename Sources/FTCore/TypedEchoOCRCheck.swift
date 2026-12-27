// TypedEchoOCRCheck.swift
// Flutter の数字系の欄が捨てた入力を、木の value が打った文字列のまま映す形を、OCR で確かめる対象の判定(純粋)

import Foundation

public enum TypedEchoOCRCheck {
    /// 欄の名前(id・ラベル・placeholder)が数字系を示す語。**木に入力の型(キーボードの種類)が載らない**ので名前でしか絞れない。
    /// 見逃しはあるが誤検知は増やさない側(警告だけ・OCR の費用を通常の入力に広げない)。
    /// 英語は**語の一致**(部分一致だと `age` が message・`pin` が shipping・`tel` が hotel に当たる)、日本語は部分一致
    static let numericWords: Set<String> = [
        "number", "numeric", "digit", "digits", "phone", "tel", "zip", "postal", "pin", "otp", "amount", "price",
        "qty", "quantity", "age",
    ]
    static let numericJapaneseHints: [String] = ["数", "電話", "郵便", "金額", "番号", "桁"]

    /// `field_number` / `phoneNumber` / `Zip code` を語に分ける(区切り記号と小文字→大文字の境目)
    static func words(_ name: String) -> [String] {
        var result: [String] = []
        var current = ""
        var previousIsLower = false
        for character in name {
            let boundary = !character.isLetter && !character.isNumber
            if boundary || (previousIsLower && character.isUppercase) {
                if !current.isEmpty { result.append(current.lowercased()) }
                current = ""
            }
            if !boundary { current.append(character) }
            previousIsLower = character.isLowercase
        }
        if !current.isEmpty { result.append(current.lowercased()) }
        return result
    }

    static func hasNumericName(_ name: String) -> Bool {
        words(name).contains(where: numericWords.contains) || numericJapaneseHints.contains(where: name.contains)
    }

    /// 打った後の木から、OCR で読む欄の枠を引く: 焦点のある(`focused == true`)入力欄で value が打った文字列のもの。
    /// 無ければ nil(確認をしない)
    /// `value` は欄が持つはずの全文(追記なら打つ前の値 + 打った文字列。nil = 打った文字列そのもの)
    public static func typedFieldFrame(in snapshot: SnapshotResponse, text: String, value: String? = nil) -> FTRect? {
        let expected = value ?? text
        return snapshot.elements.first {
            $0.focused == true && TypeReadback.isTextInput($0) && $0.value == expected
        }?.frame
    }

    /// Android の Flutter の欄は a11y の木が「書いた値」を持ち続け、アプリの入力の絞り込み(digitsOnly 等)で1文字も入らなくても
    /// 注入器の読み返しは受理する(DR-315)。そこで描かれたかを OCR で確かめ、**1文字も描かれていなければ赤**にする(DR-312)。
    /// 対象は Android の Flutter の入力欄(伏せ字欄・長すぎる文字列・OCR の読めない文字を含む文字列・文字と数字が2つ未満の文字列は除く)。replace の有無・欄の名前は問わない
    public static func shouldJudgeNothingDrawn(framework: AppUIFramework?, isAndroid: Bool, text: String,
                                               element: ElementInfo) -> Bool {
        guard framework == .flutter, isAndroid, TypeReadback.isTextInput(element), element.type != "secureTextField",
              text.count <= 40, !text.contains("\n") else { return false }
        // OCR が読める文字(文字・数字。空白は可)だけで、文字・数字が2つ以上のときだけ判定する: 絵文字・記号は Vision が読まず、
        // 1文字は取りこぼし(1 → l)が出る = 欄の中のラベル・hint の行だけが読めて「1文字も描かれていない」の誤った赤になる
        guard text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) else { return false }
        return text.filter { $0.isLetter || $0.isNumber }.count >= 2
    }

    /// OCR が欄の領域から読んだ行に、打った文字の**どれ1つも**現れないか。行が1つも無いときは false(読めなかった = 判定しない:
    /// 空の欄・小さすぎる文字・OCR の不調は「描かれていない」と区別できない)。照合は正規化(NFKC・空白除去・小文字)した文字単位。
    /// **残る見逃し**: 追記で、打つ前の値や placeholder の文字が打った文字と重なる形(黙って緑のまま = 従来どおり)
    /// `fieldValue` = 欄が持つはずの全文(追記は前の値 + 打った文字列)
    public static func nothingDrawn(typed: String, fieldValue: String, lines: [String]) -> Bool {
        // 同形異字(キリル・ギリシャ)はラテン文字へ畳む(実測: 欄の `ap` を `ар` と読み、打った文字が1つも無いと誤って赤にした)。
        // 畳むのは打った文字にも欄の全文にも畳む対象の文字が無いときだけ(前の値がキリル文字の欄で、本物のキリル文字を打った英字に
        // 化けさせて見逃さない。ASCII かで決めると前の値が `東京` の欄で畳まず、`ap` → `ар` の読み違いが誤った赤になる)
        let fold = !OCRHomoglyphs.containsLookalike(typed) && !OCRHomoglyphs.containsLookalike(fieldValue)
        let folded = fold ? lines.map(OCRHomoglyphs.foldToLatin) : lines
        let drawn = Set(TranscriptMatch.normalize(folded.joined()))
        guard !drawn.isEmpty else { return false }
        let wanted = Set(TranscriptMatch.normalize(typed))
        guard !wanted.isEmpty else { return false }
        return wanted.isDisjoint(with: drawn)
    }

    /// 同形異字を畳めば期待(欄の全文)が読めるか。期待に畳む対象の文字が無いときだけ畳む(ロシア語などの期待を壊さない = `OCRHomoglyphs`)
    public static func readableAfterFoldingHomoglyphs(expected: String, lines: [String]) -> Bool {
        guard !OCRHomoglyphs.containsLookalike(expected), !lines.isEmpty else { return false }
        return RegionText.readable(expected: expected, lines: lines.map(OCRHomoglyphs.foldToLatin))
    }

    /// 赤の文言(CLI の表示。値は載せない = 伏せ字でない欄だが長い値を失敗文言に出さない規律に倣う)
    public static let nothingDrawnFailure = "the field did not take the typed text: the screen tree reports it as the field's value,"
        + " but none of the typed characters is drawn in the field (the app may filter the input, e.g. a digits-only field)."
        + " The text was typed in full and the field shows nothing of it"

    /// アプリの VM サービスが欄は空だと答えたときの赤の文言
    public static let nothingTakenFailure = "the field did not take the typed text: the screen tree reports it as the field's value,"
        + " but the app itself says the field is still empty (the app may filter the input, e.g. a digits-only field)."
        + " The text was typed in full and the field kept nothing of it"

    /// 判定にかける要素。対象が入力欄の型でなければ(Flutter は id を外側の other に載せる)同じ枠の入力欄、無ければ対象のまま
    public static func judgedElement(_ target: ElementInfo, in elements: [ElementInfo]) -> ElementInfo {
        if TypeReadback.isTextInput(target) { return target }
        return TypeReadback.sameFrameInput(of: target, in: elements) ?? target
    }

    /// 読み返しの後に画面の欄を OCR で確かめるか。全部満たすときだけ:
    /// Flutter(他のフレームワークでは木が画面を映す)・OCR の段がオン(利用者が切った段は使わない)・置き換え入力・
    /// 入力欄・打った文字列に数字以外が含まれる(数字だけの文字列は数字の欄が受ける)・名前が数字系
    /// `locator` は書かれたセレクタ。Flutter の欄の id は外側の要素に付き、`#field_number >> .textField` の内側には無いので、スコープの id も名前に数える
    public static func shouldCheck(framework: AppUIFramework?, ocrMode: RegionTextGateMode, replace: Bool,
                                   text: String, element: ElementInfo, locator: FlowLocator?) -> Bool {
        guard framework == .flutter, ocrMode == .on, replace,
              TypeReadback.isTextInput(element), element.type != "secureTextField",
              !text.isEmpty, text.count <= 40,
              text.contains(where: { !$0.isNumber }) else { return false }
        let written = ([locator?.id] + (locator?.scope ?? []).map(\.id)).compactMap { $0 }
        let name = ([element.identifier, element.label, element.placeholder].compactMap { $0 } + written).joined(separator: " ")
        return hasNumericName(name)
    }
}
