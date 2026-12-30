import Foundation

/// セレクタの先頭の一致が触れない(容器の外の残り・覆いの下)ときに代わりに採る、触れる最初の一致
struct TouchableMatchSwap {
    let first: ElementInfo
    let match: ElementInfo
    /// 飛ばした一致の ref(木の順で `match` より前。全部触れない)
    let skipped: Set<Int>
}

extension StepExecutor {
    /// 序数・相対の指定は利用者が1つを選んでいる・代替セレクタで解決した回は主のセレクタの一致ではない = 替えない(nil)。
    /// **木を撮り直して同じセレクタを引き直す経路も同じ替え方を通す**(通さないと、撮り直した木では飛ばした先頭の一致が返り、別の要素に見える)
    func touchableSwap(of resolved: (ElementInfo, FlowLocator?)?, step: FlowStep, in snapshot: SnapshotResponse) -> TouchableMatchSwap? {
        func untouchable(_ candidate: ElementInfo) -> Bool {
            guard step.containerInference ?? true else { return false }
            return ContainerGeometry.isOutsideContainer(candidate, in: snapshot.elements, screen: snapshot.screen)
                || TapTargetGeometry.touchBlock(candidate, in: snapshot.elements, screen: snapshot.screen,
                                                safeAreaTop: snapshot.safeAreaTop, scale: driver.pointScale,
                                                inferring: true, searchFinger: nil,
                                                paintOrderIsReal: paintOrderIsReal(snapshot.elements)) != nil
        }
        guard let first = resolved?.0, untouchable(first), let locator = step.locator, resolved?.1 == nil, locator.index == nil,
              locator.relative?.isEmpty ?? true,
              let matches = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen),
              let index = matches.firstIndex(where: { !untouchable($0) }) else { return nil }
        return TouchableMatchSwap(first: first, match: matches[index], skipped: Set(matches[..<index].map(\.ref)))
    }
}
