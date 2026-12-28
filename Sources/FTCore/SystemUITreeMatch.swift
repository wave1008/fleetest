// SystemUITreeMatch.swift
// アプリの木に無い対象を、システム UI(SpringBoard)の木で引く判定。StepExecutor.systemUIMatch が使う純粋関数

import Foundation

enum SystemUITreeMatch {

    /// **id もラベルも完全一致で書いていない節は、描かれているアラート・シートの中だけで引く**: SpringBoard の木にはアプリの前に何も
    /// 出ていなくても window・空の scrollView・ステータスバーの時計や電池が在り、`countIs(".scrollView", 0)`・`countIs("*%*", 0)` が
    /// 常に赤、`select` が常に「在る」になる
    static func resolve(step: FlowStep, in tree: SnapshotResponse) -> (element: ElementInfo, usedFallback: FlowLocator?)? {
        var named = step
        if let locator = step.locator, !namesOneElement(locator) { named.locator = nil }
        named.fallbacks = step.fallbacks?.filter(namesOneElement)
        if let (element, used) = LocatorResolver.resolve(step: named, in: tree, strictForAssert: true) { return (element, used) }
        for layer in AlertTreeScope.frontInAppAlertAndActionSheet(in: tree) {
            if let (element, used) = LocatorResolver.resolve(step: step, in: AlertTreeScope.alertOnly(layer, in: tree),
                                                             strictForAssert: true) { return (element, used) }
        }
        return nil
    }

    private static func namesOneElement(_ locator: FlowLocator) -> Bool {
        (locator.id != nil && (locator.idMatch ?? .exact) == .exact) || (locator.label != nil && (locator.labelMatch ?? .exact) == .exact)
    }
}
