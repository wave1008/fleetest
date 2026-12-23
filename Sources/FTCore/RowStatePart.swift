/// 状態を持たない行(Android の設定の clickable 等)に一致した checkIsON/OFF は、行の中の同じ名前の部品で判定する
/// (行全体の画像は分類器が逆の答えを返す)。DSL と `ft_capture_element` で共有する。tap の打ち先には使わない
public enum RowStatePart {
    /// nil = `element` のまま(自身が状態を持つ・中の状態を持つ部品が0個か2個以上・名前が違う)。
    /// 「中」は枠で見る(中心が `element` の枠の中・面積が小さい)—— 同じ大きさの重なり(文字とその下の押せる層)は行ではない
    public static func inner(of element: ElementInfo, in elements: [ElementInfo], isAndroid: Bool) -> ElementInfo? {
        guard let name = element.label, !name.isEmpty,
              !SnapshotRenderer.textInputTypes.contains(element.type),
              CheckStateReading.state(of: element, isAndroid: isAndroid) == .unknown else { return nil }
        let outer = element.frame
        let parts = elements.filter { part in
            let frame = part.frame
            return part.ref != element.ref && frame.width > 0 && frame.height > 0
                && frame.width * frame.height < outer.width * outer.height
                && frame.centerX >= outer.x && frame.centerX <= outer.x + outer.width
                && frame.centerY >= outer.y && frame.centerY <= outer.y + outer.height
                && CheckStateReading.state(of: part, isAndroid: isAndroid) != .unknown
        }
        guard parts.count == 1, parts[0].label == name else { return nil }
        return parts[0]
    }
}
