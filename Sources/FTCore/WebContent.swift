// WebContent.swift

import Foundation

/// 要素が Web ページの中の物か。`ElementInfo.web` の印は DOM を読んだ木にだけ付き、**XCUITest の木の Web の部品には付かない**ので、
/// Web とアプリで分ける規則はこの判定を通す(印だけを見ると、xcuitest モードでアプリの規則が当たる)
enum WebContent {
    static func contains(_ element: ElementInfo, in elements: [ElementInfo]) -> Bool {
        if element.web == true { return true }
        return elements.contains { page in
            page.type == "webView" && page.ref != element.ref
                && LocatorResolver.scopeDescendants(of: page, in: elements).contains { $0.ref == element.ref }
        }
    }
}
