// SnapshotBuilder.java
// AccessibilityNodeInfo ツリー → BridgeDTO.SnapshotResponse 互換 JSON。
// フィルタ・型語彙マップ・テキスト昇格・ref 採番の**唯一の実装**(ホスト側に揃えるべき相方は
// 無い。iOS 側との型語彙の対応は Runner/FleetestRunnerUITests を参照)。
package com.example.ftbridge;

import android.app.UiAutomation;
import android.content.Context;
import android.graphics.Rect;
import android.os.Build;
import android.os.SystemClock;
import android.view.Display;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

final class SnapshotBuilder {

    /** BridgeAPI.maxSnapshotElements と同期(4Kトークン対策) */
    static final int MAX_ELEMENTS = 120;

    /** BridgeAPI.maxSnapshotElementsCeiling と同期(`?max=` で引き上げられる天井) */
    static final int MAX_ELEMENTS_CEILING = 400;

    /**
     * `?max=` の解釈。**規則は BridgeAPI.resolvedSnapshotElementLimit と同じ**
     * (null・非整数・0以下 = 既定、天井超え = 天井へ丸める)。片方だけ変えないこと
     */
    static int resolveElementLimit(String raw) {
        if (raw == null || raw.isEmpty()) return MAX_ELEMENTS;
        int value;
        try {
            value = Integer.parseInt(raw);
        } catch (NumberFormatException e) {
            return MAX_ELEMENTS;
        }
        if (value <= 0) return MAX_ELEMENTS;
        return Math.min(value, MAX_ELEMENTS_CEILING);
    }

    static final class Result {
        final String json;
        final Map<Integer, double[]> refCenters;  // ref → {centerX, centerY}
        /// ref → 短縮 resource-id(無い要素はキー無し)。/type・/clear が**座標がズレても同じ要素を
        /// 追跡し直す**ために使う(キーボードの開閉で adjustResize が走ると座標は当てにならない)
        final Map<Integer, String> refIds;
        /// ref → スナップショットが申告した型名(`mappedType`。**生の綴り**で、比較側が正規化する)。
        /// BridgeRouter.requireExpectedRef がホストの期待との照合に使う
        final Map<Integer, String> refTypes;
        /// ref → Flutter 等の仮想ビュー id(renderer=="virtual" かつ 0〜65535 のものだけ。/semanticsorder 用)
        final Map<Integer, Integer> refVirtualIds;
        /// ref → 仮想ノードの土台(renderHost)の z(木の中で一意)。土台なしは -1。/semanticsorder が土台の数を数える
        final Map<Integer, Integer> refHostKeys;
        /// 木を撮ったウィンドウのパッケージ(無ければ null)
        final String pkg;
        final Rect screen;
        /// ref → 撃つ直前に読み直す節の控え(TouchTargetCheck)
        final Map<Integer, TouchTargetCheck.Target> touchTargets;
        Result(String json, Map<Integer, double[]> refCenters, Map<Integer, String> refIds,
               Map<Integer, String> refTypes, Map<Integer, Integer> refVirtualIds,
               Map<Integer, Integer> refHostKeys, String pkg, Rect screen,
               Map<Integer, TouchTargetCheck.Target> touchTargets) {
            this.touchTargets = touchTargets;
            this.refVirtualIds = refVirtualIds;
            this.refHostKeys = refHostKeys;
            this.pkg = pkg;
            this.json = json;
            this.refCenters = refCenters;
            this.refIds = refIds;
            this.refTypes = refTypes;
            this.screen = screen;
        }
    }

    /** uiautomator dump の XML ノードに相当する中間表現 */
    private static final class UINode {
        /** 出どころの節 */
        AccessibilityNodeInfo source;
        /** 名前を借りた子(自分は文字を持たない)。借りていなければ null */
        UINode labelFrom;
        String className = "";
        String text = "";
        String contentDesc = "";
        String resourceID = "";
        String hint = "";
        boolean clickable;
        boolean checkable;
        boolean checked;
        /** タブ・選択行の選択状態(isChecked とは別軸。checked へ OR して出す。collect 参照) */
        boolean selected;
        /** clearInput 事後検証用(BridgeDTO.ElementInfo.focused 参照) */
        boolean focused;
        /** スクロールできる容器か(BridgeDTO.ElementInfo.scrollable 参照) */
        boolean scrollable;
        /** scrollable な容器がこの瞬間に持つスクロール系アクション(BridgeDTO.ElementInfo.scrollActions
         *  参照)。null = 非 scrollable。空リストは「容器だが今はどちらへも動けない」で null とは区別する */
        List<String> scrollActions;
        /** scrollable な容器の軸(BridgeDTO.ElementInfo.scrollAxis 参照)。null = 非 scrollable または軸が分からない */
        String scrollAxis;
        /** expand / collapse / dismiss のうち持つもの(BridgeDTO.ElementInfo.stateActions 参照)。null = 無し */
        List<String> stateActions;
        /** 根から自分までの描画順の並び(各段は API24+ の getDrawingOrder と兄弟の添字の組)。
         *  **preorder は描画順ではない** —— ViewGroup は elevation で子を並べ替えるので、
         *  木で後に出る要素が奥にあることがある(実測: Google マップは地図の FAB を
         *  シートより後に出すが、描画はシートが手前)。
         *  **単体の getDrawingOrder はホストでは合成できない**: 出力ツリーは中間ノードを
         *  間引くので、2要素の共通祖先が木に残っていない。だから**根からの並びをここで持ち**、
         *  最後に辞書式で並べて 1 本の整数 z にしてから送る(assignPaintOrder) */
        int[] zPath = new int[0];
        /** 塗り順(0 起点の通し番号。大きいほど手前)。BridgeDTO.ElementInfo.z 参照 */
        int z;
        /** 出どころの申告 "view"/"compose"/"web"/"virtual"。null = 申告しない(BridgeDTO.ElementInfo.renderer 参照) */
        String renderer;
        /** renderer=="virtual" のときの仮想ビュー id(sourceNodeId の上位 32bit)。それ以外は -1 */
        int virtualId = -1;
        /** renderer=="virtual" のとき、最も近い renderer=="view" の祖先(assignPaintOrder の後に z を読む)。null = 無い */
        UINode renderHostNode;
        /** スライダー/プログレスの現在値と範囲(API21+ の RangeInfo)。**採っていないと
         *  Android ではスライダーの状態がまったく読めない** —— iOS は XCUIElement.value が
         *  "50%" を返すので、同じ SUT の同じ要素でプラットフォームごとに結果が違っていた
         *  (2026-08-07 実測)。`hasRange` が false のときは3値とも無効 */
        boolean hasRange;
        float rangeCurrent, rangeMin, rangeMax;
        boolean enabled = true;
        /** AccessibilityNodeInfo.isEditable()(BridgeDTO.ElementInfo.inputEmpty の申告条件) */
        boolean editable;
        boolean password;
        /** android.widget.NumberPicker の中の EditText の文字(= 今のホイールの値)。NumberPicker 以外は空。numberPickerValue 参照 */
        String pickerValue = "";
        Rect bounds = new Rect();
        int depth;
        /** 木に出した祖先の数(BridgeDTO.ElementInfo.keptDepth)。assignKeptDepth が出す要素を決めた後に書く */
        int keptDepth;
        /** 子孫から引き継いだ役割クラス名(Compose の Role マーカー。adoptRoleFromMarkerChildren 参照) */
        String roleClassName = "";
        /** WebView 内ノードの Blink ロール名(非ローカライズ。EXTRA_CHROME_ROLE 参照)。web 以外は空 */
        String chromeRole = "";
        /** WebView の入れ子(Chromium の仮想ルート)。実 View 側だけ残すため除外する */
        boolean nestedWebView;
        /** WebView 内の画面外ノード(Chromium は全ドキュメントをツリーに載せる。2026-07-29 実測)。
         *  isVisibleToUser は true のまま offscreen extra だけが立つ。bounds は可視域へ
         *  クランプされ、実座標は unclippedTop/Bottom が持つ */
        boolean offscreen;
        /** クランプ前の実座標(offscreen のときだけ有効。無い側は Integer.MIN_VALUE) */
        int unclippedTop = Integer.MIN_VALUE;
        int unclippedBottom = Integer.MIN_VALUE;
        /** 子を持つか(テキスト昇格・Flutter のテキスト判定で「葉かどうか」を見るため) */
        boolean hasChildren;
        /** アクティブウィンドウより手前の別ウィンドウ(ポップアップ)から集めたノードか
         *  (BridgeDTO.ElementInfo.inOverlayWindow 参照)。false は「アクティブウィンドウの要素」の意味で、
         *  JSON へは true のときだけ送る(scrollable と同じ省略規約) */
        boolean inOverlayWindow;
        /** 自分が属するウィンドウの root の bounds。shouldInclude の「画面の大半を覆う容器」判定を
         *  ウィンドウごとに行うための基準(コンテナ推定は容器の`window`ではなく画面全体の`screen`を使うと、
         *  小さいポップアップウィンドウの中身が常に対象外になる) */
        Rect ownerWindowBounds = new Rect();
    }

    private SnapshotBuilder() {}

    /** waitForRoot のポーリング間隔(ms) */
    private static final long ROOT_POLL_MS = 50;
    /** build が根ノードを待つ上限(ms) */
    private static final long BUILD_ROOT_WAIT_MS = 2000;

    /** アクティブウィンドウの root。a11y 接続直後は null のことがあるためリトライする */
    static AccessibilityNodeInfo waitForRoot(UiAutomation ua, long timeoutMs) {
        long deadline = SystemClock.uptimeMillis() + timeoutMs;
        while (true) {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            if (root != null) return root;
            if (SystemClock.uptimeMillis() >= deadline) return null;
            SystemClock.sleep(ROOT_POLL_MS);
        }
    }

    /** アクティブウィンドウの根が窓の一覧に居ない = その窓は画面に出ていない(待たずに断る合図。
     *  handleSnapshot は WAKEUP の再試行をせず no-active-window-root を返す) */
    static final class RootNotOnScreen extends IllegalStateException {
        RootNotOnScreen() { super("the active window is not among the windows on screen"); }
    }

    /** 読み始めに一覧に居た根の窓が、読み終えたときには一覧から消えていた(読みの最中にアプリが落ちた・窓が閉じた)。
     *  中身は消えた窓のキャッシュで、返すと死んだアプリの木でセレクタが解決して操作が別のアプリへ届く
     *  (実測 Emulator・負荷下: 強制終了の 5 秒後に元の木 13 行が返り、タップが前面の別アプリに ok で届いた)。
     *  handleSnapshot は WAKEUP せずに読み直す(読みは撃ち直してよい) */
    static final class RootLeftDuringRead extends IllegalStateException {
        RootLeftDuringRead() { super("the window the UI tree was read from left the list of windows during the read"); }
    }

    /**
     * 根の窓が一覧に載るまで読み直して返す。**回転・遷移の途中は一覧が一瞬追いつかない**ので、1回の不一致では断らない
     * (Emulator の回転の直後の読みで断って赤になった)。期限は根の待ちと同じ BUILD_ROOT_WAIT_MS で、
     * 続くのはアプリ切り替えの間だけ。一覧に載る通常の読みには費用が乗らない
     */
    static AccessibilityNodeInfo rootSettledAmongWindows(UiAutomation ua, AccessibilityNodeInfo first) {
        long deadline = SystemClock.uptimeMillis() + BUILD_ROOT_WAIT_MS;
        AccessibilityNodeInfo root = first;
        while (!isRootListedAmongWindows(ua, root)) {
            if (SystemClock.uptimeMillis() >= deadline) throw new RootNotOnScreen();
            SystemClock.sleep(ROOT_POLL_MS);
            AccessibilityNodeInfo latest = ua.getRootInActiveWindow();
            if (latest != null) root = latest;
        }
        return root;
    }

    /**
     * Android 13 でアプリ切り替え(Recents)を出している間、getRootInActiveWindow() は画面に出ていない
     * アプリの窓を返し続け(実測 Pixel 4a: Active Window = アプリ・窓の一覧は Home とステータスバーだけ)、
     * アプリの画面のままの木を読ませる。**根の窓が getWindows() の一覧に無ければ画面に出ていない**と読む。
     * 一覧が取れない(空/null/例外)ときは判定せず従来どおり読む。
     */
    static boolean isRootListedAmongWindows(UiAutomation ua, AccessibilityNodeInfo root) {
        try {
            List<AccessibilityWindowInfo> windows = ua.getWindows();
            if (windows == null || windows.isEmpty()) return true;
            int rootWindowId = root.getWindowId();
            for (AccessibilityWindowInfo window : windows) {
                if (window != null && window.getId() == rootWindowId) return true;
            }
            return false;
        } catch (RuntimeException ignored) {
            return true;
        }
    }

    /**
     * ディスプレイ全体の矩形。**アクティブウィンドウの根では代用できない** —— ダイアログが
     * 出ている間はそれがダイアログの DecorView になる(実測 1024x427)。
     *
     * **インセットを除かない物理サイズ**を返す(API 30+: getMaximumWindowMetrics().getBounds()。
     * 未満: Display#getRealMetrics。どちらも下部ジェスチャーナビゲーションバー分を含む)。
     * `Resources.getSystem().getDisplayMetrics()`(widthPixels/heightPixels)は
     * **アプリウィンドウに割り当てられた領域**で、edge-to-edge 端末だと上部ステータスバー分は
     * 含むのに下部ジェスチャーバー分だけ非対称に欠ける(実測: Pixel 9/Android 15 で
     * 報告 1080x2219、実ディスプレイは 1080x2424)。**取れなければウィンドウの根へ落ちる**:
     * 嘘の大きさを返すより、従来の値のままの方が害が小さい(ホストはこれで
     * 既定スワイプとピンチの座標を作る)。
     */
    private static Rect displayBounds(Context context, Rect fallback) {
        try {
            WindowManager wm = context == null
                    ? null : (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
            if (wm != null) {
                if (Build.VERSION.SDK_INT >= 30) {
                    Rect bounds = wm.getMaximumWindowMetrics().getBounds();
                    if (bounds.width() > 0 && bounds.height() > 0) return bounds;
                } else {
                    Display display = wm.getDefaultDisplay();
                    if (display != null) {
                        android.util.DisplayMetrics metrics = new android.util.DisplayMetrics();
                        display.getRealMetrics(metrics);
                        if (metrics.widthPixels > 0 && metrics.heightPixels > 0) {
                            return new Rect(0, 0, metrics.widthPixels, metrics.heightPixels);
                        }
                    }
                }
            }
        } catch (RuntimeException ignored) {
            // 取得できない環境では従来どおり
        }
        return fallback;
    }

    /**
     * 画面上端の安全領域(ステータスバー + 表示切り欠き)の高さ。**必ず送る欄**で、測れないときは
     * `{"measured":false}`(欄を省略しない)。API 30 未満は WindowInsets の可視性無視の取得口が無いので不明。
     * 可視性を無視する(ステータスバーを隠している全画面アプリでも帯の高さは同じ)。ホストの読み手は
     * TapTargetGeometry.topSafeAreaAdvisory。座標は screen と同じ px
     */
    private static JSONObject safeAreaTopJSON(Context context) throws JSONException {
        JSONObject out = new JSONObject();
        try {
            if (context != null && Build.VERSION.SDK_INT >= 30) {
                WindowManager wm = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
                if (wm != null) {
                    android.view.WindowInsets insets = wm.getMaximumWindowMetrics().getWindowInsets();
                    int top = insets.getInsetsIgnoringVisibility(
                            android.view.WindowInsets.Type.statusBars()
                                    | android.view.WindowInsets.Type.displayCutout()).top;
                    out.put("measured", true);
                    out.put("top", top);
                    return out;
                }
            }
        } catch (RuntimeException ignored) {
            // 取得できない環境は不明を申告する
        }
        out = new JSONObject();
        out.put("measured", false);
        return out;
    }

    /** forceRefresh: WebView 外のノードも refresh() してから読むか(既定は false。collect 参照)。
     *  context: displayBounds の WindowManager 取得用(null 可・その場合はウィンドウの根へ落ちる) */
    static Result build(UiAutomation ua, Context context, boolean forceRefresh, int maxElements)
            throws JSONException {
        AccessibilityNodeInfo root = waitForRoot(ua, BUILD_ROOT_WAIT_MS);
        if (root == null) {
            throw new IllegalStateException("cannot read the UI tree of the active window");
        }
        root = rootSettledAmongWindows(ua, root);

        List<UINode> nodes = new ArrayList<>();
        // uiautomator dump の XML は hierarchy=depth1、root ノード=depth2 相当。
        // zPath の先頭にウィンドウランクを積む(0=アクティブウィンドウ)。
        // **depth はどの窓も root=2 から始まる**ので、下のテキスト昇格・markChildren・
        // adoptRoleFromMarkerChildren(いずれも「次のノードの depth > 自分の depth」で
        // 子孫を判定する preorder 走査)は、ある窓の末尾ノードから次の窓の root(depth=2)を
        // 子と誤認しない(root 自身以外は depth>2 なので、自分の depth が2以下でない限り
        // 次の窓の root へ継続しない。1窓あたり root は1つだけなので安全)
        collect(root, 2, nodes, false, forceRefresh, new int[]{0}, 0, null);
        Rect activeWindowBounds = nodes.isEmpty() ? new Rect() : nodes.get(0).bounds;
        for (UINode node : nodes) node.ownerWindowBounds = activeWindowBounds;

        // アクティブウィンドウより手前の別ウィンドウ(ドロップダウン・ツールチップ等)の要素も集める。
        // 木の根が getRootInActiveWindow() の1枚だけなので、フォーカスを取らないポップアップの
        // 中身は従来ここで丸ごと消えていた(overlayWindowFrames の遮蔽申告と同じ実害。
        // hiddenWindowRects の doc 参照)。要素として出すのは**アプリ本体と同じ package**の
        // ウィンドウだけ(他アプリ/システムの木を要素として出さない)。手前判定(layer)は
        // hiddenWindowRects の overlayWindowFrames と同じ基準(片方だけ変えない)
        String activePackage = root.getPackageName() == null ? null : root.getPackageName().toString();
        int windowRank = 1;
        for (AccessibilityWindowInfo overlayWindow : overlayWindowsForElements(ua, activePackage)) {
            AccessibilityNodeInfo overlayRoot = overlayWindow.getRoot();
            if (overlayRoot == null) continue;
            int before = nodes.size();
            collect(overlayRoot, 2, nodes, false, forceRefresh, new int[]{windowRank}, 0, null);
            if (nodes.size() > before) {
                Rect overlayBounds = nodes.get(before).bounds;
                for (int i = before; i < nodes.size(); i++) {
                    nodes.get(i).inOverlayWindow = true;
                    nodes.get(i).ownerWindowBounds = overlayBounds;
                }
            }
            windowRank++;
        }

        assignPaintOrder(nodes);
        // renderHost は z が決まってから読む(祖先の UINode を控えてある)
        markChildren(nodes);
        adoptRoleFromMarkerChildren(nodes);

        // リスト行のテキスト昇格: クリック可能な無名コンテナに最初の子孫テキストを写す。
        // **入力欄は対象外** —— 入力欄の text は値(makeInfo)なので、空の欄に子孫のラベルを写すと
        // 「ラベルを値に持つ欄」になる(Compose の label 付き TextField は EditText の子にラベルの
        // TextView を持つ。空の欄への type(replace) が「消えなかった」の誤った赤になっていた)
        for (int i = 0; i < nodes.size(); i++) {
            UINode node = nodes.get(i);
            if (!node.clickable || !node.text.isEmpty() || !node.contentDesc.isEmpty()) continue;
            if (isInputType(mappedType(node))) continue;
            String descendantDesc = null;
            int descendantDescIndex = -1;
            java.util.Set<String> keptDescs = new java.util.HashSet<>();   // 木に残る子孫が自分で出す名前(借りると2つになる)
            int skipBelow = Integer.MAX_VALUE;   // 押せる子孫の部分木の深さ(その中の名前は別の操作のものなので借りない)
            int partsHost = hostOfSeveralClickables(nodes, i);   // 押せる部品を2つ以上持つ入れ物(無ければ -1)
            int partBelow = Integer.MAX_VALUE;   // その部品の部分木の深さ
            for (int j = i + 1; j < nodes.size() && nodes.get(j).depth > node.depth; j++) {
                UINode d = nodes.get(j);
                if (d.depth <= skipBelow) skipBelow = Integer.MAX_VALUE;
                // 押せる部品が2つ以上ある入れ物は、その1つの文字を名乗らない(電話のキーパッド全体が「1」になり、tap("1") が中心の「8」を押した)。
                // 1つだけなら借りる = 押せる枠が押せる中身を包むだけの形(マップの絞り込みのチップ)の名前を消さない
                if (d.depth <= partBelow) partBelow = Integer.MAX_VALUE;
                if (partsHost >= 0 && j > partsHost && d.clickable && partBelow == Integer.MAX_VALUE) partBelow = d.depth;
                boolean ownedByAnotherPart = partBelow != Integer.MAX_VALUE;
                if (!d.text.isEmpty() && !ownedByAnotherPart) {
                    // 落ちる入れ物の説明がこの文字を部分木に持ち、文字を含む(説明 ⊇ 文字)なら説明を名前にする。文字だけだと
                    // 中身の一部しか言わない(Google マップの移動手段のタブ: 入れ物「運転モード: 1 時間」の下の文字「1 時間」が勝ち、
                    // 乗り物の種類が消えて2つのタブが同じ名前になった = uiautomator dump で実測)。比べるのは素の文字列(空白を揃えると
                    // 経路の行「埼京線」まで「埼京線、その後、中央線」に化けた = 生の木 63 画面の照合)
                    String shown = d.text.trim();
                    if (descendantDesc != null && !shown.isEmpty() && !descendantDesc.equals(d.text)
                            && descendantDesc.contains(shown) && isWithinSubtree(nodes, descendantDescIndex, j)) {
                        node.contentDesc = descendantDesc;
                        node.labelFrom = nodes.get(descendantDescIndex);
                    } else {
                        node.text = d.text;
                        node.labelFrom = d;
                    }
                    descendantDesc = null;
                    break;
                }
                if (skipBelow != Integer.MAX_VALUE) continue;
                if (d.clickable) { skipBelow = d.depth; continue; }
                // 子孫に文字が無ければ、**木から落ちる**子孫の contentDescription を名前にする(残る子孫 = 名前付きの Image /
                // StaticText は自分で木に出るので借りると同じ名前が2つになる)。名前の入れ物が id も文字も無い Other だと
                // shouldInclude が落とし、押せる要素が無名のまま名前ごと木から消えた(Google マップの移動手段のタブ: 選ばれていない側 =
                // 押せる親の子に「徒歩モード: 」。選ばれた側は selected で残るので読めていた = uiautomator dump と突き合わせた実測)
                // 小さすぎ・画面外で落ちる子孫(隠れた補助の説明)からは借りない = 描かれた入れ物が落ちる形だけ
                if (d.contentDesc.trim().isEmpty() || d.bounds.width() < 2 || d.bounds.height() < 2 || d.offscreen) continue;
                if (shouldInclude(d, d.ownerWindowBounds)) {
                    keptDescs.add(d.contentDesc);
                } else if (descendantDesc == null) {
                    descendantDesc = d.contentDesc;
                    descendantDescIndex = j;
                }
            }
            if (node.text.isEmpty() && descendantDesc != null && !keptDescs.contains(descendantDesc)) {
                node.contentDesc = descendantDesc;
                node.labelFrom = nodes.get(descendantDescIndex);
            }
        }

        // **フィルタの基準はアクティブウィンドウの根**(従来どおり。screen 計算のフォールバックに使う)。
        // ここを display に替えると「画面の大半を覆う容器を落とす」0.85 の意味が変わり、
        // ダイアログの中身の出方が動く
        Rect window = activeWindowBounds;
        // **報告する screen は display**(2026-08-06 の探索で外した)。ウィンドウの根をそのまま
        // 返していたため、ダイアログが出ている間 `screen` が 1080x2424 ではなく
        // ダイアログの DecorView(実測 1024x427 / 735x386)になり、**同じ応答に入っている
        // 要素座標(y=1342 等)が screen をはみ出す**自己矛盾した木を返していた。
        // ホスト側の実害はもう1つある: BridgeRouter はこれを lastScreen として覚え、
        // **既定の全画面スワイプとピンチの座標をここから作る**ので、ダイアログを撮った直後の
        // swipe が画面上部の狭い帯を払うことになる
        Rect screen = displayBounds(context, window);

        // **0.85 の「画面の大半を覆う」判定はウィンドウごと**(node.ownerWindowBounds)に掛ける ——
        // アクティブウィンドウの基準のままだと、ポップアップの中身(そのポップアップ内では
        // ほぼ全面を占めるのが普通)を常に除外してしまう
        List<UINode> included = new ArrayList<>();
        for (UINode node : nodes) {
            if (shouldInclude(node, node.ownerWindowBounds)) included.add(node);
        }
        List<UINode> kept = included.size() <= maxElements
                ? included : selectByPriority(included, maxElements);
        int truncated = included.size() - kept.size();
        assignKeptDepth(nodes, kept);

        JSONArray elements = new JSONArray();
        Map<Integer, double[]> centers = new HashMap<>();
        Map<Integer, String> ids = new HashMap<>();
        Map<Integer, String> types = new HashMap<>();
        Map<Integer, Integer> virtualIds = new HashMap<>();
        Map<Integer, Integer> hostKeys = new HashMap<>();
        Map<Integer, TouchTargetCheck.Target> targets = new HashMap<>();
        Map<String, Integer> idCounts = new HashMap<>();
        for (UINode node : included) {
            String shortId = shortResourceId(node.resourceID);
            if (shortId != null) idCounts.put(shortId, idCounts.containsKey(shortId) ? idCounts.get(shortId) + 1 : 1);
        }
        for (UINode node : kept) {
            int ref = elements.length() + 1;
            centers.put(ref, new double[]{node.bounds.exactCenterX(), node.bounds.exactCenterY()});
            String shortId = shortResourceId(node.resourceID);
            if (shortId != null) ids.put(ref, shortId);
            types.put(ref, mappedType(node));
            targets.put(ref, touchTarget(node, shortId, shortId == null || idCounts.get(shortId) > 1));
            if (node.virtualId >= 0 && node.virtualId <= 65535) {
                virtualIds.put(ref, node.virtualId);
                hostKeys.put(ref, node.renderHostNode != null ? node.renderHostNode.z : -1);
            }
            elements.put(makeInfo(node, ref));
        }

        // WebView 内の画面外ノード(スクロールヒント)。ホストのスクロール探索が
        // 「目的の要素がどの方向・何 px 先か」を事前に知り、盲目的スワイプを長距離ドラッグに
        // 置き換えるために使う(StepExecutor.offscreenJump)。実座標は
        // 下方向 = (bounds.top 実 / unclippedBottom 実)、上方向 = (unclippedTop 実 / bounds.bottom 実)。
        // **通常の elements には決して混ぜない**(見えない要素へ exist/tap が当たる)
        JSONArray offscreen = new JSONArray();
        for (UINode node : nodes) {
            if (!node.offscreen || offscreen.length() >= MAX_ELEMENTS) continue;
            int realTop = node.unclippedTop != Integer.MIN_VALUE ? node.unclippedTop : node.bounds.top;
            int realBottom = node.unclippedBottom != Integer.MIN_VALUE ? node.unclippedBottom : node.bounds.bottom;
            if (realBottom <= realTop) continue;   // 実座標を復元できないノードはヒントにしない
            Rect real = new Rect(node.bounds.left, realTop, node.bounds.right, realBottom);
            Rect saved = node.bounds;
            node.bounds = real;
            JSONObject info = makeInfo(node, 0);   // ref=0: タップ対象にならない(座標表にも入れない)
            node.bounds = saved;
            offscreen.put(info);
        }

        String pkg = root.getPackageName() == null ? null : root.getPackageName().toString();
        JSONObject response = new JSONObject();
        if (pkg != null) response.put("sessionBundleID", pkg);
        response.put("screen", rectJSON(screen));
        response.put("elements", elements);
        response.put("truncatedCount", truncated);
        response.put("safeAreaTop", safeAreaTopJSON(context));
        if (offscreen.length() > 0) response.put("offscreen", offscreen);
        WindowRects hidden = hiddenWindowRects(context, ua, root.getWindowId());
        if (hidden.keyboard != null) response.put("keyboardFrame", rectJSON(hidden.keyboard));
        // 木の根の窓の枠(根と同じ id の窓だけ = 読みの間に窓が替わっても木と食い違わない)。無ければ根ノードの枠で代える(どちらも空なら省略 = 申告なし)
        Rect activeFrame = hidden.active != null ? hidden.active : activeWindowBounds;
        if (!activeFrame.isEmpty()) response.put("activeWindowFrame", rectJSON(activeFrame));
        if (!hidden.overlays.isEmpty()) {
            JSONArray overlayFrames = new JSONArray();
            for (Rect overlay : hidden.overlays) overlayFrames.put(rectJSON(overlay));
            response.put("overlayWindowFrames", overlayFrames);
        }
        if (!hidden.systemWindows.isEmpty()) response.put("systemWindows", systemWindowsJSON(context, hidden.systemWindows));
        // 読みの最後に確かめる(読み始めの rootSettledAmongWindows だけでは、読みの最中に消えた窓を通す)
        if (!isRootListedAmongWindows(ua, root)) throw new RootLeftDuringRead();
        return new Result(response.toString(), centers, ids, types, virtualIds, hostKeys, pkg, screen, targets);
    }

    /** 撃つ直前の確かめの控え。名前を借りた要素の自分の文字は借りる前(空)で比べる */
    private static TouchTargetCheck.Target touchTarget(UINode node, String shortId, boolean sharedId) {
        UINode from = node.labelFrom;
        return new TouchTargetCheck.Target(node.source, node.bounds, shortId,
                from == null ? node.text : "", from == null ? node.contentDesc : "",
                sharedId && !node.editable,
                from == null ? null : from.source, from == null ? null : from.text, from == null ? null : from.contentDesc);
    }

    /** ヒント表示中の text は値ではないので空 */
    static String shownText(AccessibilityNodeInfo node) {
        return node.isShowingHintText() ? "" : charSeq(node.getText());
    }

    /**
     * 木に出ないウィンドウの矩形。**木の根は `getRootInActiveWindow()` の1枚だけ**なので、
     * アクティブウィンドウ以外はどれも `elements` に1つも載らない —— ホストはここで申告された
     * 矩形でしか「要素が覆われているか」を判定できない。
     *
     * 元は IME だけを申告していた(2026-08-08 Google マップで無警告タップ漏れを実害確認)。
     * **同じ失敗は IME 以外の別ウィンドウ全部にあった**(2026-08-28・実機 Pixel 4a の Chrome で
     * 実害確認): テキスト選択のフローティングツールバー(Copy/Share/Select all)が段落の中心を
     * 覆っている状態で ref タップが無警告の "done" を返し、実際には「Select all」に当たった。
     *
     * **数えるのは TYPE_APPLICATION だけ**(実測で決めた境界):
     *  - TYPE_INPUT_METHOD は `keyboard` が持つ(実効矩形を chrome で広げる専用の扱いがある)
     *  - TYPE_SYSTEM は**ステータスバー / ナビゲーションバーが常設で入る**ので overlays には入れず、
     *    `systemWindows` に手前の窓の触れる範囲をそのまま送る(バーと浮いた窓を分けるのはホストの
     *    `FloatingSystemWindows`。通知・クリップボードの小窓・SYSTEM_ALERT_WINDOW の窓がここに入る)
     *  - TYPE_ACCESSIBILITY_OVERLAY は検査基盤自身なので数えない
     *
     * **手前に居ることを layer で確かめる**(アクティブより奥のウィンドウは覆っていない)。
     * アクティブが1枚も無ければ何も申告しない = 従来動作へ縮退する。
     *
     * getWindows() は BridgeRouter コンストラクタで FLAG_RETRIEVE_INTERACTIVE_WINDOWS を
     * 立てないと常に空を返す。取れない(空/例外)場合は黙って空 = レスポンスから省略する。
     */
    static final class WindowRects {
        Rect keyboard;
        /** 木の根の窓(`getWindowId` が一致する窓)の枠。見つからなければ null */
        Rect active;
        final List<Rect> overlays = new ArrayList<>();
        /** アプリの窓より手前の TYPE_SYSTEM の窓ごとの触れる範囲(常設のバーを含む) */
        final List<List<Rect>> systemWindows = new ArrayList<>();
    }

    /** 1応答で申告するオーバーレイの上限。**件数を絞るのは応答を膨らませないため**で、
     *  超える画面は実測で1つも無い(溢れたら黙って落とす = 従来動作) */
    static final int MAX_OVERLAY_WINDOWS = 8;

    /** 1つの窓の region を分けた矩形の上限(実測のクリップボードの小窓は2) */
    static final int MAX_RECTS_PER_WINDOW = 8;

    /** 窓の触れる範囲。region が読めない(API 33 未満)なら外接の枠 */
    private static List<Rect> touchableRects(AccessibilityWindowInfo window, Rect bounds) {
        List<Rect> rects = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33) {
            android.graphics.Region region = new android.graphics.Region();
            window.getRegionInScreen(region);
            android.graphics.RegionIterator it = new android.graphics.RegionIterator(region);
            Rect rect = new Rect();
            while (rects.size() < MAX_RECTS_PER_WINDOW && it.next(rect)) rects.add(new Rect(rect));
        } else {
            rects.add(bounds);
        }
        return rects;
    }

    /** `{barInsets?, windows}`(ホストの `SystemWindowReport`)。帯の太さは API 30 未満・読めないときは省略 */
    private static JSONObject systemWindowsJSON(Context context, List<List<Rect>> windows) throws JSONException {
        JSONObject out = new JSONObject();
        try {
            if (context != null && Build.VERSION.SDK_INT >= 30) {
                WindowManager wm = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
                if (wm != null) {
                    android.graphics.Insets bars = wm.getMaximumWindowMetrics().getWindowInsets()
                            .getInsetsIgnoringVisibility(android.view.WindowInsets.Type.systemBars()
                                    | android.view.WindowInsets.Type.displayCutout());
                    JSONObject insets = new JSONObject();
                    insets.put("left", bars.left);
                    insets.put("top", bars.top);
                    insets.put("right", bars.right);
                    insets.put("bottom", bars.bottom);
                    out.put("barInsets", insets);
                }
            }
        } catch (RuntimeException ignored) {
            // 読めなければ省略(ホストは画面の端いっぱいの形だけで分ける)
        }
        JSONArray list = new JSONArray();
        for (List<Rect> window : windows) {
            JSONArray rects = new JSONArray();
            for (Rect rect : window) rects.put(rectJSON(rect));
            list.put(rects);
        }
        out.put("windows", list);
        return out;
    }

    /**
     * キーボードの窓の枠。フローティングのキーボードは「浮いた面 + 画面の下端の操作帯」の離れた矩形で触れる範囲を申告し、外接の枠
     * (getBoundsInScreen)は画面の幅いっぱい・下端までになる(Pixel Tablet の Gboard で実測。覆われていない要素を「キーボードの下」と扱い
     * 戻るキーで閉じた)。操作帯(下端のシステムバーの高さに収まる矩形)を除いた残りが窓より狭いときだけ、その外接にする。
     * 下付きのキーボード(残りが窓の幅いっぱい)・API 33 未満・矩形が上限に達して全部を読めていない窓は従来どおり窓の枠
     */
    private static Rect keyboardRect(Context context, AccessibilityWindowInfo window, Rect bounds) {
        if (Build.VERSION.SDK_INT < 33 || context == null) return bounds;
        List<Rect> rects = touchableRects(window, bounds);
        if (rects.size() >= MAX_RECTS_PER_WINDOW) return bounds;
        try {
            WindowManager wm = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
            if (wm == null) return bounds;
            android.view.WindowMetrics metrics = wm.getMaximumWindowMetrics();
            int barTop = metrics.getBounds().bottom - metrics.getWindowInsets()
                    .getInsetsIgnoringVisibility(android.view.WindowInsets.Type.systemBars()).bottom;
            Rect floating = new Rect();
            for (Rect rect : rects) {
                if (rect.top < barTop) floating.union(rect);
            }
            return floating.isEmpty() || floating.width() >= bounds.width() ? bounds : floating;
        } catch (RuntimeException ignored) {
            return bounds;
        }
    }

    private static WindowRects hiddenWindowRects(Context context, UiAutomation ua, int rootWindowId) {
        WindowRects out = new WindowRects();
        try {
            List<AccessibilityWindowInfo> windows = ua.getWindows();
            if (windows == null) return out;
            boolean haveActive = false;
            int activeLayer = Integer.MIN_VALUE;
            for (AccessibilityWindowInfo window : windows) {
                if (window == null || !window.isActive()) continue;
                haveActive = true;
                activeLayer = Math.max(activeLayer, window.getLayer());
            }
            for (AccessibilityWindowInfo window : windows) {
                if (window == null) continue;
                Rect bounds = new Rect();
                window.getBoundsInScreen(bounds);
                if (bounds.isEmpty()) continue;
                if (rootWindowId != -1 && window.getId() == rootWindowId) out.active = bounds;
                int type = window.getType();
                if (type == AccessibilityWindowInfo.TYPE_INPUT_METHOD) {
                    if (out.keyboard == null) out.keyboard = keyboardRect(context, window, bounds);
                    continue;
                }
                if (!haveActive || window.isActive() || window.getLayer() <= activeLayer) continue;
                if (type == AccessibilityWindowInfo.TYPE_SYSTEM) {
                    if (out.systemWindows.size() < MAX_OVERLAY_WINDOWS) out.systemWindows.add(touchableRects(window, bounds));
                    continue;
                }
                if (type != AccessibilityWindowInfo.TYPE_APPLICATION) continue;
                if (out.overlays.size() >= MAX_OVERLAY_WINDOWS) continue;
                out.overlays.add(bounds);
            }
        } catch (RuntimeException ignored) {
            // a11y サービス切断中などで getWindows が使えない環境では省略
        }
        return out;
    }

    /**
     * `#inOverlayWindow` で要素を出す対象ウィンドウ。**手前判定(layer)は hiddenWindowRects の
     * overlayWindowFrames と同じ基準**(TYPE_APPLICATION・アクティブより奥ではない。片方だけ変えない)。
     * こちらは要素の木を実際に読むので、**さらにアプリ本体と同じ package のウィンドウだけ**に絞る
     * (他アプリ・システムの木を要素として出さない)。layer 昇順(手前になるほど後ろ)で返す ——
     * build はこの並び順をそのままウィンドウランクにする = 手前のウィンドウほど z が大きくなる。
     * activePackage が null、または getWindows が使えない環境では空
     */
    private static List<AccessibilityWindowInfo> overlayWindowsForElements(UiAutomation ua,
                                                                            String activePackage) {
        List<AccessibilityWindowInfo> result = new ArrayList<>();
        if (activePackage == null) return result;
        try {
            List<AccessibilityWindowInfo> windows = ua.getWindows();
            if (windows == null) return result;
            boolean haveActive = false;
            int activeLayer = Integer.MIN_VALUE;
            for (AccessibilityWindowInfo window : windows) {
                if (window == null || !window.isActive()) continue;
                haveActive = true;
                activeLayer = Math.max(activeLayer, window.getLayer());
            }
            if (!haveActive) return result;
            for (AccessibilityWindowInfo window : windows) {
                if (window == null) continue;
                if (window.getType() != AccessibilityWindowInfo.TYPE_APPLICATION) continue;
                if (window.isActive() || window.getLayer() <= activeLayer) continue;
                AccessibilityNodeInfo overlayRoot = window.getRoot();
                if (overlayRoot == null) continue;
                CharSequence overlayPkg = overlayRoot.getPackageName();
                if (overlayPkg == null || !activePackage.contentEquals(overlayPkg)) continue;
                if (result.size() >= MAX_OVERLAY_WINDOWS) continue;
                result.add(window);
            }
        } catch (RuntimeException ignored) {
            // a11y サービス切断中などで getWindows が使えない環境では省略(hiddenWindowRects と同じ)
        }
        java.util.Collections.sort(result, new java.util.Comparator<AccessibilityWindowInfo>() {
            @Override public int compare(AccessibilityWindowInfo a, AccessibilityWindowInfo b) {
                return Integer.compare(a.getLayer(), b.getLayer());
            }
        });
        return result;
    }

    /**
     * 自分は「見えない」と申告するのに、見えるつまみ(仮想の子)を持つスライダーの本体か。Material Components 1.13 の
     * BaseSlider は本体に必ず setVisibleToUser(false) を立てる(子は ExploreByTouchHelper が自分の見え方を申告する)。
     * **スライダーの役割に限る** = 全ノードで子まで見に行くと、画面の外のページや WebView まで読む
     */
    private static boolean isHiddenSliderHost(AccessibilityNodeInfo node) {
        if (!"android.widget.SeekBar".contentEquals(charSeq(node.getClassName()))) return false;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child != null && child.isVisibleToUser()) return true;
        }
        return false;
    }

    /** preorder 走査。不可視ノードはサブツリーごと除外(uiautomator dump と同じ)。
     *  parentZPath の先頭はウィンドウランク(0=アクティブウィンドウ・1以降=手前のポップアップ。
     *  build 参照)で、再帰全体を通して不変 */
    private static void collect(AccessibilityNodeInfo node, int depth, List<UINode> out,
                                boolean insideWebView, boolean forceRefresh, int[] parentZPath, int siblingIndex,
                                UINode realAncestor) {
        if (node == null) return;

        // a11y ノードはキャッシュ供給で古い値を返し続ける(Chromium は DOM 変更のイベントを
        // 遅れて出す。interop 埋め込みで実測 4〜8 秒)。**既定は WebView 内だけ** refresh() する
        // — 全ノードに広げると snapshot 1回あたり約 +65ms 増え、View/XML SUT(ノード数が多い)の
        // scenario sum が +43% になると実測済み(2026-08-01、E2E-Android 208.3s→297.3s)。
        // forceRefresh は呼び出し側(BridgeRouter.handleSnapshot、クエリ `refresh=1`)が
        // 検証タイムアウト直前の1回だけ明示的に要求するときの逃げ道。
        // **順序が要**: isVisibleToUser() 自体が古いと、実際は見えているノードがサブツリーごと
        // 消える。getChildCount()/getChild() も refresh 後の子リストを読む必要がある。
        // 無効ノードの refresh() は false を返すだけで例外は投げないので戻り値は見ない。
        if (insideWebView || forceRefresh) node.refresh();
        if (!node.isVisibleToUser() && !isHiddenSliderHost(node)) return;

        UINode n = new UINode();
        n.className = charSeq(node.getClassName());
        // WebView は「実 View + Chromium の仮想ルート」の2段で出る(2026-07-29 実測)。
        // 外側だけ残さないと `.webView[1]` がどちらを指すか読めなくなる
        boolean isWebView = n.className.equals("android.webkit.WebView");
        n.nestedWebView = isWebView && insideWebView;
        n.source = node;
        // ヒント表示中の text は値ではない → placeholder として別枠で返す(iOS と同じ意味論)
        n.text = shownText(node);
        n.hint = charSeq(node.getHintText());
        n.contentDesc = charSeq(node.getContentDescription());
        n.resourceID = node.getViewIdResourceName() == null ? "" : node.getViewIdResourceName();
        n.clickable = node.isClickable();
        n.checkable = node.isCheckable();
        n.checked = node.isChecked();
        n.selected = node.isSelected();
        n.focused = node.isFocused();
        n.scrollable = node.isScrollable();
        if (n.scrollable) {
            n.scrollActions = scrollActionNames(node);
            int axis = BridgeRouter.snapshotScrollAxis(node);
            if (axis != 0) n.scrollAxis = axis == 1 ? "vertical" : "horizontal";
        }
        n.stateActions = stateActionNames(node);
        AccessibilityNodeInfo.RangeInfo range = node.getRangeInfo();
        if (range != null) {
            n.hasRange = true;
            n.rangeCurrent = range.getCurrent();
            n.rangeMin = range.getMin();
            n.rangeMax = range.getMax();
        }

        n.enabled = node.isEnabled();
        n.editable = node.isEditable();
        n.password = node.isPassword();
        if (n.className.equals(NUMBER_PICKER_CLASS)) n.pickerValue = numberPickerValue(node);
        n.chromeRole = chromeRole(node);
        if (insideWebView) {
            android.os.Bundle extras = node.getExtras();
            if (extras != null) {
                Object off = extras.get("AccessibilityNodeInfo.offscreen");
                n.offscreen = Boolean.TRUE.equals(off);
                Object top = extras.get("AccessibilityNodeInfo.unclippedTop");
                Object bottom = extras.get("AccessibilityNodeInfo.unclippedBottom");
                if (top instanceof Integer) n.unclippedTop = (Integer) top;
                if (bottom instanceof Integer) n.unclippedBottom = (Integer) bottom;
            }
        }
        node.getBoundsInScreen(n.bounds);
        n.depth = depth;
        n.renderer = rendererOf(node);
        if ("virtual".equals(n.renderer)) {
            n.renderHostNode = realAncestor;
            n.virtualId = virtualIdOf(node);
        }
        // 描画順が同じ兄弟(仮想の要素は全部同じ)は木の順で決めるので、兄弟の添字を組で持つ
        int[] zPath = new int[parentZPath.length + 2];
        System.arraycopy(parentZPath, 0, zPath, 0, parentZPath.length);
        zPath[parentZPath.length] = node.getDrawingOrder();
        zPath[parentZPath.length + 1] = siblingIndex;
        n.zPath = zPath;
        out.add(n);

        UINode childRealAncestor = "view".equals(n.renderer) ? n : realAncestor;
        for (int i = 0; i < node.getChildCount(); i++) {
            collect(node.getChild(i), depth + 1, out, insideWebView || isWebView, forceRefresh,
                    zPath, i, childRealAncestor);
        }
    }

    // 出どころの申告(DR-230)。getSourceNodeId は隠し API の反射で、供給時の hidden_api_policy=1
    // (AndroidBridge.swift)が前提。取れなければ全要素で renderer を出さない(省略 = 測っていない)
    private static java.lang.reflect.Method sourceNodeIdMethod;
    private static boolean sourceNodeIdTried;

    private static synchronized java.lang.reflect.Method sourceNodeIdMethod() {
        if (!sourceNodeIdTried) {
            sourceNodeIdTried = true;
            try {
                java.lang.reflect.Method m = AccessibilityNodeInfo.class.getDeclaredMethod("getSourceNodeId");
                m.setAccessible(true);
                sourceNodeIdMethod = m;
            } catch (Throwable ignored) {
                sourceNodeIdMethod = null;
            }
        }
        return sourceNodeIdMethod;
    }

    private static int virtualIdOf(AccessibilityNodeInfo node) {
        java.lang.reflect.Method m = sourceNodeIdMethod();
        if (m == null) return -1;
        try {
            return (int) (((Long) m.invoke(node)).longValue() >>> 32);
        } catch (Throwable ignored) {
            return -1;
        }
    }

    /** 仮想 id(sourceNodeId の上位 32bit)が -1 = 実体の View。仮想は extras / availableExtraData で compose・web を見分ける */
    private static String rendererOf(AccessibilityNodeInfo node) {
        java.lang.reflect.Method m = sourceNodeIdMethod();
        if (m == null) return null;
        try {
            long id = ((Long) m.invoke(node)).longValue();
            if ((int) (id >>> 32) == -1) return "view";
            List<String> extra = node.getAvailableExtraData();
            if (extra != null && extra.contains("androidx.compose.ui.semantics.id")) return "compose";
            android.os.Bundle extras = node.getExtras();
            if (extras != null) {
                for (String key : extras.keySet()) {
                    if (key.startsWith("AccessibilityNodeInfo.unclipped") || key.equals(EXTRA_CHROME_ROLE)) return "web";
                }
            }
            return "virtual";
        } catch (Throwable ignored) {
            return null;
        }
    }

    static final String NUMBER_PICKER_CLASS = "android.widget.NumberPicker";

    /**
     * NumberPicker の今の値 = 直下の EditText の文字(時と分のホイールは同じ resource-id `numberpicker_input` を持つので、
     * id では引かず親の NumberPicker から読む)。読めない・空は空文字。上下のボタン(`button "13"`)は隣の行の文字で値ではない。
     * 呼び手は先に node.refresh() して戻り値を見ること(キャッシュ供給で古い値を返し続ける。.claude/rules/android.md)
     */
    /** NumberPicker の中の入力欄(EditText)。無ければ null(numberPickerValue と同じ見つけ方) */
    static AccessibilityNodeInfo numberPickerInput(AccessibilityNodeInfo picker) {
        for (int i = 0; i < picker.getChildCount(); i++) {
            AccessibilityNodeInfo child = picker.getChild(i);
            if (child != null && "android.widget.EditText".contentEquals(charSeq(child.getClassName()))) return child;
        }
        return null;
    }

    static String numberPickerValue(AccessibilityNodeInfo picker) {
        for (int i = 0; i < picker.getChildCount(); i++) {
            AccessibilityNodeInfo child = picker.getChild(i);
            if (child == null) continue;
            if ("android.widget.EditText".contentEquals(charSeq(child.getClassName()))) {
                // 取り直せていない(false)読みは古い値なので読まない
                if (!child.refresh()) return "";
                return charSeq(child.getText());
            }
        }
        return "";
    }

    static String charSeq(CharSequence cs) {
        return cs == null ? "" : cs.toString();
    }

    /** scrollActionNames が name 配列と同じ並びで引く AccessibilityAction(id 一致で contains 判定) */
    private static final AccessibilityNodeInfo.AccessibilityAction[] SCROLL_ACTIONS = {
        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_UP,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT,
    };
    private static final String[] SCROLL_ACTION_NAMES = {"backward", "forward", "up", "down", "left", "right"};

    private static final AccessibilityNodeInfo.AccessibilityAction[] STATE_ACTIONS = {
        AccessibilityNodeInfo.AccessibilityAction.ACTION_EXPAND,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_COLLAPSE,
        AccessibilityNodeInfo.AccessibilityAction.ACTION_DISMISS,
    };
    private static final String[] STATE_ACTION_NAMES = {"expand", "collapse", "dismiss"};

    /** STATE_ACTIONS のうちノードが持つものの名前。無ければ null(JSON は省略) */
    private static List<String> stateActionNames(AccessibilityNodeInfo node) {
        List<AccessibilityNodeInfo.AccessibilityAction> actions = node.getActionList();
        List<String> names = null;
        for (int i = 0; i < STATE_ACTIONS.length; i++) {
            if (!actions.contains(STATE_ACTIONS[i])) continue;
            if (names == null) names = new ArrayList<>();
            names.add(STATE_ACTION_NAMES[i]);
        }
        return names;
    }

    /**
     * scrollable な容器がこの瞬間に申告しているスクロール系アクションだけを名前で返す
     * (BridgeDTO.ElementInfo.scrollActions 参照。Compose / RecyclerView とも既に端まで動かせない
     * 方向のアクションを申告リストから外す)。minSdk 26 なので API23 の方向つきアクションは常に使える
     */
    private static List<String> scrollActionNames(AccessibilityNodeInfo node) {
        List<AccessibilityNodeInfo.AccessibilityAction> actions = node.getActionList();
        List<String> names = new ArrayList<>();
        for (int i = 0; i < SCROLL_ACTIONS.length; i++) {
            if (actions.contains(SCROLL_ACTIONS[i])) names.add(SCROLL_ACTION_NAMES[i]);
        }
        return names;
    }

    /**
     * WebView 内ノードだけが持つ Blink のロール名(Chromium が extras に載せる)。
     * **roleDescription は端末ロケールで訳される**ので使わない(フリートのロケール差でシナリオが
     * 壊れる)。こちらは "link" / "heading" 等の非ローカライズ値。web 以外のノードでは空。
     */
    private static final String EXTRA_CHROME_ROLE = "AccessibilityNodeInfo.chromeRole";

    private static String chromeRole(AccessibilityNodeInfo node) {
        android.os.Bundle extras = node.getExtras();
        return extras == null ? "" : charSeq(extras.getCharSequence(EXTRA_CHROME_ROLE));
    }

    /**
     * zPath を辞書式に並べて 0 起点の通し番号 `z` を振る(大きいほど手前)。
     * **出力の並び(preorder)は変えない** —— `RefGuard.lineage` が preorder+depth で
     * ツリーを復元するので、並べ替えるとそちらが壊れる。順位だけを別フィールドで持つ。
     * 辞書式でよいのは塗り順がまさにそれだから: 親を塗ってから子を描画順に、を再帰する
     * = 祖先は必ず先、同じ親なら drawingOrder の小さい枝が先(同じ値なら木で前の枝が先)。
     */
    private static void assignPaintOrder(List<UINode> nodes) {
        List<UINode> sorted = new java.util.ArrayList<>(nodes);
        java.util.Collections.sort(sorted, new java.util.Comparator<UINode>() {
            @Override public int compare(UINode a, UINode b) {
                int n = Math.min(a.zPath.length, b.zPath.length);
                for (int i = 0; i < n; i++) {
                    if (a.zPath[i] != b.zPath[i]) return a.zPath[i] < b.zPath[i] ? -1 : 1;
                }
                return Integer.compare(a.zPath.length, b.zPath.length);
            }
        });
        for (int i = 0; i < sorted.size(); i++) sorted.get(i).z = i;
    }

    /** pre-order なので「次のノードの depth が自分より深い」= 子を持つ */
    private static void markChildren(List<UINode> nodes) {
        for (int i = 0; i < nodes.size(); i++) {
            UINode node = nodes.get(i);
            node.hasChildren = i + 1 < nodes.size() && nodes.get(i + 1).depth > node.depth;
        }
    }

    /**
     * Compose(CMP / Android の ComposeView)は Role.Button 等を **同一 bounds の無名子ノード**
     * (className=android.widget.Button・text/id 無し・clickable=false)として出し、testTag が付いた
     * 当の clickable ノードは android.view.View のままにする。そのままだと既定分岐に落ちて `Cell` に
     * なり、iOS(AX trait で Button になる)と型が食い違う。ここで子の役割を親へ引き上げて揃える。
     * 2026-07-26 に E2EApp(CMP)と E2EAppAndroid(ComposeView)の実スナップショットで確認。
     *
     * **矩形の完全一致を条件にしてはいけない**(2026-08-06 に実測して緩めた): 見切れると
     * 親とマーカー子が**独立にクリップされる**。一致条件では引き上げに失敗し、
     * **同じ Composable が可視状態によって Button と Clickable を行き来していた**
     * (`.button` の型セレクタがスクロール位置で落ちる)。実測した3形はどれも食い違う:
     *
     * | 見切れ方 | 親 | マーカー子 |
     * |---|---|---|
     * | 右端(`#tag_04`) | `(987,1972)-(1080,2119)` | `(987,1972)-(1038,2119)`(子が狭い) |
     * | 下端(`#btn_scroll_top`) | `(42,378)-(278,441)` | `(42,378)-(278,504)`(**子のほうが大きい**) |
     * | 上端(`#row_07`) | `(42,441)-(1038,559)` | `(42,504)-(1038,559)`(原点が違う) |
     *
     * 「子は親に内包される」も「原点は動かない」も成り立たない。**成り立つのは辺の共有**で、
     * 3形とも4辺のうち3辺が一致する(切れていない側は必ず一致する)。角で切れれば2辺なので
     * しきい値は2。装飾(行の中のアイコン等)は0〜1辺しか一致しない —— ここを緩めすぎると
     * **リスト行が Image になる**ので、面積比(3倍以内)も併せて要求する。
     */
    private static void adoptRoleFromMarkerChildren(List<UINode> nodes) {
        for (int i = 0; i < nodes.size(); i++) {
            UINode node = nodes.get(i);
            if (!node.clickable || !isGenericContainer(node.className)) continue;
            for (int j = i + 1; j < nodes.size() && nodes.get(j).depth > node.depth; j++) {
                UINode child = nodes.get(j);
                // マーカーの条件: 親と同じ矩形(見切れ許容)・名前を持たない・自身は操作対象でない
                if (!looksLikeRoleMarker(child.bounds, node.bounds)) continue;
                if (!child.text.isEmpty() || !child.contentDesc.isEmpty()
                        || !child.resourceID.isEmpty() || child.clickable) continue;
                if (isGenericContainer(child.className)) continue;
                node.roleClassName = child.className;
                break;
            }
        }
    }

    private static boolean isInputType(String type) {
        return type.equals("TextField") || type.equals("SecureTextField");
    }

    /** 役割マーカーの矩形条件: 4辺のうち2辺以上が一致し、面積が3倍以内(独立クリップの許容) */
    private static boolean looksLikeRoleMarker(Rect child, Rect parent) {
        int sharedEdges = (child.left == parent.left ? 1 : 0)
                + (child.top == parent.top ? 1 : 0)
                + (child.right == parent.right ? 1 : 0)
                + (child.bottom == parent.bottom ? 1 : 0);
        if (sharedEdges < 2) return false;
        long childArea = (long) child.width() * child.height();
        long parentArea = (long) parent.width() * parent.height();
        if (childArea <= 0 || parentArea <= 0) return false;
        return Math.min(childArea, parentArea) * 3 >= Math.max(childArea, parentArea);
    }

    /** 役割を持たない汎用コンテナ(Compose/Flutter が canvas 描画で使う)か */
    private static boolean isGenericContainer(String className) {
        return className.equals("android.view.View") || className.equals("android.view.ViewGroup")
                || className.endsWith("Layout") || className.isEmpty();
    }

    /**
     * MAX_ELEMENTS 超過時に優先度の低いノードから間引く。**preorder 順は維持する**
     * (RefGuard.lineage が preorder+depth からツリーを復元し、ref の大小を z-order の
     * 代理に使うため。並べ替え厳禁)。
     * tier0(clickable/checkable/scrollable/編集可能なテキスト欄) → tier1(非空白の
     * text/contentDesc か resourceID を持つ) → tier2(それ以外)の順に、**tier2 から**
     * 全部捨ててもまだ超過するなら tier1、それでも超過するなら tier0 を捨てる。
     * 同一 tier 内では preorder の後ろから捨てる(先頭寄りの要素を優先して残す)。
     */
    private static List<UINode> selectByPriority(List<UINode> included, int max) {
        int n = included.size();
        boolean[] keep = new boolean[n];
        java.util.Arrays.fill(keep, true);
        int remaining = n;
        for (int tier = 2; tier >= 0 && remaining > max; tier--) {
            for (int i = n - 1; i >= 0 && remaining > max; i--) {
                // scrollable は間引かない(落とすと scrollFrame の解決と容器推定が退化する。Swift 側 BridgeSnapshotThinning と同じ規則。数個なので max を僅かに超えてよい)
                if (!keep[i] || included.get(i).scrollable || priorityTier(included.get(i)) != tier) continue;
                keep[i] = false;
                remaining--;
            }
        }
        List<UINode> kept = new ArrayList<>(Math.min(max, n));
        for (int i = 0; i < n; i++) {
            if (keep[i]) kept.add(included.get(i));
        }
        return kept;
    }

    /**
     * 0=高優先(残す) .. 2=低優先(先に捨てる)。tier0/1 の条件は shouldInclude と別軸。
     * **正は Swift 側の BridgeSnapshotThinning**(Sources/FTCore/BridgeDTO.swift)。
     * あちらは iOS 専用に tier3(同一 id が20件以上の非スクロール装飾群)を持つが、
     * コーパス14本の実測で Android は1画面も発火しなかったので写していない。
     */
    private static int priorityTier(UINode node) {
        if (node.clickable || node.checkable || node.scrollable) return 0;
        String type = mappedType(node);
        if (type.equals("TextField") || type.equals("SecureTextField") || type.equals("Slider")) return 0;
        boolean hasText = !node.text.trim().isEmpty() || !node.contentDesc.trim().isEmpty();
        if (hasText || !node.resourceID.isEmpty()) return 1;
        return 2;
    }

    // MARK: - フィルタと変換(AndroidDriver.shouldInclude / makeInfo / mappedType の移植)

    private static boolean shouldInclude(UINode node, Rect screen) {
        if (node.bounds.width() < 2 || node.bounds.height() < 2) return false;
        if (node.nestedWebView) return false;
        // 画面外ノードは通常要素にしない(exist/tap が見えない要素に当たる)。
        // 現状もクランプで高さが負になり偶然落ちるが、Chromium の挙動依存なので明示する
        if (node.offscreen) return false;

        String type = mappedType(node);
        // **スクロールできる容器は id が無くても・画面の大半を覆っていても残す**(M9): 落とすと
        // `scrollable` の申告が木から消え、scrollFrame の候補にも容器推定にも使えない。
        // 全画面のリストは普通の形(iOS の全画面 scrollView と同じ扱い)
        if (node.scrollable) return true;
        // 画面の大半を覆うコンテナは除外(FM の誤タップ誘発対策)。WebView は全画面が普通で、
        // かつスコープ起点として要るので対象外にする
        if (!node.clickable && screen.width() > 0 && !type.equals("WebView")) {
            double ratio = (double) (node.bounds.width() * node.bounds.height())
                    / ((double) screen.width() * screen.height());
            if (ratio > 0.85) return false;
        }

        boolean hasText = !node.text.isEmpty() || !node.contentDesc.isEmpty() || !node.resourceID.isEmpty();
        // **選択中のノードは必ず残す**(2026-08-07 実測): Android は選択中のタブから
        // clickable を落とす。そのノードが resource-id もテキストも持たないと、下の default
        // 分岐で捨てられて**木から丸ごと消える**。実害は Google マップの経路プランナーで、
        // 移動手段タブを切り替えると**選んだ側だけが消え**、今どれが選ばれているのか
        // エージェントから読めなくなっていた(下部ナビが無事なのは id を持つから)。
        // `selected` は checked へ OR して出しているので、残れば状態も読める
        if (node.clickable || node.checkable || node.selected) return true;
        switch (type) {
            case "TextField":
            case "SecureTextField":
                return true;
            // WebView コンテナは resource-id を持たない(レイアウトで付けても a11y ノードには
            // 出ない。2026-07-29 実測)。既定分岐だと落ちてスコープ起点にできないので明示的に残す
            case "WebView":
                return true;
            case "PickerWheel":
                return true;
            case "StaticText":
            case "Image":
                return hasText;
            // 名前のある Slider は id が無くても残す。RN のボトムシートの面は SeekBar「Bottom Sheet」として a11y に出るが
            // id が無く落ちていた = 見出しの帯の下の行を覆う面が木に無く、覆いを名指せなかった(実測 2026-11 E2EY-RN の半分のシート:
            // [0,1638][1280,2784]。生の木 uiautomator dump にはある)
            // 範囲を持つ Slider は名前も id も無くても残す: Compose は子を持つつまみの contentDescription を仮想の子ノードへ移すので、
            // RangeSlider のつまみ本体(範囲と SET_PROGRESS を持つ側)が無名になる。落とすと木にラベルだけが残り値を合わせられない
            case "Slider":
                return hasText || !node.resourceID.isEmpty() || node.hasRange;
            default:
                return !node.resourceID.isEmpty();
        }
    }

    /** nodes[index] の中で押せる要素が2つ以上並ぶ入れ物。1つだけの間は、その中へ降りて数える(押せる枠が何枚か重なる形)。無ければ -1。
     *  押せる要素の中の押せる要素は数えない・描かれていない物は数えない */
    static int hostOfSeveralClickables(List<UINode> nodes, int index) {
        for (int host = index, sole; ; host = sole) {
            sole = -1;
            int insideDepth = Integer.MAX_VALUE;
            for (int k = host + 1; k < nodes.size() && nodes.get(k).depth > nodes.get(host).depth; k++) {
                UINode d = nodes.get(k);
                if (d.depth <= insideDepth) insideDepth = Integer.MAX_VALUE;
                if (insideDepth != Integer.MAX_VALUE || !d.clickable) continue;
                insideDepth = d.depth;
                if (d.offscreen || d.bounds.width() < 2 || d.bounds.height() < 2) continue;
                if (sole >= 0) return host;
                sole = k;
            }
            if (sole < 0) return -1;
        }
    }

    /** nodes[index] が nodes[ancestor] の部分木の中か(nodes は前順・depth 付き) */
    static boolean isWithinSubtree(List<UINode> nodes, int ancestor, int index) {
        if (ancestor < 0 || index <= ancestor) return false;
        int rootDepth = nodes.get(ancestor).depth;
        for (int k = ancestor + 1; k <= index; k++) {
            if (nodes.get(k).depth <= rootDepth) return false;
        }
        return true;
    }

    /** "com.example:id/foo" → "foo"(makeInfo の identifier と同じ短縮規則。片方だけ変えない) */
    static String shortResourceId(String resourceID) {
        if (resourceID == null || resourceID.isEmpty()) return null;
        int idx = resourceID.indexOf("id/");
        return idx >= 0 ? resourceID.substring(idx + 3) : resourceID;
    }

    private static JSONObject makeInfo(UINode node, int ref) throws JSONException {
        String type = mappedType(node);
        boolean isInput = type.equals("TextField") || type.equals("SecureTextField");

        String label = null;
        String value = null;
        if (isInput) {
            value = node.text.isEmpty() ? null : node.text;
            label = node.contentDesc.isEmpty() ? null : node.contentDesc;
        } else {
            label = !node.text.isEmpty() ? node.text
                    : (!node.contentDesc.isEmpty() ? node.contentDesc : null);
        }
        if (node.checkable) {
            value = node.checked ? "1" : "0";
        }
        if (type.equals("PickerWheel") && !node.pickerValue.isEmpty()) value = node.pickerValue;

        // resource-id は "com.example:id/foo" 形式 → "foo" に短縮
        String identifier = null;
        if (!node.resourceID.isEmpty()) {
            int idx = node.resourceID.indexOf("id/");
            identifier = idx >= 0 ? node.resourceID.substring(idx + 3) : node.resourceID;
        }

        // **スライダー等は現在値を value に載せる**。パーセントへ正規化しない ——
        // 0..10 のスライダーで current=3 を "30%" と言うのは、生値を読みたい側には嘘に近い。
        // 範囲は別キー `range` で添えるので、読み手は割合も自分で出せる(2026-08-07 の決定)
        String range = null;
        if (node.hasRange) {
            if (value == null) value = trimFloat(node.rangeCurrent);
            range = trimFloat(node.rangeMin) + "-" + trimFloat(node.rangeMax);
        }

        // Optional フィールドは nil のときキー省略(Swift JSONEncoder と同じ形)
        JSONObject info = new JSONObject();
        info.put("ref", ref);
        info.put("type", type);
        if (identifier != null) info.put("identifier", identifier);
        if (label != null) info.put("label", label);
        if (value != null) info.put("value", value);
        if (isInput && !node.hint.isEmpty()) info.put("placeholder", node.hint);
        info.put("enabled", node.enabled);
        // checked は true のときだけ送る(iOS の isSelected と同じ意味・同じ省略規約)。
        // Android は isChecked と isSelected の両方を OR で流し込む —— タブ・選択行は
        // isChecked を立てず isSelected だけで選択状態を出す widget がある(実測: Google マップ
        // 下部ナビ)。isChecked/isSelected どちらが立っても checkIsON の意味は同じ「選択中」
        if (node.checked || node.selected) info.put("checked", true);
        // labelSource: ラベルが contentDescription だけから来た(text が空)ときだけ "desc" を送る(省略 = 描かれた文字から来た)。
        // 可視性検証が説明だけのラベルに描かれた文字を求めないための材料(BridgeDTO.ElementInfo.labelSource 参照。上の label の決め方と対)
        if (label != null && node.text.isEmpty() && !node.contentDesc.isEmpty()) info.put("labelSource", "desc");
        // focused も同じ省略規約(clearInput 事後検証用。BridgeDTO.ElementInfo.focused 参照)
        if (node.focused) info.put("focused", true);
        // scrollable も同じ省略規約(scrollFrame の空振り検出用)
        if (node.scrollable) info.put("scrollable", true);
        // inOverlayWindow も同じ省略規約。true = アクティブウィンドウより手前の別ウィンドウ
        // (ドロップダウン等)の中身で、OverlayWindowOcclusion はこの要素自身を「覆われている」とは
        // 判定しない(BridgeDTO.ElementInfo.inOverlayWindow 参照)
        if (node.inOverlayWindow) info.put("inOverlayWindow", true);
        // clickable も同じ省略規約。型だけでは押せるかが言えない形(setOnClickListener を付けた TextView は StaticText に写る)を
        // ホストの覆いの判定が押せる覆いとして扱う(BridgeDTO.ElementInfo.clickable 参照)
        if (node.clickable) info.put("clickable", true);
        // renderer / renderHost は申告できたときだけ(BridgeDTO.ElementInfo.renderer / renderHost 参照。z と同じ木の中でだけ比べる)
        if (node.renderer != null) info.put("renderer", node.renderer);
        if (node.renderHostNode != null) info.put("renderHost", node.renderHostNode.z);
        // inputEmpty: 編集可能な入力欄で文字が空(ヒント表示中は text を空にしてある)と読めたときだけ(BridgeDTO.ElementInfo.inputEmpty 参照)。
        // 出どころが view / compose の欄だけ: Flutter の仮想ノード(virtual)・WebView の DOM(web)・出どころ不明(null)は a11y の木が実物と食い違いうる(DR-315)ので申告しない
        if (isInput && node.editable && node.text.isEmpty()
                && ("view".equals(node.renderer) || "compose".equals(node.renderer))) {
            info.put("inputEmpty", true);
        }
        // webNumber: web ページの中の数値の欄(text が値の根拠にならない。BridgeDTO.ElementInfo.webNumber 参照)
        if (isInput && WebNumberField.matches(node.source)) info.put("webNumber", true);
        // scrollActions は scrollable な容器だけ(端で撃つ空振りの回避に使う。BridgeDTO.ElementInfo 参照)
        if (node.scrollActions != null) {
            JSONArray actions = new JSONArray();
            for (String action : node.scrollActions) actions.put(action);
            info.put("scrollActions", actions);
        }
        if (node.scrollAxis != null) info.put("scrollAxis", node.scrollAxis);
        if (node.stateActions != null) {
            JSONArray states = new JSONArray();
            for (String action : node.stateActions) states.put(action);
            info.put("stateActions", states);
        }
        if (range != null) info.put("range", range);
        // 塗り順は**常に**送る(0 も有効な値。省略すると「奥から数えて0番目」と
        // 「申告なし」が区別できなくなる)
        info.put("z", node.z);
        info.put("frame", rectJSON(node.bounds));
        info.put("depth", node.depth);
        info.put("keptDepth", node.keptDepth);
        return info;
    }

    /**
     * 出す要素ごとに「木に出した祖先の数」を書く(BridgeDTO.ElementInfo.keptDepth)。depth は出さなかった入れ物も数えるので、
     * 葉の直後に並ぶ「出さなかった兄弟の入れ物」の中身が depth の上では葉の子孫に見える(OI-237)。
     * nodes は間引く前の全ノードの preorder + 元の depth(窓の根はどれも depth 2)なので、祖先はここで正しく引ける
     */
    static void assignKeptDepth(List<UINode> nodes, List<UINode> kept) {
        Set<UINode> keptSet = Collections.newSetFromMap(new IdentityHashMap<UINode, Boolean>());
        keptSet.addAll(kept);
        ArrayDeque<UINode> ancestors = new ArrayDeque<>();
        int keptAncestors = 0;
        for (UINode node : nodes) {
            while (!ancestors.isEmpty() && ancestors.peek().depth >= node.depth) {
                if (keptSet.contains(ancestors.pop())) keptAncestors--;
            }
            node.keptDepth = keptAncestors;
            ancestors.push(node);
            if (keptSet.contains(node)) keptAncestors++;
        }
    }

    /** 整数なら小数点以下を落とす("50.0" ではなく "50")。読み手はこれをそのまま値として使う */
    /**
     * スライダーの今の値。木の value と同じ順で読む(RangeInfo の現在値 → 文字 → 説明)。Flutter のスライダーは RangeInfo を
     * 持たず、値("50%")を説明に出す。同期相手: makeInfo の value / label・BridgeRouter.handleSliderSet / handleSliderStep
     */
    static String sliderValue(AccessibilityNodeInfo node) {
        AccessibilityNodeInfo.RangeInfo range = node.getRangeInfo();
        if (range != null) return trimFloat(range.getCurrent());
        String text = charSeq(node.getText());
        return !text.isEmpty() ? text : charSeq(node.getContentDescription());
    }

    private static String trimFloat(float f) {
        return f == Math.rint(f) ? String.valueOf((long) f) : String.valueOf(f);
    }

    static JSONObject rectJSON(Rect rect) throws JSONException {
        JSONObject o = new JSONObject();
        o.put("x", (double) rect.left);
        o.put("y", (double) rect.top);
        o.put("width", (double) rect.width());
        o.put("height", (double) rect.height());
        return o;
    }

    /** Android クラス名 → iOS 側と共通の型語彙(AndroidDriver.UINode.mappedType と同一) */
    private static String mappedType(UINode node) {
        // WebView 内はリンクが android.view.View(=既定分岐で Clickable)に落ち、iOS の Link と
        // 食い違う。Chromium の非ローカライズなロール名で先に確定させる(chromeRole 参照)
        if (node.chromeRole.equals("link")) return "Link";
        // 役割マーカー子から引き上げたクラス名を優先する(Compose の Button/Switch はこちらにしか出ない)
        String className = node.roleClassName.isEmpty() ? node.className : node.roleClassName;
        int dot = className.lastIndexOf('.');
        String name = dot >= 0 ? className.substring(dot + 1) : className;
        if (node.password) return "SecureTextField";
        switch (name) {
            case "Button":
            case "ImageButton":
            case "MaterialButton":
                return "Button";
            case "EditText":
            case "AutoCompleteTextView":
            case "MultiAutoCompleteTextView":
                return "TextField";
            case "TextView":
            case "CheckedTextView":
                return "StaticText";
            case "ImageView":
                return "Image";
            case "Switch":
            case "SwitchCompat":
            case "ToggleButton":
                return "Switch";
            case "CheckBox":
            case "RadioButton":
                return "CheckBox";
            case "SeekBar":
                return "Slider";
            case "RecyclerView":
            case "ListView":
            case "GridView":
                return "CollectionView";
            case "ScrollView":
            case "NestedScrollView":
            case "HorizontalScrollView":
                return "ScrollView";
            case "WebView":
                return "WebView";
            // 値は中の EditText の文字(makeInfo)。iOS の pickerWheel と同じ語にして setPickerValue の対象にする
            case "NumberPicker":
                return "PickerWheel";
            default:
                // ここから下は「className が役割を語らない」ケース(Compose / Flutter の canvas 描画)。
                // iOS 側が返す型に寄せるための推定。順序に意味がある(checkable → clickable → 葉テキスト)
                //
                // checkable な汎用ノード = Compose の Switch(Role.Switch は legacy className を持たない)。
                // Checkbox / RadioButton は className が出るので上の case で先に確定している
                if (node.checkable) return "Switch";
                // 役割が確定しない clickable 容器(リスト行・カード)。iOS のセルと同じ語にする
                if (node.clickable) return "Clickable";
                // Flutter(Android)はテキストも android.view.View で、contentDesc にだけ文字が入る。
                // 葉であることを条件にする(子を持つ汎用コンテナを StaticText にしないため)。
                // これが無いと id を振っていないテキストがスナップショットから丸ごと落ち、
                // ラベルをアンカーにした方向セレクタが使えない(2026-07-26 実測)。
                // **text 側も見る**(2026-08-13 実機で発見): Chromium は WebView 内の
                // `<td>` 等を className=android.view.View + **getText()** で出す(contentDesc は空)。
                // contentDesc だけを見ていたため Other へ落ち、shouldInclude の default が
                // resource-id を要求して**表のセルが1つも木に出なかった**。しかも
                // `<table>` 自身は GridView + id で残るので `webViewGapNote` の空白帯にもならず、
                // **黙って消える**(WebView 150 で実機再現。124 のエミュレータでは table ごと出ない)
                if (!node.hasChildren && (!node.contentDesc.isEmpty() || !node.text.isEmpty())) {
                    return "StaticText";
                }
                return "Other";
        }
    }
}
