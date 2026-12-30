// InputInjector.java
// UiAutomation.injectInputEvent による MotionEvent 合成と、ACTION_SET_TEXT によるテキスト入力。
// adb input(呼び出し毎に app_process 起動 ~0.5s)と違いミリ秒オーダーで反応する。
package com.example.ftbridge;

import android.app.UiAutomation;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;

final class InputInjector {

    private InputInjector() {}

    /** tap の DOWN から UP までの間隔(ms) */
    private static final long TAP_UP_DELAY_MS = 20;
    /** doubleTap の2回のタップの間隔(ms)。Android は 60ms(xcuitest は接触 0.08s + 2本目まで 0.25s、in-app は 0.08s。OS ごとの合成方式に合わせた値) */
    private static final long DOUBLE_TAP_GAP_MS = 60;
    /** SET_TEXT 受理後も未反映が続くとき、IME を張り直すまでの待ち(ms)。firstFireAt / lastClickAt の両方からこれだけ経ってから */
    private static final long REINJECT_AFTER_MS = 700;
    /** フォーカスが立たないとき ACTION_CLICK を撃ち直す最短間隔(ms) */
    private static final long CLICK_RETRY_INTERVAL_MS = 200;
    /** 入力確認ループの1周ごとの休み(ms) */
    private static final long RETRY_POLL_MS = 20;
    /** reconnectInput で BACK を送った後、IME 折り畳みのレイアウト移動が済むのを待つ時間(ms) */
    private static final long IME_COLLAPSE_SETTLE_MS = 150;
    /** setTextAppending(フォーカス中への追記)の確認期限(ms) */
    private static final long SET_TEXT_APPENDING_DEADLINE_MS = 2000;
    /** setTextAppending のループ内で根ノードを待つ上限(ms) */
    private static final long FOCUS_ROOT_WAIT_MS = 500;
    /** pressImeEnter が根ノードを待つ上限(ms) */
    private static final long IME_ENTER_ROOT_WAIT_MS = 2000;

    static void tap(UiAutomation ua, double x, double y) {
        long downTime = SystemClock.uptimeMillis();
        inject(ua, event(downTime, downTime, MotionEvent.ACTION_DOWN, x, y));
        inject(ua, event(downTime, SystemClock.uptimeMillis() + TAP_UP_DELAY_MS, MotionEvent.ACTION_UP, x, y));
    }

    static void press(UiAutomation ua, double x, double y, double durationSeconds) {
        // 過大値/NaN で単スレッドの accept スレッドを長時間ブロックしブリッジが無応答になるのを防ぐため
        // 0〜60s にクランプ(iOS 側 gestureDurationViolation の cap = BridgeAPI.gestureSecondsCeiling
        // と同じ絶対上限。iOS は超過を断るが、ここは丸めて成功を返す)。**方針の判定(既定10秒・maxGestureSeconds での上書き)はホスト側が持つ** ——
        // 丸め先を絶対上限より低くすると、上書きした長押しがこの層だけ短く切れて誤った成功になる。
        double clamped = Double.isFinite(durationSeconds) ? Math.min(Math.max(durationSeconds, 0), 60) : 0;
        long downTime = SystemClock.uptimeMillis();
        inject(ua, event(downTime, downTime, MotionEvent.ACTION_DOWN, x, y));
        SystemClock.sleep((long) (clamped * 1000));
        inject(ua, event(downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, x, y));
    }

    /** /hold の指が置かれている間 true(離すスレッドが戻す) */
    private static final java.util.concurrent.atomic.AtomicBoolean HOLDING =
            new java.util.concurrent.atomic.AtomicBoolean(false);

    /** /hold の指が下りている間 true。BridgeRouter が他の指の注入を 409 で断る根拠 */
    static boolean isHolding() {
        return HOLDING.get();
    }

    /**
     * DOWN を注入して戻り、UP は別スレッドが durationSeconds 後に注入する。前の指がまだ下りていれば
     * 何もせず false。秒数の丸めは press と同じ(0〜60s。方針の判定はホスト側)。
     * **UP の注入が失敗しても HOLDING は必ず戻す**(戻さないと以後の /hold が全部 409 になる)
     */
    static boolean holdWithoutWaiting(final UiAutomation ua, final double x, final double y,
                                      double durationSeconds) {
        if (!HOLDING.compareAndSet(false, true)) return false;
        final double clamped = Double.isFinite(durationSeconds)
                ? Math.min(Math.max(durationSeconds, 0), 60) : 0;
        final long downTime = SystemClock.uptimeMillis();
        try {
            inject(ua, event(downTime, downTime, MotionEvent.ACTION_DOWN, x, y));
        } catch (RuntimeException e) {
            HOLDING.set(false);
            throw e;
        }
        Thread lifter = new Thread(new Runnable() {
            @Override public void run() {
                try {
                    SystemClock.sleep((long) (clamped * 1000));
                    inject(ua, event(downTime, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, x, y));
                } catch (RuntimeException e) {
                    android.util.Log.w(BridgeInstrumentation.TAG, "hold: lifting the finger failed: " + e);
                } finally {
                    HOLDING.set(false);
                }
            }
        }, "ft-hold-lifter");
        lifter.setDaemon(true);
        lifter.start();
        return true;
    }

    /**
     * syntheticUpTime=true のとき ACTION_UP の eventTime を MOVE と同じ合成時刻
     * (downTime + durationMs)にする。**false(実時計)だと sleep(16) とイベント注入の
     * オーバーヘッドぶん UP が遅れ、VelocityTracker が「最後は止まっていた」と読んで
     * フリングが出ない** —— 飛距離が指の移動距離を下回る(実測 969px 動かして 690px)。
     * ストロークを短くするほど悪化し、150ms では [120, 780, 105, 714, 120] と
     * 「UP が間に合うか」のレースになる(View/Compose はイベントの eventTime で速度を測る)。
     *
     * **Flutter は eventTime ではなくアプリ側の壁時計で測る**(`VelocityTracker`: 最後の MOVE を受けてから
     * UP までが 40ms を超えると速度 0)。最後の MOVE の後の sleep は負荷の下で延びて 40ms を超え、払いの向きを
     * 速度で読むアプリはどの向きも「止まって離した」と読む(UP を 200ms 遅らせた陽性対照で左・上の払いが
     * swipe=down)。**liftImmediately = 最後の MOVE の直後に UP を撃つ**(人の指と同じ)。search の非フリングは
     * View/Compose の飛び越し防止が後ろの sleep の遅れに依っているので立てない(呼び手 BridgeRouter.handleSwipe)。
     *
     * 既定を true にしていないのは、探索(scrollTo)の1回の移動量がビューポート高を超えると
     * 要素を飛び越すため。用途ごとの使い分けは FTCore/BridgeDTO の FTSwipeIntent を見ること
     */
    static void swipe(UiAutomation ua, double fromX, double fromY, double toX, double toY,
                      long durationMs, boolean syntheticUpTime, boolean liftImmediately) {
        long downTime = SystemClock.uptimeMillis();
        int steps = Math.max(1, (int) (durationMs / 16));
        SwipeTrace trace = new SwipeTrace("swipe", steps + 2);
        injectTraced(ua, event(downTime, downTime, MotionEvent.ACTION_DOWN, fromX, fromY), trace);
        for (int i = 1; i <= steps; i++) {
            double t = (double) i / steps;
            injectTraced(ua, event(downTime, downTime + (long) (t * durationMs), MotionEvent.ACTION_MOVE,
                    fromX + (toX - fromX) * t, fromY + (toY - fromY) * t), trace);
            if (i < steps || !liftImmediately) SystemClock.sleep(GESTURE_TICK_MS);
        }
        long upTime = syntheticUpTime ? downTime + durationMs : SystemClock.uptimeMillis();
        injectTraced(ua, event(downTime, upTime, MotionEvent.ACTION_UP, toX, toY), trace);
        // 判定には使わない記録。DOWN→最初の MOVE が遅れた回だけ端末ログへ残す(払いが途中で切れた・長押しと読まれた回の切り分けの材料)
        if (trace.firstMoveGapActualMs() > SWIPE_GAP_LOG_THRESHOLD_MS) {
            android.util.Log.w(BridgeInstrumentation.TAG, "swipe injection timing: " + trace.summary());
        }
    }

    /** 払いの DOWN→最初の MOVE の実間隔がこれを超えたら端末ログへ要約を残す(ms)。ランチャーの長押し判定(約 400ms)の手前で気づくための目印で、判定には使わない */
    private static final long SWIPE_GAP_LOG_THRESHOLD_MS = 100;

    /**
     * 1本の払いの各イベントの記録。planned = MotionEvent の eventTime(予定)・actual = 注入を呼んだ時点の
     * uptimeMillis・accepted = injectInputEvent の戻り値。**払いは1スレッドで撃つので同期しない**(呼び手が1本ごとに作る)
     */
    static final class SwipeTrace {
        /** 要約の頭の語(払い = "swipe"・指の経路の再生 = "gesture") */
        final String kind;
        final int[] actions;
        final long[] planned;
        final long[] actual;
        final boolean[] accepted;
        int n = 0;
        int refused = 0;

        SwipeTrace(String kind, int capacity) {
            this.kind = kind;
            actions = new int[capacity];
            planned = new long[capacity];
            actual = new long[capacity];
            accepted = new boolean[capacity];
        }

        void record(int actionMasked, long plannedMs, long actualMs, boolean ok) {
            if (n < planned.length) {
                actions[n] = actionMasked;
                planned[n] = plannedMs;
                actual[n] = actualMs;
                accepted[n] = ok;
                n++;
            }
            if (!ok) refused++;
        }

        /** 最初の MOVE の添字(2本目の指の POINTER_DOWN 等は飛ばす)。無ければ -1 */
        private int firstMoveIndex() {
            for (int i = 1; i < n; i++) if (actions[i] == MotionEvent.ACTION_MOVE) return i;
            return -1;
        }

        /** 最初の MOVE を注入し始めた時刻 - DOWN を注入し始めた時刻。MOVE が無ければ -1 */
        long firstMoveGapActualMs() {
            int i = firstMoveIndex();
            return i > 0 ? actual[i] - actual[0] : -1;
        }

        long firstMoveGapPlannedMs() {
            int i = firstMoveIndex();
            return i > 0 ? planned[i] - planned[0] : -1;
        }

        /** 予定の eventTime(DOWN 起点で換算)に対する、注入を呼んだ時点の遅れの最大 */
        long maxLatenessMs() {
            long max = 0;
            for (int i = 1; i < n; i++) {
                long late = (actual[i] - actual[0]) - (planned[i] - planned[0]);
                if (late > max) max = late;
            }
            return max;
        }

        String summary() {
            return summarize(kind, n, firstMoveGapPlannedMs(), firstMoveGapActualMs(), maxLatenessMs(), refused);
        }
    }

    /** 失敗文に載せる要約(英語・一次情報だけ)。単体で確かめられるよう純粋な関数にしてある */
    static String summarize(String kind, int events, long firstMovePlannedMs, long firstMoveActualMs, long maxLatenessMs, int refused) {
        return kind + " injection trace: events=" + events
                + ", down-to-first-move planned=" + firstMovePlannedMs + "ms actual=" + firstMoveActualMs + "ms"
                + ", max lateness=" + maxLatenessMs + "ms, refused=" + refused;
    }

    private static void injectTraced(UiAutomation ua, MotionEvent e, SwipeTrace trace) {
        long planned = e.getEventTime(); // recycle 後は読めないので注入の前に取る
        int action = e.getActionMasked();
        long actual = SystemClock.uptimeMillis();
        try {
            inject(ua, e);
        } catch (BridgeRouter.BridgeException ex) {
            // 500(拒否)だけ要約を添える。503(口が死んでいる)は文言を変えない
            if (ex.status == 500) {
                trace.record(action, planned, actual, false);
                throw new BridgeRouter.BridgeException(500, ex.getMessage() + " (" + trace.summary() + ")", ex.reason);
            }
            throw ex;
        }
        trace.record(action, planned, actual, true);
    }

    /** 押す**前**に点で引いた欄(id の無い欄だけ。id のある欄は id で追えるので null)。押すと焦点で一覧が欄を送り、
     *  同じ点に次の欄が来る。setTextAppendingAt / clearTextAt は、これを取り直せる間は点から引き直さない */
    static AccessibilityNodeInfo editableBeforePress(UiAutomation ua, double x, double y, String shortId) {
        if (shortId != null) return null;
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            return root == null ? null : editableAt(root, (int) x, (int) y, new Rect());
        } catch (RuntimeException e) {
            return null;
        }
    }

    private static final int UNKNOWN_WINDOW = -1;  // AccessibilityNodeInfo の未設定の windowId と同じ値

    /** 今前に在る窓の id。読めなければ UNKNOWN_WINDOW(窓の比較をしない側) */
    static int activeWindowId(UiAutomation ua) {
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            return root == null ? UNKNOWN_WINDOW : root.getWindowId();
        } catch (RuntimeException e) {
            return UNKNOWN_WINDOW;
        }
    }

    /**
     * 押す前の欄を使い続けてよいか。**押して別の窓(検索のダイアログ・日付の選択)が前に出たら使わない** —— 背面の欄は残っていて
     * refresh() も通るので、窓を見ないと人が打つ先でない背面の欄へ書いて成功と答える
     */
    private static boolean heldInFrontWindow(AccessibilityNodeInfo held, AccessibilityNodeInfo root) {
        return held != null && root != null && held.getWindowId() == root.getWindowId() && held.refresh();
    }

    /**
     * 押す前と別の窓が前に出た後に**点から**引き直した欄を使ってよいか(id で引いた欄には掛けない)。**焦点を持つ欄だけ** —— 押して開いた検索のダイアログは
     * 自分の欄に焦点を当てる。日付の選択のダイアログは当てず、押した点にたまたま在る別の欄(月のホイール)を消していた。
     * 押す前の欄が引けなくても窓は比べる: 日付の欄のように編集できない欄(isEditable=false)は held が null になる
     */
    private static boolean mayUseRefound(AccessibilityNodeInfo held, int windowBeforePress, AccessibilityNodeInfo root,
                                         AccessibilityNodeInfo refound) {
        int before = held != null ? held.getWindowId() : windowBeforePress;
        if (before == UNKNOWN_WINDOW || root == null || refound == null || before == root.getWindowId()) return true;
        refound.refresh();  // 焦点はキャッシュから読まない(WebView は遅れる)
        return refound.isFocused();
    }

    static final String OTHER_WINDOW_IN_FRONT =
            "tapping the field opened another window, and no field in it has input focus (nothing was sent to that window)";

    /**
     * タップした点(x,y)にある editable ノードへ追記する。追跡は resource-id 優先
     * (shortId が null のときだけ点)。**キーボードの開閉で adjustResize が走ると座標は
     * 当てにならない**ため、点だけを頼ると別ノードに化ける。
     *
     * 規律(2026-07-31 の実測から。破ると値が壊れる):
     * - **combined は最初の確定読みから1回だけ作る**。再発火は常に同じ値(構造的に冪等)。
     *   後の読みから作り直すと、パスワード欄のマスク文字列を値として書き込む・遅延適用と
     *   重なって二重追記する(どちらも実害を観測した)
     * - **SET_TEXT はフォーカスが立っているときだけ撃つ**。未フォーカスの Compose 欄は
     *   受理(true)しても反映しない。立たないときは座標でなく ACTION_CLICK で立て直す
     *   (座標ズレと無縁)。猶予後の未フォーカス発火は最後の1回だけ・検証付き
     * - **パスワード欄の読みはマスクされる**ので、適用確認は長さ一致で行う
     * - performAction / ノード読みは try/catch で「取り直し」に変換する(レイアウト変化中の
     *   ノードは内部で NPE を投げる。ACTION_FOCUS 事件と同じ機構)
     * 期限内に確認できなければ 500(他フィールドへは決して書かない)。
     */
    static String setTextAppendingAt(UiAutomation ua, double x, double y, String shortId, AccessibilityNodeInfo held,
                                   int windowBeforePress, String text, long timeoutMs, AccessibilityNodeInfo focusBeforePress,
                                   boolean replaceAll) {
        long start = SystemClock.uptimeMillis();
        long deadline = start + timeoutMs;
        long focusGraceUntil = start + timeoutMs / 2;
        long lastClickAt = 0;
        long firstFireAt = 0;         // 最初に SET_TEXT を受理させた時刻(未反映の張り直し判定用)
        String lastState = "target node not found";
        String combined = null;       // 最初の確定読みから1回だけ作る(上記の規律)
        String before = null;         // combined を作ったときの読み(applied の「変わったか」の基準)
        boolean masked = false;
        boolean blindFired = false;   // 猶予後の未フォーカス発火は1回だけ
        long focusedFireAt = 0;       // 焦点のある欄が SET_TEXT を受理した時刻
        boolean lastRefreshOK = false;  // 以下3つは期限切れの文言に載せる事実(failureFacts)
        String lastRead = null;
        int accepted = 0;
        boolean readAfterAccept = false;  // ACTION_SET_TEXT の受理の後に、取り直せたノードを読んだか(false なら lastRead は受理の前の読み)
        boolean refindFailed = false;  // 直近の周回で控えのノードを取り直せなかった / 欄を1つも引けなかった(期限切れの文言に候補の事実を添える。OI-378)
        // 最初の SET_TEXT が受理されたノード。以後の読み・撃ちはこのノードだけ(引き直すと、受理後に焦点が次の欄へ移るアプリ
        // (OTP 等)で次々の欄へ同じ文字列を書いて誤った緑になる)。受理の前は何も届いていないので引き直してよい
        AccessibilityNodeInfo pinned = null;
        String decorated = null;  // 追記先の読みがアプリの足した文字を含むときの注記
        UnofferedSetText unoffered = new UnofferedSetText();
        HiddenBeforeWriting hiddenBefore = new HiddenBeforeWriting();
        boolean attempted = false;    // ACTION_SET_TEXT を1度でも送った(受理されなくても届いたかは分からない)
        Rect bounds = new Rect();
        while (true) {
            try {
                AccessibilityNodeInfo root = ua.getRootInActiveWindow();
                AccessibilityNodeInfo target = pinned;
                boolean fresh = false;
                // id の無い欄は、最初に引いたノードを取り直せる間は使う(点から引き直すと、送られた後の別の欄を掴む)
                if (target == null && shortId == null && heldInFrontWindow(held, root)) {
                    target = held;
                    fresh = true;
                }
                if (target == null && root != null) target = findEditable(root, shortId, (int) x, (int) y, bounds);
                boolean otherWindow = pinned == null && shortId == null && !mayUseRefound(held, windowBeforePress, root, target);
                if (otherWindow) target = null;
                // **読む前に必ず取り直す**。a11y ノードはキャッシュから供給され、とくに
                    // WebView(Chromium)は DOM 変更のイベントを遅れて出すため、取り直さないと
                    // getText() が**変更前の値を返し続ける**(SnapshotBuilder.collect の
                    // insideWebView refresh と同じ事情・同じ対策)。これが無いと
                    // 「SET_TEXT は効いているのに読みが古く、期限切れで 500」になる
                    // (2026-07-31 実測: WebView 入力欄で 20%。値は実際には入っていた)。
                // 1ノード1 IPC。通常経路は 1〜2 周で終わるのでコストは無視できる
                if (!fresh) fresh = target != null && target.refresh();
                if (pinned == null && fresh) held = target;
                if (!attempted && hiddenBefore.closeIfHidden(ua, root, held, shortId, windowBeforePress, fresh)) {
                    deadline = hiddenBefore.extend(deadline);
                    decorated = hiddenBefore.note();
                    continue;
                }
                refindFailed = (pinned != null && !fresh) || target == null;
                if (target != null) {
                    lastRefreshOK = fresh;
                    if (!fresh) lastState = STALE_READ;
                } else if (accepted > 0) {
                    lastState = "the field could not be found again after ACTION_SET_TEXT was accepted";
                } else if (otherWindow) {
                    lastState = OTHER_WINDOW_IN_FRONT;
                } else if (shortId != null && root != null && SystemClock.uptimeMillis() >= focusGraceUntil
                        && hasNodeWithId(root, shortId) && focusMovedSincePress(focusedEditable(root), focusBeforePress)
                        && Boolean.TRUE.equals(servedInputConnection(ua))) {
                    // 押せるだけで editable でない要素(Compose の OTP の箱)を押すと、IME は木に出ない欄へつながる。
                    // 人が押してから打つのと同じに、焦点の接続へ打つ(ref なしの type と同じ経路)。**焦点が移る猶予(focusGraceUntil)を
                    // 待ってから** —— 押した直後は前の欄が焦点のままで、そこへ打つと別の欄を汚す
                    String truncated = setTextAppending(ua, text, SET_TEXT_APPENDING_DEADLINE_MS, replaceAll);
                    return truncated == null ? FOCUSED_CONNECTION_NOTE : FOCUSED_CONNECTION_NOTE + "; " + truncated;
                }
                if (fresh) {
                    CharSequence existing = WebNumberField.content(target);
                    String current = existing == null ? "" : existing.toString();
                    lastRead = current;
                    if (accepted > 0) readAfterAccept = true;
                    if (combined != null && applied(current, combined, masked, before, accepted)) {
                        logReformatted(current, combined, masked);
                        rememberDecoration(target, combined, current, masked);
                        return joinNotes(joinNotes(joinNotes(joinNotes(truncationNote(current, combined, masked), reformatNote(current, combined, masked)),
                                noKeyboardInputNote(ua, target)),
                                offKeyboardNote(target, text)), decorated);
                    }
                    boolean focused = target.isFocused();
                    // フォーカス済みでも受理→未反映が続くことがある(高負荷で観測)。原因は
                    // **前のアプリインスタンスに紐づいた IME セッションの残留**で、focused でも
                    // semantic action が捨てられる。700ms 反映されなければ IME を閉じて
                    // (BACK。IME window が見えているときだけ = 画面を戻さない)最新 bounds の
                    // 中心を実タップし、セッションを張り直す。ACTION_CLICK では張り直らない(実測)
                    if (focused && firstFireAt != 0
                            && SystemClock.uptimeMillis() - firstFireAt >= REINJECT_AFTER_MS
                            && SystemClock.uptimeMillis() - lastClickAt >= REINJECT_AFTER_MS) {
                        reconnectInput(ua, target);
                        lastClickAt = SystemClock.uptimeMillis();
                        firstFireAt = 0;
                    }
                    boolean offered = UnofferedSetText.offers(target);
                    if (focused && !offered) {
                        String note = unoffered.typeByKeysWhenReady(ua, target, current, text, accepted, before);
                        if (note != null) return joinNotes(note, decorated);
                        lastState = unoffered.state;
                    } else if (focused || (offered && SystemClock.uptimeMillis() >= focusGraceUntil && !blindFired)) {
                        if (combined == null) {
                            masked = target.isPassword();
                            before = current;
                            if (replaceAll) {
                                combined = text;
                            } else {
                                rejectMaskedAppend(masked, current);
                                combined = appendOrReplaceSelection(target, current, text);
                                decorated = joinNotes(decorated, joinNotes(decorationNote(target, current), replacedSelectionNote(target, current)));
                            }
                        }
                        Bundle args = new Bundle();
                        args.putCharSequence(
                                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, combined);
                        attempted = true;
                        if (target.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
                            accepted++;
                            if (pinned == null) pinned = target;
                            if (firstFireAt == 0) firstFireAt = SystemClock.uptimeMillis();
                            lastState = focused ? "ACTION_SET_TEXT was accepted but the read-back never showed the new value"
                                                : "ACTION_SET_TEXT on an unfocused field did not take effect";
                            if (!focused) blindFired = true;
                            else focusedFireAt = SystemClock.uptimeMillis();
                        } else {
                            lastState = "ACTION_SET_TEXT refused (the input connection may not be established yet)";
                        }
                    } else if (!focused && SystemClock.uptimeMillis() - lastClickAt >= CLICK_RETRY_INTERVAL_MS
                            // 焦点のある欄が受理した直後に焦点が外れたのは、打ち終えて次の欄へ進んだ(桁ごとの入力欄)のかもしれない。
                            // ここで押すと焦点を前の欄へ戻し、続く欄を指定しない type が上書きする(OI-1013・13/240)。値の読みが追いつくまで待つ
                            && (focusedFireAt == 0 || SystemClock.uptimeMillis() - focusedFireAt >= REINJECT_AFTER_MS)) {
                        // フォーカスが立たない(タップがキーボードに吸われた等)。ACTION_CLICK は
                        // ノード直アクションなので座標ズレと無縁にフォーカスを要求できる
                        if (!target.isVisibleToUser()) {
                            target.performAction(AccessibilityNodeInfo.AccessibilityAction
                                    .ACTION_SHOW_ON_SCREEN.getId(), null);
                        }
                        target.performAction(AccessibilityNodeInfo.ACTION_CLICK);
                        lastClickAt = SystemClock.uptimeMillis();
                        lastState = "not focused (requesting focus with ACTION_CLICK)";
                    }
                }
            } catch (BridgeRouter.BridgeException e) {
                throw e;   // 撃たずに弾いた判断(rejectMaskedAppend 等)は再試行の対象ではない
            } catch (RuntimeException e) {
                // レイアウト変化中のノードは内部で NPE 等を投げる → 次周回で取り直す
                lastState = "the field changed while it was being read (the screen was still updating)";
                android.util.Log.w(BridgeInstrumentation.TAG, "stale node while injecting text: " + e);
            }
            if (SystemClock.uptimeMillis() >= deadline) {
                HiddenFieldReadback hidden = accepted > 0 && refindFailed
                        ? HiddenFieldReadback.closeKeyboardAndRead(ua, pinned, shortId, combined, before, masked) : null;
                if (hidden != null && hidden.shown) return joinNotes(HiddenFieldReadback.NOTE, decorated);
                throw new BridgeRouter.BridgeException(500,
                        "cannot type into the field that was tapped (" + lastState + ", "
                        + timeoutMs + "ms waited; " + (hidden == null ? "" : hidden.fact + "; ") + hiddenBefore.fact()
                        + refusedSetTextFact(attempted, accepted)
                        + typeFailureFacts(ua, lastRead, masked, lastRefreshOK, accepted, readAfterAccept, refindFailed)
                        + "; giving up rather than typing into the wrong field)" + movedFocusFact(ua, shortId)
                        + WebNumberField.fact(pinned != null ? pinned : held)
                        + (refindFailed ? refindFacts(ua, shortId, (int) x, (int) y) : "")
                        + deliveryUnknownNote(accepted)
                        + (readAfterAccept && !refindFailed ? WebNumberField.unread(pinned, accepted, lastRead, combined) : ""));
            }
            SystemClock.sleep(RETRY_POLL_MS);
        }
    }

    /**
     * 見つけ直せなかった失敗に添える測定の事実(OI-378。座標が外れたのか・欄が作り直されたのかを分ける材料。判定は変えない)。
     * 木の中の editable の数・同じ id の editable の数・タップ点に最も近い editable の bounds と点との距離。
     */
    private static String refindFacts(UiAutomation ua, String shortId, int x, int y) {
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            if (root == null) return "; refind: no active window root";
            int editables = 0;
            int sameId = 0;
            Rect nearestBounds = null;
            double nearestDistance = Double.MAX_VALUE;
            Rect tmp = new Rect();
            java.util.ArrayDeque<AccessibilityNodeInfo> queue = new java.util.ArrayDeque<>();
            queue.add(root);
            while (!queue.isEmpty()) {
                AccessibilityNodeInfo node = queue.poll();
                if (node == null) continue;
                if (node.isEditable()) {
                    editables++;
                    String id = node.getViewIdResourceName();
                    if (shortId != null && id != null) {
                        int idx = id.indexOf("id/");
                        if (shortId.equals(idx >= 0 ? id.substring(idx + 3) : id)) sameId++;
                    }
                    node.getBoundsInScreen(tmp);
                    double dx = tmp.centerX() - x;
                    double dy = tmp.centerY() - y;
                    double distance = dx * dx + dy * dy;
                    if (distance < nearestDistance) {
                        nearestDistance = distance;
                        nearestBounds = new Rect(tmp);
                    }
                }
                for (int i = 0; i < node.getChildCount(); i++) queue.add(node.getChild(i));
            }
            // 見つけ直しの本体が今この木で何を拾うか(拾えない = none)。拾えるのに失敗したなら欄は引けていて、読み・撃ちの側の問題
            AccessibilityNodeInfo picked = findEditable(root, shortId, x, y, new Rect());
            String pickedText = "none";
            if (picked != null) {
                Rect pickedBounds = new Rect();
                picked.getBoundsInScreen(pickedBounds);
                pickedText = pickedBounds.toShortString();
            }
            String nearest = nearestBounds == null ? "none"
                    : nearestBounds.toShortString() + " (centre " + (int) Math.sqrt(nearestDistance) + "px from the tap point)";
            return "; refind: " + editables + " editable node(s) in the tree, " + sameId + " with id "
                    + (shortId == null ? "(none)" : shortId) + ", tap point (" + x + "," + y + "), nearest editable bounds "
                    + nearest + ", findEditable now picks " + pickedText;
        } catch (RuntimeException e) {
            return "; refind: facts unavailable (" + e.getClass().getSimpleName() + ")";
        }
    }

    /**
     * 腐った input connection の張り直し: IME window が**見えているときだけ** BACK で閉じ
     * (見えていないのに撃つと画面が戻る)、対象の**最新 bounds** の中心を実タップする。
     * 残留 IME セッション(前のアプリインスタンス由来)は ACTION_CLICK では張り直らない(実測)。
     */
    private static void reconnectInput(UiAutomation ua, AccessibilityNodeInfo target) {
        if (imeWindowVisible(ua)) closeKeyboard(ua);
        target.refresh();   // BACK 直後は IME 折り畳みでレイアウトが動く → bounds を取り直す
        Rect fresh = new Rect();
        target.getBoundsInScreen(fresh);
        tap(ua, fresh.exactCenterX(), fresh.exactCenterY());
    }

    /** 呼ぶのは `imeWindowVisible` を確かめた直後だけ(出ていないのに送ると画面が戻る) */
    static void closeKeyboard(UiAutomation ua) {
        long downTime = SystemClock.uptimeMillis();
        injectKey(ua, new KeyEvent(downTime, downTime, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BACK, 0));
        injectKey(ua, new KeyEvent(downTime, SystemClock.uptimeMillis(), KeyEvent.ACTION_UP, KeyEvent.KEYCODE_BACK, 0));
        SystemClock.sleep(IME_COLLAPSE_SETTLE_MS);
    }

    /** IME が今つないでいる入力接続の有無(`dumpsys input_method` の mServedInputConnection)。TRUE = つながっている /
     *  FALSE = `null` と明示されている / null = 読めない(呼び手は「読めない」で断らない)。
     *  最初の1行を読んだら流れを閉じる(dump の大半は IME 自身の dump。editorEnterIsNewLine と同じ理由) */
    static Boolean servedInputConnection(UiAutomation ua) {
        try (java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.InputStreamReader(
                new android.os.ParcelFileDescriptor.AutoCloseInputStream(ua.executeShellCommand("dumpsys input_method")),
                java.nio.charset.StandardCharsets.UTF_8))) {
            String line;
            int lines = 0;
            while ((line = reader.readLine()) != null && ++lines <= EDITOR_INFO_SCAN_MAX_LINES) {
                for (String key : SERVED_INPUT_CONNECTION_KEYS) {
                    int at = line.indexOf(key);
                    if (at < 0) continue;
                    String value = line.substring(at + key.length()).trim();
                    return value.isEmpty() ? null : !value.equals("null");
                }
            }
        } catch (Exception e) {
            return null;
        }
        return null;
    }

    static final int OWNED_NONE = 0;
    static final int OWNED_SUBMITS = 1;
    static final int OWNED_NEW_LINE = 2;

    /** 入力接続が生きていて、IME が見ている欄(IMMS の mInputEditorInfo)の持ち主が pkg か。OWNED_NONE = 違う・どれかが読めない
     *  (= 呼び手は「誰も受け取らない」側に倒す)/ OWNED_SUBMITS = 持ち主で Enter がアクション(単一行・アクション付きの複数行)/
     *  OWNED_NEW_LINE = 持ち主で Enter が改行(規則は editorEnterIsNewLine と同じ。inputType・imeOptions が読めなければ改行の側 =
     *  キーイベントへ回さない)。`dumpsys input_method` は1回だけ読む */
    static int liveConnectionOwnedBy(UiAutomation ua, CharSequence pkg) {
        if (pkg == null) return OWNED_NONE;
        String owner = null;
        Boolean live = null;
        Integer inputType = null;
        Integer imeOptions = null;
        boolean inEditor = false;
        try (java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.InputStreamReader(
                new android.os.ParcelFileDescriptor.AutoCloseInputStream(ua.executeShellCommand("dumpsys input_method")),
                java.nio.charset.StandardCharsets.UTF_8))) {
            String line;
            int lines = 0;
            while ((line = reader.readLine()) != null && ++lines <= EDITOR_INFO_SCAN_MAX_LINES) {
                if (line.contains("mInputEditorInfo:")) {
                    inEditor = owner == null;
                } else if (inEditor) {
                    java.util.regex.Matcher m = EDITOR_PACKAGE.matcher(line);
                    if (owner == null && m.find()) owner = m.group(1);
                    java.util.regex.Matcher t = EDITOR_INPUT_TYPE.matcher(line);
                    if (inputType == null && t.find()) inputType = parseHex(t.group(1));
                    java.util.regex.Matcher o = EDITOR_IME_OPTIONS.matcher(line);
                    if (imeOptions == null && o.find()) imeOptions = parseHex(o.group(1));
                    if (line.contains("hintLocales=")) inEditor = false;
                }
                if (live == null) {
                    for (String key : SERVED_INPUT_CONNECTION_KEYS) {
                        int at = line.indexOf(key);
                        if (at < 0) continue;
                        String value = line.substring(at + key.length()).trim();
                        if (!value.isEmpty()) live = !value.equals("null");
                        break;
                    }
                }
                if (owner != null && live != null && !inEditor) break;
            }
        } catch (Exception e) {
            return OWNED_NONE;
        }
        if (!Boolean.TRUE.equals(live) || !pkg.toString().equals(owner)) return OWNED_NONE;
        if (inputType == null || imeOptions == null) return OWNED_NEW_LINE;
        return enterIsNewLine(inputType, imeOptions) ? OWNED_NEW_LINE : OWNED_SUBMITS;
    }

    private static Integer parseHex(String hex) {
        try {
            return (int) Long.parseLong(hex, 16);
        } catch (NumberFormatException e) {
            return null;
        }
    }

    // 欄の名前は OS で違う(実測: Android 17 の Emulator は mServedInputConnection= / Android 12 の Pixel 3a は
    // mServedInputConnectionWrapper=)。前者だけ探すと 12 で null = 不明になり、読み取り専用の欄の注記が黙って出ない
    private static final String[] SERVED_INPUT_CONNECTION_KEYS = {"mServedInputConnection=", "mServedInputConnectionWrapper="};

    /** setTextAppendingAt が焦点の接続へ回したときの応答の注記(OKResponse.note。ホストは lastActionNote で拾う) */
    static final String FOCUSED_CONNECTION_NOTE =
            "the target is not an input field; the text was typed into the field that took input focus after the tap"
            + " (an input connection that is not in the accessibility tree)";

    static boolean imeWindowVisible(UiAutomation ua) {
        for (AccessibilityWindowInfo w : ua.getWindows()) {
            if (w.getType() == AccessibilityWindowInfo.TYPE_INPUT_METHOD) return true;
        }
        return false;
    }

    static void injectKey(UiAutomation ua, KeyEvent e) {
        if (!ua.injectInputEvent(e, true)) {
            // 口が死んでいれば 503 + exit(BridgeRouter.assertConnectionAlive)。生きていて拒否なら 500
            BridgeRouter.assertConnectionAlive(ua);
            throw new BridgeRouter.BridgeException(500, "injectInputEvent (key) was refused");
        }
    }

    /**
     * **中身のあるマスク欄への追記は撃たずに弾く**(2026-08-06 に実害を観測)。
     *
     * 追記は `既存の読み + text` を SET_TEXT で書き戻す形だが、**パスワード欄の読みは伏せ字**
     * (`••••`)なので、そのまま書き戻すと**伏せ字そのものが本文になる**。
     * 実測: 空欄へ "abc" → 続けて "def" で、アプリ側の echo が `•••def` になった。
     * ツールは "Typed" と成功を返すため、値が壊れたことは後段の検証まで分からない。
     *
     * setTextAppendingAt の「combined を**作り直す**と伏せ字を書く」規律は**初回構築にも効く**。
     * 読める術が無い以上ここは追記できない —— 置換したいなら呼び手が先に clearInput する
     * (それは冪等で安全)。空欄への1回目は `current` が "" なので通る。
     */
    private static void rejectMaskedAppend(boolean masked, String current) {
        if (!masked || current.isEmpty()) return;
        throw new BridgeRouter.BridgeException(422,
                "cannot append to a password field (its value reads back masked, so appending would write the mask "
                + "as real text). To replace the value, drop replace: false (type replaces by default); "
                + "otherwise pass the whole value in a single type");
    }

    /**
     * 適用確認。マスク欄(パスワード)は読みが伏せ字になるため長さ一致で見る。
     * 読み返しの目的は「受理されたが反映されていない」の検出なので、**before(SET_TEXT 前の読み)から
     * 値が変わっていれば反映の証拠**として通す —— 電話番号の整形・AllCaps・maxLength・桁区切りの
     * ように書いた文字列をそのまま返さない欄は、完全一致だけだと入っているのに 4 秒待って 500 になる
     * (その間の reconnectInput が IME 越しに BACK まで撃つ)。空の読み返しは整形ではなく
     * アプリが欄を消した形なので通さない。
     * 完全一致でない2つの根拠(長さ・変化)は、SET_TEXT が受理された後にだけ使う —— 1度も受理されていない回の変化は
     * アプリが入れた値で、こちらは何も書いていない。
     */
    private static boolean applied(String current, String combined, boolean masked, String before, int accepted) {
        if (combined.equals(current)) return true;
        if (accepted == 0) return false;
        if (masked) return current.length() == combined.length();
        return !current.isEmpty() && !current.equals(before);
    }

    /**
     * 書いた文字列の末尾が欄に残らなかった(読み返しが書いた文字列の先頭部分で短い)ときの注記。整形(区切り・大文字化)は
     * 先頭部分にならないので黙る。原因(maxLength・入力の絞り込み)は言わない = 測っていない。合否は変えない(新しい検知は警告から)。
     * 応答の note はホストの `AndroidDriver.lastActionNote` → ステップの説明へ運ばれる
     */
    /** 書けたが**人はキーボードで打てない欄**(inputType なし = 読み取り専用のドロップダウン等)だったときの注記。
     *  ACTION_SET_TEXT は inputType を見ずに書く(E2EX-Android の `#field_fruit` = inputType="none" へ "x" が入った)。
     *  判定は**inputType が TYPE_NULL・EditText を名乗らない・IME が入力接続を持たないと明示**の3つが揃うときだけ(Compose は
     *  inputType を申告せず接続はある = 65 回・Flutter は名乗るが直後は接続が無いと読める = 2 回。11/9 に Android の 12 SUT で計測)。
     *  dumpsys は前の2つが揃った回だけ */
    static String noKeyboardInputNote(UiAutomation ua, AccessibilityNodeInfo node) {
        int inputType = node.getInputType();
        if (inputType != android.text.InputType.TYPE_NULL) return null;
        // **欄だと名乗るノードには言わない**: Flutter の欄は EditText を名乗り、書いた直後は接続が無いと読める
        // (E2EY-Flutter の OTP で servedInputConnection=false = 人は打てる)。読み取り専用のドロップダウンは
        // EditText を名乗らない(アプリの申告。SnapshotBuilder.mappedType で Clickable になる)
        CharSequence cls = node.getClassName();
        String name = cls == null ? "" : cls.toString();
        if (name.endsWith("EditText") || name.endsWith("AutoCompleteTextView")) return null;
        Boolean served = servedInputConnection(ua);
        android.util.Log.i(BridgeInstrumentation.TAG, "type: inputType=none class=" + name + " servedInputConnection=" + served);
        return Boolean.FALSE.equals(served) ? NO_KEYBOARD_INPUT_NOTE : null;
    }

    /** OKResponse.note → ホストの lastActionNote → ステップの driverFallback に載る(合否は変えない = 新しい検知は警告から) */
    static final String NO_KEYBOARD_INPUT_NOTE =
            "the field took the text, but it does not accept keyboard input (no input type and no input connection,"
            + " e.g. a read-only dropdown) — a person could not type here; choose the value the way the screen offers it";

    /** 数字・電話のキーボードの欄へ、そのキーボードに無い文字(文字種 = Character.isLetter)を書いたときの注記。合否は変えない。
     *  `text` は注入した引数(読み返しではない)。inputType の class だけで決める(IME の実体は見ない) */
    static String offKeyboardNote(AccessibilityNodeInfo node, String text) {
        int cls = node.getInputType() & android.text.InputType.TYPE_MASK_CLASS;
        String kind = cls == android.text.InputType.TYPE_CLASS_NUMBER ? "number"
                : cls == android.text.InputType.TYPE_CLASS_PHONE ? "phone" : null;
        if (kind == null || text == null) return null;
        StringBuilder letters = new StringBuilder();
        for (int i = 0; i < text.length(); ) {
            int cp = text.codePointAt(i);
            i += Character.charCount(cp);
            if (Character.isLetter(cp) && letters.indexOf(new String(Character.toChars(cp))) < 0) letters.appendCodePoint(cp);
        }
        if (letters.length() == 0) return null;
        return "typed letters this field's " + kind + " keyboard does not have (\"" + letters
                + "\") — a person could not type them on the on-screen keyboard, so the app may get input it does not expect";
    }

    static String joinNotes(String a, String b) {
        if (a == null) return b;
        if (b == null) return a;
        return a + "; " + b;
    }

    static String truncationNote(String current, String combined, boolean masked) {
        if (masked || current.length() >= combined.length() || !combined.startsWith(current)) return null;
        int dropped = combined.length() - current.length();
        return "the field did not keep the last " + dropped + " character(s) written: read back \"" + current
                + "\" after writing \"" + combined + "\"";
    }

    /** 読み返しが書いた文字列と食い違い、かつ先頭部分でない(`truncationNote` が黙る形 = 文字を捨てた・整形した・捨ててから桁上限で切った)ときの注記。
     *  iOS の「accepted as input the app transforms」と同じ水準で事実だけ言う。**整形(区切り・大文字化)も同じ注記になる**(区別できない)。
     *  合否は変えない。空の読み返しは `applied` が通さない */
    static String reformatNote(String current, String combined, boolean masked) {
        if (masked || current.isEmpty() || combined.equals(current) || combined.startsWith(current)) return null;
        return "the field read back \"" + current + "\" after writing \"" + combined
                + "\" (the app changed the text it accepted: dropped, reformatted or limited characters)";
    }

    /** 「変わったが完全一致ではない」で通したことを logcat に残す(/type の応答は {"ok":true} のみ) */
    private static void logReformatted(String current, String combined, boolean masked) {
        if (masked || combined.equals(current)) return;
        android.util.Log.i(BridgeInstrumentation.TAG,
                "type: the field reformatted the text: read back \"" + current + "\""
                + " (wrote \"" + combined + "\")");
    }

    /** 直前に書いた欄の「書いた文字列」と「それを含んで足された読み返し」。追記は読みに本文を足して書き戻すので、
     *  足された文字(見出し等)はそのとき本文になる。整形(区切り・通貨記号)と見分けられないので断らず注記だけ */
    private static AccessibilityNodeInfo decoratedNode;
    private static String decoratedWritten;
    private static String decoratedRead;

    private static void rememberDecoration(AccessibilityNodeInfo node, String written, String readBack, boolean masked) {
        boolean added = !masked && !written.isEmpty() && !readBack.equals(written) && readBack.contains(written);
        decoratedNode = added ? node : null;
        decoratedWritten = added ? written : null;
        decoratedRead = added ? readBack : null;
    }

    /** 追記先の読み `current` が、直前の書き込みにアプリが文字を足した読みそのものなら注記(ほかは null) */
    private static String decorationNote(AccessibilityNodeInfo node, String current) {
        if (decoratedNode == null || !decoratedNode.equals(node) || !current.equals(decoratedRead)) return null;
        return "the text was appended to what the field reports (\"" + current + "\"), which is more than what was last"
                + " written to it (\"" + decoratedWritten + "\"): if the app adds that text only to what it reports, it is now"
                + " part of the field's content (type without replace: false to set the whole value)";
    }

    /** 欄に**範囲選択**(start < end)があれば、その範囲を text で置き換える(人が打った結果・iOS と同じ)。
     *  カーソルだけ(start == end)・選択が読めない(-1)・ヒント表示中・欄の長さと食い違う読みは従来どおり末尾へ足す
     *  (カーソルの位置は SET_TEXT 後の Compose / Flutter で信用できない)。パスワード欄は呼び手が先に断る */
    private static String appendOrReplaceSelection(AccessibilityNodeInfo node, String current, String text) {
        if (!hasRangeSelection(node, current)) return current + text;
        return current.substring(0, node.getTextSelectionStart()) + text + current.substring(node.getTextSelectionEnd());
    }

    private static boolean hasRangeSelection(AccessibilityNodeInfo node, String current) {
        int start = node.getTextSelectionStart(), end = node.getTextSelectionEnd();
        return !node.isShowingHintText() && start >= 0 && end > start && end <= current.length();
    }

    /** 打ち足しのつもりの入力が、選ばれていた文字を置き換えた事実(長押しで語が選ばれた欄)。SET_TEXT の前に読む */
    private static String replacedSelectionNote(AccessibilityNodeInfo node, String current) {
        if (!hasRangeSelection(node, current)) return null;
        return "\"" + current.substring(node.getTextSelectionStart(), node.getTextSelectionEnd())
                + "\" was selected in the field, so the text replaced it instead of being added at the end";
    }

    /** SET_TEXT が1回でも受理された後の期限切れは「入らなかった」と確定できない(欄が木から消える・読みが古い等で
     *  読み返せないだけのことがある)。届いたか分からない操作は撃ち直させない(CLAUDE.md) */
    private static String deliveryUnknownNote(int accepted) {
        return accepted > 0
                ? "; whether the text reached the field is unknown (ACTION_SET_TEXT was accepted, so it may already be in"
                  + " the field): read the screen again before typing again; a retry can enter it twice"
                : "";
    }

    /** `refresh()` の false は「取り直せなかった」で、**ノードの中身は古いまま残る**。
     *  その読みを「値がまだ入っている」の根拠にすると、反映済みの欄を期限切れで失敗にする
     *  (読む経路は4つとも、false の周回では読まず・撃たず、次の周回で木から引き直す)。 */
    private static final String STALE_READ =
            "the node could not be refreshed, so reading it would return stale text";

    /** 失敗文言に載せる「最後に読み返した値」。**マスク欄は長さだけ**(値そのものは出さない)。
     *  長い欄で応答が膨らまないよう 40 文字で切る。null = 一度も読めていない */
    static String describeRead(String value, boolean masked) {
        if (value == null) return "nothing was read back";
        if (masked) return "read back " + value.length() + " masked characters";
        String shown = value.length() <= 40 ? value : value.substring(0, 40) + "...";
        return "read back \"" + shown + "\"";
    }

    /** 送ったのに1度も受理されなかった回を、送っていない回と分けて言う(どちらも accepted は 0) */
    private static String refusedSetTextFact(boolean attempted, int accepted) {
        return attempted && accepted == 0 ? "ACTION_SET_TEXT was sent but refused; " : "";
    }

    /** 期限切れの失敗に添える事実。**どれも失敗の時点の観測で、推測は入れない** ——
     *  「読みが古かった」のか「アプリが値を戻した」のかは、この4つが無いと記録から割れない。 */
    private static String failureFacts(UiAutomation ua, String lastRead, boolean masked,
                                       boolean lastRefreshOK, int accepted) {
        return describeRead(lastRead, masked)
                + ", refresh " + (lastRefreshOK ? "ok" : "failed")
                + ", ACTION_SET_TEXT accepted " + accepted + (accepted == 1 ? " time" : " times")
                + (imeWindowVisible(ua) ? ", the IME window is in front" : "");
    }

    /** `failureFacts` に、受理の後に読めていないときの事実を足した setTextAt 用。
     *  受理の後に読み直せなかった(欄が木に無い・取り直せない)とき、「read back」の値は ACTION_SET_TEXT の前の読みで、書いた後の値ではない。
     *  さらにキーボードが前にあるなら、欄が縮んだ窓の外(キーボードの下)へ押し出された可能性を事実として添える(欄の上の表示が伸びると起きる。OI-418) */
    private static String typeFailureFacts(UiAutomation ua, String lastRead, boolean masked, boolean lastRefreshOK,
                                           int accepted, boolean readAfterAccept, boolean fieldGone) {
        String facts = failureFacts(ua, lastRead, masked, lastRefreshOK, accepted);
        if (accepted == 0 || readAfterAccept) return facts;
        facts = "no read after ACTION_SET_TEXT was accepted (the \"read back\" value below is from before it, not the typed value): " + facts;
        if (fieldGone && imeWindowVisible(ua)) {
            facts += "; the field is no longer in the tree while the keyboard is up (it may have been pushed below the keyboard,"
                    + " e.g. by text above it growing; the text may already be in it: close the keyboard and read the field)";
        }
        return facts;
    }

    /** ref なしの入力・消去の前: 焦点のある欄があるのに IME の窓が前に無ければ、その欄の中心を1回タップして入力接続を
     *  張り直させる(`isFocusedEditable` と同じ理由: IME アクションの後の Flutter は焦点を残したままキーボードを閉じ、
     *  SET_TEXT がセマンティクスの値だけを書き換えて画面の欄に届かない)。焦点の欄が無い・読めないときは何もしない */
    static void tapFocusedEditableIfImeHidden(UiAutomation ua) {
        try {
            AccessibilityNodeInfo root = SnapshotBuilder.waitForRoot(ua, FOCUS_ROOT_WAIT_MS);
            AccessibilityNodeInfo focus = root == null ? null : focusedEditable(root);
            if (focus == null || !focus.refresh() || imeWindowVisible(ua)) return;
            // 押すと取り消せない実タップになるので、見えていない欄(帯の下・画面外)は押さない。物理キーボードの有無では分けない
            // (Flutter の入力接続の切れは IME の窓の有無と無関係に起き、押すのは焦点のある欄そのもの)
            if (!focus.isVisibleToUser()) return;
            Rect bounds = new Rect();
            focus.getBoundsInScreen(bounds);
            if (bounds.isEmpty()) return;
            tap(ua, bounds.exactCenterX(), bounds.exactCenterY());
        } catch (RuntimeException e) {
            // 読めない = 今までどおりそのまま撃つ
        }
    }

    /** id で引いた欄が今フォーカスを持ち、かつ IME が前面か(読めない・取り直せないときは false = 今までどおり撃つ) */
    static boolean isFocusedEditable(UiAutomation ua, double x, double y, String shortId) {
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            if (root == null) return false;
            Rect tmp = new Rect();
            java.util.List<AccessibilityNodeInfo> matches = new java.util.ArrayList<>();
            AccessibilityNodeInfo target = collectEditableById(root, shortId, (int) x, (int) y, tmp, matches);
            if (target == null && matches.size() == 1) target = matches.get(0);
            if (target == null && matches.isEmpty()) {
                target = editableInsideTagged(root, shortId, (int) x, (int) y, tmp);
            }
            // IME の窓が前に無い「焦点だけ残った欄」は欄が入力を受けていない: IME アクション(Enter)の後の Flutter は
            // a11y の焦点を残したままキーボードを閉じ、SET_TEXT がセマンティクスの値だけを書き換えて画面の欄に届かない。
            // その欄は撃たずに実タップして入力接続を張り直させる(false = 呼び手がタップする)
            return target != null && target.refresh() && target.isFocused() && imeWindowVisible(ua)
                    && UnofferedSetText.offers(target);  // 申告が無ければ焦点は外れた後の古い答えでありうる(Flutter)
        } catch (RuntimeException e) {
            return false;
        }
    }

    /**
     * resource-id(短縮形)優先でノードを探す。**id は画面内で一意とは限らない**
     * (Google マップの時刻ピッカーで時/分の EditText が同じ id を持つ)ので、一致が
     * 複数あるときは**先頭を採らず ref の座標で選び分ける**。1件目を採ると ref で指した欄と
     * 別の欄を操作する(実測: 分を clear したら時が消えた)。
     * 選び分けは「点を含む → 中心が最も近い」の順: **座標そのものへは落とさない** ——
     * IME の開閉でダイアログが数百 px 動くので、点一致だけだと "target node not found" になる。
     * setTextAppendingAt/clearTextAt の両方がここを通るので分岐を2箇所に書かない。
     */
    private static AccessibilityNodeInfo findEditable(AccessibilityNodeInfo root, String shortId,
                                                      int x, int y, Rect tmp) {
        if (shortId != null) {
            java.util.List<AccessibilityNodeInfo> matches = new java.util.ArrayList<>();
            AccessibilityNodeInfo containing = collectEditableById(root, shortId, x, y, tmp, matches);
            if (containing != null) return containing;
            if (matches.size() == 1) return matches.get(0);
            if (matches.size() > 1) return nearest(matches, x, y, tmp);
            AccessibilityNodeInfo inside = editableInsideTagged(root, shortId, x, y, tmp);
            if (inside != null) return inside;
            // 木のどこにも id が無い = 対象は消えた。座標へ落とすと同じ位置の別の欄へ書く。
            // id のノードが在るのに欄でない形(Compose の testTag が内側のノードに付く等)だけ座標で引く
            if (!hasNodeWithId(root, shortId)) return null;
        }
        return editableAt(root, x, y, tmp);
    }

    /**
     * 同じ id の候補から ref の点で中心が最も近いものを選ぶ。**包含一致は collectEditableById
     * が走査中に確定して返す**ので、ここに来る候補はいずれも点を含まない(判定軸はここでは
     * 中心距離だけ)。
     */
    private static AccessibilityNodeInfo nearest(java.util.List<AccessibilityNodeInfo> matches,
                                                 int x, int y, Rect tmp) {
        AccessibilityNodeInfo best = null;
        double bestDistance = Double.MAX_VALUE;
        for (AccessibilityNodeInfo node : matches) {
            node.getBoundsInScreen(tmp);
            double dx = tmp.centerX() - x;
            double dy = tmp.centerY() - y;
            double distance = dx * dx + dy * dy;
            if (distance < bestDistance) {
                bestDistance = distance;
                best = node;
            }
        }
        return best;
    }

    /**
     * 短縮 resource-id が一致する editable ノードを集める(SnapshotBuilder.shortResourceId
     * と同じ規則)。**点 (x,y) を含む一致は走査中に確定してその場で返す**(件数上限と無関係。
     * 一致が何件並んでいても対象は必ず見つかる)。含む一致が最後まで無かったときは
     * nearest() が matches 全件から中心距離で選ぶので、**matches の収集数に上限を付けない**
     * ——IME の開閉でダイアログが数百 px 動き点がどの欄にも乗らないケースがあり、上限を切ると
     * 対象が上限より後ろにあるとき別の欄を選んでしまう。
     */
    private static AccessibilityNodeInfo collectEditableById(AccessibilityNodeInfo node, String shortId,
                                            int x, int y, Rect tmp, java.util.List<AccessibilityNodeInfo> matches) {
        if (node == null) return null;
        String id = node.getViewIdResourceName();
        if (id != null && node.isEditable()) {
            int idx = id.indexOf("id/");
            String shortened = idx >= 0 ? id.substring(idx + 3) : id;
            if (shortId.equals(shortened)) {
                node.getBoundsInScreen(tmp);
                if (tmp.contains(x, y)) return node;
                matches.add(node);
            }
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo found = collectEditableById(node.getChild(i), shortId, x, y, tmp, matches);
            if (found != null) return found;
        }
        return null;
    }

    /**
     * id が**入力欄そのものでなく外側の入れ物**に付く形(Flutter の Semantics(identifier:)。入れ物は
     * editable でなく、欄は id を持たない)。入れ物の**今の枠**に収まる editable を返す。
     * これが無いと点(x,y)だけで追うことになり、キーボードが出て欄が動いた後は見失うか別の欄を掴む
     * (実測: 値は入っているのに読み返せず期限切れ)。同じ id の入れ物が複数あれば点に近いものを採る
     */
    private static AccessibilityNodeInfo editableInsideTagged(AccessibilityNodeInfo root, String shortId,
                                                              int x, int y, Rect tmp) {
        java.util.List<AccessibilityNodeInfo> tagged = new java.util.ArrayList<>();
        java.util.List<AccessibilityNodeInfo> editables = new java.util.ArrayList<>();
        java.util.ArrayDeque<AccessibilityNodeInfo> queue = new java.util.ArrayDeque<>();
        queue.add(root);
        while (!queue.isEmpty()) {
            AccessibilityNodeInfo node = queue.poll();
            if (node == null) continue;
            if (node.isEditable()) {
                editables.add(node);
            } else {
                String id = node.getViewIdResourceName();
                if (id != null) {
                    int idx = id.indexOf("id/");
                    if (shortId.equals(idx >= 0 ? id.substring(idx + 3) : id)) tagged.add(node);
                }
            }
            for (int i = 0; i < node.getChildCount(); i++) queue.add(node.getChild(i));
        }
        if (tagged.isEmpty()) return null;
        AccessibilityNodeInfo holder = tagged.size() == 1 ? tagged.get(0) : nearest(tagged, x, y, tmp);
        Rect frame = new Rect();
        holder.getBoundsInScreen(frame);
        java.util.List<AccessibilityNodeInfo> inside = new java.util.ArrayList<>();
        for (AccessibilityNodeInfo node : editables) {
            node.getBoundsInScreen(tmp);
            if (!tmp.isEmpty() && frame.contains(tmp)) inside.add(node);
        }
        if (inside.isEmpty()) return null;
        return inside.size() == 1 ? inside.get(0) : nearest(inside, frame.centerX(), frame.centerY(), tmp);
    }

    /**
     * タップした点(x,y)にある editable ノードを空文字へ全置換する(/clear の ref 経路)。
     * 追跡・フォーカスゲート・try/catch の規律は setTextAppendingAt と同一(そちらのコメント参照)。
     * **値を読んだノードを控え、以後はそのノードだけを読む**(受理の後に欄がキーボードで押し上げられると、撃つ前の点には
     * 欄が無いか別の欄がある = 別の欄を空と読むと誤った成功)。控えを取り直せないときに引き直すのは同じ id が1つだけのときで、
     * それ以外は見失ったと言う(古い読みを「値が残っている」の根拠にしない)。
     * 空への置換は冪等なので combined の1回構築は不要。マスク欄も「空」の読みは "" になる。
     * 期限内に確認できなければ 409(setTextAppendingAt の 500 とは意図的に異なる)。
     * **Android では 409 に受け皿が無い** —— ホストの typeDriver フォールバックが効くのは
     * iOS の hybrid だけ(ScenarioRunnerMain が iOS の分岐でしか typeDriver を渡さない)ので、
     * ここの 409 はそのままシナリオの失敗になる。判断材料は失敗文言に全部載せること。
     */
    static String clearTextAt(UiAutomation ua, double x, double y, String shortId, AccessibilityNodeInfo held,
                            int windowBeforePress, long timeoutMs) {
        long start = SystemClock.uptimeMillis();
        long deadline = start + timeoutMs;
        long focusGraceUntil = start + timeoutMs / 2;
        long lastClickAt = 0;
        long firstFireAt = 0;
        String lastState = "target node not found";
        boolean blindFired = false;
        boolean lastRefreshOK = false;  // 以下4つは期限切れの文言に載せる事実(failureFacts)
        String lastRead = null;
        boolean masked = false;
        int accepted = 0;
        AccessibilityNodeInfo pinned = null;  // 値を読んだ欄
        boolean unverifiableEmpty = false;    // 空の読みを「消えている」の根拠にできない欄(web の数値の欄)
        boolean lost = false;                 // 直近の周回で控えの欄を読めなかった
        HiddenBeforeWriting hiddenBefore = new HiddenBeforeWriting();
        boolean attempted = false;            // setTextAppendingAt と同じ
        Rect bounds = new Rect();
        while (true) {
            try {
                AccessibilityNodeInfo root = ua.getRootInActiveWindow();
                AccessibilityNodeInfo target = pinned != null ? pinned
                        : heldInFrontWindow(held, root) ? held
                        : root == null ? null
                        : findEditable(root, shortId, (int) x, (int) y, bounds);
                if (pinned == null && shortId == null && !mayUseRefound(held, windowBeforePress, root, target)) {
                    target = null;
                    lastState = OTHER_WINDOW_IN_FRONT;
                }
                // 読む前に取り直す(理由は setTextAppendingAt の同じ位置のコメント)。破損は再現していないが、
                // 古い空文字を読むと「消えていないのに成功」を黙って返す(コストは 1ノード1 IPC = 実測で誤差)
                boolean fresh = target != null && target.refresh();
                if (!fresh && pinned != null && shortId != null && root != null) {
                    target = soleEditableWithId(root, shortId);
                    fresh = target != null && target.refresh();
                }
                if (!attempted && hiddenBefore.closeIfHidden(ua, root, pinned != null ? pinned : held, shortId, windowBeforePress, fresh)) {
                    deadline = hiddenBefore.extend(deadline);
                    pinned = null;   // 何も書いていないので引き直してよい
                    continue;
                }
                lost = pinned != null && !fresh;
                if (lost) lastRefreshOK = false;
                if (target != null) {
                    lastRefreshOK = fresh;
                    if (!fresh) lastState = STALE_READ;
                }
                if (fresh) {
                    if (unverifiableEmpty && accepted > 0) return joinNotes(WebNumberField.UNVERIFIABLE_CLEAR_NOTE, hiddenBefore.note());
                    CharSequence remaining = WebNumberField.content(target);
                    if (remaining == null || remaining.length() == 0) {
                        // web の数値の欄は値があっても空と読める = 一度は "" を送ってから、確かめられないと言う
                        if (accepted == 0 && WebNumberField.matches(target)) unverifiableEmpty = true;
                        if (!unverifiableEmpty) return hiddenBefore.note();
                    }
                    pinned = target;
                    lastRead = remaining == null ? "" : remaining.toString();
                    masked = target.isPassword();
                    boolean focused = target.isFocused();
                    if (focused && firstFireAt != 0
                            && SystemClock.uptimeMillis() - firstFireAt >= REINJECT_AFTER_MS
                            && SystemClock.uptimeMillis() - lastClickAt >= REINJECT_AFTER_MS) {
                        reconnectInput(ua, target);   // setTextAppendingAt と同じ張り直し
                        lastClickAt = SystemClock.uptimeMillis();
                        firstFireAt = 0;
                    }
                    boolean offered = UnofferedSetText.offers(target);  // 申告が無い間は書かない(UnofferedSetText の doc)
                    if (focused && !offered) {
                        lastState = UnofferedSetText.notOffered(accepted);
                    } else if (focused || (offered && SystemClock.uptimeMillis() >= focusGraceUntil && !blindFired)) {
                        Bundle args = new Bundle();
                        args.putCharSequence(
                                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "");
                        attempted = true;
                        if (target.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
                            accepted++;
                            if (firstFireAt == 0) firstFireAt = SystemClock.uptimeMillis();
                            lastState = focused ? "ACTION_SET_TEXT was accepted but the value is still there"
                                                : "ACTION_SET_TEXT on an unfocused field did not take effect";
                            if (!focused) blindFired = true;
                        } else {
                            lastState = "ACTION_SET_TEXT refused (the input connection may not be established yet)";
                        }
                    } else if (!focused && SystemClock.uptimeMillis() - lastClickAt >= CLICK_RETRY_INTERVAL_MS) {
                        if (!target.isVisibleToUser()) {
                            target.performAction(AccessibilityNodeInfo.AccessibilityAction
                                    .ACTION_SHOW_ON_SCREEN.getId(), null);
                        }
                        target.performAction(AccessibilityNodeInfo.ACTION_CLICK);
                        lastClickAt = SystemClock.uptimeMillis();
                        lastState = "not focused (requesting focus with ACTION_CLICK)";
                    }
                }
            } catch (BridgeRouter.BridgeException e) {
                throw e;   // 撃たずに弾いた判断は再試行の対象ではない(上のコメント参照)
            } catch (RuntimeException e) {
                lastState = "the field changed while it was being read (the screen was still updating)";
                android.util.Log.w(BridgeInstrumentation.TAG, "stale node while injecting text: " + e);
            }
            if (SystemClock.uptimeMillis() >= deadline) {
                HiddenFieldReadback hidden = accepted > 0 && lost && !unverifiableEmpty
                        ? HiddenFieldReadback.closeKeyboardAndConfirmEmpty(ua, pinned, shortId, lastRead, masked) : null;
                if (hidden != null && hidden.shown) return joinNotes(HiddenFieldReadback.NOTE, hiddenBefore.note());
                throw new BridgeRouter.BridgeException(409,
                        "cannot clear the field that was tapped (" + (lost ? LOST_WHILE_CLEARING : lastState) + ", "
                        + timeoutMs + "ms waited; " + (hidden == null ? "" : hidden.fact + "; ") + hiddenBefore.fact()
                        + refusedSetTextFact(attempted, accepted)
                        + (lost ? "the \"read back\" value below is from before the field was lost: " : "")
                        + failureFacts(ua, lastRead, masked, lastRefreshOK, accepted) + ")"
                        + WebNumberField.fact(pinned != null ? pinned : held));
            }
            SystemClock.sleep(RETRY_POLL_MS);
        }
    }

    private static final String LOST_WHILE_CLEARING =
            "the field could not be found again, so whether it is empty is unknown";

    /** 短縮 id が一致する editable が木にちょうど1つのときだけそれ(0個・2個以上は null = 同じ欄と言えない) */
    static AccessibilityNodeInfo soleEditableWithId(AccessibilityNodeInfo root, String shortId) {
        AccessibilityNodeInfo found = null;
        java.util.ArrayDeque<AccessibilityNodeInfo> queue = new java.util.ArrayDeque<>();
        queue.add(root);
        while (!queue.isEmpty()) {
            AccessibilityNodeInfo node = queue.poll();
            if (node == null) continue;
            String id = node.isEditable() ? node.getViewIdResourceName() : null;
            if (id != null) {
                int idx = id.indexOf("id/");
                if (shortId.equals(idx >= 0 ? id.substring(idx + 3) : id)) {
                    if (found != null) return null;
                    found = node;
                }
            }
            for (int i = 0; i < node.getChildCount(); i++) queue.add(node.getChild(i));
        }
        return found;
    }

    /** 点(x,y)を bounds に含む editable ノード(最深一致)。無ければ null。 */
    private static AccessibilityNodeInfo editableAt(AccessibilityNodeInfo root, int x, int y, Rect tmp) {
        AccessibilityNodeInfo best = null;
        java.util.ArrayDeque<AccessibilityNodeInfo> queue = new java.util.ArrayDeque<>();
        queue.add(root);
        while (!queue.isEmpty()) {
            AccessibilityNodeInfo node = queue.poll();
            if (node == null) continue;
            node.getBoundsInScreen(tmp);
            // 子は親の bounds に含まれるとは限らない(スクロール等)ため枝刈りはしない
            if (node.isEditable() && tmp.contains(x, y)) best = node;  // BFS 後勝ち = より深い一致
            for (int i = 0; i < node.getChildCount(); i++) queue.add(node.getChild(i));
        }
        return best;
    }

    /**
     * フォーカス中の入力欄へ追記する(/type の ref なし経路)。
     * combined の1回構築・マスク長さ判定・try/catch は setTextAppendingAt と同じ規律
     * (そちらのコメント参照。読みから作り直すとマスク文字列の書き込み・二重追記になる)。
     */
    static String setTextAppending(UiAutomation ua, String text) {
        return setTextAppending(ua, text, SET_TEXT_APPENDING_DEADLINE_MS, false);
    }

    /** focusWaitMs = 焦点の欄が一度も見つからないまま待つ上限(TypeRequest.focusWaitMs)。欄を見つけた後の期限は変えない。
     *  replaceAll = 読めた中身へ継ぎ足さず全体を書き換える(TypeRequest.replaceLateContent) */
    static String setTextAppending(UiAutomation ua, String text, long focusWaitMs, boolean replaceAll) {
        long start = SystemClock.uptimeMillis();
        long deadline = start + SET_TEXT_APPENDING_DEADLINE_MS;
        long focusDeadline = Math.min(deadline, start + focusWaitMs);
        boolean fieldSeen = false;
        boolean attempted = false;  // performAction を一度でも呼んだか(戻り値は見ない)。INPUT_NOT_SENT_REASON の根拠
        String lastState = "no-input-focus: nothing has input focus (tap the field by ref first)";
        String combined = null;
        String before = null;
        boolean masked = false;
        boolean lastRefreshOK = false;  // 以下3つは期限切れの文言に載せる事実(failureFacts)
        String lastRead = null;
        int accepted = 0;
        AccessibilityNodeInfo pinned = null;  // 最初の SET_TEXT が受理されたノード。以後はこのノードだけ(setTextAppendingAt の同名の変数と同じ理由)
        String decorated = null;
        UnofferedSetText unoffered = new UnofferedSetText();
        while (true) {
            try {
                AccessibilityNodeInfo root = pinned != null ? null : SnapshotBuilder.waitForRoot(ua, FOCUS_ROOT_WAIT_MS);
                // 入れ物へ倒れた findFocus から combined を作ると空読み + 拒否で 2 秒待って 500
                // (focusedEditable の doc)
                AccessibilityNodeInfo focus = pinned != null ? pinned : root == null ? null : focusedEditable(root);
                // 読む前に取り直す(理由は setTextAppendingAt の同じ位置のコメント)
                boolean fresh = focus != null && focus.refresh();
                if (focus != null) {
                    fieldSeen = true;
                    lastRefreshOK = fresh;
                    if (!fresh) lastState = STALE_READ;
                }
                if (fresh) {
                    CharSequence existing = WebNumberField.content(focus);
                    String current = existing == null ? "" : existing.toString();
                    lastRead = current;
                    if (combined != null && applied(current, combined, masked, before, accepted)) {
                        logReformatted(current, combined, masked);
                        rememberDecoration(focus, combined, current, masked);
                        return joinNotes(joinNotes(joinNotes(joinNotes(truncationNote(current, combined, masked), reformatNote(current, combined, masked)),
                                noKeyboardInputNote(ua, focus)),
                                offKeyboardNote(focus, text)), decorated);
                    }
                    boolean offered = UnofferedSetText.offers(focus);
                    if (!offered) {
                        String note = unoffered.typeByKeysWhenReady(ua, focus, current, text, accepted, before);
                        if (note != null) return joinNotes(note, decorated);
                        lastState = unoffered.state;
                    } else if (combined == null) {
                        masked = focus.isPassword();
                        before = current;
                        if (replaceAll) {
                            combined = text;
                        } else {
                            rejectMaskedAppend(masked, current);
                            combined = appendOrReplaceSelection(focus, current, text);
                            decorated = joinNotes(decorationNote(focus, current), replacedSelectionNote(focus, current));
                        }
                    }
                    if (offered) {
                        Bundle args = new Bundle();
                        args.putCharSequence(
                                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, combined);
                        attempted = true;
                        if (focus.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
                            accepted++;
                            if (pinned == null) pinned = focus;
                            lastState = "ACTION_SET_TEXT was accepted but the read-back never showed the new value";
                        } else {
                            lastState = "this field does not accept ACTION_SET_TEXT (a WebView, for example)";
                        }
                    }
                }
            } catch (BridgeRouter.BridgeException e) {
                throw e;   // 撃たずに弾いた判断は再試行の対象ではない(上のコメント参照)
            } catch (RuntimeException e) {
                lastState = "the field changed while it was being read (the screen was still updating)";
                android.util.Log.w(BridgeInstrumentation.TAG, "stale node while injecting text: " + e);
            }
            if (SystemClock.uptimeMillis() >= (fieldSeen ? deadline : focusDeadline)) {
                if (pinned == null) logFocusSearchFacts(ua);
                throw new BridgeRouter.BridgeException(500, lastState + " (" + ((fieldSeen ? deadline : focusDeadline) - start) + "ms waited; "
                        + failureFacts(ua, lastRead, masked, lastRefreshOK, accepted) + ")"
                        + deliveryUnknownNote(accepted)
                        + (lastRefreshOK ? WebNumberField.unread(pinned, accepted, lastRead, combined) : ""), attempted ? null : BridgeRouter.INPUT_NOT_SENT_REASON);
            }
            SystemClock.sleep(RETRY_POLL_MS);
        }
    }

    /** 焦点の欄を最後まで見つけられなかったときの測定(logcat のみ・判定には使わない): 根の有無・子の数・findFocus の戻り・focusedEditable の結果 */
    private static void logFocusSearchFacts(UiAutomation ua) {
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            if (root == null) {
                android.util.Log.w(BridgeInstrumentation.TAG, "type: no focused field; getRootInActiveWindow=null");
                return;
            }
            AccessibilityNodeInfo input = root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
            AccessibilityNodeInfo editable = focusedEditable(root);
            android.util.Log.w(BridgeInstrumentation.TAG, "type: no focused field; root=" + root.getClassName()
                    + " children=" + root.getChildCount()
                    + " findFocus(INPUT)=" + (input == null ? "null" : input.getClassName() + " editable=" + input.isEditable()
                            + " password=" + input.isPassword() + " focused=" + input.isFocused())
                    + " focusedEditable=" + (editable == null ? "null" : String.valueOf(editable.getClassName())));
        } catch (RuntimeException e) {
            android.util.Log.w(BridgeInstrumentation.TAG, "type: no focused field; facts unreadable: " + e);
        }
    }

    /** 押す前の焦点の欄(無ければ null)。try/catch で null に倒す(取れないときは「前は無かった」= 従来の回す側) */
    static AccessibilityNodeInfo focusedEditableNow(UiAutomation ua) {
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            return root == null ? null : focusedEditable(root);
        } catch (RuntimeException e) {
            return null;
        }
    }

    /** 焦点の欄が今あり、かつ押す前の焦点の欄と別物(前が無い含む)。同じ欄のままなら押した要素は入力欄ではない
     *  (静的テキストを押しても焦点は動かない)ので、その欄へ打たず失敗させる。equals はノードの source id・window・接続の一致 */
    private static boolean focusMovedSincePress(AccessibilityNodeInfo now, AccessibilityNodeInfo before) {
        return now != null && (before == null || !now.equals(before));
    }

    /**
     * 入力フォーカスを持つ**編集可能な**ノード(ref なしの clear / IME Enter の対象)。
     * `findFocus(FOCUS_INPUT)` は Flutter で半分の確率でフォーカス中の欄ではなく FlutterView の
     * 入れ物(FrameLayout・editable=false・text=null・子 1 つ)を返す(実機 Pixel 4a・2026-09-06 の
     * logcat プローブ。Flutter の a11y ブリッジが入力フォーカスのセマンティクスノードを持って
     * いない瞬間は、フレームワークがフォーカスを持つ View 自体へ倒す)。入れ物を「空」と読めば
     * 黙って成功、SET_TEXT を撃てば拒否(409)になる —— 10 周中 5 周がこれだった。
     * 編集可能でなければ木から `isFocused && isEditable` を探し、無ければ null
     * (呼び手が期限まで引き直す)。
     */
    static AccessibilityNodeInfo focusedEditable(AccessibilityNodeInfo root) {
        AccessibilityNodeInfo focus = root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
        if (focus != null && focus.isEditable()) {
            // **findFocus が返すノードの isFocused は焦点を移した後も true のまま古い**(Pixel 4a・Android 13 の Compose:
            // 取り直すと false で、別の欄が true。logcat で実測)。取り直して今も焦点が立っているときだけ採る
            if (focus.refresh() && focus.isFocused()) return focus;
            AccessibilityNodeInfo other = findFocusedEditable(root);
            // 木のどこにも焦点が見えなければ従来どおり findFocus の欄(焦点が一瞬どこにも無い Flutter 等)
            return other != null ? other : focus;
        }
        return findFocusedEditable(root);
    }

    /** 木から `isFocused && isEditable` を探す。**editable は取り直してから isFocused を読む**(木のキャッシュの isFocused は古いことがある) */
    private static AccessibilityNodeInfo findFocusedEditable(AccessibilityNodeInfo node) {
        if (node == null) return null;
        if (node.isEditable() && node.refresh() && node.isFocused()) return node;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo hit = findFocusedEditable(node.getChild(i));
            if (hit != null) return hit;
        }
        return null;
    }

    /**
     * フォーカス中の入力欄を空文字へ全置換する(/clear の ref なし経路)。
     * **ref あり(clearTextAt)と同じ再試行の規律**: フォーカスは毎回引き直し、読む前に refresh、
     * 空を読めたら成功(ACTION_SET_TEXT の true は受理であって反映ではない)、期限まで撃ち直す(performAction の false は一瞬の拒否のことがある)。
     * 対象なし/期限切れは 409(setTextAppending の 500 とは意図的に異なる。
     * **Android には typeDriver が無いのでそのまま失敗になる** —— clearTextAt の doc 参照)。
     */
    static String clearFocused(UiAutomation ua, long timeoutMs, long focusWaitMs) {
        long start = SystemClock.uptimeMillis();
        long deadline = start + timeoutMs;
        long focusDeadline = Math.min(deadline, start + focusWaitMs);  // 以下3つは setTextAppending と同じ
        boolean fieldSeen = false;
        boolean attempted = false;
        String lastState = "no-input-focus: nothing has input focus (tap the field by ref first)";
        boolean lastRefreshOK = false;  // 以下4つは期限切れの文言に載せる事実(failureFacts)
        String lastRead = null;
        boolean masked = false;
        int accepted = 0;
        // 最初の SET_TEXT が受理された欄。以後はこの欄だけを読む(空になった欄から前の欄へ焦点を戻すアプリで、
        // 引き直すと別の欄まで消して成功を返す)
        AccessibilityNodeInfo pinned = null;
        String pinnedId = null, pinnedWrapper = null;
        boolean unverifiableEmpty = false;
        boolean lost = false;
        while (true) {
            try {
                AccessibilityNodeInfo root = pinned != null ? null : ua.getRootInActiveWindow();
                AccessibilityNodeInfo focus = pinned != null ? pinned : root == null ? null : focusedEditable(root);
                boolean fresh = focus != null && focus.refresh();   // 読む前に取り直す(clearTextAt と同じ理由)
                if (!fresh && pinnedId != null && (root = ua.getRootInActiveWindow()) != null) {
                    // 受理の後に欄のノードが作り直された: 同じ id の欄が1つだけならそれ(clearTextAt と同じ)
                    focus = soleEditableWithId(root, pinnedId);
                    fresh = focus != null && focus.refresh();
                }
                lost = pinned != null && !fresh;
                if (focus != null) {
                    fieldSeen = true;
                    lastRefreshOK = fresh;
                    if (!fresh) lastState = STALE_READ;
                }
                if (fresh) {
                    if (unverifiableEmpty && accepted > 0) return WebNumberField.UNVERIFIABLE_CLEAR_NOTE;
                    CharSequence remaining = WebNumberField.content(focus);
                    if (remaining == null || remaining.length() == 0) {
                        if (accepted == 0 && WebNumberField.matches(focus)) unverifiableEmpty = true;
                        if (!unverifiableEmpty) return null;
                    }
                    lastRead = remaining == null ? "" : remaining.toString();
                    masked = focus.isPassword();
                    if (UnofferedSetText.offers(focus)) {
                        Bundle args = new Bundle();
                        args.putCharSequence(
                                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "");
                        attempted = true;
                        if (focus.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
                            accepted++;
                            pinned = focus;
                            pinnedId = SnapshotBuilder.shortResourceId(focus.getViewIdResourceName()); pinnedWrapper = HiddenFieldReadback.wrapperId(focus);
                            lastState = "ACTION_SET_TEXT was accepted but the value is still there";
                        } else {
                            lastState = "this field does not accept ACTION_SET_TEXT (a WebView, for example)";
                        }
                    } else {
                        lastState = UnofferedSetText.notOffered(accepted);
                    }
                }
            } catch (RuntimeException e) {
                lastState = "the field changed while it was being read (the screen was still updating)";
                android.util.Log.w(BridgeInstrumentation.TAG, "stale node while injecting text: " + e);
            }
            if (SystemClock.uptimeMillis() >= (fieldSeen ? deadline : focusDeadline)) {
                HiddenFieldReadback hidden = accepted > 0 && lost && !unverifiableEmpty
                        ? HiddenFieldReadback.closeKeyboardAndConfirmEmpty(ua, pinned, pinnedId != null ? pinnedId : pinnedWrapper, lastRead, masked) : null;
                if (hidden != null && hidden.shown) return HiddenFieldReadback.NOTE;
                throw new BridgeRouter.BridgeException(409, (lost ? LOST_WHILE_CLEARING : lastState) + " (" + ((fieldSeen ? deadline : focusDeadline) - start) + "ms waited; "
                        + (hidden == null ? "" : hidden.fact + "; ")
                        + failureFacts(ua, lastRead, masked, lastRefreshOK, accepted) + ")",
                        attempted ? null : BridgeRouter.INPUT_NOT_SENT_REASON);
            }
            SystemClock.sleep(RETRY_POLL_MS);
        }
    }

    /**
     * フォーカス中の入力欄へ IME の「実行」アクションを直接発火する(ACTION_IME_ENTER、API 30+)。
     * keyevent 66 はソフトキーボード表示中の View/XML EditText では IME に吸われ
     * OnEditorActionListener に届かない(Compose は独自のキーイベント処理経路のため keyevent でも
     * 発火する。実機実測で確認済み)。呼び出し元 BridgeRouter が API レベルを判定してから呼ぶこと
     * (この関数自体は SDK_INT を見ない)。戻り値は応答の note(null = 言うことが無い。imeActionNotDeliveredNote)。
     */
    static String pressImeEnter(UiAutomation ua) {
        AccessibilityNodeInfo root = SnapshotBuilder.waitForRoot(ua, IME_ENTER_ROOT_WAIT_MS);
        // 入れ物へ倒れた findFocus に ACTION_IME_ENTER を撃つと必ず失敗する(focusedEditable の doc)
        AccessibilityNodeInfo focus = root == null ? null : focusedEditable(root);
        if (focus == null) {
            // 木に焦点の欄が無くても、前面のアプリの欄が生きた入力接続を持っていれば欄は焦点を持っている(横向きの Flutter のダイアログは
            // キーボードに押し潰された欄を木から落とす。そのとき keyevent 66 は欄に届き単一行の IME アクションを起こすと実測)。目印を付けない
            // 409 でホストのキーイベント経路へ回す。接続が無い・読めない・持ち主が別のアプリなら「誰も受け取らない」の目印を付ける
            // (別のアプリの欄へ黙って Enter を送らない)。接頭辞 field-not-in-tree はホストが注記を立てる目印(AndroidDriver.fieldNotInTreeMarker)
            // **Enter が改行になる欄(EditorInfo)は回さない**: 木から落ちた View の複数行の欄へのキーイベントは改行を入れず焦点を別の部品へ
            // 移した(実機 Pixel 4a / 3a の E2E-Android `#field_multiline`・dumpsys の mServedView が btn_back へ)。欄に届くかを端末側で
            // 見分けられないので、改行の欄は断る(届かない Enter を緑にしない。接頭辞 multi-line-not-in-tree はホストが止める目印 =
            // AndroidDriver.multiLineNotInTreeMarker)
            int owned = liveConnectionOwnedBy(ua, root == null ? null : root.getPackageName());
            if (owned == OWNED_SUBMITS) {
                throw new BridgeRouter.BridgeException(409,
                        "field-not-in-tree: the focused field is not in the accessibility tree but its input connection is live: Enter is sent as a key event");
            }
            if (owned == OWNED_NEW_LINE) {
                throw new BridgeRouter.BridgeException(409,
                        "multi-line-not-in-tree: the focused field makes a new line on Enter but is not in the accessibility tree, so a key event Enter is not known to reach it");
            }
            throw new BridgeRouter.BridgeException(409,
                    "no-input-focus: nothing has input focus (tap the field by ref first)", BridgeRouter.INPUT_NOT_SENT_REASON);
        }
        // 入力接続が閉じている欄へは撃たない。Flutter は IME アクションで接続を閉じても a11y の焦点を残し、ACTION_IME_ENTER を
        // 接続の有無を見ずに true で受けて捨てる(2回目の pressEnter が ok のまま届かない = OI-163 ⑬)。読めない(null)ときは撃つ。
        // 接頭辞 no-input-focus はホストがキーイベントへ落とさない目印(AndroidDriver.noInputFocusMarker)
        ServedEditor served = servedEditor(ua);
        if (Boolean.FALSE.equals(served.live)) {
            throw new BridgeRouter.BridgeException(409,
                    "no-input-focus: the focused field has no live input connection (tap the field by ref first)");
        }
        // **Enter が改行になる欄では撃たない**(ホストの keyevent 66 = 改行へ回す)。ACTION_IME_ENTER は複数行の RN / Compose で
        // 改行にもアクションにもならないのに true を返す(実機 Pixel 3a: 値が変わらず ime=0。keyevent 66 は改行が入った)。
        // **Compose を一律に keyevent へ回さない**: keyevent 66 は単一行の ImeAction.Next を起こさない(E2EX-CMP 入力の種類 S0020)
        if (enterMakesNewLine(ua, focus)) {
            throw new BridgeRouter.BridgeException(409, "multi-line field: Enter is sent as a key event (a new line)");
        }
        // 撃つ前に読む(撃った後は焦点が次の欄へ移りうる)
        String note = imeActionNotDeliveredNote(focus, parseEditor(served.editorBlock, focus.getPackageName()));
        // ホストがキーイベント経路へフォールバックできるよう、失敗は 409 で返す(500 にしない)
        if (!focus.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.getId())) {
            throw new BridgeRouter.BridgeException(409, "the IME Enter action could not be performed");
        }
        return note;
    }

    /** ACTION_IME_ENTER が View の TextView へ届ける actionId は android:imeActionId(既定 0)で、imeOptions のアクションではない
     *  (TextView.onEditorAction(getImeActionId()))。actionId を見て確定するリスナーは動かないのに true が返るので注記で言う。
     *  アクションを届ける口は IME の InputConnection だけでブリッジには無い。**GO / SEARCH / SEND だけ** —— NEXT / DONE は
     *  無指定の単一行の欄にも TextView が自分で立てるので、言うとほぼ全部の欄に付く。Compose(onImeAction が動く)・
     *  Web・TextView でない欄(Flutter)には言わない */
    private static String imeActionNotDeliveredNote(AccessibilityNodeInfo focus, int[] editor) {
        if (editor == null || editor[2] != 0) return null;
        int action = editor[1] & IME_MASK_ACTION;
        String name = action == IME_ACTION_GO ? "go" : action == IME_ACTION_SEARCH ? "search" : action == IME_ACTION_SEND ? "send" : null;
        if (name == null || isComposeNode(focus) || !isTextViewNode(focus)) return null;
        return "Enter was sent with action id 0 (Android's accessibility Enter action), not the field's keyboard action (" + name
                + "): a listener that reacts only to that action id does not run, so check that the submit happened";
    }

    /** View の TextView が作ったノードか(文字の位置の追加データを出す。Web の Chromium も出すので役割の印で除く) */
    private static boolean isTextViewNode(AccessibilityNodeInfo node) {
        java.util.List<String> keys = node.getAvailableExtraData();
        return keys != null && keys.contains("android.view.accessibility.extra.DATA_TEXT_CHARACTER_LOCATION_KEY")
                && !node.getExtras().containsKey("AccessibilityNodeInfo.chromeRole");
    }

    /** 入力接続の有無(servedInputConnection と同じ 3 値)と mInputEditorInfo の塊(null = 読めない) */
    private static final class ServedEditor {
        Boolean live;
        String editorBlock;
    }

    /** servedInputConnection と editorInfo を `dumpsys input_method` 1回で読む(pressEnter の緑の回の読みを増やさない) */
    private static ServedEditor servedEditor(UiAutomation ua) {
        ServedEditor out = new ServedEditor();
        StringBuilder block = null;
        try (java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.InputStreamReader(
                new android.os.ParcelFileDescriptor.AutoCloseInputStream(ua.executeShellCommand("dumpsys input_method")),
                java.nio.charset.StandardCharsets.UTF_8))) {
            String line;
            int lines = 0;
            while ((line = reader.readLine()) != null && ++lines <= EDITOR_INFO_SCAN_MAX_LINES) {
                if (out.editorBlock == null) {
                    if (block != null) {
                        block.append(line).append('\n');
                        if (line.contains("hintLocales=")) out.editorBlock = block.toString();
                    } else if (line.contains("mInputEditorInfo:")) {
                        block = new StringBuilder();
                    }
                }
                if (out.live == null) {
                    for (String key : SERVED_INPUT_CONNECTION_KEYS) {
                        int at = line.indexOf(key);
                        if (at < 0) continue;
                        String value = line.substring(at + key.length()).trim();
                        if (!value.isEmpty()) out.live = !value.equals("null");
                        break;
                    }
                }
                if (out.live != null && out.editorBlock != null) break;
            }
        } catch (Exception e) {
            return out;
        }
        if (out.editorBlock == null && block != null) out.editorBlock = block.toString();
        return out;
    }

    /** Compose のセマンティクスノードか(Compose は追加データの鍵に自分の semantics id を出す。実機 Pixel 3a の CMP で確認) */
    private static boolean isComposeNode(AccessibilityNodeInfo node) {
        java.util.List<String> keys = node.getAvailableExtraData();
        return keys != null && keys.contains("androidx.compose.ui.semantics.id");
    }

    /** 応答の note に足す、焦点の欄が単一行だという事実の文(ホストの AndroidDriver.singleLineFieldMarker と同期。
     *  ホストはこの文があるときだけ単一行の欄向けの対処を言う) */
    static final String SINGLE_LINE_FIELD_NOTE = "the field that took the text is single-line";

    /** 打った欄が単一行と確かめられるとき SINGLE_LINE_FIELD_NOTE、分からないとき null。a11y の isMultiLine の false は
     *  単一行の根拠にならない(Compose・Flutter は複数行の欄でも申告しない。View と className でも見分けられない)ので、
     *  どの欄も IME の EditorInfo の複数行フラグで確かめる(読めなければ null = 言わない) */
    static String singleLineFieldNote(UiAutomation ua) {
        AccessibilityNodeInfo focus = focusedEditableNow(ua);
        if (focus == null || focus.isMultiLine()) return null;
        int[] editor = editorInfo(ua, focus);
        if (editor == null || (editor[0] & TYPE_TEXT_FLAG_MULTI_LINE) != 0) return null;
        return SINGLE_LINE_FIELD_NOTE;
    }

    /** EditorInfo.TYPE_TEXT_FLAG_MULTI_LINE / IME_FLAG_NO_ENTER_ACTION / IME_MASK_ACTION / IME_ACTION_NONE */
    private static final int TYPE_TEXT_FLAG_MULTI_LINE = 0x20000;
    private static final int IME_FLAG_NO_ENTER_ACTION = 0x40000000;
    private static final int IME_MASK_ACTION = 0xff;
    private static final int IME_ACTION_NONE = 1;
    private static final int IME_ACTION_GO = 2;
    private static final int IME_ACTION_SEARCH = 3;
    private static final int IME_ACTION_SEND = 4;
    private static final java.util.regex.Pattern EDITOR_ACTION_ID = java.util.regex.Pattern.compile("actionId=(-?\\d+)");
    private static final java.util.regex.Pattern EDITOR_INPUT_TYPE = java.util.regex.Pattern.compile("inputType=0x([0-9a-fA-F]+)");
    private static final java.util.regex.Pattern EDITOR_IME_OPTIONS = java.util.regex.Pattern.compile("imeOptions=0x([0-9a-fA-F]+)");
    private static final java.util.regex.Pattern EDITOR_PACKAGE = java.util.regex.Pattern.compile("packageName=(\\S+)");
    /** mInputEditorInfo の塊を探して読む行数の上限(IMMS の節は実機 Pixel 3a で約 700 行。この先は IME 自身の巨大な dump) */
    private static final int EDITOR_INFO_SCAN_MAX_LINES = 3000;

    /**
     * 焦点の欄でソフトキーボードの Enter が**改行**になるか。規則はキーボードの Enter と同じ: 複数行で、かつ Enter をアクションに
     * しない(IME_FLAG_NO_ENTER_ACTION か、アクションが無い)ときだけ改行。複数行でもアクション(送信・次へ等)を持つ欄はアクション
     * (Emulator の CMP: 複数行 inputType=0x28001 imeOptions=0x42000000 / 「姓」0x28001・0x2000005 = 次へ / 単一行 0x8001)。
     * imeOptions は a11y に出ないので IME の今の欄(`dumpsys input_method` の mInputEditorInfo)で見る。**読むのは複数行を申告した欄と
     * Compose の欄だけ**(Compose は isMultiLine を申告しない。View の単一行は読まない)。読めない・別のアプリなら a11y の申告に倒す
     */
    private static boolean enterMakesNewLine(UiAutomation ua, AccessibilityNodeInfo focus) {
        boolean multiLine = focus.isMultiLine();
        if (!multiLine && !isComposeNode(focus)) return false;
        Boolean byEditor = editorEnterIsNewLine(ua, focus);
        return byEditor != null ? byEditor : multiLine;
    }

    /**
     * IME が今つないでいる欄の EditorInfo から、Enter が改行になるか(null = 読めない・形が違う・別のアプリ)。
     * **必要な塊を読んだら流れを閉じる** —— dump の大半は IME 自身の dump(実機 Pixel 3a の Gboard で約 1.1MB・全部読むと
     * adb 越しで 0.4〜1 秒、塊の後で閉じると 0.15〜0.3 秒)。
     * 同じアプリの直前の欄の EditorInfo が残っている瞬間は見分けられない(Compose の欄はどれも fieldId=-1)。焦点の移動と打鍵の
     * 読み返しを待つ type の直後にはまず起きない(再現していない)
     */
    private static Boolean editorEnterIsNewLine(UiAutomation ua, AccessibilityNodeInfo focus) {
        int[] editor = editorInfo(ua, focus);
        if (editor == null) return null;
        return enterIsNewLine(editor[0], editor[1]);
    }

    /** ソフトキーボードの Enter が改行になる EditorInfo か(複数行で、Enter をアクションにしない) */
    private static boolean enterIsNewLine(int inputType, int imeOptions) {
        if ((inputType & TYPE_TEXT_FLAG_MULTI_LINE) == 0) return false;
        int action = imeOptions & IME_MASK_ACTION;
        return (imeOptions & IME_FLAG_NO_ENTER_ACTION) != 0 || action == 0 || action == IME_ACTION_NONE;
    }

    /** IME が今つないでいる欄の {inputType, imeOptions, actionId}(null = 読めない・形が違う・別のアプリ。actionId は読めなければ -1) */
    private static int[] editorInfo(UiAutomation ua, AccessibilityNodeInfo focus) {
        CharSequence pkg = focus.getPackageName();
        if (pkg == null) return null;
        StringBuilder block = null;
        try (java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.InputStreamReader(
                new android.os.ParcelFileDescriptor.AutoCloseInputStream(ua.executeShellCommand("dumpsys input_method")),
                java.nio.charset.StandardCharsets.UTF_8))) {
            String line;
            int lines = 0;
            while ((line = reader.readLine()) != null && ++lines <= EDITOR_INFO_SCAN_MAX_LINES) {
                if (block == null) {
                    if (line.contains("mInputEditorInfo:")) block = new StringBuilder();
                    continue;
                }
                block.append(line).append('\n');
                if (line.contains("hintLocales=")) break;
            }
        } catch (Exception e) {
            return null;
        }
        return block == null ? null : parseEditor(block.toString(), pkg);
    }

    private static int[] parseEditor(String block, CharSequence pkg) {
        if (block == null || pkg == null) return null;
        java.util.regex.Matcher type = EDITOR_INPUT_TYPE.matcher(block);
        java.util.regex.Matcher options = EDITOR_IME_OPTIONS.matcher(block);
        java.util.regex.Matcher owner = EDITOR_PACKAGE.matcher(block);
        if (!type.find() || !options.find() || !owner.find() || !owner.group(1).equals(pkg.toString())) return null;
        java.util.regex.Matcher actionId = EDITOR_ACTION_ID.matcher(block);
        try {
            return new int[] {(int) Long.parseLong(type.group(1), 16), (int) Long.parseLong(options.group(1), 16),
                    actionId.find() ? Integer.parseInt(actionId.group(1)) : -1};
        } catch (NumberFormatException e) {
            return null;
        }
    }

    /**
     * ダブルタップ。2回のタップは**同じ downTime を共有しない**(別ストローク)が、
     * GestureDetector は「1回目の UP から DOUBLE_TAP_TIMEOUT(既定 300ms)以内の DOWN」を
     * ダブルタップと見なすので、間隔は固定 60ms にする。**ホストから2回 /tap を撃つ形にはできない**
     * (HTTP の往復だけで 300ms を超えることがあり、単タップ2回に化ける)。
     * 座標は動かさない(タップスロップを超えると別ジェスチャになる)。
     */
    static void doubleTap(UiAutomation ua, double x, double y) {
        tap(ua, x, y);
        SystemClock.sleep(DOUBLE_TAP_GAP_MS);
        tap(ua, x, y);
    }

    /** 60Hz フレーム間隔(swipe の sleep(16) と同じ刻み。gesture のチェックポイント生成用) */
    private static final long GESTURE_TICK_MS = 16;

    /**
     * 指ごとの時刻つき経路(BridgeRouter.parseFingers が検証・変換済み。fingers[i][j] = {x,y,t秒})を
     * 1回の多点タッチ列として再生する(DSL の gesture / MCP の ft_gesture の実体。**pinch も
     * これを通す** —— 指の置き方はホストの `FTCore.PinchGesture` が決め、fingers として
     * ちょうど2本届く)。各指は自分の最初の点で押し、最後の点で離す(同座標が続く区間 = 静止。
     * 位置は positionAt の線形補間なので t が進んでも座標は変わらない)。
     *
     * 規律: **ACTION_POINTER_DOWN/UP は pointer index を action へ埋める**・
     * **MOVE は現在アクティブな指ぶんの座標を必ず1イベントに載せる**。pointer id は指の配列添字で
     * 固定する(押す/離す順が入れ替わっても id は変わらない。index だけがそのときのアクティブ
     * 集合で決まる)。**単点の DOWN/UP も pointerEvent で作る** —— event() は id 0 固定なので、
     * 2本目の指が先に押す/最後まで残る形で同じタッチ列の中の id が食い違う(不整合な列は捨てられうる)。
     *
     * チェックポイントは「GESTURE_TICK_MS 刻み」と「各指の押下/離脱の実時刻」の和集合。各
     * チェックポイントは基準時刻 `base` からの絶対時刻まで sleep してから撃つ —— 固定 16ms を
     * 毎回加算する形(swipe と同じ)は、長いジェスチャでは注入のオーバーヘッドぶんのドリフトが
     * 蓄積するため使わない。
     *
     * 注入が途中で失敗しても finally で残っている指を全部離す(端末にタッチを残さないため。
     * 後始末自体の失敗は元の例外を隠さないよう握りつぶす)。
     */
    static void gesture(UiAutomation ua, double[][][] fingers) {
        int n = fingers.length;
        long[] downMs = new long[n];
        long[] upMs = new long[n];
        for (int i = 0; i < n; i++) {
            double[][] points = fingers[i];
            downMs[i] = Math.round(points[0][2] * 1000);
            upMs[i] = Math.round(points[points.length - 1][2] * 1000);
            // 丸めで区間(1ms未満)が潰れたときの保険。押した瞬間に離す形は表現できない
            if (upMs[i] <= downMs[i]) upMs[i] = downMs[i] + 1;
        }
        long globalStart = downMs[0], globalEnd = upMs[0];
        for (int i = 1; i < n; i++) {
            globalStart = Math.min(globalStart, downMs[i]);
            globalEnd = Math.max(globalEnd, upMs[i]);
        }
        java.util.TreeSet<Long> checkpoints = new java.util.TreeSet<>();
        for (long t = globalStart; t < globalEnd; t += GESTURE_TICK_MS) checkpoints.add(t);
        checkpoints.add(globalEnd);
        for (int i = 0; i < n; i++) {
            checkpoints.add(downMs[i]);
            checkpoints.add(upMs[i]);
        }

        // 拒否(500)の失敗文の events= が何番目のイベントで拒否されたかを言う(tapAppIcon のドロワーを開く払いはこの経路)
        // 1つのチェックポイントで複数の指が押す・離すと複数のイベントになる = 上限はチェックポイント + 指ごとの押す・離す
        SwipeTrace trace = new SwipeTrace("gesture", checkpoints.size() + 2 * n);
        long base = SystemClock.uptimeMillis();
        long downTime = base + globalStart;
        boolean[] active = new boolean[n];
        try {
            for (long t : checkpoints) {
                sleepUntilUptime(base + t);
                long eventTime = base + t;
                double tSec = t / 1000.0;
                boolean transitioned = false;
                for (int i = 0; i < n; i++) {
                    if (active[i] || downMs[i] != t) continue;
                    active[i] = true;
                    int[] ids = activeIndices(active);
                    if (ids.length == 1) {
                        // 指が0本から置く DOWN は新しいタッチ列 = downTime を取り直す。古いままだと GestureDetector が
                        // 長押しの予約時刻(downTime + 長押し時間)を過ぎた扱いにし、短いタップが長押しになる
                        downTime = eventTime;
                        injectTraced(ua, pointerEvent(downTime, eventTime, MotionEvent.ACTION_DOWN, ids, fingers, tSec), trace);
                    } else {
                        int idx = indexOf(ids, i);
                        int action = MotionEvent.ACTION_POINTER_DOWN
                                | (idx << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
                        injectTraced(ua, pointerEvent(downTime, eventTime, action, ids, fingers, tSec), trace);
                    }
                    transitioned = true;
                }
                for (int i = 0; i < n; i++) {
                    if (!active[i] || upMs[i] != t) continue;
                    int[] ids = activeIndices(active);
                    if (ids.length == 1) {
                        injectTraced(ua, pointerEvent(downTime, eventTime, MotionEvent.ACTION_UP, ids, fingers, tSec), trace);
                    } else {
                        int idx = indexOf(ids, i);
                        int action = MotionEvent.ACTION_POINTER_UP
                                | (idx << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
                        injectTraced(ua, pointerEvent(downTime, eventTime, action, ids, fingers, tSec), trace);
                    }
                    active[i] = false;
                    transitioned = true;
                }
                if (!transitioned) {
                    int[] ids = activeIndices(active);
                    if (ids.length > 0) {
                        injectTraced(ua, pointerEvent(downTime, eventTime, MotionEvent.ACTION_MOVE, ids, fingers, tSec), trace);
                    }
                }
            }
            // 判定には使わない記録(swipe と同じ閾値)
            if (trace.firstMoveGapActualMs() > SWIPE_GAP_LOG_THRESHOLD_MS) {
                android.util.Log.w(BridgeInstrumentation.TAG, "gesture injection timing: " + trace.summary());
            }
        } finally {
            for (int i = 0; i < n; i++) {
                if (!active[i]) continue;
                try {
                    long releaseTime = SystemClock.uptimeMillis();
                    double tSec = upMs[i] / 1000.0;
                    int[] ids = activeIndices(active);
                    if (ids.length == 1) {
                        inject(ua, pointerEvent(downTime, releaseTime, MotionEvent.ACTION_UP, ids, fingers, tSec));
                    } else {
                        int idx = indexOf(ids, i);
                        int action = MotionEvent.ACTION_POINTER_UP
                                | (idx << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
                        inject(ua, pointerEvent(downTime, releaseTime, action, ids, fingers, tSec));
                    }
                } catch (RuntimeException ignored) {
                    // 後始末の失敗で元の例外の伝播を隠さない(finally 内 throw は握り潰す)
                } finally {
                    active[i] = false;
                }
            }
        }
    }

    /** 絶対時刻(uptimeMillis)まで実時間で待つ。gesture の各チェックポイントはここを通す
     *  (固定 sleep(16) の積み上げだと長いジェスチャでドリフトが蓄積するため基準時刻から測り直す) */
    private static void sleepUntilUptime(long targetUptimeMs) {
        long remaining = targetUptimeMs - SystemClock.uptimeMillis();
        if (remaining > 0) SystemClock.sleep(remaining);
    }

    /** 現在アクティブな指の添字を昇順で返す(pointer id = 添字なので、そのまま昇順 id 順になる) */
    private static int[] activeIndices(boolean[] active) {
        int count = 0;
        for (boolean b : active) if (b) count++;
        int[] ids = new int[count];
        int k = 0;
        for (int i = 0; i < active.length; i++) if (active[i]) ids[k++] = i;
        return ids;
    }

    /** ids 内での id の位置(= action へ埋める pointer index)。呼び出し側は必ず含まれる前提で呼ぶ */
    private static int indexOf(int[] ids, int id) {
        for (int k = 0; k < ids.length; k++) if (ids[k] == id) return k;
        throw new IllegalStateException("pointer id " + id + " is not active");
    }

    /** 指の経路(点の列 {x,y,t})上、時刻 tSec の座標を線形補間で求める。区間外は端の点で固定。 */
    private static double[] positionAt(double[][] points, double tSec) {
        int last = points.length - 1;
        if (tSec <= points[0][2]) return new double[]{points[0][0], points[0][1]};
        if (tSec >= points[last][2]) return new double[]{points[last][0], points[last][1]};
        for (int k = 0; k < last; k++) {
            double t0 = points[k][2], t1 = points[k + 1][2];
            if (tSec > t1) continue;
            double f = t1 > t0 ? (tSec - t0) / (t1 - t0) : 1;
            return new double[]{
                    points[k][0] + (points[k + 1][0] - points[k][0]) * f,
                    points[k][1] + (points[k + 1][1] - points[k][1]) * f
            };
        }
        return new double[]{points[last][0], points[last][1]};
    }

    /** N 本ぶんの座標を載せた MotionEvent。pointer id は呼び出し側(gesture)が指の配列添字で固定して渡す */
    private static MotionEvent pointerEvent(long downTime, long eventTime, int action,
                                            int[] ids, double[][][] fingers, double tSec) {
        int count = ids.length;
        MotionEvent.PointerProperties[] props = new MotionEvent.PointerProperties[count];
        MotionEvent.PointerCoords[] coords = new MotionEvent.PointerCoords[count];
        for (int k = 0; k < count; k++) {
            MotionEvent.PointerProperties p = new MotionEvent.PointerProperties();
            p.id = ids[k];
            p.toolType = MotionEvent.TOOL_TYPE_FINGER;
            props[k] = p;
            double[] xy = positionAt(fingers[ids[k]], tSec);
            MotionEvent.PointerCoords c = new MotionEvent.PointerCoords();
            c.x = (float) xy[0];
            c.y = (float) xy[1];
            c.pressure = 1;
            c.size = 1;
            coords[k] = c;
        }
        return MotionEvent.obtain(downTime, eventTime, action, count, props, coords,
                0, 0, 1, 1, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
    }

    /**
     * 1本指のイベント。**道具の種類は指(TOOL_TYPE_FINGER)と明示する**: 座標だけの obtain は種類が不明に
     * なり、Compose は不明の道具を指と数えない部品がある(実測 CMP の TooltipBox: 不明だと長押しで出ず、
     * 指を名乗る adb の input では出る)
     */
    private static MotionEvent event(long downTime, long eventTime, int action, double x, double y) {
        MotionEvent.PointerProperties[] properties = { new MotionEvent.PointerProperties() };
        properties[0].id = 0;
        properties[0].toolType = MotionEvent.TOOL_TYPE_FINGER;
        MotionEvent.PointerCoords[] coords = { new MotionEvent.PointerCoords() };
        coords[0].x = (float) x;
        coords[0].y = (float) y;
        coords[0].pressure = 1f;
        coords[0].size = 1f;
        return MotionEvent.obtain(downTime, eventTime, action, 1, properties, coords, 0, 0, 1f, 1f, 0, 0,
                InputDevice.SOURCE_TOUCHSCREEN, 0);
    }

    /** 応答時間計測の記録。hold の UP は別スレッドから注入されるので全アクセスを firstDownLock で守る。
     *  ResponseObserver の呼び出しはこのロックの外で行う(observer → injector の一方向のロック順を保つ) */
    private static final Object firstDownLock = new Object();
    private static boolean firstDownArmed = false;
    private static long firstDownTime = -1;
    private static long lastDownTime = -1;
    private static int downCount = 0;

    /** 記録を空にして待ち受ける。次の ACTION_DOWN の downTime が最初・最後・回数として記録される */
    static void armFirstDown() {
        synchronized (firstDownLock) {
            firstDownArmed = true;
            firstDownTime = -1;
            lastDownTime = -1;
            downCount = 0;
        }
    }

    /** シナリオの終わり(ResponseObserver.stopAll): 待ち受けを解き記録を消す。呼び元は observer のロックの中(observer → injector の順) */
    static void disarmAndClear() {
        synchronized (firstDownLock) {
            firstDownArmed = false;
            firstDownTime = -1;
            lastDownTime = -1;
            downCount = 0;
        }
    }

    /** 記録された最初の downTime(uptimeMillis)。無ければ -1。取り出すと待ち受けを解く。
     *  最後の downTime と回数は次の armFirstDown まで残す(collect と ResponseObserver が後から読む) */
    static long takeFirstDown() {
        synchronized (firstDownLock) {
            long t = firstDownTime;
            firstDownArmed = false;
            return t;
        }
    }

    /** {最初の downTime, 最後の downTime, DOWN の回数}。無ければ -1 / -1 / 0 */
    static long[] peekDownStats() {
        synchronized (firstDownLock) {
            return new long[] {firstDownTime, lastDownTime, downCount};
        }
    }

    private static void inject(UiAutomation ua, MotionEvent e) {
        // recycle 後は読めないので注入の前に取る。キーは injectKey 経由でここを通らない
        if (e.getActionMasked() == MotionEvent.ACTION_DOWN) {
            long first = -1;
            long later = -1;
            int count = 0;
            synchronized (firstDownLock) {
                if (firstDownArmed) {
                    if (firstDownTime < 0) {
                        firstDownTime = e.getDownTime();
                        first = firstDownTime;
                    } else {
                        later = e.getDownTime();
                    }
                    lastDownTime = e.getDownTime();
                    downCount++;
                    count = downCount;
                }
            }
            // 前のステップの観測を締めて新しい観測を始めるのは、この DOWN を撃つ前(締める時刻 = この downTime)。
            // 同じステップの2回目以降の DOWN は観測を記録し直させる(t2 は最後の注入より後だけを数える = 前の記録は使われない)
            if (first >= 0) ResponseObserver.onFirstDown(ua, first);
            else if (later >= 0) ResponseObserver.onLaterDown(later, count);
        }
        try {
            if (!ua.injectInputEvent(e, true)) {
                // 口が死んでいれば 503 + exit(BridgeRouter.assertConnectionAlive)。生きていて拒否なら 500
                BridgeRouter.assertConnectionAlive(ua);
                throw new BridgeRouter.BridgeException(500, "injectInputEvent was refused");
            }
        } finally {
            e.recycle();
        }
    }

    // id 一致の走査(collectEditableById)より後ろに置く: InputInjectorEditableIdUniquenessTests は getViewIdResourceName を読む最初の
    // 本体をその走査と見なす
    static boolean hasNodeWithId(AccessibilityNodeInfo node, String shortId) {
        if (node == null) return false;
        String id = node.getViewIdResourceName();
        if (id != null) {
            int idx = id.indexOf("id/");
            if (shortId.equals(idx >= 0 ? id.substring(idx + 3) : id)) return true;
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            if (hasNodeWithId(node.getChild(i), shortId)) return true;
        }
        return false;
    }

    /**
     * 諦めた時点で入力の焦点が**対象と別の id の編集可能な欄**にあれば、その事実を名指す(押すと展開して別の欄へ焦点を渡す
     * 検索バー = E2EX-Android。「入力の接続が未確立かも」とだけ言っていた)。読めない・同じ欄・id が無いときは黙る(推測しない)
     */
    private static String movedFocusFact(UiAutomation ua, String shortId) {
        if (shortId == null) return "";
        try {
            AccessibilityNodeInfo root = ua.getRootInActiveWindow();
            AccessibilityNodeInfo now = root == null ? null : focusedEditable(root);
            String id = now == null ? null : now.getViewIdResourceName();
            if (id == null) return "";
            int idx = id.indexOf("id/");
            String shortNow = idx >= 0 ? id.substring(idx + 3) : id;
            if (shortNow.isEmpty() || shortNow.equals(shortId)) return "";
            return ". Input focus is now on another field (#" + shortNow + "), not on the tapped element: type into that field"
                    + " (with its selector, or without a selector right after the tap)";
        } catch (RuntimeException e) {
            return "";
        }
    }
}
