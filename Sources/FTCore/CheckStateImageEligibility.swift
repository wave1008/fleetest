/// checkIsON / checkIsOFF が要素の絵を CheckStateClassifier へ渡してよいか。分類器は見本のラベルのどれかを必ず答えるので、
/// 渡した絵が部品でなければ答えは根拠にならない(文字の切り出しにも、容器の外で手前のバーが写った切り出しにも ON を答えうる)。
/// 判定だけを持ち、文言は呼び手が持つ
public enum CheckStateImageEligibility {
    public enum Refusal {
        /// 押せない素の文字(`staticText` で clickable の申告も無い)。状態を描く部品ではない。
        /// ステップが `prefer: .classifier` と明示したときは渡す(文字の記号で描いた自作のチェックボックスの逃げ道。
        /// iOS は clickable を申告しないので、onTapGesture の Text は素の文字と見分けられない)
        case plainText
        /// 中心が画面の外(`TapTargetGeometry.offscreenScrollGateCentre`。textIs / valueIs の可視性検証と同じ門)
        case offscreen
        /// 中心が属するスクロール容器の枠の外 = 容器に切られて描かれない(`TapTargetGeometry.centreOutsideScrollContainer`)。
        /// 容器の外は手前の覆い(タブバー)が描かれていることがあり、塗り順が無くても幾何で言える形。
        /// 中身を切らない容器(clipsToBounds = false のカルーセル)の上の、状態を申告しない部品は誤って断りうる
        case outsideScrollContainer(ElementInfo)

        /// 絵に要素が写っていない側か(状態が分からないとき checkIsOFF も通さない = 見ていない OFF を緑にしない)
        public var isHidden: Bool {
            if case .plainText = self { return false }
            return true
        }
    }

    /// `explicitClassifier`: ステップの `prefer: .classifier`(プロファイルの既定は含めない = 既定は true で全要素に効く)
    public static func refusal(for element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                               explicitClassifier: Bool) -> Refusal? {
        if TapTargetGeometry.offscreenScrollGateCentre(for: element, screen: screen) != nil { return .offscreen }
        if let scroller = TapTargetGeometry.centreOutsideScrollContainer(element, in: elements) {
            return .outsideScrollContainer(scroller)
        }
        if !explicitClassifier, element.type == "staticText", element.clickable != true { return .plainText }
        return nil
    }
}
