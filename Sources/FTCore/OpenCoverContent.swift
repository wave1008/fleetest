// OpenCoverContent.swift
// 探索の始めに前面にあった覆い(シート・メニュー)の中身と分かっている物。何本も送れば始めの行は全部流れ去るので、
// 行が連なって入れ替わった分と一覧の枠を読みのたびに足し、「中身が消えた = 閉じた」(`ScrollSearchVerdict.modalGone` / `androidCoverGone`)と読み違えない

import Foundation

struct OpenCoverContent: Equatable {
    private(set) var names: Set<String>
    /// 中身と分かった一覧の枠(シートが広がった後の枠も足す)。1本の払いで行が全部入れ替わっても、同じ枠の一覧が残っていれば開いたまま
    private(set) var listFrames: [FTRect] = []

    init(names: Set<String>) { self.names = names }

    /// この木に覆いの中身が残っているか
    func isShown(in elements: [ElementInfo]) -> Bool {
        let all = ScrollSearchVerdict.contentNames(elements)
        if sharesEnough(all) { return true }
        // 名前が1つも続かず枠だけが同じ一覧は、一覧の外に知らない名前が無いときだけ開いたままと言う。広がったシートの一覧は裏の一覧と
        // 同じ枠になりうる = 閉じて裏の画面(見出し・戻るボタンつき)に替わった読みを「開いたまま」と読まない
        return Self.lists(in: elements).contains { list in
            sharesEnough(list.names)
                || (listFrames.contains { ContainerGeometry.sameFrame($0, list.frame) } && all.subtracting(list.names).isSubset(of: names))
        }
    }

    /// この読みで中身と分かった一覧の行の名前と枠を足したもの。**読みの名前を丸ごと足さない** —— 閉じる途中の読みには裏の画面の要素が混ざり、
    /// 足すと閉じた後もずっと「開いたまま」と読む。枠だけが同じ一覧も足さない(裏の一覧かもしれない)
    func extended(by elements: [ElementInfo]) -> OpenCoverContent {
        Self.lists(in: elements).reduce(into: self) { content, list in
            guard content.sharesEnough(list.names) else { return }
            content.names.formUnion(list.names)
            if !content.listFrames.contains(list.frame) { content.listFrames.append(list.frame) }
        }
    }

    private typealias List = (frame: FTRect, names: Set<String>)

    private static func lists(in elements: [ElementInfo]) -> [List] {
        elements.filter { $0.scrollable == true && $0.frame.width > 0 && $0.frame.height > 0 }.map {
            ($0.frame, ScrollSearchVerdict.contentNames(LocatorResolver.scopeDescendants(of: $0, in: elements)))
        }
    }

    /// 文字1つの一致では同じ物と言わない(裏の一覧にも同じ金額・同じ題名の行がある)。id か、2つ以上の名前か、相手の名前が全部
    private func sharesEnough(_ other: Set<String>) -> Bool {
        let shared = names.intersection(other)
        return !shared.isEmpty && (shared.count > 1 || shared == other || shared.contains { $0.hasPrefix("#") })
    }
}
