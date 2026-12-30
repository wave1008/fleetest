// ScrollHintJump.swift
// WebView のスクロールヒント(画面外ノードの実座標)から、あと何 px 送るか・どこをドラッグするかを出す

import Foundation

enum ScrollHintJump {
    /// スクロールヒント(WebView の画面外ノード・実座標付き)から「あと何 px 先か」を出す。
    ///
    /// **なぜ**: スクロール探索の支配項はスワイプ1回のジェスチャ時間(Android 実測 1.05s / 974px。
    /// スナップショットは 25ms)。距離が分かれば、固定幅スワイプ N 回を少数の長距離ドラッグに
    /// 置き換えられる(1500px を 0.44s)。ヒントは Android の WebView だけが供給する
    /// (Chromium が全ドキュメントをツリーに載せる。ネイティブのリストは画面外を載せないため、
    /// **ヒントが無いことは不在の根拠にならない** = 通常の探索ループの代替であって不在の即断には使わない)。
    ///
    /// 戻り値: 正 = 指を上へ(内容を下へ読み進める)動かす px。ヒント不一致・方向不一致・
    /// 水平方向・既に画面内なら nil(呼び手は通常のスワイプに落ちる)。
    /// 呼び手はスナップショットごとに再計算する(ドラッグの実移動はフリングで揺れるが、
    /// 毎回測り直す自己補正で収束する。較正は持たない)
    static func offscreenJump(step: FlowStep, snapshot: SnapshotResponse,
                              finger: FTSwipeDirection) -> Double? {
        guard finger == .up || finger == .down, let hint = offscreenTarget(step: step, in: snapshot) else { return nil }
        let screen = snapshot.screen
        // 着地目標: 要素の上端を画面の 40% 位置へ(中央より上 = 下端の固定要素・タブに重ねない)
        let jump = hint.frame.y - (screen.y + screen.height * 0.4)
        // 方向が合っているときだけ(逆向きのヒントで往復しない。ドラッグ過走の戻しは
        // ここではなく通常ループの資格 = 見えたら resolve が拾う、に任せる)
        if finger == .up, jump > screen.height * 0.3 { return jump }
        if finger == .down, jump < -screen.height * 0.3 { return jump }
        return nil
    }

    /// iOS の跳躍のドラッグ(0.3 秒以上)が中身を運びうる距離の、指の距離に対する上限の比。WKWebView の慣性は離した速さ × 約 0.5 秒
    /// (減速率 0.998/ms)なので最大 1 + 0.5 / 0.3 ≒ 2.7。実測 2.35(502pt のドラッグで 1178pt・iPhone 18 Pro iOS 27.3)
    static let iosFlingTravelBound = 3.0

    /// 止める形で続けて撃つ本数の上限。`mayOvershoot` が真になる距離は指の距離の `iosFlingTravelBound` 倍までなので、この本数で足りる
    static let maxRestingDrags = 3
    /// 着地目標との差をこの割合(掴む枠の高さ)まで許す。残っても対象は枠の半分より上
    static let landingTolerance = 0.1

    /// 着地目標(画面の 40%)を、枠の上から 20% より上に出ないように下げる量(画面いっぱいの枠では 0)
    static func landingShift(area: FTRect, screen: FTRect) -> Double {
        max(0, (area.y + area.height * 0.2) - (screen.y + screen.height * 0.4))
    }

    /// 対象を通り過ぎうる跳躍か = 慣性を残さずに終える形(`RestingDrag`)で撃つ。通り過ぎた行は木に1度も載らず、前後の読みに共通の行も
    /// 残らない。遠い対象は false = 慣性ごと使う(全部を止める形にすると、長いページで送りの上限に届かない)。
    /// Android は見ない(慣性の比を測っていない。跳躍の速さは Android の px で実測した値)
    static func mayOvershoot(jump: Double, dragDistance: Double, isAndroid: Bool) -> Bool {
        !isAndroid && abs(jump) < dragDistance * iosFlingTravelBound
    }

    /// 画面外のヒントのうち、対象に当たる物。無ければ nil
    static func offscreenTarget(step: FlowStep, in snapshot: SnapshotResponse) -> ElementInfo? {
        guard let hints = snapshot.offscreen, !hints.isEmpty else { return nil }
        let pseudo = SnapshotResponse(sessionBundleID: nil, screen: snapshot.screen, elements: hints, truncatedCount: 0)
        return LocatorResolver.resolve(step: step, in: pseudo, strictForAssert: true)?.0
    }

    /// スクロールヒントの端(その方向にまだ続く実座標の限界)までの距離。scrollToEdge 用。
    /// 正 = 指を上へ。ヒントがその方向に無ければ nil(署名ループへ)
    static func offscreenEdgeJump(snapshot: SnapshotResponse,
                                  finger: FTSwipeDirection) -> Double? {
        guard finger == .up || finger == .down,
              let hints = snapshot.offscreen, !hints.isEmpty else { return nil }
        let screen = snapshot.screen
        // 閾値は小さくてよい(100px): 端スクロールは行き過ぎても端で止まる(クランプされる)ので
        // 過走が無害。scrollTo(offscreenJump)の 30% 閾値とは安全条件が違う
        switch finger {
        case .up:
            // 下端: いちばん下のヒント下端が画面下端に来るまでの残り
            guard let maxBottom = hints.map({ $0.frame.y + $0.frame.height }).max() else { return nil }
            let jump = maxBottom - (screen.y + screen.height)
            return jump > 100 ? jump : nil
        case .down:
            // 上端: いちばん上のヒント上端(負)が画面上端に来るまでの残り
            guard let minTop = hints.map({ $0.frame.y }).min() else { return nil }
            let jump = minTop - screen.y
            return jump < -100 ? jump : nil
        default:
            return nil
        }
    }

    /// ページを先頭側へあと何 pt 戻せるか = ページの上端より上にある中身の高さ(iOS の逆走査が、先頭に着いたページを引っ張って
    /// 再読み込みさせないため)。上に何も無ければ 0。画面外の要素が木に載っていない(`offscreen` が無い)・`container` がページの上端から
    /// 始まらない(ページの中の一覧 = ページの上端と比べても一覧の残りは分からない)なら nil。
    /// 横に重ならない要素は数えない(読み上げ用に画面の左の遠くへ置いた文字が、いつも上に在ることになる)。
    /// **木の一番上がページの先頭と言えるのは、離れた行を木に残すページだけ**: 離れた行を外す一覧(仮想化)では先読みの行が一番上になり、
    /// 途中で「先頭」と読む(呼び手が `keepsDistantContent` を先に確かめる)。
    /// 上端が画面の外へ出た webView も nil(ネイティブの一覧に埋めた物 = 自分ではスクロールしない)
    static func roomAbove(container: FTRect, in snapshot: SnapshotResponse) -> Double? {
        guard let hints = snapshot.offscreen, !hints.isEmpty,
              let page = snapshot.elements.first(where: { $0.type == "webView" })?.frame,
              page.y >= snapshot.screen.y, abs(container.y - page.y) < 1, TapTargetGeometry.frameContains(page, container) else { return nil }
        let tops = (shownInWebView(snapshot) + hints).map(\.frame)
            .filter { $0.x < page.x + page.width && $0.x + $0.width > page.x }.map(\.y)
        return tops.min().map { max(container.y - $0, 0) }
    }

    /// 画面から離れた行を木に残すページか: 探索の始め(`start`)に見えていた文字のうち、送った後も同じ所に居る物(固定の見出し・下部ナビ)と
    /// どちらかの木に2つ以上ある物(行ごとの「詳細を見る」)を除いた半分以上が、送った後の木(`moved`)にも在る。
    /// 除くのは、行が木から外れても残り続けて多数決を埋めるため。除いて何も残らなければ言えない = 偽
    static func keepsDistantContent(start: SnapshotResponse?, moved: SnapshotResponse) -> Bool {
        guard let start else { return false }
        func byLabel(_ elements: [ElementInfo]) -> [String: [FTRect]] {
            Dictionary(grouping: elements.filter { $0.label?.isEmpty == false }, by: { $0.label ?? "" }).mapValues { $0.map(\.frame) }
        }
        let before = byLabel(shownInWebView(start)), after = byLabel(shownInWebView(moved) + (moved.offscreen ?? []))
        guard !before.isEmpty else { return false }
        let telling = before.filter { label, frames in
            // リンク・ボタンは同じ枠に同じ文字の子を持つので、枠の違う物だけを2つと数える
            func isSingle(_ frames: [FTRect]) -> Bool { frames.allSatisfy { abs($0.y - frames[0].y) < 1 } }
            guard isSingle(frames) else { return false }
            guard let now = after[label] else { return true }
            return isSingle(now) && abs(now[0].y - frames[0].y) >= 1
        }
        return !telling.isEmpty && telling.keys.filter { after[$0] != nil }.count * 2 >= telling.count
    }

    /// 最初の webView の中身のうち、画面に掛かっている要素
    private static func shownInWebView(_ snapshot: SnapshotResponse) -> [ElementInfo] {
        guard let index = snapshot.elements.firstIndex(where: { $0.type == "webView" }) else { return [] }
        return Array(snapshot.elements[(index + 1)...].prefix { $0.depth > snapshot.elements[index].depth })
    }

    /// スナップショット中の webView コンテナ(ヒントのドラッグ領域)。無ければ nil
    static func webViewContainer(in snapshot: SnapshotResponse) -> FTRect? {
        snapshot.elements.first(where: { $0.type == "webView" })?.frame
    }
}
