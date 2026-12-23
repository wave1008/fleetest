// 解決できない指定の書き方そのもの(`id=2` の形)が、画面の要素のラベルになっている回の見分け。文言は呼び手が持つ

import Foundation

extension LocatorResolver {
    /// `key=value` の形の指定(`id=2`・`value=3`・`checked=true` 等)のうち、その文字列がそのまま要素のラベルになっているもの。無ければ nil
    public static func selectorTextShownAsLabel(_ locators: [FlowLocator], in elements: [ElementInfo]) -> String? {
        locators.lazy.map(\.summary).first { written in
            written.contains("=") && elements.contains { $0.label == written }
        }
    }
}
