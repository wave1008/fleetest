/// 見切れた対象を寄せようとしても、送れる物が画面に無いか(見切れの寄せと、縁の対象をもう少し出す寄せが共有する)。
/// 送れる物の無い所で払うと、払いを受けるのは始点の下の行 = その行を押す
enum NothingToScroll {
    /// **言えるのは Android の実体の View だけの木**: スクロールする View は中身が余っていれば必ず `scrollable` を申告する。
    /// 申告を信じない形(1つでもあれば false): 仮想ノード・Compose・Web・出どころの申告が無い木、`webView`(中の一覧は申告されない)、
    /// 伸縮するパネル(`stateActions`。申告が無くても引けば中身が動く)、間引かれた木(容器が落ちたかもしれない)。
    /// 対象の中心が見えていることも求める(中心が隠れているなら、撃つ点が無い = 従来どおり寄せる)
    static func holds(for element: ElementInfo, viewport: FTRect, in snapshot: SnapshotResponse, isAndroid: Bool) -> Bool {
        guard isAndroid, snapshot.truncatedCount == 0, !snapshot.elements.isEmpty,
              viewport.containsClosed(x: element.frame.centerX, y: element.frame.centerY) else { return false }
        return snapshot.elements.allSatisfy {
            $0.renderer == "view" && $0.scrollable != true && $0.type != "webView" && ($0.stateActions ?? []).isEmpty
        }
    }
}
