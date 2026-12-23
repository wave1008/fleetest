/// iOS の「行の幅いっぱいのスイッチ」(switch の中に switch が1つ)。外側の中心は文字の右の空白で、押しても切り替わらず、
/// 枠を切り抜くと行全体になる。押す点と checkIsON/OFF の切り抜きは中のスイッチを使う(DSL と MCP で共有)
public enum NestedSwitch {
    private static let switchTypes: Set<String> = ["switch", "toggle"]

    /// `element` の代わりに触る・切り抜く中のスイッチ。nil = `element` のまま。
    /// Android は対象外(行と中の Switch が別の操作を持つ形を否定できる観測が無い)。
    /// 枠の完全な内包は求めない(中の枠は外側から数 pt はみ出る)
    public static func inner(of element: ElementInfo, in elements: [ElementInfo], isAndroid: Bool) -> ElementInfo? {
        guard !isAndroid, switchTypes.contains(element.type), element.enabled, let value = element.value else { return nil }
        let switches = LocatorResolver.descendants(of: element, in: elements).filter { switchTypes.contains($0.type) }
        guard switches.count == 1, let inner = switches.first, inner.enabled, inner.value == value,
              inner.frame.width > 0, inner.frame.height > 0 else { return nil }
        let outer = element.frame
        guard inner.frame.centerX >= outer.x, inner.frame.centerX <= outer.x + outer.width,
              inner.frame.centerY >= outer.y, inner.frame.centerY <= outer.y + outer.height else { return nil }
        return inner
    }

    /// 中のスイッチへ移した手の注記(tap・長押し・doubleTap・hold で同じ)
    static func touchedNote(_ element: ElementInfo) -> String {
        "touched the switch control inside \(TapTargetGeometry.describe(element))"
    }
}

extension StepExecutor {
    /// `element` の代わりに触る中のスイッチ(無ければ nil)。覆いの控えの照合に使う ref も控える
    func nestedSwitchToTouch(_ element: ElementInfo, in snapshot: SnapshotResponse) -> ElementInfo? {
        guard let inner = NestedSwitch.inner(of: element, in: snapshot.elements, isAndroid: isAndroid) else { return nil }
        nestedSwitchRefThisStep = inner.ref
        return inner
    }
}
