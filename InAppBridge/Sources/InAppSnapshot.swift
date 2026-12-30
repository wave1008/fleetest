// アプリ内アクセシビリティツリー走査 → ElementInfo(BridgeDTO と共有形式)。
// Runner/BridgeRouter の collect/shouldInclude/makeInfo(XCUITest 版)と「同じ出力」を目指す
// プロセス内実装。XCUITest は testmanagerd 経由で AX ツリーを IPC 取得するが、こちらは
// UIKit の UIAccessibility API を直接読む(IPC ゼロ)。フィルタ規則は BridgeRouter と揃える
// (契約=どの要素を返すか。ずれると FM への画面像が XCUITest 版と食い違う)。

import UIKit

enum InAppSnapshot {

    /// 収集結果。frames は ref → 画面座標フレーム(tap の座標解決用)、
    /// nodes は ref → 走査した AX 要素/ビュー(accessibilityActivate 等の直接操作用)。
    struct Result {
        var screen: FTRect
        var elements: [ElementInfo]
        var frames: [Int: CGRect]
        var nodes: [Int: NSObject]
        /// ref → 祖先のスクロール容器で切った後に**見えている範囲**(画面座標)。祖先に容器が無い要素は
        /// 持たない。座標タップが容器で切れた要素を撃ち抜かないための材料(InAppBridge.handleTap)
        var clips: [Int: CGRect] = [:]
        var truncated: Int
        /// 捨てた候補の内訳(SnapshotResponse.truncatedTiers)
        var truncatedTiers: [String: Int] = [:]
        /// 要素上限の外で送った bulk の件数(SnapshotResponse.bulkExemptCount)
        var bulkExempt: Int = 0
        /// ノード → 枠に掛けた補正(`rescaleBelow`。掛けたものだけ)。ref ではなくノードで引く =
        /// WebView の DOM マージで ref が振り直されても辿れる。後から AX ノードの「今の」枠を読む所
        /// (InAppBridge.requireFocusMoved)が同じ補正を掛けるために使う
        var rescales: [ObjectIdentifier: AXFrameRescale] = [:]
        /// 手前の窓に覆われて木から落とした要素の申告(SnapshotResponse.coveredByFrontWindow)。落とした物が無ければ nil
        var frontWindowCover: FrontWindowCover?
        /// 手前の窓に中心を覆われて木から落とした WebView(中身を読んで `coveredWebTexts` に申告する = `InAppBridge.textsBehindFrontWindows`)
        var coveredWebViews: [UIView] = []
        /// `accessibilityViewIsModal` の view の外として木から外した兄弟の申告(SnapshotResponse.modalScope)。外した物が無ければ nil
        var modalScope: ModalScopeCover?
        /// elements の添字 → 木に出した直近の祖先の elements の添字(`BridgeAPI.keptParents`)。DOM マージが間引き直した後に
        /// keptDepth を数え直すために使う
        var keptParents: [Int?]
    }

    /// 手前の窓に覆われて落とした要素の集計(collect が書く。1スナップショットにつき1つ・メインスレッドだけ)
    private final class CoverTally {
        var dropped = 0
        var elements: [FrontWindowCover.Element] = []
        var webViews: [UIView] = []
        var windows: [ObjectIdentifier: UIWindow] = [:]
        var order: [ObjectIdentifier] = []
        var modalDropped = 0
        var modalFrames: [FTRect] = []
        var modalSamples: [String] = []
        func recordModal(dropped: Int, frame: CGRect, samples: [String]) {
            modalDropped += dropped
            let rect = FTRect(x: frame.origin.x, y: frame.origin.y, width: frame.width, height: frame.height)
            if !modalFrames.contains(rect) { modalFrames.append(rect) }
            for sample in samples where modalSamples.count < modalDroppedSampleLimit { modalSamples.append(sample) }
        }
        // Compose の popup/dialog の層(`UIKitComposeSceneLayerView`)。層が開いている間、本体の `AccessibilityRoot` は a11y の子が0個になる
        // (実測 2026-11: CMP の Dialog・DropdownMenu。層の無い画面・インラインのパネルでは本体の根に子がある。全要素 accessibilityViewIsModal == false)。
        // フレームワークのクラス名で見る(アプリ固有の id・ラベルは使わない)。1回の走査の中で数える
        var layerNesting = 0
        var layerSeen = false
        var mainRoots = 0
        var mainRootsWithChildren = 0
        var layerFrames: [CGRect] = []
        var modalResult: ModalScopeCover? {
            if modalDropped > 0 { return ModalScopeCover(droppedCount: modalDropped, frames: modalFrames, droppedSamples: modalSamples) }
            guard layerSeen, mainRoots > 0, mainRootsWithChildren == 0 else { return nil }
            let box = layerFrames.dropFirst().reduce(layerFrames.first ?? .zero) { $0.union($1) }
            let rect = layerFrames.isEmpty ? [] : [FTRect(x: box.origin.x, y: box.origin.y, width: box.width, height: box.height)]
            return ModalScopeCover(droppedCount: 1, frames: rect, droppedSamples: [
                "Compose scene behind a popup layer (its accessibility tree is empty while the layer is open)"])
        }
        func record(_ window: UIWindow, element: ElementInfo? = nil) {
            dropped += 1
            if let element {
                elements.append(FrontWindowCover.Element(type: element.type, identifier: element.identifier,
                                                         label: element.label, frame: element.frame))
            }
            let id = ObjectIdentifier(window)
            if windows[id] == nil { windows[id] = window; order.append(id) }
        }
        var result: FrontWindowCover? {
            guard dropped > 0 else { return nil }
            return FrontWindowCover(droppedCount: dropped, frames: order.compactMap { windows[$0] }.map {
                let f = $0.convert($0.bounds, to: nil)
                return FTRect(x: f.origin.x, y: f.origin.y, width: f.width, height: f.height)
            }, elements: elements)
        }
    }

    /// 1パス目(collect)で拾った要素。ref はまだ未採番(0)
    private struct Gathered {
        var info: ElementInfo
        var frame: CGRect
        var node: NSObject
        var clip: CGRect?
        var rescale: AXFrameRescale?
        /// 直近の「集めた」祖先の gathered の添字(nil = 根)。`ElementInfo.keptDepth` の材料
        var parent: Int?
    }

    /// **2パス**: 集めるときは上限で打ち切らず、超過したときだけ優先度順に間引いて ref を振る
    /// (規則と根拠は BridgeSnapshotThinning。XCUITest 版 BridgeRouter.collect と同じ形)
    /// `max` は要求ごとの要素上限(既定 BridgeAPI.maxSnapshotElements。`?max=` で引き上げる)
    static func capture(window: UIWindow, max limit: Int = BridgeAPI.maxSnapshotElements) -> Result {
        capture(windows: [window], max: limit)
    }

    /// **可視な窓を奥から手前へ歩き、手前の窓に覆われた要素は落とす**。
    ///
    /// キーウィンドウ1枚に決め打っていたため、**別 UIWindow に載るモーダル**
    /// (アプリ内メッセージ SDK 等。`makeKey` しない)が木に載らず、画面を覆っているのに
    /// テストが何も失敗しなかった = **誤った緑になる**(受け手報告。自前 SUT で再現)。
    ///
    /// **「手前だけ見せる」ではなく「覆われたものを落とす」**を選んだ理由:
    /// 画面の一部だけを覆う形(上部のバナー・半分のシート)では、**見えている背面は
    /// 見えていなければならない**。手前の窓だけに切り替えると、バナー1枚でアプリ本体が
    /// 丸ごと木から消える(逆に、バナーを選ばない安全弁を入れるとバナー自体が見えず
    /// `irregularHandler` で閉じられない)。
    ///
    /// 判定は**その窓が実際にタッチを受ける位置か**(`hitTest`)。全画面の暗幕は受けるので
    /// 背面は落ち、素通しの窓(`isUserInteractionEnabled = false`)は受けないので背面は残る。
    /// **並びは奥から手前**(ホストの遮蔽判定が「後に出るものが上」を前提にしている)
    /// `extraRoots`: 窓の外から足す根(キーボード側の窓に載る `inputAccessoryView`。窓ごと載せるとキーが
    /// 写り込むので部分木だけ)。最前面として扱う = 覆いの判定は掛けない
    /// `paintOrder`: 塗り順 z を送るか(`AppUIFramework.viewHierarchyIsPaintOrder`。偽なら全要素 nil)
    static func capture(windows: [UIWindow], extraRoots: [UIView] = [], paintOrder: Bool = false,
                        max limit: Int = BridgeAPI.maxSnapshotElements) -> Result {
        let screen = windows.first.map { screenRect($0) } ?? .zero
        // 同じオブジェクトが2経路から届くことがある(Compose iOS の interop は WKWebView を
        // accessibilityElements と subviews の両方から見せ、同じ WebView が2度出た。2026-07-29 実測)。
        // 重複すると同じラベルが並んでセレクタが曖昧になり、DOM も2回読むことになる
        var visited = Set<ObjectIdentifier>()
        var gathered: [Gathered] = []
        let tally = CoverTally()
        let ordered = FTInAppBridge.backToFront(windows)   // 奥 → 手前
        for (index, window) in ordered.enumerated() {
            collect(window, depth: 0, screen: screen, front: Array(ordered[(index + 1)...]),
                    clip: nil, flutter: nil, parent: nil, visited: &visited, gathered: &gathered, tally: tally)
        }
        for root in extraRoots {
            collect(root, depth: 0, screen: screen, front: [],
                    clip: nil, flutter: nil, parent: nil, visited: &visited, gathered: &gathered, tally: tally)
        }

        // 塗り順 z: 全要素の番号が決まるときだけ付ける(全か無か。BridgeAPI.paintNumber / allOrNothingPaintOrder)。
        // 並べ替え(cellsInDisplayOrder)や間引きの前の gathered 全体で決める
        if paintOrder {
            let paint = paintOrderTable(ordered, extraRoots: extraRoots)
            let elementViews = Set(gathered.compactMap { ($0.node as? UIView).map(ObjectIdentifier.init) })
            let paintZ = BridgeAPI.allOrNothingPaintOrder(gathered.map { entry in
                let container = (entry.node as? UIAccessibilityElement)?.accessibilityContainer as? UIView
                return BridgeAPI.paintNumber(
                    own: (entry.node as? UIView).flatMap { paint[ObjectIdentifier($0)] },
                    isView: entry.node is UIView,
                    container: container.flatMap { paint[ObjectIdentifier($0)] },
                    containerIsElement: container.map { elementViews.contains(ObjectIdentifier($0)) } ?? false)
            })
            for index in gathered.indices { gathered[index].info.z = paintZ[index] }
        }

        let keptIndices: [Int]
        var truncatedTiers: [String: Int] = [:]
        var bulkExempt = 0
        if gathered.count <= limit {
            keptIndices = Array(gathered.indices)
        } else {
            let candidates = gathered.map { BridgeSnapshotThinning.Candidate(info: $0.info) }
            keptIndices = BridgeSnapshotThinning.indicesToKeep(candidates, max: limit)
            // **落とした本人しか内訳を知らない**(ホストへ届くのは残った側だけ)
            truncatedTiers = BridgeSnapshotThinning.droppedByTier(candidates, kept: keptIndices)
            // 上限の外で送った bulk の件数(61)。ホストが「超過は異常ではない」と言うために要る
            bulkExempt = BridgeSnapshotThinning.bulkExemptCount(candidates)
        }

        var elements: [ElementInfo] = []
        var frames: [Int: CGRect] = [:]
        var nodes: [Int: NSObject] = [:]
        var clips: [Int: CGRect] = [:]
        var rescales: [ObjectIdentifier: AXFrameRescale] = [:]
        let keptParents = BridgeAPI.keptParents(parents: gathered.map(\.parent), order: keptIndices)
        let keptDepths = BridgeAPI.keptDepths(keptParents: keptParents)
        for index in keptIndices {
            if let rescale = gathered[index].rescale {
                rescales[ObjectIdentifier(gathered[index].node)] = rescale
            }
            let ref = elements.count + 1
            var info = gathered[index].info
            info.ref = ref
            info.keptDepth = keptDepths[ref - 1]
            frames[ref] = gathered[index].frame
            nodes[ref] = gathered[index].node
            clips[ref] = gathered[index].clip
            elements.append(info)
        }
        return Result(
            screen: FTRect(x: screen.origin.x, y: screen.origin.y,
                           width: screen.width, height: screen.height),
            elements: elements, frames: frames, nodes: nodes, clips: clips,
            truncated: gathered.count - keptIndices.count,
            truncatedTiers: truncatedTiers, bulkExempt: bulkExempt, rescales: rescales,
            frontWindowCover: tally.result, coveredWebViews: tally.webViews, modalScope: tally.modalResult, keptParents: keptParents)
    }

    /// UIView → 塗り順の通し番号。窓を渡された順(奥 → 手前)に、各窓のビュー階層を前順(親 → 子)で辿り、
    /// 兄弟は `layer.zPosition` で安定ソートしてから降りる(`BridgeAPI.paintSiblingOrder`)。`extraRoots` は最後(最前面)。
    /// 隠れたビューにも番号を振る(要素にならないので影響しない)。1スナップショットにつき1回の走査
    private static func paintOrderTable(_ windows: [UIWindow], extraRoots: [UIView]) -> [ObjectIdentifier: Int] {
        var table: [ObjectIdentifier: Int] = [:]
        func walk(_ view: UIView) {
            guard table[ObjectIdentifier(view)] == nil else { return }
            table[ObjectIdentifier(view)] = table.count
            let subviews = view.subviews
            for index in BridgeAPI.paintSiblingOrder(zPositions: subviews.map { Double($0.layer.zPosition) }) {
                walk(subviews[index])
            }
        }
        for window in windows { walk(window) }
        for root in extraRoots { walk(root) }
        return table
    }

    /// 手前の窓に覆われていれば、その窓。**手前の窓が無ければ即 nil**(通常画面のコストはゼロ)
    private static func coveringWindow(_ frame: CGRect, by front: [UIWindow]) -> UIWindow? {
        guard !front.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        for window in front {
            let local = window.convert(center, from: nil)
            guard window.bounds.contains(local) else { continue }
            if window.hitTest(local, with: nil) != nil { return window }
        }
        return nil
    }

    /// メインで呼ぶ。WebView の載る窓より手前の窓に中心を覆われた DOM の要素を落とす(ネイティブの要素に `collect` が掛けるのと同じ判定)。
    /// `windows` = 木に載せる窓(`FTInAppBridge.visibleWindows`)。手前の窓が無ければ何もしない
    static func droppingCovered(_ captured: InAppWebViewDOM.Captured, webView: UIView, windows: [UIWindow])
        -> (captured: InAppWebViewDOM.Captured, cover: FrontWindowCover?) {
        let ordered = FTInAppBridge.backToFront(windows)
        guard let own = webView.window, let index = ordered.firstIndex(where: { $0 === own }) else { return (captured, nil) }
        let front = Array(ordered[(index + 1)...])
        guard !front.isEmpty else { return (captured, nil) }
        let tally = CoverTally()
        let kept = captured.frames.indices.filter { index in
            guard let covering = coveringWindow(captured.frames[index], by: front) else { return true }
            tally.record(covering)
            return false
        }
        guard let cover = tally.result else { return (captured, nil) }
        var visible = captured
        visible.elements = kept.map { captured.elements[$0] }
        visible.frames = kept.map { captured.frames[$0] }
        visible.parents = BridgeAPI.keptParents(parents: captured.parents, order: kept)
        // XCUITest は覆われた要素も「押せる」と答える。申告しないと、木に無い対象の照会がそれを採って手前の窓を押す
        visible.covered += Set(captured.frames.indices).subtracting(kept).sorted().map { index in
            var hidden = captured.elements[index]
            hidden.label = hidden.label ?? hidden.placeholder
            return hidden
        }
        return (visible, cover)
    }

    /// 2つの集計の合算(件数は和・窓の枠は重複を除いて並べる)
    static func merged(_ a: FrontWindowCover?, _ b: FrontWindowCover?) -> FrontWindowCover? {
        guard let a, let b else { return a ?? b }
        return FrontWindowCover(droppedCount: a.droppedCount + b.droppedCount,
                                frames: a.frames + b.frames.filter { !a.frames.contains($0) }, elements: a.elements + b.elements)
    }

    /// `clip` = 祖先のスクロール容器の枠の積(容器が無ければ nil)。容器の外に出た行は frame 上は
    /// 画面内でも実際には描かれていない(SwiftUI は行の AX ノードがホスティング view にしか辿れず、
    /// hitTest では見分けられない)ので、見えている範囲を別に運ぶ
    /// `flutter` = Flutter の縮んだ AX 矩形の補正の状態(`rescaleBelow` 参照)。nil = 申告どおり
    private static func collect(_ node: NSObject, depth: Int, screen: CGRect, front: [UIWindow],
                                clip: CGRect?, flutter inherited: FlutterFrames?, parent: Int?,
                                visited: inout Set<ObjectIdentifier>, gathered: inout [Gathered], tally: CoverTally,
                                drawClip: CGRect? = nil) {
        guard visited.insert(ObjectIdentifier(node)).inserted else { return }
        // 非表示サブツリーは丸ごと除外
        if let view = node as? UIView, view.isHidden || view.alpha < 0.01
            || view.accessibilityElementsHidden || hiddenByAncestor(view) { return }
        if isLeavingBackButton(node) { return }
        let flutter = rescaleBelow(node, inherited: inherited)
        let rescale = flutter?.rescale
        let nodeClass = NSStringFromClass(Swift.type(of: node))
        // 層の範囲は `UIKitComposeSceneLayerView` を直接の子に持つ入れ物の部分木(層の view 自身の下は背景の入力だけで、層の
        // `AccessibilityRoot` は兄弟の OverlayInputView の下にある = 実測のダンプ)
        let isComposeLayer = (node as? UIView)?.subviews.contains {
            NSStringFromClass(Swift.type(of: $0)).contains("UIKitComposeSceneLayerView")
        } ?? false
        if isComposeLayer { tally.layerNesting += 1; tally.layerSeen = true }
        defer { if isComposeLayer { tally.layerNesting -= 1 } }

        let type = elementType(node)
        // キーボードのキーは大量に写り込むため除外(入力は /type が担うので情報として不要)。
        // **キーボードの表示判定はここではできない**(キーウィンドウの外に載るため。
        // 判定は InAppBridge.keyboardIsVisible)
        if type == .keyboardKey { return }

        let nodeFrame = frame(node, rescale: rescale)
        var included = false
        if var info = shouldInclude(node, type: type, frame: nodeFrame, screen: screen, rescale: rescale) {
            // スクロール容器の枠は、切り取る祖先(clipsToBounds)の外を描かない。ホストは容器の枠で「容器の外の行」を決めて送るので、
            // 枠のまま出すと描かれていない行の中心へ撃って ✅ になる(キーボードで縮んだメニューの台 = 一覧の枠 874・台 452)
            var drawClipped = false
            if let drawClip, isScrollableContainer(node) == true {
                let visible = info.frame.intersection(drawClip)
                if !visible.isNull, visible.width > 0, visible.height > 0, visible != info.frame {
                    info.frame = visible
                    drawClipped = true
                }
            }
            if let covering = coveringWindow(info.frame, by: front) {
                tally.record(covering, element: makeInfo(node, type: type, ref: 0, depth: depth, frame: info.frame))
                if type == .webView, let page = node as? UIView { tally.webViews.append(page) }
            } else {
                included = true
                if tally.layerNesting > 0, !(info.frame.width >= screen.width - 1 && info.frame.height >= screen.height - 1) {
                    tally.layerFrames.append(info.frame)
                }
                var element = makeInfo(node, type: type, ref: 0, depth: depth, frame: info.frame)
                // 見えている広さも絞った枠に揃える(申告のままだと「全部見えている = 送れない」と読まれる)
                if drawClipped, var extent = element.scrollExtent {
                    extent.visibleWidth = min(extent.visibleWidth, Double(info.frame.width))
                    extent.visibleHeight = min(extent.visibleHeight, Double(info.frame.height))
                    element.scrollExtent = extent
                }
                gathered.append(Gathered(
                    info: element,
                    frame: info.frame, node: node, clip: clip, rescale: rescale, parent: parent))
            }
        }

        // WKWebView の内部(WKScrollView/WKContentView)は AX を別プロセスが持つため走査しても
        // 何も採れない。降りるだけ無駄なので葉として閉じる(中身は InAppWebViewDOM が DOM から読む)
        if type == .webView { return }

        // AX 子の探索: isAccessibilityElement な要素は葉として扱いサブツリーに降りない。
        // それ以外は accessibilityElements(あれば)を、無ければ subviews を辿る。
        // **木に出さなかった要素(名前も id も無い入れ物)は葉にしない**: RN の Pressable は既定で
        // isAccessibilityElement で、その中の id つきの View(pointerEvents="none" の欄)が丸ごと消えていた
        // (XCUITest の木には出る = 型セレクタも id もブリッジで食い違う)
        if let view = node as? UIView, view.isAccessibilityElement, included { return }
        let allChildren = axChildren(node)
        if tally.layerNesting == 0, nodeClass.contains("AccessibilityRoot") {
            tally.mainRoots += 1
            if !allChildren.isEmpty { tally.mainRootsWithChildren += 1 }
        }
        let children = modalChildOnly(allChildren, tally: tally)
        let childClip = isScrollableContainer(node) == true
            ? (clip ?? .infinite).intersection(nodeFrame) : clip
        let childDrawClip = (node as? UIView)?.clipsToBounds == true
            ? (drawClip ?? .infinite).intersection(nodeFrame) : drawClip
        var childParent = included ? gathered.count - 1 : parent
        // **Flutter のセマンティクスの容器は子の先頭に自分自身のノードを持ち、中身はその後ろに兄弟として並ぶ**(rescaleBelow と
        // 同じ実測)。id はその先頭の子に付くので、先頭の子を木に出したら後ろの兄弟はその子の中身として数える(keptDepth)。
        // 数えないと `#list_nested >> …` が「容器に中身が無い」になる(元の depth ではたまたま子孫に見えていた)
        let ownNode = !included && NSStringFromClass(Swift.type(of: node)) == "SemanticsObjectContainer" ? allChildren.first : nil
        for child in children {
            let before = gathered.count
            collect(child, depth: depth + 1, screen: screen, front: front, clip: childClip,
                    flutter: flutter, parent: childParent, visited: &visited, gathered: &gathered, tally: tally,
                    drawClip: childDrawClip)
            if let ownNode, child === ownNode, gathered.count > before, gathered[before].node === child {
                childParent = before
            }
        }
    }

    /// 去り際の戻るボタン: ナビゲーションバーの戻るボタン(id `BackButton`)で、そのバーのナビゲーションがもうルート(画面 1 枚)にいる。
    /// ルートへ pop した後も約 0.2〜0.7 秒、pop した画面の戻るボタンが透明度 1・操作可のまま残り(画面の数は pop の約 0.18 秒後に 1 になる)、
    /// 直後の `back()` の前後の木が1要素違って「効かなかった」の注記が欠けた。ルートのナビゲーションバーにシステムの戻るボタンは出ない。
    /// 入れ物は `UINavigationBar` 自身(戻るボタンの要素の accessibilityContainer)で、その delegate のナビゲーションの画面の数を読む。
    /// ツールバーの戻る(Safari)はバーの中に無いので当たらない。バーに置いた自前の戻るは `isOwnBarItem` が除く
    private static func isLeavingBackButton(_ node: NSObject) -> Bool {
        guard axIdentifier(node) == "BackButton" else { return false }   // 木と同じ読み方(as? では取れない部品がある)
        var view: UIView? = (node as? UIView) ?? ((node as? UIAccessibilityElement)?.accessibilityContainer as? UIView)
        var steps = 0   // 祖先を辿る回数の上限(輪を作る階層への安全網。実測は 0 段(戻るボタンの要素)と 11 段(SwiftUI の入れ物))
        while let current = view, !(current is UINavigationBar), steps < 40 {
            view = current.superview
            steps += 1
        }
        // 対象はナビゲーションバーの中の戻るボタンだけ(本文に置いた自前の `BackButton` は祖先にバーを持たないので当たらない)。
        // SwiftUI(iOS 27)の居残る入れ物(`other id=BackButton` = _UIButtonBarButton)も祖先を辿るとバーに着く(実測 11 段)
        guard let bar = view as? UINavigationBar, let nav = bar.delegate as? UINavigationController else { return false }
        guard nav.viewControllers.count <= 1 else { return false }
        return !isOwnBarItem(node, of: nav.viewControllers.first)
    }

    /// 根の画面がバーに自分で置いたボタン(id を `BackButton` にした閉じるボタン等)。去り際の戻るボタンではないので木に残す
    /// (落とすと `back()` が押さずに緑になる)。根の `navigationItem` に載っていると言えるものだけ
    private static func isOwnBarItem(_ node: NSObject, of root: UIViewController?) -> Bool {
        guard let item = root?.navigationItem else { return false }
        let own = (item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? [])
        let view = (node as? UIView) ?? ((node as? UIAccessibilityElement)?.accessibilityContainer as? UIView)
        return own.contains { barItem in
            if barItem.accessibilityIdentifier == "BackButton" { return true }
            guard let custom = barItem.customView else { return false }
            return custom.accessibilityIdentifier == "BackButton" || view?.isDescendant(of: custom) == true
        }
    }

    /// 兄弟に可視の `accessibilityViewIsModal` な view があれば、その view と手前の兄弟だけを残す(XCUITest / VoiceOver と同じ。
    /// 規則と実測は `BridgeAPI.visibleModalChildStart`)
    /// 外した見えている兄弟の数と旗付きの view の枠は `tally` へ申告する(`SnapshotResponse.modalScope`。ホストが失敗の文で名指す)
    private static func modalChildOnly(_ children: [NSObject], tally: CoverTally) -> [NSObject] {
        let views = children.map { $0 as? UIView }
        let modal = BridgeAPI.visibleModalChildStart(
            isModal: views.map { $0?.accessibilityViewIsModal ?? false },
            isVisible: views.map { $0.map { !$0.isHidden && $0.alpha >= 0.01 && !$0.accessibilityElementsHidden } ?? false })
        guard let start = modal else { return children }
        let droppedNodes = children[..<start].filter { node in
            guard let view = node as? UIView else { return true }
            return !(view.isHidden || view.alpha < 0.01 || view.accessibilityElementsHidden)
        }
        if !droppedNodes.isEmpty, let modalView = views[start] {
            tally.recordModal(dropped: droppedNodes.count, frame: screenRect(modalView),
                              samples: droppedNodes.prefix(max(0, modalDroppedSampleLimit - tally.modalSamples.count)).map(droppedSample))
        }
        return Array(children[start...])
    }

    /// `ModalScopeCover.droppedSamples` の件数と、1件に載せる文字の数(応答の大きさの上限。名指すには数件で足りる)
    static let modalDroppedSampleLimit = 3
    static let modalDroppedSampleTextLimit = 3

    /// 外した兄弟1つの見本: 型・画面上の枠・部分木の読み上げの文字(先頭から数件。走査は浅く小さく打ち切る)
    private static func droppedSample(_ node: NSObject) -> String {
        var texts: [String] = []
        var queue: [(NSObject, Int)] = [(node, 0)]
        var visited = 0
        while !queue.isEmpty, texts.count < modalDroppedSampleTextLimit, visited < 200 {
            let (current, depth) = queue.removeFirst()
            visited += 1
            if let view = current as? UIView, view.isHidden || view.alpha < 0.01 { continue }
            if let label = current.accessibilityLabel, !label.isEmpty, !texts.contains(label) { texts.append(label) }
            if depth < 12 { queue.append(contentsOf: axChildren(current).map { ($0, depth + 1) }) }
        }
        let rect = (node as? UIView).map { screenRect($0) } ?? node.accessibilityFrame
        // Int(_:) は非有限・巨大な枠で落ちる(シナリオのプロセスごと落ちた型)ので書式で丸める
        let box = String(format: "(%.0f,%.0f %.0fx%.0f)", rect.origin.x, rect.origin.y, rect.width, rect.height)
        return "\(NSStringFromClass(Swift.type(of: node))) \(box)" + texts.map { " \"\($0)\"" }.joined()
    }

    /// 祖先の view に隠れた・透明なものがあるか(判定は `BridgeAPI.hiddenByAncestor`。走査が `accessibilityElements` で祖先を飛ばした要素に効く)
    private static func hiddenByAncestor(_ view: UIView) -> Bool {
        var chain: [(hidden: Bool, alpha: Double)] = []
        var current = view.superview
        while let ancestor = current {
            chain.append((ancestor.isHidden, Double(ancestor.alpha)))
            current = ancestor.superview
        }
        return BridgeAPI.hiddenByAncestor(ancestors: chain)
    }

    private static func axChildren(_ node: NSObject) -> [NSObject] {
        if let els = node.accessibilityElements as? [NSObject], !els.isEmpty { return els }
        if let view = node as? UIView { return cellsInDisplayOrder(view) }
        // **非 UIView 限定**: Flutter の SemanticsObjectContainer は accessibilityElements を
        // 実装せず、旧式の indexed UIAccessibilityContainer API(accessibilityElementCount /
        // accessibilityElement(at:))だけを実装する。これを辿らないと FlutterView の
        // 直下(コンテナ)で走査が止まり snapshot が 0 要素になる(2026-07-23 実測)。
        // UIView に適用してはいけない: UITableView 等も indexed API を実装しており、
        // subviews 走査(UITableViewCell を拾う従来経路)を乗っ取って `.Cell` が消える退行を
        // 実際に起こした。上限は暴走ガード(通常の Flutter コンテナは子1〜数十個)。
        let count = node.accessibilityElementCount()
        if count > 0, count != NSNotFound, count < 10_000 {
            var out: [NSObject] = []
            for i in 0..<count {
                if let el = node.accessibilityElement(at: i) as? NSObject { out.append(el) }
            }
            if !out.isEmpty { return out }
        }
        return []
    }

    /// UITableView / UICollectionView の子を、セル同士だけ画面上の位置の順に並べる(規則と理由は `BridgeAPI.cellDisplayOrder`)
    private static func cellsInDisplayOrder(_ view: UIView) -> [NSObject] {
        let subviews = view.subviews
        guard view is UITableView || view is UICollectionView,
              let order = BridgeAPI.cellDisplayOrder(
                  screenFrames: subviews.map { $0.convert($0.bounds, to: nil) },
                  isCell: subviews.map { ($0 is UITableViewCell || $0 is UICollectionViewCell) && !$0.isHidden && $0.alpha >= 0.01 },
                  listVisible: view.convert(view.bounds.inset(by: (view as? UIScrollView)?.adjustedContentInset ?? .zero), to: nil))
        else { return subviews }
        return order.map { subviews[$0] }
    }

    private struct Included { var frame: CGRect }

    private static func namelessScrollChildFrames(_ node: NSObject, rescale: AXFrameRescale?) -> [CGRect] {
        axChildren(node).compactMap { child in
            if let view = child as? UIView, view.isHidden || view.alpha < 0.01 { return nil }
            guard isScrollableContainer(child) == true, (axIdentifier(child) ?? "").isEmpty,
                  (child.accessibilityLabel ?? "").isEmpty, (child.accessibilityValue ?? "").isEmpty
            else { return nil }
            return frame(child, rescale: rescale)
        }
    }

    private static func shouldInclude(_ node: NSObject, type: UIKitType, frame: CGRect,
                                      screen: CGRect, rescale: AXFrameRescale?) -> Included? {
        // 画面上の位置を持たない枠(`CGRect.infinite` / null / 非有限)は出さない。iOS の連絡先で合成 AX 要素の slider が
        // infinite の枠で来た(XCUITest の木には出ない)。素通しすると全画面を覆う要素に見え、Int 変換で落ちた
        guard !frame.isInfinite, !frame.isNull,
              [frame.origin.x, frame.origin.y, frame.width, frame.height].allSatisfy(\.isFinite) else { return nil }
        guard frame.width >= 2, frame.height >= 2 else { return nil }
        guard screen.isEmpty || frame.intersects(screen) else { return nil }

        // 画面を覆う Other コンテナは除外(基準は `ScreenCoveringContainer`。BridgeRouter と同じ)。
        // **スクロール容器だけは残す**: 全画面のスクロール画面はまさにこの形で、
        // 落とすと scrollFrame の候補が1つも出ない。誤タップは offscreen/中身外しの注記が守る
        if type == .other, isScrollableContainer(node) != true,
           ScreenCoveringContainer.isDropped(
               frame: frame, screen: screen, identifier: axIdentifier(node),
               scrollChildFrames: { namelessScrollChildFrames(node, rescale: rescale) }) { return nil }

        let hasText = !(axIdentifier(node) ?? "").isEmpty
            || !(node.accessibilityLabel ?? "").isEmpty
            || !(node.accessibilityValue ?? "").isEmpty

        switch type {
        case .button, .toggle, .textField, .secureTextField, .textView, .adjustable, .pickerWheel, .cell,
             .link, .searchField, .picker, .datePicker:
            return Included(frame: frame)
        case .staticText, .image:
            return hasText ? Included(frame: frame) : nil
        case .navigationBar, .tabBar, .alert, .sheet, .webView:
            return Included(frame: frame)
        case .keyboardKey:
            return nil
        case .other:
            // id 無しでも**スクロール容器なら出す**(2026-08-08。Android の `|| node.selected` と
            // 同じ型 = 情報を持つノードをフィルタで黙らせない)。Compose のスクロール容器は
            // testTag が無いのが普通で、落とすと scrollFrame の候補も scroll マークも出ない
            if isScrollableContainer(node) == true { return Included(frame: frame) }
            return (axIdentifier(node) ?? "").isEmpty ? nil : Included(frame: frame)
        }
    }

    /// スクロールできる容器か。**UIKit/SwiftUI** = UIScrollView の存在(従来どおり)。
    /// **Compose/Flutter** = `UIFocusItemScrollableContainer`(公開プロトコル)への
    /// **インスタンス毎の準拠**で判る(2026-08-08 PoC・sut-ec-mobile 3画面 + E2E-Flutter で確認):
    /// Compose の AccessibilityElement は `conformsToProtocol:` を自前実装し、スクロール可能な
    /// セマンティクスノードでだけ準拠を名乗る。ツールバー・Scaffold ルートのような
    /// 非スクロールの traversal group(accessibilityContainerType は同じ semanticGroup)は
    /// 準拠しない = ct では割れない誤検知がこれで消える。Flutter の FlutterSemanticsScrollView は
    /// UIScrollView 側の分岐で従来どおり拾われる。
    /// visible が 0 のガードは Flutter が持つ迷子の UIScrollView(402x0・content 2x2)対策
    static func isScrollableContainer(_ node: NSObject) -> Bool? {
        if let scrollView = node as? UIScrollView {
            // content が 0x0 の UIScrollView はどこへも動けない。Compose の画面が持つ
            // 「本体のスクロールとは無関係な UIScrollView」(handleSwipe の注記参照)が
            // まさにこの形(402x874・content 0x0)で、素通しすると全画面の偽 scroll マークになる
            let content = scrollView.contentSize
            guard content.width > 0 || content.height > 0 else { return nil }
            return true
        }
        guard let container = node as? (any UIFocusItemScrollableContainer) else { return nil }
        let visible = container.visibleSize
        guard visible.width > 0, visible.height > 0 else { return nil }
        return true
    }

    // SwiftUI の AccessibilityNode/UIKitTextField は UIAccessibilityIdentification 準拠を
    // 宣言しないため as? では取れない。セレクタ直接呼び出し(FTAccessibilityIdentifier)で取る。
    private static func axIdentifier(_ node: NSObject) -> String? {
        FTAccessibilityIdentifier(node)
    }

    private static func makeInfo(_ node: NSObject, type: UIKitType, ref: Int, depth: Int,
                                 frame: CGRect) -> ElementInfo {
        let traits = node.accessibilityTraits
        let enabled = !traits.contains(.notEnabled) && Self.stepperPartEnabled(node) != false
        let id = axIdentifier(node)
        // `accessibilityLabel` が空でも、OS が子から合成したラベルが `accessibilityAttributedLabel` にあることがある
        // (リマインダーの行。XCUITest の木の label と同じ値 = 2026-11-24 の測定)。空のときだけ落とす
        let plain = node.accessibilityLabel
        let label = (plain?.isEmpty ?? true) ? node.accessibilityAttributedLabel?.string : plain
        return ElementInfo(
            ref: ref,
            type: typeName(type),
            identifier: (id?.isEmpty ?? true) ? nil : id,
            label: (label?.isEmpty ?? true) ? nil : label,
            value: valueString(node),
            placeholder: placeholderString(node),
            enabled: enabled,
            frame: FTRect(x: frame.origin.x, y: frame.origin.y,
                          width: frame.width, height: frame.height),
            depth: depth,
            // XCUITest 版と同じ経路(UIAccessibilityTraits.selected)。false は送らない
            checked: traits.contains(.selected) ? true : nil,
            // clearInput 事後検証用(ElementInfo.focused 参照)。true のときだけ送る
            focused: (node as? UIResponder)?.isFirstResponder == true ? true : nil,
            // スクロールできる容器か(scroll マーク・scrollFrame の空振り検出用)。
            // 判定は isScrollableContainer(Compose/Flutter も 2026-08-08 から判る。false は送らない)
            scrollable: Self.isScrollableContainer(node),
            drawnTitle: type == .button ? drawnTitle(node) : nil,
            scrollExtent: Self.isScrollableContainer(node) == true ? scrollExtent(node) : nil,
            // 実物(UITextField / UITextView)の text が空と読めた欄だけ(`ElementInfo.inputEmpty`)。CMP・Flutter の自前描画の欄は UITextField でなく申告しない
            inputEmpty: Self.declaresInputEmpty(node) ? true : nil)
    }

    /// `UIStepper` が子として出す +/- の要素(`UIAccessibilityElement`・container が UIStepper)の押せるか。
    /// 要素の traits は端でも `.notEnabled` を立てない(実測: SwiftUI の Stepper は UIStepper へ橋渡しされ、子の traits は 0x1 のまま・
    /// 描画は SwiftUI のホスティングビューで UIControl のボタンも無い)ので、UIStepper の公開の値で決める: 無効なら両方押せない・
    /// wraps なら両方押せる・それ以外は + は value < maximumValue、− は value > minimumValue(SwiftUI は端に着いた側だけ
    /// min / max を今の値に揃える = qty 0/1/10 で min 0/-2/-2・max 2/2/0・value 0)。どちらの子かは中心が UIStepper の
    /// どちらの半分か(右から左の言語では逆)。UIStepper の子でなければ nil(従来どおり traits だけで決める)
    static func stepperPartEnabled(_ node: NSObject) -> Bool? {
        guard let element = node as? UIAccessibilityElement,
              let stepper = element.accessibilityContainer as? UIStepper else { return nil }
        guard stepper.isEnabled else { return false }
        if stepper.wraps { return true }
        let whole = UIAccessibility.convertToScreenCoordinates(stepper.bounds, in: stepper)
        // 枠が空・UIStepper の枠の外(窓に載っていない代理のビュー等)なら左右を決められない = traits だけに戻す
        let part = element.accessibilityFrame
        guard !part.isEmpty, !whole.isEmpty, whole.contains(CGPoint(x: part.midX, y: part.midY)) else { return nil }
        let rightHalf = part.midX > whole.midX
        let isIncrement = rightHalf != (stepper.effectiveUserInterfaceLayoutDirection == .rightToLeft)
        return isIncrement ? stepper.value < stepper.maximumValue : stepper.value > stepper.minimumValue
    }

    /// スクロール容器の内容の広さ(`ElementInfo.scrollExtent`)。UIScrollView = contentOffset・contentSize・bounds.size /
    /// `UIFocusItemScrollableContainer`(Compose)= contentOffset・contentSize・visibleSize。値は容器自身の実寸(pt)で、
    /// Flutter の縮んだ AX 矩形の補正(`rescaleBelow`)は枠だけに掛ける(実測: Flutter の棚 bounds 402x120 は画面の実寸)
    private static func scrollExtent(_ node: NSObject) -> ScrollExtent? {
        let raw: (CGPoint, CGSize, CGSize)
        if let scrollView = node as? UIScrollView {
            raw = (scrollView.contentOffset, scrollView.contentSize, scrollView.bounds.size)
        } else if let container = node as? (any UIFocusItemScrollableContainer) {
            raw = (container.contentOffset, container.contentSize, container.visibleSize)
        } else { return nil }
        let (offset, content, visible) = raw
        let values = [offset.x, offset.y, content.width, content.height, visible.width, visible.height]
        // 非有限(見積もりの無限の広さ・レイアウト中の NaN)を1つでも送ると JSONEncoder が投げ、/snapshot ごと答えられなくなる
        guard values.allSatisfy(\.isFinite) else { return nil }
        return ScrollExtent(offsetX: offset.x, offsetY: offset.y, contentWidth: content.width, contentHeight: content.height,
                            visibleWidth: visible.width, visibleHeight: visible.height)
    }

    /// ボタンが**タイトルとして描いている文字**(`ElementInfo.drawnTitle`)。UIButton は `titleLabel` の表示中の文字。
    /// それ以外の view(RN の Pressable 等)は、配下の表示中の文字の view(UILabel / RN の Paragraph・Text)がちょうど1つのときだけその文字。
    /// アイコンだけ・文字が複数・走査の上限超え・view でない要素は nil(= 測っていない。a11y ラベルは描かれた文字と限らない)
    private static func drawnTitle(_ node: NSObject) -> String? {
        guard let view = node as? UIView, view.window != nil else { return nil }
        if let button = view as? UIButton {
            guard let label = button.titleLabel, !label.isHidden, label.alpha >= 0.01,
                  let text = label.text, !text.isEmpty else { return nil }
            return text
        }
        var found: [String] = []
        var budget = drawnTitleScanLimit
        func walk(_ v: UIView, level: Int) {
            for sub in v.subviews where !sub.isHidden && sub.alpha >= 0.01 && budget > 0 {
                budget -= 1
                let text: String?
                if let label = sub as? UILabel { text = label.text }
                else {
                    let name = NSStringFromClass(type(of: sub))
                    text = name.contains("Paragraph") || name.hasPrefix("RCTText") ? sub.accessibilityLabel : nil
                }
                if let text, !text.isEmpty { found.append(text); continue }
                if level < drawnTitleScanDepth { walk(sub, level: level + 1) }
            }
        }
        walk(view, level: 0)
        return budget > 0 && found.count == 1 ? found[0] : nil
    }

    /// `drawnTitle` の走査の上限(子孫の view 数 / 深さ)。ボタンの中身は浅く小さいので十分で、超えたら nil(申告しない)
    private static let drawnTitleScanLimit = 60
    private static let drawnTitleScanDepth = 6

    // 空の UITextField は accessibilityValue が placeholder を返すため value に漏れる。
    // 実テキストが空なら value なし(placeholder は placeholder フィールドで返す)。
    // 非空の SecureTextField は accessibilityValue がマスク(•••)を返すので実テキストは晒さない。
    // 縦に伸びる SwiftUI の TextField(axis: .vertical)は UITextView で、空のときの accessibilityValue が同じく placeholder
    // (UITextView に placeholder の公開プロパティは無い)。実テキストが空の UITextView も value なしにして、placeholder の欄へ回す。
    private static func valueString(_ node: NSObject) -> String? {
        if isEmptyTextInput(node) { return nil }
        let value = node.accessibilityValue
        return (value?.isEmpty ?? true) ? nil : value
    }

    /// `ElementInfo.inputEmpty` を申告してよい欄。`isEmptyTextInput` に加え、`UISearchTextField` はトークン(検索のチップ)を持つ間は
    /// 中身があるので申告しない(`text` はトークンを含まない)。`valueString` の placeholder 除外は `isEmptyTextInput` のまま(挙動を変えない)
    static func declaresInputEmpty(_ node: NSObject) -> Bool {
        guard isEmptyTextInput(node) else { return false }
        if let search = node as? UISearchTextField, !search.tokens.isEmpty { return false }
        return true
    }

    /// 実テキストが空の UITextField / UITextView(accessibilityValue が placeholder を返す対象)
    static func isEmptyTextInput(_ node: NSObject) -> Bool {
        if let tf = node as? UITextField { return (tf.text ?? "").isEmpty }
        if let tv = node as? UITextView { return (tv.text ?? "").isEmpty }
        return false
    }

    private static func placeholderString(_ node: NSObject) -> String? {
        if let tf = node as? UITextField { return tf.placeholder }
        if node is UITextView, isEmptyTextInput(node) {
            let value = node.accessibilityValue
            return (value?.isEmpty ?? true) ? nil : value
        }
        return nil
    }

    /// Flutter の画面で枠の補正に使う状態(`rescaleBelow` が木を降りながら作る)
    struct FlutterFrames {
        /// FlutterView の実の枠(window 座標)と画面倍率
        let view: FTRect
        let screenScale: Double
        /// この下で掛ける補正。nil = 申告どおり
        var rescale: AXFrameRescale?
    }

    /// この要素とその下で使う状態。**FlutterView で始め**、**セマンティクスの容器の自分自身のノードが
    /// 「FlutterView ÷ 画面倍率」を申告していたらその下へ補正を掛ける**(`AXFrameRescale.shrunkSubtree`)。
    /// **セマンティクスでない UIView(PlatformView を包む FlutterTouchInterceptingView とその中身等)で外す**
    /// (実の view ジオメトリを持つので縮まない)。セマンティクスの UIView(FlutterSemanticsScrollView 等)は
    /// 申告と同じく縮むので掛けたまま
    static func rescaleBelow(_ node: NSObject, inherited: FlutterFrames?) -> FlutterFrames? {
        if let view = node as? UIView {
            let className = NSStringFromClass(type(of: view))
            if className == "FlutterView" {
                return FlutterFrames(view: ftRect(screenRect(view)),
                                     screenScale: Double(view.traitCollection.displayScale), rescale: nil)
            }
            return className.hasPrefix("FlutterSemantics") ? inherited : nil
        }
        // セマンティクスの容器は子の先頭に自分自身のノードを持つ(SemanticsObjectContainer。実測)
        guard var state = inherited, state.rescale == nil,
              NSStringFromClass(type(of: node)) == "SemanticsObjectContainer",
              let own = axChildren(node).first,
              let rescale = AXFrameRescale.shrunkSubtree(reported: ftRect(own.accessibilityFrame),
                                                         view: state.view,
                                                         screenScale: state.screenScale) else { return inherited }
        state.rescale = rescale
        return state
    }

    /// 補正を掛けた画面座標の枠
    static func frame(_ node: NSObject, rescale: AXFrameRescale?) -> CGRect {
        let raw = axFrame(node)
        guard let rescale else { return raw }
        let fixed = rescale.apply(ftRect(raw))
        return CGRect(x: fixed.x, y: fixed.y, width: fixed.width, height: fixed.height)
    }

    private static func ftRect(_ rect: CGRect) -> FTRect {
        FTRect(x: Double(rect.origin.x), y: Double(rect.origin.y),
               width: Double(rect.width), height: Double(rect.height))
    }

    static func axFrame(_ node: NSObject) -> CGRect {
        // UIView は view ジオメトリを使う(accessibilityFrame は AX 未活性時に
        // zero を返すことがあり、フィルタで全要素が落ちる)。合成 AX 要素は accessibilityFrame。
        if let view = node as? UIView {
            return screenRect(view)
        }
        return node.accessibilityFrame
    }

    /// view の枠(画面座標)。このブリッジが扱う枠と点はすべて画面座標(窓の座標を受ける関数へ渡す直前にだけ戻す)
    static func screenRect(_ view: UIView) -> CGRect { screenRect(view.bounds, in: view) }

    /// view の座標の矩形を画面座標へ。`convert(_:to: nil)` は **UIView の型では窓の座標までで**、画面座標へは
    /// UIWindow 型の値の同名メソッドでもう1段要る(原点が (0,0) でない窓でだけ値が変わる)
    static func screenRect(_ rect: CGRect, in view: UIView) -> CGRect {
        let inWindow = view.convert(rect, to: nil)
        guard let window = (view as? UIWindow) ?? view.window else { return inWindow }
        return window.convert(inWindow, to: nil as UIWindow?)
    }

    // MARK: - 型判定(UIAccessibilityTraits + クラス → BridgeDTO の型名)

    enum UIKitType {
        case button, staticText, textField, secureTextField, textView, image, adjustable
        /// ピッカーのホイール(調整できる要素のうち、入れ物に UIPickerView / UIDatePicker があるもの)。
        /// XCUITest の elementType は pickerWheel を返すので、in-app だけ Slider だと `.pickerWheel` が inapp-boost モードで当たらない
        case pickerWheel
        case cell, link, searchField, picker, navigationBar, tabBar, alert, sheet, keyboardKey, other
        /// UIDatePicker の入れ物。XCUITest は `datePicker`(ラベル付き)と出す = 落とすと `時刻:left(.pickerWheel)` のような
        /// 入れ物を起点にした指定が inapp-boost でだけ解けない
        case datePicker
        /// switch は予約語なので toggle と命名(型名は "Switch" = XCUITest 版と同じ語彙)
        case toggle
        /// WKWebView。**a11y ツリー経由では中身が一切見えない**(Web コンテンツの AX は別プロセスが
        /// 提供する。2026-07-29 実測)。中身は InAppWebViewDOM が DOM から読んでここへ差し込む。
        /// コンテナ自体は識別子が無くても必ず出す(スコープ起点 `.webView` + ホスト側の委譲判定)
        case webView
    }

    /// WebKit をリンクせずに WKWebView を判定する(dylib の依存を増やさない)。
    /// クラス取得は1回だけ(走査で全ノードに当たるため)
    private static let webViewClass: AnyClass? = NSClassFromString("WKWebView")

    /// テキスト入力を表す非公開 trait(`1<<18`)。公開 API に相当するものが無く、
    /// UIKit の UITextField/UITextView と Compose/Flutter の合成 AX 要素が共通で立てる
    /// (2026-08-06 に iOS 27.0 の Simulator で実測)。`elementType` の宣言参照
    private static let textEntryTrait = UIAccessibilityTraits(rawValue: 1 << 18)

    private static func elementType(_ node: NSObject) -> UIKitType {
        // trait 判定より先に置く: WKWebView は内部に別の trait を持つ子を抱えており、
        // 後ろに置くと other に落ちてホストが webview 画面だと気付けない
        if let webViewClass, node.isKind(of: webViewClass) { return .webView }
        if node is UIDatePicker { return .datePicker }
        if let tf = node as? UITextField {
            if tf.isSecureTextEntry { return .secureTextField }
            // 検索欄(UISearchBar の中身)は XCUITest が searchField と報告する。UITextField の判定を先に
            // 置くと in-app だけ TextField になり、`.SearchField` がブリッジで当たり外れした
            if tf is UISearchTextField || tf.accessibilityTraits.contains(.searchField) { return .searchField }
            return .textField
        }
        if node is UITextView { return .textView }
        // セルは trait を持たないため、クラスで判定しないと .other に落ちて `.Cell` セレクタが
        // XCUITest ブリッジとだけ食い違う(2026-07-23 に TestProjects/E2E-iOS で実測)。
        // trait 判定より先に置く: セル内のボタン trait に引きずられて Button にしないため。
        if node is UITableViewCell || node is UICollectionViewCell { return .cell }
        let t = node.accessibilityTraits
        // スイッチは `.button` も併せ持つので **button 判定より先**に見る。UIKit/SwiftUI/Compose とも
        // 実測で traits = .button|.toggleButton(0x20000000000001)だった(2026-07-27・E2E-iOS と E2E)。
        // これが無いと in-app だけ型が Button になり、`.switch` / `:rightSwitch` が xcuitest と食い違う
        // (XCUITest は elementType が switch を直接返すため気づきにくい)
        if #available(iOS 17.0, *), t.contains(.toggleButton) { return .toggle }
        if node is UISwitch { return .toggle }
        if t.contains(.keyboardKey) { return .keyboardKey }
        if t.contains(.searchField) { return .searchField }
        if t.contains(.link) { return .link }
        // **自前描画フレームワークの入力欄**(Compose / Flutter)。UIKit の UITextField/UITextView
        // ではないので上のクラス判定を素通りし、trait も button/staticText を持たないため、
        // これが無いと `.other` に落ちる —— 2026-08-06 に E2E-CMP で実害を観測した
        // (in-app だけ `other`・xcuitest は `textView`。型セレクタが探索と実行で食い違う)。
        //
        // 判定は**テキスト入力 trait(1<<18)**。実測値(iPhone 17 Pro / iOS 27.0):
        //   Compose `AccessibilityElement`      traits=1<<47|1<<18  UITextInput 非準拠
        //   Flutter `TextInputSemanticsObject`  traits=1<<37|1<<18  UITextInput 準拠
        // 上位ビットはフレームワーク固有なので見ない。**分岐は UITextInput 準拠**で、
        // これが XCUITest の elementType と一致する(同じ画面で実測):
        //   Flutter → textField / Compose → textView(パスワード欄も同じ = secure は出ない)。
        // ここを片方に寄せると、寄せなかった側が xcuitest と食い違う
        if t.contains(Self.textEntryTrait) {
            return node.conforms(to: UITextInput.self) ? .textField : .textView
        }
        if t.contains(.button) { return .button }
        if t.contains(.image) { return .image }
        if t.contains(.adjustable) { return isInsidePicker(node) ? .pickerWheel : .adjustable }
        if t.contains(.staticText) || t.contains(.header) { return .staticText }
        if node is UINavigationBar { return .navigationBar }
        if node is UITabBar { return .tabBar }
        // 入れ物 = UIAlertController の根の view(SwiftUI の `.alert` / `confirmationDialog` もこれ)。XCUITest は alert 形を `alert`・
        // actionSheet 形を `sheet` と出すので preferredStyle で分ける(合わせないと `.alert >> …` / `.sheet >> …` がモードで割れる)。
        // 表示の形(modalPresentationStyle)では分けない: SwiftUI の confirmationDialog は iPhone でも `.popover` と申告して
        // 画面下のシートに適応表示する(分けた版は iPhone で容器が消え `.sheet >> …` も `.alert >> …` も赤 = 60周目の確認)
        if let view = node as? UIView, let controller = view.next as? UIAlertController {
            return alertContainerType(preferredStyle: controller.preferredStyle)
        }
        if node.isAccessibilityElement,
           LiveRegionText.isLabelOnlyLiveRegion(traits: t.rawValue, label: node.accessibilityLabel) {
            return .staticText
        }
        return .other
    }

    /// UIAlertController の根の view の型(純粋関数。テスト用に internal)
    static func alertContainerType(preferredStyle: UIAlertController.Style) -> UIKitType {
        switch preferredStyle {
        case .alert: return .alert
        case .actionSheet: return .sheet
        @unknown default: return .other
        }
    }

    /// 入れ物(a11y の container と superview)をたどって UIPickerView / UIDatePicker に行き着くか。
    /// ホイールの要素は汎用の UIAccessibilityElement(ランナーの axClass で実測)でクラスからは分からない
    private static func isInsidePicker(_ node: NSObject) -> Bool {
        var current: NSObject? = node
        while let x = current {
            if x is UIPickerView || x is UIDatePicker { return true }
            if let view = x as? UIView {
                current = view.superview
            } else if let element = x as? UIAccessibilityElement {
                current = element.accessibilityContainer as? NSObject
            } else {
                current = nil
            }
        }
        return false
    }

    private static func typeName(_ type: UIKitType) -> String {
        switch type {
        case .button: return "Button"
        case .toggle: return "Switch"
        case .staticText: return "StaticText"
        case .textField: return "TextField"
        case .secureTextField: return "SecureTextField"
        case .textView: return "TextView"
        case .image: return "Image"
        case .adjustable: return "Slider"
        case .pickerWheel: return "PickerWheel"
        case .cell: return "Clickable"
        case .link: return "Link"
        case .searchField: return "SearchField"
        case .picker: return "Picker"
        case .datePicker: return "DatePicker"
        case .navigationBar: return "NavigationBar"
        case .tabBar: return "TabBar"
        case .alert: return "Alert"
        case .sheet: return "Sheet"
        case .keyboardKey: return "KeyboardKey"
        case .webView: return "WebView"
        case .other: return "Other"
        }
    }
}
