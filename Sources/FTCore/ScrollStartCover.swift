// ScrollStartCover.swift
// 枠なしの払いの始点(ブリッジ既定 = 画面中央)が、全面を覆う押せる要素(ボトムシートの暗幕等)の上に落ちるかの幾何判定

import Foundation

public enum ScrollStartCover {

    /// 全面とみなす余白(画面の各辺からの差。単位は木と同じ)。丸め・システムバーの端数を吸うだけ
    static let fullScreenTolerance: Double = 2

    /// システムバー(ステータスバー・ナビゲーションバー・切り欠き)の帯として全面から外してよい、各辺の欠けの上限(その軸の長さに対する比)。
    /// 実機の View の暗幕は帯を除いた枠で来る(Pixel 3a 縦 (0,77 1080x2099)/画面 1080x2220 = 上 3.5%・下 2%、4a 横 (136,77 2204x937)/2340x1080 =
    /// 左 5.8%・上 7.1%・下 6.1%)。上限の 8% は、アプリバーの下から始まる本文(上の欠け 10% 超)を全面と読まない側の余白
    static let systemBarInsetRatio: Double = 0.08
    /// 帯を除いた枠が画面に占める面積の下限(画面の一部だけの暗幕 = ボトムシートの上半分だけ等を拾わない。実機の帯抜きの最小は 4a 横の 82%)
    static let systemBarMinAreaRatio: Double = 0.8

    /// 厳密な全面(各辺 `fullScreenTolerance` 以内)。**シートの材料(`hasFullScreenTouchable` → `SheetGeometry.hasSheetEvidence` = DR-258 の
    /// シートを広げる自動の操作の引き金)と、塗り順の全面の層(ClosingLayerWait)はこちら**。緩めた方を使わない(帯を除いた枠まで引き金にしない)
    static func coversScreen(_ f: FTRect, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0 else { return false }
        return f.x - screen.x <= fullScreenTolerance && f.y - screen.y <= fullScreenTolerance
            && screen.x + screen.width - (f.x + f.width) <= fullScreenTolerance
            && screen.y + screen.height - (f.y + f.height) <= fullScreenTolerance
    }

    /// 全面か、システムバーの帯を除いた全面(幾何だけ。名前・型を見ない)。**四辺とも欠けが上限以内で、面積が下限以上**のときだけ。
    /// **使うのは `coveringScrim` と `scrimPresent`(DR-277 の覆いの控え)だけ**
    static func coversScreenIgnoringSystemBars(_ f: FTRect, screen: FTRect) -> Bool {
        let left = f.x - screen.x, top = f.y - screen.y
        let right = screen.x + screen.width - (f.x + f.width), bottom = screen.y + screen.height - (f.y + f.height)
        guard screen.width > 0, screen.height > 0 else { return false }
        if left <= fullScreenTolerance && top <= fullScreenTolerance && right <= fullScreenTolerance && bottom <= fullScreenTolerance {
            return true
        }
        return left <= screen.width * systemBarInsetRatio && right <= screen.width * systemBarInsetRatio
            && top <= screen.height * systemBarInsetRatio && bottom <= screen.height * systemBarInsetRatio
            && f.width * f.height >= screen.width * screen.height * systemBarMinAreaRatio
            && left >= -fullScreenTolerance && top >= -fullScreenTolerance
            && right >= -fullScreenTolerance && bottom >= -fullScreenTolerance
    }

    /// 木に、全面を覆う押せる要素(`clickable` を申告し scrollable でなく、枠が画面を収める)があるか。シートの暗幕(scrim)の材料
    /// (`SheetGeometry.hasSheetEvidence`)。始点を問わない = `coveringScrim` と違い中央の要素は見ない。`clickable` を申告しないブリッジ(iOS)は false
    public static func hasFullScreenTouchable(in snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains {
            $0.clickable == true && $0.scrollable != true && $0.frame.width > 0 && $0.frame.height > 0
                && coversScreen($0.frame, screen: snapshot.screen)
        }
    }

    /// 画面中央に払いを始めると触れる、**全面を覆う押せる要素**(`clickable` を申告し、枠が画面を収める)。
    /// 中央に**画面より小さい要素が1つでも**・**scrollable を申告する要素が1つでも**あるときは nil(一覧・本文が中央にあれば払いはそちらへ届く = 暗幕ではない)。キーボード表示中も nil。
    /// 型・id・ラベルの名前は見ない(幾何と申告だけ)。`clickable` を申告しないブリッジ(iOS)は nil
    public static func coveringScrim(in snapshot: SnapshotResponse, at point: (x: Double, y: Double)? = nil) -> ElementInfo? {
        let screen = snapshot.screen
        let x = point?.x ?? screen.centerX, y = point?.y ?? screen.centerY
        func coversScreen(_ f: FTRect) -> Bool { Self.coversScreenIgnoringSystemBars(f, screen: screen) }
        let atCentre = snapshot.elements.filter {
            $0.frame.width > 0 && $0.frame.height > 0 && $0.frame.containsClosed(x: x, y: y)
        }
        guard !atCentre.contains(where: { !coversScreen($0.frame) }) else { return nil }
        // 中央を含む要素のどれかが scrollable なら暗幕ではない(全画面の ViewPager の中の押せる全画面の画像)
        guard !atCentre.contains(where: { $0.scrollable == true }) else { return nil }
        // キーボード表示中の実際の払いは keyboardSafePath が上の帯へ移すので画面中央を通らない
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        return atCentre.last { $0.clickable == true && coversScreen($0.frame) }
    }

    /// 要素が `dismiss` を申告するか(Android の ACTION_DISMISS。ブリッジの `stateActions`)
    static func declaresDismiss(_ e: ElementInfo) -> Bool { e.stateActions?.contains("dismiss") == true }

    /// 探索の始めの覆いの控え(DR-277 の `ScrollSearchVerdict.androidCoverAtSearchStart`)だけが使う、始点の下の覆い。`coveringScrim`(注記・失敗文の
    /// 「始点は幕の上」)より緩い: 控えは払いの後にそれが消えたときだけ探索を止めるので、緩めても覆いが残る探索の挙動は変わらない(消えて一覧が現れた形は `cardBecameList` が外す)。
    /// ①始点を含む全面の押せる要素(始点に画面より小さい要素が重なってもよい。RN のメニューの暗幕「Close menu」(0,0 1280x2856) の始点
    /// (640,857) に裏の文字 (48,801 1184x57) の下端 1px が重なり、`coveringScrim` が外した)②始点を含む `dismiss` を申告する要素
    /// (Flutter の横向きのシートの暗幕 Scrim (0,0 2856x384) は全面でない)③始点を含む大きい押せる要素(`partialCover`。横向きのドロワーの暗幕)。
    /// 始点に送れる要素が居れば nil(払いはその一覧が引き取る)・キーボード表示中も nil。`vertical` = 払いの軸
    static func coverUnderSearchStart(in snapshot: SnapshotResponse, at start: (x: Double, y: Double),
                                      vertical: Bool) -> AndroidSearchCover? {
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        let at = snapshot.elements.filter { $0.frame.width > 0 && $0.frame.height > 0 && $0.frame.containsClosed(x: start.x, y: start.y) }
        guard !at.contains(where: { $0.scrollable == true }) else { return nil }
        if let full = at.last(where: { $0.clickable == true && coversScreenIgnoringSystemBars($0.frame, screen: snapshot.screen) }) {
            return .scrim(frame: full.frame, identifier: full.identifier, name: TapTargetGeometry.describe(full))
        }
        if let dismissible = at.last(where: declaresDismiss) { return AndroidSearchCover(dismissible: dismissible) }
        return partialCover(in: snapshot, under: at, vertical: vertical)
    }

    /// 部分の覆いとみなす大きさの下限(画面の幅・高さそれぞれに対する比)。実測の横向きのドロワーの暗幕は幅 57%・高さ 67%(Compose)と
    /// 100%・77%(RN)。行・ボタンは片方の軸が届かない。尽きたとき(より小さい暗幕)は控えない = 覆いを控えない従来の動き
    static let partialCoverMinimumExtentRatio = 0.5

    /// 全面でない暗幕の控え。名指せる(id かラベルのある)大きい押せる要素で、始点に WebView が無いもの。普通の大きいカードも当たりうるので、
    /// 止めるのは「それが消え、残った要素が払いの軸へ1つも動いていない」ときだけ(`ScrollSearchVerdict.androidCoverGone`)
    private static func partialCover(in snapshot: SnapshotResponse, under at: [ElementInfo], vertical: Bool) -> AndroidSearchCover? {
        let screen = snapshot.screen
        guard !at.contains(where: { ElementInfo.normalizedType($0.type) == ElementInfo.normalizedType("webView") }) else { return nil }
        // `max(by:)` に枠の積を書くと Swift 6.4.4 のコンパイラが落ちる(SemanticARCOpts)のでループで選ぶ
        var largest: (element: ElementInfo, area: Double)?
        for element in at where element.clickable == true
            && (element.identifier?.isEmpty == false || element.label?.isEmpty == false) {
            let size = element.frame
            guard size.width >= screen.width * partialCoverMinimumExtentRatio,
                  size.height >= screen.height * partialCoverMinimumExtentRatio else { continue }
            let area = size.width * size.height
            if area >= largest?.area ?? 0 { largest = (element, area) }
        }
        guard let cover = largest?.element else { return nil }
        return .partial(frame: cover.frame, identifier: cover.identifier, label: cover.label, type: cover.type,
                        name: TapTargetGeometry.describe(cover),
                        anchors: AndroidSearchCover.anchors(of: snapshot.elements, excluding: cover.ref), vertical: vertical)
    }

    /// 始点を問わない、前面の全面の押せる非スクロール要素 + `dismiss` を申告する要素の組の幕(全幅のボトムシート = 窓が全面で `floatingWindow` が nil になる形)。
    /// 全面の押せる要素だけでは返さない(全面 clickable の地図面等が反例。実アプリのコーパスで全面 clickable の木に `dismiss` の申告は無い)。
    /// 幕の照合は `ScrollSearchVerdict.scrimPresent` と同じ緩めの全面。キーボード表示中は nil(`FrontModalWatch.cover` の Android の枝と同じ除外)
    static func dismissibleFullScreenScrim(in snapshot: SnapshotResponse) -> AndroidSearchCover? {
        guard !KeyboardWait.isShown(snapshot), snapshot.elements.contains(where: { declaresDismiss($0) }),
              let scrim = snapshot.elements.last(where: {
                  $0.clickable == true && $0.scrollable != true && $0.frame.width > 0 && $0.frame.height > 0
                      && coversScreenIgnoringSystemBars($0.frame, screen: snapshot.screen)
              }) else { return nil }
        return .scrim(frame: scrim.frame, identifier: scrim.identifier, name: TapTargetGeometry.describe(scrim))
    }

    /// 始点が木のどの要素にも入らない(空白)のに、`dismiss` を申告する要素が木にあるとき、その要素。CMP の ModalBottomSheet の形: シートは
    /// アプリ自身の全面のダイアログの窓で、木は窓の中身だけ(上半分は要素なし)・暗幕の節は (0,1488 1280x1368) と下半分の枠で来る・取っ手が
    /// `expand / dismiss` を申告する。始点 (640,857) の払いが暗幕に落ちてシートを閉じた。**スナックバーも `dismiss` を申告する**
    /// (CMP の `削除しました` (0,2640 1280x216)) ので、呼び手はアプリ自身のダイアログの窓が前面にあると窓の行で確かめてから控える
    /// (`StepExecutor.recordAndroidSearchStartCover`)。キーボード表示中は nil
    static func dismissibleBehindVoidStart(in snapshot: SnapshotResponse, at start: (x: Double, y: Double)) -> ElementInfo? {
        guard !KeyboardWait.isShown(snapshot),
              !snapshot.elements.contains(where: { $0.frame.width > 0 && $0.frame.height > 0 && $0.frame.containsClosed(x: start.x, y: start.y) })
        else { return nil }
        return snapshot.elements.first { declaresDismiss($0) && $0.frame.width > 0 && $0.frame.height > 0 }
    }

    /// Android ブリッジが path なしの `/swipe` を撃つ始点(距離を送らない = ブリッジ既定。縦 0.7→0.3・横 0.8→0.2。
    /// 同期相手: `AndroidRunner/…/BridgeRouter.java` の swipe の from/to)。端送り(`.edge`)は実際のストローク(`androidDefaultSwipePath`)の始点。
    /// 画面中央で判定すると、シートの中の一覧へ届く探索の払い(始点 0.7)まで暗幕の上と読んだ
    public static func androidDefaultSwipeStart(finger: FTSwipeDirection, intent: FTSwipeIntent,
                                                screen: FTRect) -> (x: Double, y: Double) {
        if intent == .edge {
            return androidDefaultSwipePath(finger: finger, intent: intent, screen: screen).map { ($0.fromX, $0.fromY) }
                ?? (screen.centerX, screen.centerY)
        }
        switch finger {
        case .up: return (screen.centerX, screen.y + screen.height * 0.7)
        case .down: return (screen.centerX, screen.y + screen.height * 0.3)
        case .left: return (screen.x + screen.width * 0.8, screen.centerY)
        case .right: return (screen.x + screen.width * 0.2, screen.centerY)
        }
    }

    /// Android で path なしの払いが実際に撃つ軌跡。端送り(`.edge`)は `AndroidDriver.edgeStroke` のストローク(画面の端から端・
    /// 唯一の定義はここ)、それ以外はブリッジ既定(縦 0.7→0.3・横 0.8→0.2 = `BridgeRouter.java` の handleSwipe の distance 既定。
    /// ホストは distance を送らない)。画面の大きさが無ければ nil
    public static func androidDefaultSwipePath(finger: FTSwipeDirection, intent: FTSwipeIntent, screen: FTRect) -> FTSwipePath? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        if intent == .edge {
            let kind = FlickKind.edge(for: finger)
            return ScrollGeometry.flickPath(
                container: screen, viewport: screen, kind: kind,
                startMarginRatio: FTScrollDefaults.startMarginRatio(intent: .gesture, vertical: kind.isVertical))
        }
        let start = androidDefaultSwipeStart(finger: finger, intent: intent, screen: screen)
        switch finger {
        case .up: return FTSwipePath(fromX: start.x, fromY: start.y, toX: start.x, toY: screen.y + screen.height * 0.3)
        case .down: return FTSwipePath(fromX: start.x, fromY: start.y, toX: start.x, toY: screen.y + screen.height * 0.7)
        case .left: return FTSwipePath(fromX: start.x, fromY: start.y, toX: screen.x + screen.width * 0.2, toY: start.y)
        case .right: return FTSwipePath(fromX: start.x, fromY: start.y, toX: screen.x + screen.width * 0.8, toY: start.y)
        }
    }

    /// 始点が**前面の浮いた窓(ダイアログ・メニュー)の外**か。窓の枠はブリッジの申告(`activeWindowFrame` = Android の
    /// 木の根の `AccessibilityWindowInfo` の枠)だけで決める: 枠の左右が両方とも・上下の少なくとも一方が画面の縁から離れている(浮いた窓)・始点がその枠の外・キーボードが出ていない。
    /// **木の要素を囲む矩形から窓を推さない** —— 横向きで全幅の要素が木から消える画面(左寄せの文字だけ)が浮いた窓と同じ形になった(誤った注記。
    /// 固定 `Tests/Fixtures/ActiveWindowTrees`)。申告の無い木(iOS)は言わない。
    /// 窓の外のタッチで閉じるのは Android の AlertDialog の性質で、人の同じ払いでも閉じる = 断らず注記だけ
    /// `ignoringKeyboard` = キーボード表示中も見る(探索の関所だけ。あちらはダイアログの窓の行という別の裏付けを持つ = キーボードで縮んだ
    /// アプリの窓を浮いた窓と読む誤りを、窓の行が止める)
    public static func startsOutsideFloatingWindow(in snapshot: SnapshotResponse, at point: (x: Double, y: Double),
                                                   ignoringKeyboard: Bool = false) -> Bool {
        guard ignoringKeyboard || !KeyboardWait.isShown(snapshot), let window = floatingWindow(in: snapshot) else { return false }
        return startsOutside(window, in: snapshot, at: point)
    }

    private static func startsOutside(_ window: FTRect, in snapshot: SnapshotResponse, at point: (x: Double, y: Double)) -> Bool {
        // 始点は窓の中身(窓の中に丸ごと収まる要素を囲む矩形)で見る。窓の申告は影の余白を含むことがあり(横向きの AlertDialog: 窓の下端 925・
        // 中身の下端 877)、既定の始点がその帯に落ちると「窓の中」と読んで関所が外れ、払いがダイアログを閉じて裏を押した。浮いた窓かどうかは申告だけで決める
        let body = windowContent(window, in: snapshot)
        guard point.x < body.x || point.x > body.x + body.width
            || point.y < body.y || point.y > body.y + body.height else { return false }
        // 窓の前に出た別の窓(ダイアログから開いたドロップダウン = `inOverlayWindow`)の上の始点は窓の外と言わない
        return !snapshot.elements.contains { $0.inOverlayWindow == true && $0.frame.containsClosed(x: point.x, y: point.y) }
    }

    /// 申告された前面の窓が浮いた窓(ダイアログ・メニュー)なら、その枠。左右の両方が画面の縁から離れ、上下の少なくとも一方も離れた窓だけ
    /// (片側が縁に付く窓 = 分割画面のアプリの窓・上下いっぱいの窓 = 横向きの3ボタンナビで切り欠きとバーに左右を削られたアプリの窓は浮いた窓ではない)
    public static func floatingWindow(in snapshot: SnapshotResponse) -> FTRect? {
        guard let window = snapshot.activeWindowFrame, window.width > 0, window.height > 0 else { return nil }
        let screen = snapshot.screen
        guard window.x > screen.x + fullScreenTolerance
                && window.x + window.width < screen.x + screen.width - fullScreenTolerance,
              window.y > screen.y + fullScreenTolerance
                || window.y + window.height < screen.y + screen.height - fullScreenTolerance else { return nil }
        return window
    }

    /// 申告された前面の窓が、全幅でも上下の両方が画面の縁から離れている窓(中央に浮く全幅のダイアログ = Android の日付ピッカー `[0,618][1280,2322]`/画面 2856)なら、その枠。
    /// 離れの下限はシステムバーの帯(`systemBarInsetRatio`)= 全画面の窓・ボトムシート(下辺が縁)・分割画面(片側が縁)・
    /// キーボードで縮んだ窓(上辺が縁)は含まれない。`floatingWindow` の拡張ではなく探索の関所だけが使う(他の注記・覆いの控えの扱いは変えない)
    static func fullWidthFloatingWindow(in snapshot: SnapshotResponse) -> FTRect? {
        guard let window = snapshot.activeWindowFrame, window.width > 0, window.height > 0 else { return nil }
        let screen = snapshot.screen
        guard screen.height > 0 else { return nil }
        let top = window.y - screen.y, bottom = screen.y + screen.height - (window.y + window.height)
        let minGap = screen.height * systemBarInsetRatio
        return top > minGap && bottom > minGap ? window : nil
    }

    /// 窓の中に丸ごと収まる要素を囲む矩形(窓で切る)。収まる要素が無ければ窓そのもの
    static func windowContent(_ window: FTRect, in snapshot: SnapshotResponse) -> FTRect {
        let inside = snapshot.elements.filter {
            $0.frame.width > 0 && $0.frame.height > 0 && $0.inOverlayWindow != true
                && window.containsClosed(x: $0.frame.x, y: $0.frame.y)
                && window.containsClosed(x: $0.frame.x + $0.frame.width, y: $0.frame.y + $0.frame.height)
        }.map(\.frame)
        guard let first = inside.first else { return window }
        let union = inside.dropFirst().reduce(first) { a, b in
            let x = min(a.x, b.x), y = min(a.y, b.y)
            return FTRect(x: x, y: y, width: max(a.x + a.width, b.x + b.width) - x, height: max(a.y + a.height, b.y + b.height) - y)
        }
        return ScrollGeometry.intersection(union, window) ?? window
    }

    /// 探索の入口の判定(`StepExecutor.ownDialogSearchGate`)の結果。
    public enum OwnDialogSearchGate: Equatable {
        case clear
        /// 窓の中の送れる一覧が1つだけ: 探索の払いをその枠の中へ固定する(窓の外に始点を置かない)
        case confineTo(FTRect)
        /// 窓の中に送れる一覧が無い・複数: 払わずに断る。値は名指す窓の行
        case refuse(windows: [String])
    }

    /// 枠なしの探索の払いが、**前面のアプリ自身のダイアログ**(枠の外の触れも受ける窓 = `scroll:` 無しの同じ操作が名指して断る形。
    /// `StepExecutor.ownDialogHint`)の送れる一覧の外から始まるか(`searchStartLeavesFloatingWindowLists` = 窓の外か、窓の中の部品の上)。
    /// 窓の外のタッチで閉じる AlertDialog では、払いがダイアログを閉じて裏の要素を押す(誤った成功)。窓の中の部品の上の払いは
    /// 一覧を送らず部品を動かす(時刻ピッカーの文字盤が時刻を変えた)。
    /// 窓の中の送れる一覧(枠が丸ごと窓の中 = Android の木は窓をまたぐので、中心だけでは背面の全画面の一覧も数える)がちょうど1つなら
    /// その枠へ固定し、それ以外は断る。`ownWindows` = 呼び手が絞った、枠の外の触れも受けるアプリ自身のダイアログの窓の行
    /// (`StepExecutor.ownDialogSearchGate` が絞る。判定の型から実行機を参照しない)
    /// `vertical` = 探索の軸。数えるのはその軸に送れる一覧だけで、数えた一覧の中に入れ子になった一覧は外側に含めて1つと数える
    public static func ownDialogSearchGate(in snapshot: SnapshotResponse, ownWindows own: [String],
                                           at start: (x: Double, y: Double), vertical: Bool) -> OwnDialogSearchGate {
        guard !own.isEmpty, searchStartLeavesFloatingWindowLists(in: snapshot, at: start, vertical: vertical),
              let window = snapshot.activeWindowFrame else { return .clear }
        let inWindow = listsInWindow(window, in: snapshot, vertical: vertical)
        // 同じ枠の重複(入れ物と中の一覧が同じ大きさで2つの節に出る形)は1つに数える
        let distinct = inWindow.reduce(into: [FTRect]()) { if !$0.contains($1) { $0.append($1) } }
        // **包含は丸ごと**(`FTRect.contains` は中心点の判定で、内側が外側の中心を覆うと両方が消える)。
        // 大きい順に残す = 丸めの差で互いに包含し合う2枠も1つになる
        var lists: [FTRect] = []
        for frame in distinct.sorted(by: { $0.width * $0.height > $1.width * $1.height })
        where !lists.contains(where: { TapTargetGeometry.contains($0, frame) }) {
            lists.append(frame)
        }
        return lists.count == 1 ? .confineTo(lists[0]) : .refuse(windows: own)
    }

    /// 探索の払いの始点が、前面の浮いた窓の**送れる一覧の外**か = 窓の外(`startsOutsideFloatingWindow`。キーボード表示中も見る)か、
    /// 窓の中身の上だが窓の中の探索の軸の一覧のどれにも入らないか。後者は払いが一覧でなく窓の中の部品を動かす: 時刻ピッカーの縦の文字盤
    /// (CMP・Flutter の Android。始点 (640,1999) が「6 時間」の部品 (568,1928 144x96) の上で、払い2本で時刻を 09:30 → 00:00 に変えた)。
    /// 窓の中の判定はキーボード表示中は掛けない(実際の払いは `keyboardSafePath` が別の帯へ移す = この始点を通らない)
    static func searchStartLeavesFloatingWindowLists(in snapshot: SnapshotResponse, at start: (x: Double, y: Double), vertical: Bool) -> Bool {
        // 探索の関所は、全幅でも上下に縁がある窓(日付ピッカーのダイアログ)も浮いた窓に数える(呼び手が窓の行でアプリ自身のダイアログと確かめた後)
        guard let window = floatingWindow(in: snapshot) ?? fullWidthFloatingWindow(in: snapshot) else { return false }
        if startsOutside(window, in: snapshot, at: start) { return true }
        guard !KeyboardWait.isShown(snapshot),
              window.containsClosed(x: start.x, y: start.y),
              // 窓の前に出た別の窓(ダイアログから開いたドロップダウン)の上の始点は見ない(`startsOutsideFloatingWindow` と同じ)
              !snapshot.elements.contains(where: { $0.inOverlayWindow == true && $0.frame.containsClosed(x: start.x, y: start.y) })
        else { return false }
        return !listsInWindow(window, in: snapshot, vertical: vertical).contains { $0.containsClosed(x: start.x, y: start.y) }
    }

    /// 窓の中の、探索の軸に送れる一覧の枠(枠が丸ごと窓の中 = Android の木は窓をまたぐので、中心だけでは背面の全画面の一覧も数える)
    static func listsInWindow(_ window: FTRect, in snapshot: SnapshotResponse, vertical: Bool) -> [FTRect] {
        snapshot.elements.filter {
            $0.scrollable == true && $0.frame.width > 0 && $0.frame.height > 0
                && window.containsClosed(x: $0.frame.x, y: $0.frame.y)
                && window.containsClosed(x: $0.frame.x + $0.frame.width, y: $0.frame.y + $0.frame.height)
                && ($0.scrollAxis.map { $0 == (vertical ? "vertical" : "horizontal") } ?? true)  // 軸の申告が無ければ数える
        }.map(\.frame)
    }

    /// 始点を含む要素のうち、**状態を変える操作(expand / collapse / dismiss)を申告する**最小の要素(Android のブリッジの `stateActions`。
    /// 実測: View のボトムシートの面・CMP のシートの取っ手・Flutter の暗幕。RN は申告しない)。その上で始めた払いはシートを畳む・閉じることがある
    /// (CMP の半分のシートは押せる暗幕が木に無く、端送りの始点が取っ手の上だった)。申告と幾何だけ(名前・型を見ない)。送れる一覧の中の要素・キーボード表示中は nil
    public static func stateChangingElement(in snapshot: SnapshotResponse, at point: (x: Double, y: Double)) -> ElementInfo? {
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        // 送れる一覧の中の要素(展開できる行・カード・スワイプで消す行)は数えない = 一覧の中身でシートではない。
        // 要素自身が送れる(NestedScrollView がシートの面)は数える: 半分のシートは中身より先にシートが広がる・畳まれる
        return snapshot.elements.enumerated().filter { index, e in
            e.stateActions?.isEmpty == false && e.frame.width > 0 && e.frame.height > 0
                && e.frame.containsClosed(x: point.x, y: point.y)
                && ContainerGeometry.nearestScrollableAncestor(of: e, at: index, in: snapshot.elements) == nil
                // 始点が中の送れる一覧の上なら払いはその一覧が引き取る(シートの中の一覧を払うのは普通の操作)
                && !LocatorResolver.descendants(of: e, in: snapshot.elements).contains {
                    $0.scrollable == true && $0.frame.containsClosed(x: point.x, y: point.y) }
        }.map(\.element).min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// `hasList` = 木に送れる一覧がある(`treeHasList`)。無ければ名指す相手が無いので scrollFrame: を勧めない(一覧の無いドロワー = r4 aultra F0)
    public static func stateChangeNote(name: String, actions: [String], hasList: Bool, remedy: ScrollFrameRemedy) -> String {
        "the swipe started on \(name), which reports it can \(actions.joined(separator: " / ")) — a swipe there can change it"
            + " instead of scrolling" + (hasList ? "; to scroll a list, \(remedy.naming("it"))" : "")
    }

    /// 横の払いの始点が、**縦の向きだけを申告する一覧の中の押せる行**の上か。Android の一覧は、横に動かしても指が行の中で離れれば
    /// その行の click になる(プラットフォームの性質。E2E-RN・E2EX-Android の Android で、枠なしの横の払いが行を押して画面が変わった)。
    /// 判定は幾何と申告だけ(行の名前・型を見ない): 始点を含む `clickable` の最小の要素と、その最も近い scrollable の祖先が縦にしか動かないか
    /// (`ContainerGeometry.runsOtherAxis` = 向きの申告 → 内容の広さ → 直下の子の並び。View の RecyclerView は `forward` しか申告しない)。
    /// 軸を言えない祖先・キーボード表示中は言わない。払いは撃つ(断らない)
    public static func rowUnderHorizontalStart(in snapshot: SnapshotResponse, at point: (x: Double, y: Double)) -> ElementInfo? {
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        let rows = snapshot.elements.enumerated().filter { _, e in
            e.clickable == true && e.frame.width > 0 && e.frame.height > 0 && e.frame.containsClosed(x: point.x, y: point.y)
        }
        guard let (index, row) = rows.min(by: { $0.element.frame.width * $0.element.frame.height
                                                 < $1.element.frame.width * $1.element.frame.height }),
              let list = ContainerGeometry.nearestScrollableAncestor(of: row, at: index, in: snapshot.elements),
              ContainerGeometry.runsOtherAxis(list, in: snapshot.elements, vertical: false) else { return nil }
        return row
    }

    public static func rowTapNote(name: String, remedy: ScrollFrameRemedy) -> String {
        "the swipe started on \(name) inside a list that scrolls only vertically — a horizontal swipe there can be taken as a tap"
            + " on it; to swipe a horizontal area, \(remedy.naming("it"))"
    }

    /// `hasList` = 木に送れる一覧がある(`treeHasList`)。無ければ scrollFrame: を勧めない
    public static func outsideWindowNote(hasList: Bool, remedy: ScrollFrameRemedy) -> String {
        "the swipe started outside the window in front (a dialog or menu smaller than the screen); a touch outside such a window"
            + " can close it" + (hasList ? " — to scroll inside it, \(remedy.naming("it"))" : "")
    }

    /// 注記の文(英語)。`name` は `TapTargetGeometry.describe` の名指し。払いは撃っている(断らない)。
    /// `hasList` = 木に送れる一覧がある(`treeHasList`)。無ければ名指す相手が無いので scrollFrame: を勧めない
    public static func startNote(name: String, hasList: Bool, remedy: ScrollFrameRemedy) -> String {
        "the swipe started on \(name) — a full-screen touchable; "
            + (hasList ? "if a sheet or dialog was dismissed, \(remedy.naming("the list inside it"))" : "a swipe there can dismiss a sheet or dialog")
    }

    /// 木に送れる一覧(scrollable の申告)が1つでもあるか。覆いの前で「中の一覧を scrollFrame: で名指せ」と勧めてよいかの境界
    /// (Android の木は前面の窓だけ = 一覧の無いシート・メニュー・ダイアログでは名指す相手が無い。窓の関所の断りは `listsInWindow`)。
    /// **false を「一覧が無い」と読めるのは Android だけ**(ブリッジが isScrollable を必ず申告する)。iOS の in-app の木(Compose・Flutter)は
    /// scrollable を申告しないので常に false になる = iOS の呼び手は案内を消さない。同じ窓の暗幕(裏の画面も木に載る)では裏の一覧で true になる
    public static func treeHasList(_ snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains { $0.scrollable == true }
    }
}
