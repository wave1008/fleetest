import Foundation

/// 素のセレクタが2つ以上の別々の要素に一致したときの判定と注記(MCP の ft_tap の注記と DSL の記録が共有する)。
/// 選び方(先頭を撃つ)は変えない = セレクタの既定。ここは「複数に一致した・撃ったのは何か」を言う材料だけ
public enum AmbiguousMatch {
    /// ロケータに当たる**別々の**要素の数(撃った要素を含む)。撃った要素と入れ子(包む・包まれる)の一致は同じ部品
    /// (ボタンとその中の文字が同じラベルを持つ形)なので数えない。複数一致の注記と下書きの耐久性が共有する
    public static func separateCount(_ locator: FlowLocator, acted: ElementInfo, in elements: [ElementInfo]) -> Int {
        let frame = acted.frame
        let others = (LocatorResolver.candidates(locator, elements: elements) ?? [])
            .filter { !TapTargetGeometry.contains(frame, $0.frame) && !TapTargetGeometry.contains($0.frame, frame) }
            .filter { !isFieldAndItsName($0, acted, in: elements) }
        return others.count + 1
    }

    /// Web の欄と、その名前になっている隣の文字の組か(画面では1つの部品)
    static func isFieldAndItsName(_ a: ElementInfo, _ b: ElementInfo, in elements: [ElementInfo]) -> Bool {
        LocatorResolver.isNamed(a, by: b, in: elements) || LocatorResolver.isNamed(b, by: a, in: elements)
    }

    /// 撃った要素が一致の先頭(木の順で最初。同じ鎖の祖先・子孫は同じ部品)か。**撃つ前に覆われた先頭を覆われていない別の候補へ替えた回**
    /// (`StepExecutor+Actions` の uncoveredAlternative)は false = 「先頭を撃った」と言えない。一致が引けなければ true(従来の言い方)
    public static func pressedIsFirstMatch(_ locator: FlowLocator, pressed: ElementInfo, in elements: [ElementInfo]) -> Bool {
        guard let first = LocatorResolver.candidates(locator, elements: elements)?.first, first.ref != pressed.ref else { return true }
        return TapTargetGeometry.lineage(of: pressed, in: elements).contains(first.ref)
    }

    /// 押せる要素か = 押す部品の型か、ブリッジが押せると申告した(Android の `clickable`。Compose の押せるカード・行は staticText に写る)。
    /// iOS は clickable を送らないので nil は「押せない」と読まず、型だけで決める(`TapTargetGeometry.isOperableCover` と同じ「型か clickable」の考え方)
    static func isPressable(_ element: ElementInfo) -> Bool {
        TapTargetGeometry.interactiveTypes.contains(element.type) || element.clickable == true
    }

    /// 複数一致で撃った先頭が押す部品の型でないときの事実(続く検証の失敗文の「直前の tap が画面を変えなかった」の行が使う)。押せる型なら nil。
    /// 対処は `nameRemedy` を次の行へ
    /// `replaced` = 先頭でなく別の候補を撃った回(`pressedIsFirstMatch` が false)。撃った要素が押せる候補なので言わない
    public static func unpressableFact(count: Int, pressed: ElementInfo?, replaced: Bool) -> String? {
        guard !replaced, let pressed, !isPressable(pressed) else { return nil }
        return "the selector matched \(count) separate elements and the first, a \(pressed.type), was pressed — it is not pressable, so the press may have done nothing"
    }

    /// 複数一致の注記を出してよいステップの結果か。撃った回(成功)だけ = どの一致も覆われていて1つも撃たずに断った tap(失敗)に
    /// 「the first … was used」と言わない
    public static func notesApply(to status: StepResult.Status) -> Bool {
        switch status {
        case .passed, .passedViaFallback, .healed: return true
        case .failed, .skipped, .inconclusive: return false
        }
    }

    public static let nameRemedy = "Name the one you mean with #id or a typed selector such as .button&&<label>."

    /// DSL の記録に残す注記(`StepOutcome.ambiguousMatchCount` = 数・`pressed` = 撃った要素)。撃った要素が押す部品の型でなければ、
    /// 押しても何も起きない側を撃った可能性を言う(型だけで言う = 画面の変化は見ていない)
    /// `replaced` = 先頭でなく覆われていない別の候補を撃った回。何を撃ったかは `driverFallback` の「the first match is covered … touched instead」が
    /// 言うので、ここは件数と対処だけ(同じ事実を2回言わない)。「先頭」と言わず、押せない型の注意も付けない
    public static func shownNote(count: Int, pressed: ElementInfo?, replaced: Bool) -> String {
        if replaced {
            return "the selector matched \(count) separate elements; name the one you mean with #id or a typed selector such as .button&&<label>"
        }
        let what = pressed.map { ", a \($0.type)," } ?? ""
        var text = "the selector matched \(count) separate elements; the first\(what) was used"
        if let pressed, !isPressable(pressed) {
            text += " — a \(pressed.type) is not pressable, so the press may have done nothing; a pressable one may be among the other matches"
        }
        return text + "; name the one you mean with #id or a typed selector such as .button&&<label>"
    }
}
