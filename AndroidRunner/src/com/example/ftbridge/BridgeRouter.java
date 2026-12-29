// BridgeRouter.java
// エンドポイントのディスパッチ(Runner/FleetestRunnerUITests/BridgeRouter.swift の Java 版)。
// iOS ブリッジと同一のプロトコル: パス・DTO の JSON 形状・400/404/409/500 規約。
// /snapshot /tap 等はセッションレス(uiautomator dump と同じ「今フォアグラウンドのもの」意味論)。
package com.example.ftbridge;

import android.app.Instrumentation;
import android.app.KeyguardManager;
import android.content.Context;
import android.app.UiAutomation;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.os.Build;
import android.os.ParcelFileDescriptor;
import android.os.PowerManager;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

final class BridgeRouter implements BridgeHttpServer.Handler {

    /** type/clear の確認期限(ms)。Android は値をまとめて注入して読み返す(xcuitest は1キーずつ打鍵して読み返すため 8s) */
    private static final long TEXT_INPUT_CONFIRM_BUDGET_MS = 4000;
    /** swipe の durationMs 未指定時の所要(ms) */
    private static final long SWIPE_DEFAULT_STROKE_MS = 300;
    /** press の duration 未指定時の長押し秒数(s) */
    private static final double PRESS_DEFAULT_SECONDS = 1.0;
    /** プロセス終了要求の応答を返し切るための猶予(ms)。経過後に System.exit */
    private static final long EXIT_GRACE_MS = 500;
    /** snapshot 再試行前の KEYCODE_WAKEUP 後に display が起きるのを待つ時間(ms) */
    private static final long WAKEUP_SETTLE_MS = 500;
    /** 起動後に対象が前面に来るのを待つ間のポーリング間隔(ms) */
    private static final long FOREGROUND_POLL_MS = 50;
    /** stableActivePackage() の再確認の間隔(ms)。遷移中とみなした2回連続不一致のときだけ空ける */
    private static final long PACKAGE_RECHECK_MS = 30;
    /** /session の起動待ち上限(ms)。root ウィンドウが対象パッケージに切り替わるまでの上限。
     *  超過は 500 エラー(黙って成功にしない) */
    private static final long LAUNCH_CAP_MS = 10_000;
    /** stableActivePackage() の安定待ち上限(ms)。クロスパッケージ遷移の検知用 */
    private static final long STABLE_PACKAGE_BUDGET_MS = 100;
    /**
     * ジェスチャ(POST /gesture・POST /pinch)全体の絶対上限(秒)。InputInjector.press の
     * クランプと同じ 60s(= BridgeAPI.gestureSecondsCeiling)。
     * **gesture/pinch は丸めず拒否する** —— press は単純な往復なのでクランプの実害が小さいが、
     * 指ごとの経路は形そのものが意味を持つので丸めると別物になる(pinch もホストが組んだ経路を
     * 再生するので同じ)。
     */
    private static final double GESTURE_SECONDS_CEILING = 60;
    /** 指の本数上限。Sources/FTCore/BridgeDTO.swift の BridgeAPI.gestureMaxFingers と同じ値
     *  (片方だけ変えない。cross-language な値の一致は GestureLimitsSyncTests が固定する) */
    private static final int MAX_GESTURE_FINGERS = 5;
    /** 1本の指に置ける点の上限。同じく BridgeAPI.gestureMaxPointsPerFinger と同じ値 */
    private static final int MAX_GESTURE_POINTS_PER_FINGER = 625;
    /**
     * アプリの上に乗る「システムのダイアログ」のパッケージ。**force-stop の対象にしない**
     * (殺すと権限フローが壊れ、systemui なら端末ごと巻き添え)。handleLaunch の前面判定が
     * これらで詰まったときは「アプリは前面に居て、その上にダイアログが乗っている」として成功を
     * 返す(以後はホストの system-alert 処理が引き取る)。
     * 先頭5つは Sources/fleetest-mcp/MCPServer+Driver.swift の `systemDialogPackages` と同じ集合
     * (同期相手。片方だけ変えない = BridgeRouterGuardsJavaSyncTests)。
     * com.android.chrome はこちらだけの追加: Custom Tab はアプリの上に別プロセスの全画面が乗る形で、
     * force-stop するとアプリ側の遷移が壊れる。
     */
    static final Set<String> SYSTEM_DIALOG_PACKAGES = new HashSet<>(Arrays.asList(
            "com.google.android.permissioncontroller", "com.android.permissioncontroller",
            "com.android.packageinstaller", "com.google.android.packageinstaller",
            "com.android.systemui",
            "com.android.chrome"
    ));

    static final class BridgeException extends RuntimeException {
        final int status;
        /** 機械可読な断りの理由(ErrorResponse.reason)。何も撃たずに断ったときだけ付ける。無ければ null */
        final String reason;
        BridgeException(int status, String message) {
            this(status, message, null);
        }
        BridgeException(int status, String message, String reason) {
            super(message);
            this.status = status;
            this.reason = reason;
        }
    }

    /**
     * 古い ref を撃たずに断るときの reason。同期相手: Sources/FTCore/BridgeDTO.swift の
     * BridgeAPI.staleRefReason(ホストの BridgeClient.check がこの値で DriverError.staleRef に写す。
     * 片方だけ変えない)
     */
    static final String STALE_REF_REASON = "stale-ref";
    /** 焦点の欄への入力(ref なしの type / clear・pressEnter)を、文字も Enter も送らずに断った(BridgeAPI.inputNotSentReason と同期)。
     *  **performAction を呼んだら、戻り値が false でも付けない**(先行する tapFocusedEditableIfImeHidden のタップは数えない) */
    static final String INPUT_NOT_SENT_REASON = "input-not-sent";

    /**
     * handleSnapshot が「a11y 根が無い」で断るときの本文接頭辞(422)。
     * 同期相手: Sources/FTCore/BridgeDTO.swift の BridgeAPI.androidNoActiveWindowRootPrefix
     * (片方だけ変えない。AndroidNoReadableWindowSyncTests が固定)。
     * status は 422 —— 400/404/409/500 は既に別の意味で使用中(表は DS-4.3)。
     * 409 は Android では「対象なし/SET_TEXT 拒否 = ホストの typeDriver フォールバックの合図」
     * なので使えない。422 は InputInjector.rejectMaskedAppend が /type で使っているが、
     * エンドポイントが違うので衝突しない。
     */
    static final String NO_ACTIVE_WINDOW_ROOT = "no-active-window-root:";

    private final Instrumentation instrumentation;
    /** UI 整定検知(操作後の固定 sleep の代替)。構築時に UiAutomation へ1回だけ登録する。
     *  既定 IME の読み出しに context が要るのでコンストラクタで作る(フィールド初期化子では
     *  instrumentation がまだ null) */
    private final QuietWaiter quietWaiter;
    /** 直近スナップショットの ref → 中心座標(iOS ランナーの refFrames と同じ役割) */
    private Map<Integer, double[]> refCenters = new HashMap<>();
    private Map<Integer, String> refIds = new HashMap<>();
    private Map<Integer, TouchTargetCheck.Target> touchTargets = new HashMap<>();
    /** 直近スナップショットの ref → 型名(生の綴り。requireExpectedRef の照合先) */
    private Map<Integer, String> refTypes = new HashMap<>();
    // 直近の /snapshot の仮想ノード(/semanticsorder 用。SnapshotBuilder.Result 参照)
    private Map<Integer, Integer> refVirtualIds = new HashMap<>();
    private Map<Integer, Integer> refHostKeys = new HashMap<>();
    private String snapshotPackage;
    private Rect lastScreen = new Rect();
    private String sessionBundleID;
    /** 自 APK の versionCode(/status で申告)。取得失敗時は 0 = 申告しない */
    private final int versionCode;

    BridgeRouter(Instrumentation instrumentation) {
        this.instrumentation = instrumentation;
        this.versionCode = resolveVersionCode(instrumentation);
        this.quietWaiter = new QuietWaiter(instrumentation.getContext());
        UiAutomation ua = ua();
        ua.setOnAccessibilityEventListener(quietWaiter.listener());
        // getWindows() は既定でこのフラグが立っていないと空を返す(IME ウィンドウの bounds が
        // 拾えない=keyboardFrame が常に省略される)。SnapshotBuilder.keyboardBounds 参照
        android.accessibilityservice.AccessibilityServiceInfo info = ua.getServiceInfo();
        if (info != null) {
            info.flags |= android.accessibilityservice.AccessibilityServiceInfo
                    .FLAG_RETRIEVE_INTERACTIVE_WINDOWS;
            ua.setServiceInfo(info);
        }
    }

    /** インストール済み APK の実 versionCode(build.sh の VERSION_CODE と手動同期しないため実物を引く) */
    private static int resolveVersionCode(Instrumentation instrumentation) {
        try {
            android.content.Context ctx = instrumentation.getContext();
            return ctx.getPackageManager().getPackageInfo(ctx.getPackageName(), 0).versionCode;
        } catch (Exception e) {
            return 0;
        }
    }

    /** 処理中のリクエストが `X-FT-Settle: 0` を持つか(handle の冒頭で毎回入れ直す。リクエストは1本ずつ処理)。
     *  true の間は settle() と awaitScrollSettled を飛ばす。検証の待ち(回転到達等)は対象外 */
    private volatile boolean skipSettle = false;

    @Override
    public BridgeHttpServer.Response handle(BridgeHttpServer.Request request) {
        skipSettle = request.skipSettle;
        try {
            String route = request.method + " " + request.path;
            switch (route) {
                case "GET /status": return handleStatus();
                case "GET /snapshot": return handleSnapshot(request);
                case "POST /tap": return handleTap(body(request));
                case "POST /type": return handleType(body(request));
                case "POST /clear": return handleClear(body(request));
                case "POST /swipe": return handleSwipe(body(request));
                case "POST /scrollAction": return handleScrollAction(body(request));
                case "POST /pickerStep": return handlePickerStep(body(request));
                case "POST /pickerType": return handlePickerType(body(request));
                case "POST /sliderSet": return handleSliderSet(body(request));
                case "POST /sliderStep": return handleSliderStep(body(request));
                case "POST /doubletap": return handleDoubleTap(body(request));
                case "POST /pinch": return handlePinch(body(request));
                case "POST /gesture": return handleGesture(body(request));
                case "POST /press": return handlePress(body(request));
                case "POST /pressEnter": return handlePressEnter();
                case "POST /hold": return handleHold(body(request));
                case "GET /screenshot": return handleScreenshot();
                case "POST /session": return handleLaunch(body(request));
                case "POST /terminate": return handleTerminate();
                case "POST /locale": return handleLocale(body(request));
                case "POST /settle": return handleSettle();
                case "POST /semanticsorder": return handleSemanticsOrder();
                case "POST /waitForSettle": return handleWaitForSettle(body(request));
                case "POST /quiet": return handleQuiet(body(request));
                case "POST /responsePrepare": return handleResponsePrepare(body(request));
                case "POST /responseCollect": return handleResponseCollect();
                case "POST /responseObservation": return handleResponseObservation(body(request));
                case "POST /responseObservationStop": return handleResponseObservationStop();
                default:
                    return BridgeHttpServer.Response.error(404,
                            "not found: " + request.method + " " + request.path);
            }
        } catch (BridgeException e) {
            return BridgeHttpServer.Response.error(e.status, e.getMessage(), e.reason);
        } catch (Exception e) {
            return BridgeHttpServer.Response.error(500, String.valueOf(e));
        }
    }

    /** UiAutomationConnection が生きているか(handleStatus の doc)。echo が戻れば生きている */
    static boolean uiAutomationConnectionAlive(UiAutomation ua) {
        try {
            return rawShell(ua, "echo ft-alive").contains("ft-alive");
        } catch (Exception e) {
            return false;
        }
    }

    /** 応答を書き切ってから終了する(即時 exit だと ready:false の応答自体が届かない) */
    private static void scheduleExit() {
        // ラムダにしない: build.sh は android.jar を bootclasspath に -source 8 で javac するので
        // LambdaMetafactory が解決できずビルドが落ちる
        Thread t = new Thread(new Runnable() {
            @Override public void run() {
                SystemClock.sleep(EXIT_GRACE_MS);
                System.exit(0);
            }
        });
        t.setDaemon(true);
        t.start();
    }

    private UiAutomation ua() {
        UiAutomation ua = instrumentation.getUiAutomation();
        if (ua == null) {
            throw new BridgeException(500,
                    "cannot obtain UiAutomation (am instrument must be started with -w)");
        }
        return ua;
    }

    /** リクエストボディの JSON パース(不正は 400 — iOS の decode() と同じ) */
    private JSONObject body(BridgeHttpServer.Request request) {
        try {
            String text = new String(request.body, StandardCharsets.UTF_8);
            return text.isEmpty() ? new JSONObject() : new JSONObject(text);
        } catch (JSONException e) {
            throw new BridgeException(400, "the request body is not valid JSON: " + e);
        }
    }

    /** "a=1&b=2" 形式から key を1つ引く。"?" が無い/値が無い/複数パラメータでも例外を投げない */
    private static String queryParam(String query, String key) {
        if (query == null || query.isEmpty()) return null;
        for (String pair : query.split("&")) {
            if (pair.isEmpty()) continue;
            int eq = pair.indexOf('=');
            String k = eq >= 0 ? pair.substring(0, eq) : pair;
            if (!k.equals(key)) continue;
            return eq >= 0 ? pair.substring(eq + 1) : "";
        }
        return null;
    }

    private static boolean isTruthy(String value) {
        return "1".equals(value) || "true".equalsIgnoreCase(value);
    }

    // MARK: - Handlers

    private BridgeHttpServer.Response handleStatus() throws JSONException {
        boolean ready;
        String pkg = null;
        try {
            AccessibilityNodeInfo root = ua().getRootInActiveWindow();
            ready = true;
            if (root != null && root.getPackageName() != null) {
                pkg = root.getPackageName().toString();
            }
        } catch (Exception e) {
            ready = false;
        }
        // UiAutomationConnection(shell / screenshot / 入力注入の口)の死活。adbd の再起動
        // (adb tcpip / adb usb)でこの binder だけ死に、a11y は生きたまま = 上の root は取れる。
        // executeShellCommand は RemoteException を握って空のパイプを返す(例外にならない)ので、
        // エコーが戻るかで見る。実測 2026-09-05・Pixel 4a: DeadObjectException ×47 のまま
        // /status が ready:true を返し続け、launch/screenshot が全部 500 になった
        boolean connectionAlive = uiAutomationConnectionAlive(ua());
        JSONObject o = new JSONObject();
        o.put("ready", ready && connectionAlive);
        if (!connectionAlive) {
            o.put("reason", "uiautomation-dead");
            // 死んだ口は戻らない。自ら終了してホストに connection refused を返し、
            // AndroidBridge.ensureBridge の再セットアップ(force-stop + am instrument)へ倒す
            scheduleExit();
        }
        o.put("device", Build.MODEL);
        o.put("osVersion", "Android " + Build.VERSION.RELEASE);
        // 稼働中プロセスの版をホストが照合できるように申告(AndroidBridge.swift probeBridge が
        // expectedBridgeVersionCode と比較し、不一致なら再インストール+再起動する)
        if (versionCode > 0) o.put("bridgeVersionCode", versionCode);
        String session = pkg != null ? pkg : sessionBundleID;
        if (session != null) o.put("sessionBundleID", session);
        // 起動元の自己申告(doctor の診断用。BridgeDTO.StatusResponse の同名フィールド参照)
        if (BridgeInstrumentation.ownerRepo != null) o.put("ownerRepo", BridgeInstrumentation.ownerRepo);
        o.put("idleSeconds", BridgeHttpServer.lastIdleSeconds);
        // 画面が進んでいるかの計器(DisplayHeartbeat 参照)。負値 = 計器が動いていない = 申告しない
        double displayIdle = DisplayHeartbeat.idleSeconds();
        if (displayIdle >= 0) o.put("displayIdleSeconds", displayIdle);
        // 所要内訳ログの状態。起動時にしか切り替わらないので、ホストは希望と違えば起動し直す
        // (同期相手: Sources/FTAndroid/AndroidBridge.swift の startBridge)
        if (BridgeInstrumentation.timingEnabled) o.put("timingEnabled", true);
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /**
     * 画面の静穏を待つだけのエンドポイント(状態は変えない)。
     *
     * ホストが adb/gRPC でブリッジを経由せずに画面を変える経路(activate の monkey intent、
     * KEYCODE_HOME / APP_SWITCH / ENTER の keyevent)は、このブリッジの settle() を通らないため
     * 従来はホスト側で固定 800ms 待っていた。固定待ちはマシン性能・負荷・アニメーション長で
     * 過不足が出るので、a11y イベント駆動の QuietWaiter をホストから呼べるようにする。
     */
    private BridgeHttpServer.Response handleSettle() {
        settle();
        return ok();
    }

    /** 直近の /snapshot の木について Flutter のセマンティクスのダンプを返す(読むだけ。契約は FlutterSemanticsOrder) */
    private BridgeHttpServer.Response handleSemanticsOrder() throws JSONException {
        return BridgeHttpServer.Response.json(200, FlutterSemanticsOrder.answer(
                ua(), snapshotPackage, refVirtualIds, refHostKeys, refCenters).toString());
    }

    /** 直近の GET /snapshot の読み始め(uptime ms)。未取得は 0。POST /quiet の床(QuietWaiter.quietWaitSince) */
    private volatile long lastSnapshotStartedMs = 0;

    /** POST /quiet の capMs の受け付け範囲(ms)。Sources/FTCore/BridgeOperations.swift の QuietRequest の写し。
     *  上は ACTION_CAP_MS(操作後の静穏待ちの上限 2s)より大きく、ホストの HTTP の待ち(capSeconds + 5s)に収まる値。ホストが送るのは 0.4s */
    private static final int QUIET_CAP_MIN_MS = 0;
    private static final int QUIET_CAP_MAX_MS = 5000;

    /**
     * POST /quiet(契約は FTCore/BridgeOperations.QuietRequest)。アプリの a11y イベントが QUIET_MS 静かになるまで(最長 capMs)待つ。
     * 読むだけ: 入力を注入せず rejectWhileHolding も settle も通さない(skipSettle も見ない = 明示の問い合わせ)。
     * 床 = 直近の snapshot の読み始め(無ければ呼び出し開始)
     */
    private BridgeHttpServer.Response handleQuiet(JSONObject body) throws JSONException {
        if (!body.has("capMs") || !(body.opt("capMs") instanceof Number)) {
            throw new BridgeException(400, "capMs is required and must be a number");
        }
        long capMs = Math.max(QUIET_CAP_MIN_MS, Math.min(QUIET_CAP_MAX_MS, body.optLong("capMs")));
        long t0 = SystemClock.uptimeMillis();
        long floor = lastSnapshotStartedMs == 0 ? t0 : lastSnapshotStartedMs;
        // 上限はパッケージの確定(最長 STABLE_PACKAGE_BUDGET_MS)も含めて呼び出しの開始から数える
        String pkg = stableActivePackage(Math.min(STABLE_PACKAGE_BUDGET_MS, capMs));
        boolean quiet = quietWaiter.quietWaitSince(pkg, floor, QuietWaiter.QUIET_MS, t0 + capMs);
        JSONObject o = new JSONObject();
        o.put("ok", true);
        o.put("quiet", quiet);
        o.put("waitedMs", SystemClock.uptimeMillis() - t0);
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    private BridgeHttpServer.Response handleSnapshot(BridgeHttpServer.Request request) throws JSONException {
        lastSnapshotStartedMs = SystemClock.uptimeMillis();
        // クエリ `refresh=1`(または `true`)は「タイムアウト直前の1回だけ全ノード refresh() する」
        // 契約(ホスト側と同期。SnapshotBuilder.collect のコメント参照)。無指定は従来どおり false
        boolean forceRefresh = isTruthy(queryParam(request.query, "refresh"));
        // クエリ `max=<n>` は「この1回だけ要素上限を引き上げる」契約(ホスト側 BridgeAPI の
        // resolvedSnapshotElementLimit と同じ規則: 0以下・非整数=既定、天井超え=天井へ丸める)。
        // web ページのように候補が数百ある画面で、間引きが本文テキストを丸ごと落とすのを
        // 呼び手が回避するためのもの
        int maxElements = SnapshotBuilder.resolveElementLimit(queryParam(request.query, "max"));
        // **読み直しはキャッシュごと捨てる**(API 34+)。node.refresh() はキャッシュを更新しないので、読み直した直後の
        // 素取得が古い木を返し続ける —— Compose は親の配置だけがずれた変化(縮むヘッダ)を a11y のイベントで知らせず、
        // キャッシュが払う前のまま残った(E2EY-CMP の折りたたみヘッダ: 次のタブのタップがヘッダの開いた位置を撃った)。
        // 34 未満(手元の実機 API 32/33)はホストの A11yCacheStalenessGuard(FTAndroid)が素取得を確かめて受ける
        if (forceRefresh && Build.VERSION.SDK_INT >= 34) ua().clearCache();
        SnapshotBuilder.Result result;
        try {
            result = buildRereadingIfRootLeft(forceRefresh, maxElements);
        } catch (SnapshotBuilder.RootLeftDuringRead left) {
            throw new BridgeException(422, NO_ACTIVE_WINDOW_ROOT + ROOT_LEFT_TWICE);
        } catch (SnapshotBuilder.RootNotOnScreen notOnScreen) {
            throw new BridgeException(422, NO_ACTIVE_WINDOW_ROOT
                    + " the active window stayed off the list of windows on screen (the app switcher or a window transition), so the UI tree"
                    + " cannot be read right now. It clears on its own once an app is in the foreground again.");
        } catch (IllegalStateException first) {
            // root=null が waitForRoot の 2s を超えて続く一時ストール(高負荷時の画面消灯/描画停止で
            // 実測。黒スクショと対の症状)。WAKEUP 注入で display を起こしてから1回だけ再試行する
            shell("input keyevent KEYCODE_WAKEUP");
            SystemClock.sleep(WAKEUP_SETTLE_MS);
            try {
                result = buildRereadingIfRootLeft(forceRefresh, maxElements);
            } catch (SnapshotBuilder.RootLeftDuringRead left) {
                throw new BridgeException(422, NO_ACTIVE_WINDOW_ROOT + ROOT_LEFT_TWICE);
            } catch (IllegalStateException second) {
                // 再試行も root=null のまま。実測 Pixel 3a/Android 12: 13〜37 秒 null が続き
                // 自然に回復した(全 4 ラウンド中 1 回再現)。生の Java 例外(BridgeRouter.handle の
                // 総括 catch → 500)ではなく、事実だけを 422 で申告する(SnapshotBuilder.java の
                // IllegalStateException 自体は内部合図として変えない)
                throw new BridgeException(422, NO_ACTIVE_WINDOW_ROOT
                        + " the device reports no accessibility root for the active window, so the UI"
                        + " tree cannot be read right now (the app switcher, a screen that is turning"
                        + " off, and a window transition all do this). It clears on its own once an"
                        + " app is in the foreground again.");
            }
        }
        refCenters = result.refCenters;
        refIds = result.refIds;
        touchTargets = result.touchTargets;
        cachedPickerRef = -1;   // ref は木ごとの番号
        cachedPicker = null;
        refTypes = result.refTypes;
        refVirtualIds = result.refVirtualIds;
        refHostKeys = result.refHostKeys;
        snapshotPackage = result.pkg;
        lastScreen = result.screen;
        return BridgeHttpServer.Response.json(200, result.json);
    }

    /** 読みの最中に根の窓が消えた回は1回だけ読み直す(WAKEUP は撃たない。2回続けば RootLeftDuringRead を投げる) */
    private SnapshotBuilder.Result buildRereadingIfRootLeft(boolean forceRefresh, int maxElements) throws JSONException {
        try {
            return SnapshotBuilder.build(ua(), instrumentation.getContext(), forceRefresh, maxElements);
        } catch (SnapshotBuilder.RootLeftDuringRead left) {
            // refresh=1 の「キャッシュごと捨てる」契約は読み直しの回にも守る(handleSnapshot の clearCache と同じ条件)
            if (forceRefresh && Build.VERSION.SDK_INT >= 34) ua().clearCache();
            return SnapshotBuilder.build(ua(), instrumentation.getContext(), forceRefresh, maxElements);
        }
    }

    private static final String ROOT_LEFT_TWICE =
            " the window the UI tree was being read from left the screen during the read, twice in a row (an app closing or"
            + " a window transition), so the UI tree cannot be read right now. It clears on its own once a window stays in front.";

    /**
     * /hold の指が下りている間は他の指の注入を断る(409。2本目の DOWN が別のジェスチャに化けて、押している間の
     * 部品の検証も壊す)。**断るのは指(タッチ)を注入する要求だけ**。木・スクリーンショット・キー・a11y のアクションは通す。
     * 409 はこのブリッジでは一時的競合(ホストの分岐契約 = DS-4.3)
     */
    private static void rejectWhileHolding() {
        if (InputInjector.isHolding()) {
            throw new BridgeException(409, "a finger placed by an earlier hold is still down; wait for it to lift");
        }
    }

    private BridgeHttpServer.Response handleTap(JSONObject body) {
        rejectWhileHolding();
        long t0 = SystemClock.uptimeMillis();
        double[] point = resolvePoint(body);
        requireStillThere(body, point);
        InputInjector.tap(ua(), point[0], point[1]);
        long t1 = SystemClock.uptimeMillis();
        settle("tap");
        if (BridgeInstrumentation.timingEnabled) {
            android.util.Log.i(BridgeInstrumentation.TAG, "tapTiming inject=" + (t1 - t0)
                    + " settle=" + (SystemClock.uptimeMillis() - t1));
        }
        return ok();
    }

    /** ref なしの打鍵・消去で焦点の欄を押すか。ホストが false(Flutter でないと分かっている)と言ったときだけ撃たない
     *  (物理キーボードで IME が出ない端末では押すとカーソル移動・貼り付けの吹き出しになる)。欄が無い・true は押す */
    private static boolean shouldTapFocusedWhenImeHidden(JSONObject body) {
        return !(body.has("focusTapWhenImeHidden") && !body.isNull("focusTapWhenImeHidden")
                && !body.optBoolean("focusTapWhenImeHidden", true));
    }

    /** 焦点の欄が見つからないまま待つ上限(TypeRequest.focusWaitMs)。無ければ経路ごとの期限まで */
    private static long focusWaitMs(JSONObject body) {
        long ms = body.optLong("focusWaitMs", TEXT_INPUT_CONFIRM_BUDGET_MS);
        return ms > 0 ? Math.min(ms, TEXT_INPUT_CONFIRM_BUDGET_MS) : TEXT_INPUT_CONFIRM_BUDGET_MS;
    }

    private BridgeHttpServer.Response handleType(JSONObject body) {
        if (!body.has("text")) {
            throw new BridgeException(400, "text is required");
        }
        String text = body.optString("text");
        boolean replaceAll = body.optBoolean("replaceLateContent", false);
        if (body.has("ref")) {
            rejectWhileHolding();   // ref 経路は欄を実タップする
            int ref = body.optInt("ref");
            double[] center = centerOf(ref, body);
            android.view.accessibility.AccessibilityNodeInfo focusBeforePress = InputInjector.focusedEditableNow(ua());
            android.view.accessibility.AccessibilityNodeInfo held = InputInjector.editableBeforePress(ua(), center[0], center[1], refIds.get(ref));
            int windowBeforePress = InputInjector.activeWindowId(ua());
            tapUnlessAlreadyFocused(center, refIds.get(ref));
            // 確認と注入を統合した経路(InputInjector.setTextAppendingAt のコメント参照)。
            // resource-id を渡す: キーボードの開閉で座標がズレても同じ要素を追跡し直すため
            String note = InputInjector.setTextAppendingAt(ua(), center[0], center[1], refIds.get(ref), held, windowBeforePress, text, TEXT_INPUT_CONFIRM_BUDGET_MS, focusBeforePress,
                    replaceAll);
            note = withSingleLineNote(note, text);
            if (note != null) {   // 焦点の接続へ回した(OKResponse.note。ホストが lastActionNote で拾う)
                settle();
                return BridgeHttpServer.Response.json(200, "{\"ok\":true,\"note\":" + JSONObject.quote(note) + "}");
            }
        } else {
            if (shouldTapFocusedWhenImeHidden(body)) InputInjector.tapFocusedEditableIfImeHidden(ua());
            String note = InputInjector.setTextAppending(ua(), text, focusWaitMs(body), replaceAll);
            note = withSingleLineNote(note, text);
            if (note != null) {   // 書いた文字列の末尾が欄に残らなかった(InputInjector.truncationNote)
                settle();
                return BridgeHttpServer.Response.json(200, "{\"ok\":true,\"note\":" + JSONObject.quote(note) + "}");
            }
        }
        settle();
        return ok();
    }

    /** 文中に改行のある type だけ、打った欄が単一行ならその事実を note に足す(ホストが改行の注記の対処を出し分ける)。
     *  改行が無い type は欄を調べない(dumpsys を撃たない) */
    private String withSingleLineNote(String note, String text) {
        if (text.indexOf('\n') < 0) return note;
        String single = InputInjector.singleLineFieldNote(ua());
        if (single == null) return note;
        return note == null ? single : note + "; " + single;
    }

    /**
     * 入力の前のタップ。**対象の欄が既にフォーカスを持っていれば撃たない**: 自動でフォーカスを取る欄
     * (ダイアログの autofocus)はキーボードが上がる間に動くので、snapshot の座標を撃つと欄の外
     * (ダイアログの枠の外 = 閉じる)に当たる(実測 Flutter: prompt=cancel で閉じていた)。
     * 判定は id で引けた欄だけ(点で引いた欄は、座標が古いと別の欄でありうる)
     */
    private void tapUnlessAlreadyFocused(double[] center, String shortId) {
        if (shortId != null && InputInjector.isFocusedEditable(ua(), center[0], center[1], shortId)) return;
        InputInjector.tap(ua(), center[0], center[1]);
    }

    /** ref あり = その要素を空文字へ全置換(BridgeDTO.ClearRequest 参照)。ref なしはフォーカス欄。
     *  対象なし/SET_TEXT 拒否は 409(ホストの typeDriver フォールバックの合図。500 にしない) */
    private BridgeHttpServer.Response handleClear(JSONObject body) {
        String note;
        if (body.has("ref")) {
            rejectWhileHolding();
            int ref = body.optInt("ref");
            double[] center = centerOf(ref, body);
            android.view.accessibility.AccessibilityNodeInfo held = InputInjector.editableBeforePress(ua(), center[0], center[1], refIds.get(ref));
            int windowBeforePress = InputInjector.activeWindowId(ua());
            tapUnlessAlreadyFocused(center, refIds.get(ref));
            note = InputInjector.clearTextAt(ua(), center[0], center[1], refIds.get(ref), held, windowBeforePress, TEXT_INPUT_CONFIRM_BUDGET_MS);
        } else {
            if (shouldTapFocusedWhenImeHidden(body)) InputInjector.tapFocusedEditableIfImeHidden(ua());
            note = InputInjector.clearFocused(ua(), TEXT_INPUT_CONFIRM_BUDGET_MS, focusWaitMs(body));
        }
        settle();
        if (note != null) return BridgeHttpServer.Response.json(200, "{\"ok\":true,\"note\":" + JSONObject.quote(note) + "}");
        return ok();
    }

    private BridgeHttpServer.Response handleSwipe(JSONObject body) {
        rejectWhileHolding();
        String direction = body.optString("direction");
        Rect screen = screenRect();
        double w = screen.width();
        double h = screen.height();
        double cx = screen.left + w / 2, cy = screen.top + h / 2;
        boolean vertical = direction.equals("up") || direction.equals("down");
        // 可変パラメータはホストが用途(FTSwipeIntent)に応じて送る(契約は FTCore/BridgeDTO.SwipeRequest)。
        // distance の既定は**軸で違う**(縦 0.4 = 0.7→0.3 / 横 0.6 = 0.8→0.2。v40 までの固定値と同一)。
        // 一律 0.4 にすると、何も送らない gesture / search の横スワイプまで黙って狭くなる。
        // 明示値は既定と同値でも必ず計算に使う(「既定と同じなら無視」だと、既定を変えた瞬間に
        // ホストの指定が黙って無視される)
        double span = body.optDouble("distance", vertical ? 0.4 : 0.6);
        long strokeMs = body.optLong("durationMs", SWIPE_DEFAULT_STROKE_MS);
        // ホストが決める値の最後の砦: 0 以下は MOVE が作れず(steps=1 の即離し)、上限超えは単スレッドの accept スレッドを塞ぐ
        if (strokeMs <= 0 || strokeMs > (long) (GESTURE_SECONDS_CEILING * 1000)) {
            throw new BridgeException(400, "durationMs must be between 1 and "
                    + (long) (GESTURE_SECONDS_CEILING * 1000) + " (received: " + strokeMs + ")");
        }
        boolean syntheticUp = body.optBoolean("fling", false);
        // 向きの検出が目的の払い(gesture = scroll 無し)とフリングは最後の MOVE の直後に離す(InputInjector.swipe の doc)
        boolean liftImmediately = syntheticUp || !body.optBoolean("scroll", false);
        double half = Math.min(Math.max(span, 0.05), 0.9) / 2;
        double[] from, to;
        // **スクロール領域を指定されたときはホストが計算した実座標を使う**(FTCore/ScrollGeometry)。
        // ここで軸別既定や distance を混ぜてはいけない —— 領域内の座標として計算済みで、
        // 比率で作り直すと画面中央基準に戻ってしまう
        JSONObject path = body.optJSONObject("path");
        if (path != null) {
            InputInjector.swipe(ua(), path.optDouble("fromX"), path.optDouble("fromY"),
                    path.optDouble("toX"), path.optDouble("toY"), strokeMs, syntheticUp, liftImmediately);
            settle();
            return ok();
        }
        switch (direction) {
            case "up": from = new double[]{cx, screen.top + h * (0.5 + half)}; to = new double[]{cx, screen.top + h * (0.5 - half)}; break;
            case "down": from = new double[]{cx, screen.top + h * (0.5 - half)}; to = new double[]{cx, screen.top + h * (0.5 + half)}; break;
            case "left": from = new double[]{screen.left + w * (0.5 + half), cy}; to = new double[]{screen.left + w * (0.5 - half), cy}; break;
            case "right": from = new double[]{screen.left + w * (0.5 - half), cy}; to = new double[]{screen.left + w * (0.5 + half), cy}; break;
            default:
                throw new BridgeException(400, "direction must be one of up/down/left/right");
        }
        moveStartOffFocusedField(from, to, vertical, screen);
        InputInjector.swipe(ua(), from[0], from[1], to[0], to[1], strokeMs, syntheticUp, liftImmediately);
        settle();
        return ok();
    }

    /**
     * キーボードが出ていないのに焦点の残る入力欄の中から払うと、キーボードが出直して画面が覆われる(横向きの全画面入力)。
     * 始点が焦点の欄の枠の中のときだけ、枠の外へ出す。縦の払いは始点を上下へ(終点は変えず、向きと行程の半分以上を保つ)、
     * 横の払いは線ごと上下へ。出せる点が無い・読めないときは従来のまま。ホストが座標を指定した払い(path)は変えない
     */
    private void moveStartOffFocusedField(double[] from, double[] to, boolean vertical, Rect screen) {
        try {
            if (InputInjector.imeWindowVisible(ua())) return;
            AccessibilityNodeInfo field = InputInjector.focusedEditableNow(ua());
            if (field == null) return;
            Rect bounds = new Rect();
            field.getBoundsInScreen(bounds);
            if (!bounds.contains((int) from[0], (int) from[1])) return;
            double gap = screen.height() * SWIPE_FIELD_GAP;
            double min = screen.top + screen.height() * SWIPE_EDGE_MARGIN;
            double max = screen.bottom - screen.height() * SWIPE_EDGE_MARGIN;
            double travel = to[1] - from[1];
            double best = Double.NaN;
            for (double y : new double[]{bounds.bottom + gap, bounds.top - gap}) {
                if (y < min || y > max) continue;
                if (vertical && !((to[1] - y) * travel > 0 && Math.abs(to[1] - y) >= Math.abs(travel) / 2)) continue;
                if (Double.isNaN(best) || Math.abs(y - from[1]) < Math.abs(best - from[1])) best = y;
            }
            if (Double.isNaN(best)) return;
            from[1] = best;
            if (!vertical) to[1] = best;
        } catch (RuntimeException e) {
            // 読めない = 従来の点で払う
        }
    }

    /** 欄の枠から始点を離す量(画面の高さの比)。枠の縁そのものは欄の当たりに入りうる */
    private static final double SWIPE_FIELD_GAP = 0.02;
    /** 始点を置かない画面の上下の端(高さの比)。端はシステムのジェスチャ(通知・ホーム)が取る */
    private static final double SWIPE_EDGE_MARGIN = 0.1;

    /**
     * 端送りの1本を a11y のスクロール操作で送る(契約は BridgeDTO.ScrollActionRequest / ScrollActionResponse)。
     * 指のドラッグは端を越えた余りが入れ子の親(SwipeRefreshLayout・PullToRefresh)へ渡り、上端へ戻す最後の1本が
     * 引っ張って更新に化ける。a11y の操作は容器の中だけを動かすので親へ渡らない。
     * 宛先は (x, y) を含み**軸が指の向きと一致する**最小の scrollable(ホストの scrollContainerElement と同じ
     * 「最小」の規則。軸を見るのは、中央に横のカルーセルがある縦の一覧で横へ送らないため)。
     * - 軸が分からない容器は候補にしない(汎用の backward/forward は軸を言わない)
     * - 候補はあるが送る向きの操作を申告していない = もう端 → atEdge:true(ドラッグを撃たせない)
     * - 候補が無い・performAction が false → performed:false(ホストは従来のドラッグへ落ちる)
     */
    private BridgeHttpServer.Response handleScrollAction(JSONObject body) throws JSONException {
        String finger = body.optString("finger");
        boolean vertical;
        switch (finger) {
            case "up": case "down": vertical = true; break;
            case "left": case "right": vertical = false; break;
            default: throw new BridgeException(400, "finger must be one of up/down/left/right");
        }
        if (!body.has("x") || !body.has("y")) throw new BridgeException(400, "x/y is required");
        int x = (int) Math.round(body.optDouble("x"));
        int y = (int) Math.round(body.optDouble("y"));
        AccessibilityNodeInfo root = ua().getRootInActiveWindow();
        JSONObject o = new JSONObject();
        AccessibilityNodeInfo target = root == null ? null : smallestScrollableOnAxis(root, x, y, vertical, 0);
        if (target == null) {
            o.put("performed", false);
            return BridgeHttpServer.Response.json(200, o.toString());
        }
        AccessibilityNodeInfo.AccessibilityAction action = scrollActionFor(target, finger, vertical);
        if (action == null) {
            // **最小の容器が端でも、それを包む容器がまだ送れることがある**: 伸縮するヘッダ(AppBarLayout)は
            // 一覧が先頭に着いた後も縮んだままで、開く操作は外側(CoordinatorLayout)が申告する。
            // 引っ張って更新の親は送る操作を申告しないので、ここで拾っても更新は引かない
            AccessibilityNodeInfo outer = enclosingScrollableWithAction(target, finger, vertical);
            if (outer != null) {
                target = outer;
                action = scrollActionFor(outer, finger, vertical);
            }
        }
        if (action == null) {
            // 点が端の容器の中でも、その中に同じ軸・同じ向きへ送れると申告している容器が入っていて、点の列を通っていれば
            // そちらを送る(観測: 横向きの E2EY-Android で1本目にバーが戻り、一覧(backward あり)の上端が点(y=640)の
            // 下へ下がると、点を含む最小の容器が外側の ScrollView([forward] のみ)になり atEdge:true で上端に着かずに ✅)。
            // 枠なしの送りの点はホストが決める(変えない)ので、ここで容器を選び直す。送った容器は note で応答に載せる
            AccessibilityNodeInfo inner = nestedSenderInColumn(target, x, y, finger, vertical, 0);
            if (inner != null) {
                AccessibilityNodeInfo.AccessibilityAction innerAction = scrollActionFor(inner, finger, vertical);
                boolean innerPerformed = innerAction != null && inner.performAction(innerAction.getId());
                if (innerPerformed) {
                    if (!skipSettle) awaitScrollSettled(inner);
                    settle();
                }
                o.put("performed", innerPerformed);
                Rect ib = new Rect();
                inner.getBoundsInScreen(ib);
                o.put("note", "the container at the point cannot scroll " + finger
                        + "; scrolled the nested container " + ib.toShortString() + " in the same column instead");
                return BridgeHttpServer.Response.json(200, o.toString());
            }
            o.put("performed", false);
            // **軸を言わない内側が下へまだ送れると申告しているなら端と言わない**(Flutter の縮むヘッダの下の一覧 = 軸の手がかりが
            // 無く、外側の ScrollView だけが端になる)。軸の分からない相手へ操作は撃たず、ホストの指の払いに任せる。
            // **指を上へ(末尾側)だけ**: 指を下へは、横のページャの backward を拾うと引っ張って更新を起こしうる
            if (finger.equals("up") && hasUnknownAxisForwardSender(target, x, y, 0)) {
                o.put("note", "the container at the point cannot scroll up, but a nested container in the same column that declares"
                        + " no axis can still move forward; a finger stroke is used instead of calling it the end");
                return BridgeHttpServer.Response.json(200, o.toString());
            }
            o.put("atEdge", true);
            return BridgeHttpServer.Response.json(200, o.toString());
        }
        boolean performed = target.performAction(action.getId());
        if (performed) {
            if (!skipSettle) awaitScrollSettled(target);
            settle();
        }
        o.put("performed", performed);
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /**
     * POST /pickerStep {ref, direction: "forward"|"backward"}。NumberPicker を a11y の ACTION_SCROLL_FORWARD/BACKWARD で
     * 1段送り、整定後に中の EditText の文字を読み直して {performed, value} を返す。
     * **ACTION_SET_TEXT は使わない**(EditText への SET_TEXT は true を返すが値は変わらない = 打鍵では合わせられない)。
     * 汎用の forward/backward は scrollAxis が NumberPicker を軸不明にするので /scrollAction では撃てない。
     * 送るかどうかの判断(向き・止め時)はホスト(FTCore.PickerValueLoop)。ここは1回撃って読むだけ。
     * ref の型が pickerWheel でなければ 422(何も撃たない)
     */
    private BridgeHttpServer.Response handlePickerStep(JSONObject body) throws JSONException {
        if (!body.has("ref")) throw new BridgeException(400, "ref is required");
        String direction = body.optString("direction");
        if (!direction.equals("forward") && !direction.equals("backward")) {
            throw new BridgeException(400, "direction must be forward or backward");
        }
        AccessibilityNodeInfo picker = numberPickerForRef(body.optInt("ref"));
        AccessibilityNodeInfo.AccessibilityAction action = direction.equals("forward")
                ? AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD
                : AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD;
        String before = SnapshotBuilder.numberPickerValue(picker);
        boolean performed = picker.performAction(action.getId());
        JSONObject o = new JSONObject();
        o.put("performed", performed);
        // **値が送る前と変わるまで読み直す**(画面全体の settle() は待たない)。待ちたいのは表示の値の変化だけで、settle() を含めると
        // 1段 約 0.55s(分の 34→00 に 19.9s)かかっていた。待たずに読むと送る前の値が返る(実測: 1段ずつ遅れて読めた)。
        // 変わらないまま上限(SCROLL_SETTLE_CAP_MS)に着いたら、その値を返す = 一覧の端(ホストのループが「動かない」で止まる)
        String value = null;
        if (performed) {
            long deadline = SystemClock.uptimeMillis() + SCROLL_SETTLE_CAP_MS;
            while (SystemClock.uptimeMillis() < deadline) {
                SystemClock.sleep(PICKER_POLL_MS);
                // 取り直せていない(false)回は中身が古いので読まない(.claude/rules/android.md)
                if (!picker.refresh()) continue;
                String now = SnapshotBuilder.numberPickerValue(picker);
                if (!now.isEmpty() && !now.equals(before)) { value = now; break; }
            }
        }
        if (value == null && picker.refresh()) value = SnapshotBuilder.numberPickerValue(picker);
        if (value != null && !value.isEmpty()) o.put("value", value);
        return BridgeHttpServer.Response.json(200, o.toString());
    }


    /** ref の位置にある NumberPicker(同じ ref なら前の段のノードを使い回す)。型が違えば 422・今その位置に無ければ 422 stale-ref(どちらも何も撃たない) */
    private AccessibilityNodeInfo numberPickerForRef(int ref) {
        double[] center = centerOf(ref);
        String storedType = refTypes.get(ref);
        if (storedType == null || !normalizedType(storedType).equals("pickerWheel")) {
            throw new BridgeException(422, "reference [" + ref + "] is a " + storedType
                    + ", not a NumberPicker (pickerWheel); nothing was sent");
        }
        // **同じ木の同じ ref は、前の段のノードだけ**(控えは snapshot が捨てる)。欄への ACTION_FOCUS で一覧が送られると
        // ref の中心には別のホイールが来るので、枠で照合して引き直すと別のホイールを回す。取り直せなければ断る。
        // 探し直さないので1段ごとに画面の木を全部たどらずに済む
        AccessibilityNodeInfo picker = null;
        if (ref == cachedPickerRef && cachedPicker != null) {
            if (cachedPicker.refresh()
                    && SnapshotBuilder.NUMBER_PICKER_CLASS.contentEquals(String.valueOf(cachedPicker.getClassName()))) {
                picker = cachedPicker;
            }
        } else {
            AccessibilityNodeInfo root = ua().getRootInActiveWindow();
            picker = root == null ? null : smallestNumberPickerAt(root, center[0], center[1]);
            // 取り直せていない(false)ノードは中身が古いままなので撃たない
            if (picker != null && !picker.refresh()) picker = null;
        }
        cachedPickerRef = picker == null ? -1 : ref;
        cachedPicker = picker;
        if (picker == null) {
            throw new BridgeException(422, "no NumberPicker is at reference [" + ref + "]'s position now;"
                    + " nothing was sent — take a new snapshot and resolve the target again", STALE_REF_REASON);
        }
        return picker;
    }

    /**
     * POST /pickerType {ref, value}。NumberPicker の中の入力欄へ値を打って合わせる(人が欄を押して数字を打つのと同じ):
     * 欄へ入力の焦点を移し(ACTION_FOCUS)、全体を選び、value をキー入力で送り、焦点を外す(NumberPicker は焦点が外れた時に
     * 打たれた文字を値へ確定する)。**1段ずつ送らないので途中の値を通らない**(分 58 → 03 で時を繰らない)。
     * **キー入力で書けない value(ASCII 以外)・入力欄の無いホイール・焦点を移せない欄は何も撃たずに typed:false**
     * (ホストは /pickerStep の送りへ回る)。ACTION_SET_TEXT は使わない(handlePickerStep の doc)。
     * 返す {typed, value}: typed = キーを送ったか・value = 焦点を外した後に読み直した値(合ったかの判定はホスト)。
     * 同期相手: Sources/FTCore/BridgeOperations.swift PickerTypeRequest / PickerTypeResponse・Sources/FTAndroid/AndroidDriver.swift setPickerValue
     */
    private BridgeHttpServer.Response handlePickerType(JSONObject body) throws JSONException {
        if (!body.has("ref") || !body.has("value")) throw new BridgeException(400, "ref and value are required");
        String value = body.optString("value");
        AccessibilityNodeInfo picker = numberPickerForRef(body.optInt("ref"));
        String before = SnapshotBuilder.numberPickerValue(picker);
        JSONObject o = new JSONObject();
        android.view.KeyEvent[] keys = value.isEmpty() ? null
                : android.view.KeyCharacterMap.load(android.view.KeyCharacterMap.VIRTUAL_KEYBOARD).getEvents(value.toCharArray());
        AccessibilityNodeInfo input = SnapshotBuilder.numberPickerInput(picker);
        UiAutomation ua = ua();
        // 焦点を移す前に見る(焦点で出たキーボードを「前から出ていた」と取り違えると閉じずに残す)
        boolean imeBefore = InputInjector.imeWindowVisible(ua);
        if (keys == null || input == null || !input.performAction(AccessibilityNodeInfo.ACTION_FOCUS)) {
            o.put("typed", false);
            if (!before.isEmpty()) o.put("value", before);
            return BridgeHttpServer.Response.json(200, o.toString());
        }
        // 取り直せない(古い)ノードの文字数で選ぶと打鍵が後ろへ足される。打つ前なので焦点を戻して打たなかったと返す
        if (!input.refresh()) {
            input.performAction(AccessibilityNodeInfo.ACTION_CLEAR_FOCUS);
            o.put("typed", false);
            if (!before.isEmpty()) o.put("value", before);
            o.put("keyboardClosed", closeKeyboardOpenedByFocus(ua, imeBefore));
            return BridgeHttpServer.Response.json(200, o.toString());
        }
        CharSequence shown = input.getText();
        android.os.Bundle selection = new android.os.Bundle();
        selection.putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, 0);
        selection.putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, shown == null ? 0 : shown.length());
        input.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, selection);
        for (android.view.KeyEvent k : keys) {
            InputInjector.injectKey(ua, android.view.KeyEvent.changeTimeRepeat(k, SystemClock.uptimeMillis(), 0));
        }
        input.performAction(AccessibilityNodeInfo.ACTION_CLEAR_FOCUS);
        o.put("typed", true);
        // 欄に入力の焦点が残っていれば NumberPicker は値を確定していない(欄には打った文字が見えるので、読めた値で合うと誤った成功になる)。
        // 値が変わり、かつ焦点が外れたと読めるまで待つ(取り直しの失敗は次の周で読み直す)。上限まで確かめられなければ値を返さない =
        // ホストは送らずに止める(打った後に読めない回と同じ)
        String now = null;
        boolean committed = false;
        long deadline = SystemClock.uptimeMillis() + SCROLL_SETTLE_CAP_MS;
        while (SystemClock.uptimeMillis() < deadline) {
            if (picker.refresh()) {
                now = SnapshotBuilder.numberPickerValue(picker);
                AccessibilityNodeInfo field = SnapshotBuilder.numberPickerInput(picker);
                committed = field != null && field.refresh() && !field.isFocused();
                if (committed && !now.isEmpty() && !now.equals(before)) break;
            }
            SystemClock.sleep(PICKER_POLL_MS);
        }
        if (committed && now != null && !now.isEmpty()) o.put("value", now);
        o.put("keyboardClosed", closeKeyboardOpenedByFocus(ua, imeBefore));
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /**
     * 欄へ焦点を移したことで OS が出したソフトキーボードを閉じる(窓をキーボードに合わせて縮める画面は、編集欄が焦点を取ると
     * 自動で出す。時刻・日付のダイアログでは出ない = 実測)。**前から出ていたキーボードは閉じない**。出るのは焦点の後の非同期なので
     * `PICKER_IME_APPEAR_WAIT_MS` まで出るのを待ち、出ていれば BACK を1回(**出ている間の BACK はキーボードだけを閉じる**。
     * 出ていないのに撃つと画面が戻る = reconnectInput と同じ守り)。閉じたら true
     */
    private static boolean closeKeyboardOpenedByFocus(UiAutomation ua, boolean imeBefore) {
        if (imeBefore) return false;
        long deadline = SystemClock.uptimeMillis() + PICKER_IME_APPEAR_WAIT_MS;
        while (!InputInjector.imeWindowVisible(ua)) {
            if (SystemClock.uptimeMillis() >= deadline) return false;
            SystemClock.sleep(PICKER_POLL_MS);
        }
        // 消え始めた(焦点を外したことで OS が閉じている)キーボードへは撃たない = 隠す動きの間も窓は一覧に残り、BACK がアプリへ
        // 届いて画面が戻る。窓の有無でなく、入力メソッドのサービスが表示中と記録しているか(mInputShown。隠す要求で動きより先に
        // false になる = AOSP の InputMethodManagerService)で決める。読めなければ撃たない(キーボードが残るだけ)
        if (!Boolean.TRUE.equals(imeShownByService(ua)) || !InputInjector.imeWindowVisible(ua)) return false;
        long downTime = SystemClock.uptimeMillis();
        InputInjector.injectKey(ua, new android.view.KeyEvent(downTime, downTime, android.view.KeyEvent.ACTION_DOWN,
                android.view.KeyEvent.KEYCODE_BACK, 0));
        InputInjector.injectKey(ua, new android.view.KeyEvent(downTime, SystemClock.uptimeMillis(),
                android.view.KeyEvent.ACTION_UP, android.view.KeyEvent.KEYCODE_BACK, 0));
        long gone = SystemClock.uptimeMillis() + SCROLL_SETTLE_CAP_MS;
        while (InputInjector.imeWindowVisible(ua) && SystemClock.uptimeMillis() < gone) SystemClock.sleep(PICKER_POLL_MS);
        return true;
    }

    /** /pickerType の後にキーボードが出るのを待つ上限(ms)。根拠: 焦点からキーボードの窓が出るまで Emulator の実測は
     *  打鍵と読み直しの間(約 0.1〜0.2 秒)に収まる。尽きたら出なかったとみなし何もしない(出なかった画面ではこの分だけ遅くなる) */
    private static final long PICKER_IME_APPEAR_WAIT_MS = 300;
    /** `dumpsys input_method` の mInputShown(Android 12・13・17 で実在を確認)。見つからなければ null */
    private static Boolean imeShownByService(UiAutomation ua) {
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("mInputShown=(true|false)")
                .matcher(rawShell(ua, "dumpsys input_method"));
        return m.find() ? Boolean.valueOf(m.group(1)) : null;
    }

    /** 直前の /pickerStep が使ったホイール(同じ ref の次の段で使い回す。handlePickerStep 参照) */
    private int cachedPickerRef = -1;
    private AccessibilityNodeInfo cachedPicker;
    /** ホイールの値の読み直しの間隔(ms)。1フレーム(60Hz)。値はアニメーションの途中で切り替わるので、
     *  切り替わりを見逃す遅れを1フレームに抑える(SCROLL_SETTLE_POLL_MS は動きの止まりを見るための間隔で、ここには長い) */
    private static final long PICKER_POLL_MS = 16;

    /**
     * POST /sliderSet {ref, value}。ref が指すスライダーを ACTION_SET_PROGRESS で value(RangeInfo の単位 = 木の value と同じ数)へ置き、
     * 値が変わるまで読み直して {supported, performed, value} を返す。**SET_PROGRESS を持たないノード(Flutter のスライダーは送りだけ)は
     * supported:false で何も撃たない**(ホストが /sliderStep で1段ずつ合わせる)。合ったかの判定はホスト(FTCore.SliderValueMatch)。
     * 同期相手: Sources/FTCore/BridgeDTO.swift SliderSetRequest / SliderSetResponse・Sources/FTAndroid/AndroidDriver.swift setSliderValue
     */
    private BridgeHttpServer.Response handleSliderSet(JSONObject body) throws JSONException {
        if (!body.has("ref") || !body.has("value")) throw new BridgeException(400, "ref and value are required");
        AccessibilityNodeInfo slider = sliderAt(body.optInt("ref"), body.optJSONObject("area"));
        int setProgress = AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.getId();
        boolean supported = hasAction(slider, setProgress);
        JSONObject o = new JSONObject();
        o.put("supported", supported);
        String before = SnapshotBuilder.sliderValue(slider);
        if (!supported) {
            o.put("performed", false);
            if (!before.isEmpty()) o.put("value", before);
            o.put("actions", actionNames(slider));
            return BridgeHttpServer.Response.json(200, o.toString());
        }
        android.os.Bundle args = new android.os.Bundle();
        args.putFloat(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, (float) body.optDouble("value"));
        boolean performed = slider.performAction(setProgress, args);
        o.put("performed", performed);
        String value = performed ? awaitSliderValueChange(slider, before) : before;
        if (value != null && !value.isEmpty()) o.put("value", value);
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /**
     * POST /sliderStep {ref, direction: "increment"|"decrement"}。ACTION_SCROLL_FORWARD / BACKWARD で1段動かし、値が変わるまで
     * 読み直して {performed, value} を返す(その操作を持たないノードは performed:false で何も撃たない)。
     * 同期相手: Sources/FTCore/BridgeDTO.swift SliderStepRequest / SliderStepResponse・FTCore.SliderValueLoop.byStepping
     */
    private BridgeHttpServer.Response handleSliderStep(JSONObject body) throws JSONException {
        if (!body.has("ref")) throw new BridgeException(400, "ref is required");
        String direction = body.optString("direction");
        if (!direction.equals("increment") && !direction.equals("decrement")) {
            throw new BridgeException(400, "direction must be increment or decrement");
        }
        AccessibilityNodeInfo slider = sliderAt(body.optInt("ref"), body.optJSONObject("area"));
        int action = (direction.equals("increment")
                ? AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD
                : AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD).getId();
        String before = SnapshotBuilder.sliderValue(slider);
        boolean performed = hasAction(slider, action) && slider.performAction(action);
        JSONObject o = new JSONObject();
        o.put("performed", performed);
        String value = performed ? awaitSliderValueChange(slider, before) : before;
        if (value != null && !value.isEmpty()) o.put("value", value);
        if (!performed) o.put("actions", actionNames(slider));
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /** ノードが持つ a11y 操作の名前(撃てなかった回の事実としてホストの失敗文に出す。名前の無い独自操作はラベルか番号) */
    private static org.json.JSONArray actionNames(AccessibilityNodeInfo node) {
        org.json.JSONArray names = new org.json.JSONArray();
        for (AccessibilityNodeInfo.AccessibilityAction action : node.getActionList()) {
            // toString は "AccessibilityAction: ACTION_CLICK - <label>"(名前の表を引く actionToString は公開 API でない)
            names.put(action.toString().replaceFirst("^AccessibilityAction: ", ""));
        }
        return names;
    }

    /**
     * ref が指すスライダー(RangeInfo を持つ・SeekBar・SET_PROGRESS を持つノード)。**木を撮った時に控えたノードそのものを読み直して使う** ——
     * 範囲スライダーのつまみは枠が重なり、値と一緒に動くので、位置で探すと隣のつまみを動かして緑になる。
     * 控えがスライダーでない(id が外側の入れ物に付いた形 = Flutter)・もう無い回だけ位置で探し、**1つに決まらなければ何も撃たずに 422**
     */
    private AccessibilityNodeInfo sliderAt(int ref, JSONObject area) {
        double[] center = centerOf(ref);
        TouchTargetCheck.Target named = touchTargets.get(ref);
        // 控えの性質は refresh の前に読む(refresh は中身を書き換える)
        boolean namedIsSlider = named != null && isSliderLike(named.node) && !holdsSlider(named.node);
        if (namedIsSlider && named.node.refresh() && isSliderLike(named.node)
                && (!named.visible || named.node.isVisibleToUser())) {
            return named.node;
        }
        AccessibilityNodeInfo root = ua().getRootInActiveWindow();
        java.util.List<AccessibilityNodeInfo> found = new java.util.ArrayList<>();
        if (root != null && namedIsSlider) {
            // 名指したスライダーのノードが作り直された: 撮った時と枠が同じ物だけを同じスライダーとみなす(近くの別のつまみを代わりに動かさない)
            collectSlidersAt(root, (int) Math.round(center[0]), (int) Math.round(center[1]), found);
            for (int i = found.size() - 1; i >= 0; i--) {
                Rect bounds = new Rect();
                found.get(i).getBoundsInScreen(bounds);
                if (!bounds.equals(named.bounds)) found.remove(i);
            }
        } else if (root != null) {
            if (area != null) {
                Rect bounds = new Rect((int) Math.round(area.optDouble("x")), (int) Math.round(area.optDouble("y")),
                        (int) Math.round(area.optDouble("x") + area.optDouble("width")),
                        (int) Math.round(area.optDouble("y") + area.optDouble("height")));
                collectSlidersIn(root, bounds, found);
            }
            if (found.size() != 1) {
                found.clear();
                collectSlidersAt(root, (int) Math.round(center[0]), (int) Math.round(center[1]), found);
            }
        }
        if (found.size() > 1) {
            throw new BridgeException(422, "reference [" + ref + "]'s position holds " + found.size()
                    + " overlapping sliders (the thumbs of a range slider?), so which one to move cannot be decided; nothing was sent");
        }
        // 取り直せていない(false)ノードは中身が古いままなので撃たない(.claude/rules/android.md)。
        // **何も撃っていないので stale-ref**(ホストが木を撮り直して引き直す。Pixel 3a・Android 12 で、直後の問い合わせでは見つかる
        // スライダーをこの瞬間だけ見つけられなかった = 実測)
        if (found.isEmpty() || !found.get(0).refresh()) {
            throw new BridgeException(422, "no slider (a node with a range, a SeekBar, or one that takes SET_PROGRESS)"
                    + " is at reference [" + ref + "]'s position now; nothing was sent", STALE_REF_REASON);
        }
        return found.get(0);
    }

    /** 子孫にスライダーを持つか(Material の範囲スライダーの本体は SeekBar を名乗り、値を持つのは中のつまみ) */
    private static boolean holdsSlider(AccessibilityNodeInfo node) {
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child != null && (isSliderLike(child) || holdsSlider(child))) return true;
        }
        return false;
    }

    /** 中心が `area` の中にあるスライダーを集める(入れ子のスライダーは内側だけ = 外側の入れ物がスライダーを名乗っても数えない) */
    private static void collectSlidersIn(AccessibilityNodeInfo node, Rect area, java.util.List<AccessibilityNodeInfo> out) {
        if (node == null) return;
        int before = out.size();
        for (int i = 0; i < node.getChildCount(); i++) collectSlidersIn(node.getChild(i), area, out);
        if (out.size() > before || !isSliderLike(node)) return;
        Rect bounds = new Rect();
        node.getBoundsInScreen(bounds);
        if (area.contains(bounds.centerX(), bounds.centerY())) out.add(node);
    }

    /** 点を含むスライダーを集める(入れ子は内側だけ。collectSlidersIn と同じ) */
    private static void collectSlidersAt(AccessibilityNodeInfo node, int x, int y, java.util.List<AccessibilityNodeInfo> out) {
        if (node == null) return;
        int before = out.size();
        for (int i = 0; i < node.getChildCount(); i++) collectSlidersAt(node.getChild(i), x, y, out);
        if (out.size() > before || !isSliderLike(node)) return;
        Rect bounds = new Rect();
        node.getBoundsInScreen(bounds);
        if (bounds.contains(x, y)) out.add(node);
    }

    private static boolean isSliderLike(AccessibilityNodeInfo node) {
        return node.getRangeInfo() != null
                || String.valueOf(node.getClassName()).endsWith("SeekBar")
                || hasAction(node, AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.getId());
    }

    private static boolean hasAction(AccessibilityNodeInfo node, int actionId) {
        for (AccessibilityNodeInfo.AccessibilityAction action : node.getActionList()) {
            if (action.getId() == actionId) return true;
        }
        return false;
    }

    /**
     * 値が `before` から変わるまで読み直す(/pickerStep と同じ間隔と上限)。変わらないまま上限に着いたらその値を返す
     * (端・同じ値への SET_PROGRESS)。取り直せない回は読まない
     */
    private static String awaitSliderValueChange(AccessibilityNodeInfo slider, String before) {
        long deadline = SystemClock.uptimeMillis() + SCROLL_SETTLE_CAP_MS;
        while (SystemClock.uptimeMillis() < deadline) {
            SystemClock.sleep(PICKER_POLL_MS);
            if (!slider.refresh()) continue;
            String now = SnapshotBuilder.sliderValue(slider);
            if (!now.isEmpty() && !now.equals(before)) return now;
        }
        return slider.refresh() ? SnapshotBuilder.sliderValue(slider) : null;
    }

    /** (x, y) を含む NumberPicker のうち最小のもの(見つからなければ null) */
    private static AccessibilityNodeInfo smallestNumberPickerAt(AccessibilityNodeInfo node, double x, double y) {
        if (node == null) return null;
        AccessibilityNodeInfo best = null;
        Rect bounds = new Rect();
        node.getBoundsInScreen(bounds);
        if (SnapshotBuilder.NUMBER_PICKER_CLASS.contentEquals(String.valueOf(node.getClassName()))
                && bounds.contains((int) Math.round(x), (int) Math.round(y))) {
            best = node;
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo inner = smallestNumberPickerAt(node.getChild(i), x, y);
            if (inner != null) best = inner;
        }
        return best;
    }

    /** 読み直しの間隔(ms)。Compose の a11y スクロールはアニメーション(実測 数百 ms)なので、1 フレームより長く・
     *  アニメーションより十分短く */
    private static final long SCROLL_SETTLE_POLL_MS = 60;
    /** 待ちの上限(ms)。尽きたら動いている途中のまま返す(ホストの整定待ちと署名の比較が後を受ける) */
    private static final long SCROLL_SETTLE_CAP_MS = 1500;

    /**
     * a11y のスクロールが**止まるまで**待つ。Compose は performAction の後にアニメーションで動かし、settle()
     * (a11y イベントの静穏)はその途中で返る。途中の木を読むとスクロール操作の申告が欠け、ホストが「もう端」と
     * 誤って打ち切った(実測: E2EX-CMP の scrollToTop が 0.29 秒で止まり先頭行に届かなかった)。
     * 子の矩形が2回続けて同じになったら止まったとみなす
     */
    private static void awaitScrollSettled(AccessibilityNodeInfo node) {
        long deadline = SystemClock.uptimeMillis() + SCROLL_SETTLE_CAP_MS;
        String previous = null;
        while (SystemClock.uptimeMillis() < deadline) {
            SystemClock.sleep(SCROLL_SETTLE_POLL_MS);
            if (!node.refresh()) return;
            String current = childBoundsSignature(node);
            if (current.equals(previous)) return;
            previous = current;
        }
    }

    private static String childBoundsSignature(AccessibilityNodeInfo node) {
        StringBuilder sb = new StringBuilder();
        Rect bounds = new Rect();
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child == null) continue;
            child.refresh();
            child.getBoundsInScreen(bounds);
            sb.append(bounds.toShortString());
        }
        return sb.toString();
    }

    /** 深さの上限。木の実測は深くても 40 段台(ループする木への備えで、届く画面は無い) */
    private static final int SCROLL_ACTION_MAX_DEPTH = 96;

    private static AccessibilityNodeInfo smallestScrollableOnAxis(AccessibilityNodeInfo node, int x, int y,
                                                                  boolean vertical, int depth) {
        if (node == null || depth > SCROLL_ACTION_MAX_DEPTH) return null;
        AccessibilityNodeInfo best = null;
        long bestArea = Long.MAX_VALUE;
        Rect bounds = new Rect();
        node.getBoundsInScreen(bounds);
        if (node.isScrollable() && bounds.contains(x, y)) {
            // **操作の申告はキャッシュから読まない**: 直前のスクロールの後、キャッシュのノードは送れる向きが
            // 古いままのことがあり、動かせる一覧を「もう端」と答える(Compose の a11y キャッシュ遅れと同じ型)
            // refresh() が false なら古いまま = 候補にしない(古い一覧で「もう端」と誤答しない)
            boolean fresh = node.refresh();
            node.getBoundsInScreen(bounds);
            int axis = scrollAxis(node);
            if (fresh && axis == (vertical ? 1 : 2)) {
                best = node;
                bestArea = (long) bounds.width() * bounds.height();
            }
        }
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo found = smallestScrollableOnAxis(node.getChild(i), x, y, vertical, depth + 1);
            if (found == null) continue;
            Rect b = new Rect();
            found.getBoundsInScreen(b);
            long area = (long) b.width() * b.height();
            if (area <= bestArea) {
                best = found;
                bestArea = area;
            }
        }
        return best;
    }

    /**
     * 端の容器 outer の**中**にある scrollable のうち、軸が一致し、送る向きの操作を申告し、点の交差軸の座標(縦なら x)を
     * 通るもの。点に近い(主軸方向の距離が小さい)順、同じなら小さい順。無ければ null。
     * 包む側ではなく入れ子の内側だけを見る: 外側が端でも内側が送れる形(外側 [forward] のみ・内側 backward あり)の観測に限る
     */
    private static AccessibilityNodeInfo nestedSenderInColumn(AccessibilityNodeInfo outer, int x, int y,
                                                              String finger, boolean vertical, int depth) {
        if (outer == null || depth > SCROLL_ACTION_MAX_DEPTH) return null;
        AccessibilityNodeInfo best = null;
        long bestDist = Long.MAX_VALUE, bestArea = Long.MAX_VALUE;
        Rect b = new Rect();
        for (int i = 0; i < outer.getChildCount(); i++) {
            AccessibilityNodeInfo child = outer.getChild(i);
            if (child == null) continue;
            AccessibilityNodeInfo cand = null;
            // NumberPicker は送ると値が回る(日付・時刻が変わる)ので候補にしない
            if (child.isScrollable() && !isNumberPicker(child) && child.refresh() && child.isVisibleToUser()
                    && scrollAxis(child) == (vertical ? 1 : 2) && scrollActionFor(child, finger, vertical) != null) {
                child.getBoundsInScreen(b);
                int cross = vertical ? x : y;
                int crossLo = vertical ? b.left : b.top, crossHi = vertical ? b.right : b.bottom;
                if (cross >= crossLo && cross < crossHi) cand = child;
            }
            if (cand == null && !isNumberPicker(child)) cand = nestedSenderInColumn(child, x, y, finger, vertical, depth + 1);
            if (cand == null) continue;
            cand.getBoundsInScreen(b);
            int main = vertical ? y : x;
            int mainLo = vertical ? b.top : b.left, mainHi = vertical ? b.bottom : b.right;
            long dist = main < mainLo ? mainLo - main : (main >= mainHi ? main - mainHi + 1 : 0);
            long area = (long) b.width() * b.height();
            if (dist < bestDist || (dist == bestDist && area < bestArea)) {
                best = cand;
                bestDist = dist;
                bestArea = area;
            }
        }
        return best;
    }

    private static boolean isNumberPicker(AccessibilityNodeInfo node) {
        return String.valueOf(node.getClassName()).endsWith("NumberPicker");
    }

    /**
     * outer の中の、点と同じ列(x)で見えていて、軸が分からないのに汎用の forward を申告する scrollable があるか。
     * **点を含むことは求めない**: 横向きではヘッダが縮んでも一覧の上端が画面の中央より下に残る。NumberPicker は指の払いで値が
     * 回るので数えない。子の並びでは絞らない: 行は直接の子とは限らず(Flutter の一覧は行が数段下に在る)、絞ると途中を端と言う。
     * 代償は、頁が1つのページャの上でホストが縦の払いで確かめること(横のページャは動かない)。
     * 同期相手: FTCore の DeclaredScrollEdge.nestedScrollableMoves
     */
    private static boolean hasUnknownAxisForwardSender(AccessibilityNodeInfo outer, int x, int y, int depth) {
        if (outer == null || depth > SCROLL_ACTION_MAX_DEPTH) return false;
        Rect b = new Rect();
        for (int i = 0; i < outer.getChildCount(); i++) {
            AccessibilityNodeInfo child = outer.getChild(i);
            if (child == null) continue;
            // 送れる向きの申告はキャッシュから読まない(smallestScrollableOnAxis と同じ)
            if (child.isScrollable() && child.refresh() && child.isVisibleToUser() && scrollAxis(child) == 0
                    && !isNumberPicker(child)
                    && child.getActionList().contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD)) {
                child.getBoundsInScreen(b);
                if (x >= b.left && x < b.right) return true;
            }
            if (hasUnknownAxisForwardSender(child, x, y, depth + 1)) return true;
        }
        return false;
    }

    /** node を包む祖先のうち、軸が一致して送る向きの操作を申告している最も近いもの。無ければ null */
    private static AccessibilityNodeInfo enclosingScrollableWithAction(AccessibilityNodeInfo node, String finger,
                                                                       boolean vertical) {
        AccessibilityNodeInfo parent = node.getParent();
        for (int depth = 0; parent != null && depth < SCROLL_ACTION_MAX_DEPTH; depth++) {
            if (parent.isScrollable() && parent.refresh()
                    && scrollAxis(parent) == (vertical ? 1 : 2)
                    && scrollActionFor(parent, finger, vertical) != null) {
                return parent;
            }
            parent = parent.getParent();
        }
        return null;
    }

    /**
     * 容器の軸: 1 = 縦 / 2 = 横 / 0 = 分からない。方向つきの操作(API 23)を申告していればそれで決まる。
     * RecyclerView は汎用の backward/forward しか申告しないので CollectionInfo(縦の一覧は列 1・横は行 1)、
     * ScrollView 系はクラス名で決める。グリッド(行も列も 2 以上)は分からない側
     */
    static int scrollAxis(AccessibilityNodeInfo node) { return scrollAxis(node, false); }

    /**
     * 木へ載せる軸(ホストが別の軸の送りを断る根拠)。送りの経路(/scrollAction)と違い、CollectionInfo の行 1 が縦に送れる1行の縦のグリッドにも
     * 見える形(`looksLikeOneRowGrid`)は軸を言わない(0)= 曖昧なら断らない側へ。送りの経路は今までどおり横と読む
     */
    static int snapshotScrollAxis(AccessibilityNodeInfo node) { return scrollAxis(node, true); }

    private static int scrollAxis(AccessibilityNodeInfo node, boolean ambiguousRowIsUnknown) {
        List<AccessibilityNodeInfo.AccessibilityAction> actions = node.getActionList();
        boolean v = actions.contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_UP)
                || actions.contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN);
        boolean h = actions.contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT)
                || actions.contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT);
        if (v != h) return v ? 1 : 2;
        AccessibilityNodeInfo.CollectionInfo info = node.getCollectionInfo();
        if (info != null) {
            if (info.getColumnCount() <= 1 && info.getRowCount() > 1) return 1;
            // 行 1 は横の一覧(列 = 項目数)と、項目が列の数以下の縦のグリッド(列 = span 数)の両方が出す。後者が縦に送れるのは
            // 行が容器の上か下の縁まで届く(はみ出す)ときだけなので、木へ載せる軸はその形で中身が横にもはみ出さないとき言わない
            // (背の高いカードで縦に送れるグリッドの縦の送りを断らない。間隔の広い横の一覧が同じ形なら言わない = 断らないだけ)
            if (info.getRowCount() <= 1 && info.getColumnCount() > 1)
                return ambiguousRowIsUnknown && looksLikeOneRowGrid(node, info.getColumnCount()) ? 0 : 2;
        }
        CharSequence cls = node.getClassName();
        String name = cls == null ? "" : cls.toString();
        if (name.endsWith("HorizontalScrollView")) return 2;
        if (name.endsWith("ScrollView")) return 1;
        return 0;
    }

    /**
     * 縦に送れる1行の縦のグリッドに見えるか: 見えている子が容器の上か下の縁(1px 以内)に届き、かつ
     * 列の数 × 子の1列ぶんの最大幅(列の span で割る)が容器の幅を越えない(= 横にはみ出さない)。見えている子が無ければ false
     */
    /** 枠の比較の遊び(px)。境界の整数への丸め(1px)だけを吸う = 余白・間隔は吸わない(吸うと間隔の広い横の一覧をグリッドと読む)。足りなければ「グリッドに見えない」= 横のまま */
    private static final int EDGE_SLACK_PX = 1;

    private static boolean looksLikeOneRowGrid(AccessibilityNodeInfo node, int columns) {
        Rect box = new Rect();
        node.getBoundsInScreen(box);
        double perColumn = 0;
        boolean reachesEdge = false;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child == null) continue;
            if (child.isVisibleToUser()) {  // 画面の外の子の枠は幅に数えない
                Rect r = new Rect();
                child.getBoundsInScreen(r);
                AccessibilityNodeInfo.CollectionItemInfo item = child.getCollectionItemInfo();
                int span = item != null ? Math.max(1, item.getColumnSpan()) : 1;
                perColumn = Math.max(perColumn, (double) r.width() / span);
                if (r.top <= box.top + EDGE_SLACK_PX || r.bottom >= box.bottom - EDGE_SLACK_PX) reachesEdge = true;
            }
            child.recycle();
        }
        return reachesEdge && box.width() > 0 && columns * perColumn <= box.width() + EDGE_SLACK_PX;
    }

    /**
     * 指の向きに中身を動かす操作。**指と中身は逆向き**(指を下へ = 先頭側 = UP / BACKWARD。
     * FTCore.ScrollActionAvailability と同じ対応。片方だけ変えない)。方向つきを先に採り、
     * 汎用は軸が一致している容器(呼び手が保証)でだけ使う。左右のどちらかを名指しで申告する容器では、
     * 横の汎用を使わない(右から左へ書く言語では BACKWARD が逆へ送り、端で折り返した)。汎用しか申告しない容器は左から右の前提のまま
     */
    private static AccessibilityNodeInfo.AccessibilityAction scrollActionFor(AccessibilityNodeInfo node,
                                                                             String finger, boolean vertical) {
        List<AccessibilityNodeInfo.AccessibilityAction> actions = node.getActionList();
        AccessibilityNodeInfo.AccessibilityAction directional;
        AccessibilityNodeInfo.AccessibilityAction generic;
        switch (finger) {
            case "down":
                directional = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_UP;
                generic = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD; break;
            case "up":
                directional = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_DOWN;
                generic = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD; break;
            case "right":
                directional = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT;
                generic = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD; break;
            default:
                directional = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT;
                generic = AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD; break;
        }
        if (actions.contains(directional)) return directional;
        if (!vertical && (actions.contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_LEFT)
                || actions.contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_RIGHT))) return null;
        if (actions.contains(generic)) return generic;
        return null;
    }

    /** ダブルタップ(ref または x/y。iOS ブリッジと同じ受理形) */
    private BridgeHttpServer.Response handleDoubleTap(JSONObject body) {
        rejectWhileHolding();
        double[] point = resolvePoint(body);
        requireStillThere(body, point);
        InputInjector.doubleTap(ua(), point[0], point[1]);
        settle();
        return ok();
    }

    /**
     * gesture / pinch が共有する「fingers の JSON → 検査済み double[i][j] = {x,y,t}」変換。
     * 本数上限・点数上限は MAX_GESTURE_FINGERS / MAX_GESTURE_POINTS_PER_FINGER
     * (Swift の BridgeAPI.gestureMaxFingers / .gestureMaxPointsPerFinger と同じ値。
     * cross-language なので GestureLimitsSyncTests が Swift 側の値との一致を固定する)。
     * 本数の**下限**は呼び手ごとに違う(gesture は1本から・pinch はちょうど2本)ので、
     * ここでは「空でない」だけを見て、下限は呼び手が別途検査する。
     */
    private static double[][][] parseFingers(JSONArray fingersJson) {
        if (fingersJson == null || fingersJson.length() == 0) {
            throw new BridgeException(400, "a gesture needs at least one finger");
        }
        if (fingersJson.length() > MAX_GESTURE_FINGERS) {
            throw new BridgeException(400, "a gesture can use at most " + MAX_GESTURE_FINGERS
                    + " fingers (got " + fingersJson.length() + ")");
        }
        double[][][] fingers = new double[fingersJson.length()][][];
        for (int i = 0; i < fingersJson.length(); i++) {
            JSONObject fingerObj = fingersJson.optJSONObject(i);
            JSONArray pointsJson = fingerObj == null ? null : fingerObj.optJSONArray("points");
            if (pointsJson == null || pointsJson.length() < 2) {
                throw new BridgeException(400, "finger " + (i + 1)
                        + " needs at least two points (where it touches down and where it lifts)");
            }
            if (pointsJson.length() > MAX_GESTURE_POINTS_PER_FINGER) {
                throw new BridgeException(400, "finger " + (i + 1) + " has " + pointsJson.length()
                        + " points; at most " + MAX_GESTURE_POINTS_PER_FINGER + " are allowed");
            }
            double[][] points = new double[pointsJson.length()][3];
            double previousT = -1;
            for (int j = 0; j < pointsJson.length(); j++) {
                JSONObject p = pointsJson.optJSONObject(j);
                double x = p == null ? Double.NaN : p.optDouble("x", Double.NaN);
                double y = p == null ? Double.NaN : p.optDouble("y", Double.NaN);
                double t = p == null ? Double.NaN : p.optDouble("t", Double.NaN);
                if (!Double.isFinite(x) || !Double.isFinite(y) || !Double.isFinite(t)) {
                    throw new BridgeException(400, "finger " + (i + 1) + ", point " + (j + 1)
                            + ": x/y/t must be finite numbers");
                }
                if (t < 0 || t < previousT) {
                    throw new BridgeException(400, "finger " + (i + 1) + ", point " + (j + 1)
                            + ": t must not go backwards (got " + t + " after " + previousT + ")");
                }
                previousT = t;
                points[j][0] = x;
                points[j][1] = y;
                points[j][2] = t;
            }
            if (!(points[points.length - 1][2] > points[0][2])) {
                throw new BridgeException(400, "finger " + (i + 1) + " lifts at the moment it touches down");
            }
            fingers[i] = points;
        }
        return fingers;
    }

    /** 全指の中で最後に離れる時刻(秒)。gesture の総所要 = pinch の総所要 */
    private static double totalSeconds(double[][][] fingers) {
        double total = 0;
        for (double[][] finger : fingers) {
            total = Math.max(total, finger[finger.length - 1][2]);
        }
        return total;
    }

    /**
     * 2本指のピンチ。**指の置き方はホストが決める**(`FTCore.PinchGesture`。1つの規則を OS ごとに
     * 持つのは BridgeDTO.PinchRequest.fingers のドキュメント参照)—— ここは指を組まず、host が
     * 組んだ2本指の経路(fingers)をそのまま `InputInjector.gesture` へ渡して再生するだけ。
     * PinchRequest.identifier は iOS 専用(XCUITest は座標指定の多点ジェスチャを持たないため
     * 要素を掴むしかない)で、こちらは読まない。
     */
    private BridgeHttpServer.Response handlePinch(JSONObject body) {
        rejectWhileHolding();
        double scale = body.optDouble("scale", 0);
        if (!(scale > 0) || scale == 1 || Double.isInfinite(scale)) {
            throw new BridgeException(400, "scale must be positive and not 1 (received: " + scale + ")");
        }
        double[][][] fingers = parseFingers(body.optJSONArray("fingers"));
        if (fingers.length != 2) {
            throw new BridgeException(400, "pinch needs exactly 2 fingers (got " + fingers.length + ")");
        }
        double totalSeconds = totalSeconds(fingers);
        if (totalSeconds > GESTURE_SECONDS_CEILING) {
            throw new BridgeException(400, "the total duration of pinch must be "
                    + GESTURE_SECONDS_CEILING + " seconds or less (got " + totalSeconds + ")");
        }
        InputInjector.gesture(ua(), fingers);
        settle();
        return ok();
    }

    /**
     * 指ごとの時刻つき経路を1回の多点タッチ列として再生する(DSL の gesture / MCP の ft_gesture)。
     * 契約は Sources/FTCore/BridgeDTO.swift の GestureRequest(座標は px・t はジェスチャ開始からの秒)。
     * **ホストは FTCore/TouchGesture.validate を通した形だけを送るが、ここでも同じ上限で断る**
     * (古いホスト・直叩きから InputInjector.press と同じ理由で守る最後の砦。parseFingers を pinch と共有)。
     * 点の間の補間・タッチの合成は InputInjector.gesture に委ねる(ここは検査と JSON→配列の変換だけ)。
     */
    private BridgeHttpServer.Response handleGesture(JSONObject body) {
        rejectWhileHolding();
        double[][][] fingers = parseFingers(body.optJSONArray("fingers"));
        double totalSeconds = totalSeconds(fingers);
        if (totalSeconds > GESTURE_SECONDS_CEILING) {
            throw new BridgeException(400, "the total duration of gesture must be "
                    + GESTURE_SECONDS_CEILING + " seconds or less (got " + totalSeconds + ")");
        }
        InputInjector.gesture(ua(), fingers);
        settle();
        return ok();
    }

    private BridgeHttpServer.Response handlePress(JSONObject body) {
        rejectWhileHolding();
        // ref または x/y(iOS ブリッジと同じ受理形。ホストは ref を自前解決して x/y で送る)
        double[] center = resolvePoint(body);
        double duration = body.optDouble("duration", PRESS_DEFAULT_SECONDS);
        requireStillThere(body, center);
        InputInjector.press(ua(), center[0], center[1], duration);
        settle();
        return ok();
    }

    /**
     * フォーカス中の入力欄へ IME の Enter アクションを直接発火する(ACTION_IME_ENTER、API 30+)。
     * ソフトキーボード表示中の View/XML EditText では keyevent 66 が IME に吸われ届かないため、
     * ホスト側 AndroidDriver.pressEnter() はこのエンドポイントを優先し、404/409/501 でだけ
     * 既存のキーイベント経路へフォールバックする(実装は InputInjector.pressImeEnter 参照)。
     */
    private BridgeHttpServer.Response handlePressEnter() {
        if (Build.VERSION.SDK_INT < 30) {
            throw new BridgeException(501, "ACTION_IME_ENTER is not supported below API 30");
        }
        String note = InputInjector.pressImeEnter(ua());
        settle();
        if (note != null) return BridgeHttpServer.Response.json(200, "{\"ok\":true,\"note\":" + JSONObject.quote(note) + "}");
        return ok();
    }

    /**
     * 指を置いたら応答を返し、duration 秒後に別スレッドが離す(契約は FTCore/BridgeDTO.HoldRequest)。
     * このブリッジは要求を1本ずつ処理するので、/press のように離すまで待つと、押している間は木も
     * スクショも返せない(押している間だけ出る部品を検証できない)。
     * **同時に置ける指は1本**: 前の指が離れる前の /hold は 409(2本目の DOWN は別のジェスチャに化ける)
     */
    private BridgeHttpServer.Response handleHold(JSONObject body) {
        if (!body.has("x") || !body.has("y") || !body.has("duration")) {
            throw new BridgeException(400, "x, y and duration are required");
        }
        if (!InputInjector.holdWithoutWaiting(ua(), body.optDouble("x"), body.optDouble("y"),
                body.optDouble("duration"))) {
            throw new BridgeException(409, "a finger placed by an earlier hold is still down");
        }
        return ok();
    }

    private BridgeHttpServer.Response handleScreenshot() {
        Bitmap bitmap = ua().takeScreenshot();
        if (bitmap == null) {
            assertConnectionAlive(ua());
            throw new BridgeException(500, "cannot take a screenshot");
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out);
        bitmap.recycle();
        return BridgeHttpServer.Response.png(out.toByteArray());
    }

    // MARK: - waitForSettle

    /** waitForSettle の静止の窓の受け付け範囲(ms)と待ちの上限の受け付け範囲(ms)。Sources/FTCore/BridgeDTO.swift の
     *  BridgeAPI.waitForSettleQuietRangeMs / waitForSettleTimeoutRangeMs の写し(片方だけ変えない。AndroidWaitForSettleScanTests が固定する) */
    private static final int WAIT_FOR_SETTLE_QUIET_MIN_MS = 100;
    private static final int WAIT_FOR_SETTLE_QUIET_MAX_MS = 5000;
    private static final int WAIT_FOR_SETTLE_TIMEOUT_MIN_MS = 0;
    private static final int WAIT_FOR_SETTLE_TIMEOUT_MAX_MS = 60000;
    /**
     * エミュレータか。撮影の負担の行き先で撮り方を分ける: エミュレータの撮影はホストの CPU を使う(1枚約 22 ms・連続で
     * 1台約 1.5 コア。並列の E2E で積み上がる)ので枚数を抑える。実機は端末内で済み、撮影自体(Pixel 4a 約 50 ms)が間隔になる
     */
    private static final boolean IS_EMULATOR = "ranchu".equals(Build.HARDWARE) || "goldfish".equals(Build.HARDWARE)
            || Build.PRODUCT.startsWith("sdk_");
    /** エミュレータ: 1枚目から2枚目までの間隔(ms)。変化が1枚だけのときの次の間隔にも使う。タップの描画は約 100 ms 以内に終わるので早めに捉える */
    private static final long WAIT_FOR_SETTLE_FIRST_GAP_MS = 50;
    /** エミュレータ: 変化が続く間の間隔の上限(ms)。50 → 100 と広げる。広げすぎると動きの終わりの検出がその分遅れる */
    private static final long WAIT_FOR_SETTLE_MAX_INTERVAL_MS = 100;
    /** 比べる範囲を各辺削る割合(100×200 なら内側 80×160)。縁のスクロールバー・インジケータのフェード(止まった後も変わる)を拾わないため。
     *  同期相手: Sources/FTCore/BridgeDTO.swift の BridgeAPI.waitForSettleRegionInsetRatio */
    private static final double WAIT_FOR_SETTLE_REGION_INSET = 0.1;

    /** responsePrepare の quietMs の許容範囲(ms)。0 以下は待たずに quiet と誤読するので下限を置く */
    private static final long RESPONSE_QUIET_MIN_MS = 50;
    private static final long RESPONSE_QUIET_MAX_MS = 5_000;
    /** responsePrepare の timeoutMs の許容範囲(ms)。上限はホストの HTTP 待ちの導出元でもある(BridgeClient.responsePrepare) */
    private static final long RESPONSE_TIMEOUT_MIN_MS = 100;
    private static final long RESPONSE_TIMEOUT_MAX_MS = 30_000;
    /** responsePrepare の observeMs の許容範囲(ms)。下限は木の読み1回(数十〜数百 ms)を1回は含める値、
     *  上限 60s は ResponseObserver.MAX_READS / MAX_TREES の見積り(応答が数 MB)の前提 */
    private static final long RESPONSE_OBSERVE_MIN_MS = 200;
    private static final long RESPONSE_OBSERVE_MAX_MS = 60_000;

    /**
     * POST /responsePrepare(契約は FTCore/BridgeDTO.ResponsePrepareRequest)。アプリのフレームが出なくなるまで待ち、
     * 次に注入する最初の DOWN を記録する状態にする。**settle は呼ばない**(待ちが計測を汚す)。
     * quietMs / timeoutMs は必須で、範囲外は RESPONSE_*_MIN/MAX_MS へ丸める
     */
    private BridgeHttpServer.Response handleResponsePrepare(JSONObject body) throws JSONException {
        if (!body.has("quietMs") || !body.has("timeoutMs") || !body.has("observeMs")) {
            throw new BridgeException(400, "quietMs, timeoutMs and observeMs are required");
        }
        long quietMs = body.optLong("quietMs", -1);
        long timeoutMs = body.optLong("timeoutMs", -1);
        long observeMs = body.optLong("observeMs", -1);
        if (quietMs <= 0 || timeoutMs <= 0 || observeMs <= 0) {
            throw new BridgeException(400, "quietMs, timeoutMs and observeMs must be positive integers");
        }
        observeMs = Math.max(RESPONSE_OBSERVE_MIN_MS, Math.min(observeMs, RESPONSE_OBSERVE_MAX_MS));
        quietMs = Math.max(RESPONSE_QUIET_MIN_MS, Math.min(quietMs, RESPONSE_QUIET_MAX_MS));
        timeoutMs = Math.max(RESPONSE_TIMEOUT_MIN_MS, Math.min(timeoutMs, RESPONSE_TIMEOUT_MAX_MS));
        ResponseProbe.Prepared r = ResponseProbe.prepare(ua(), instrumentation.getContext(), sessionBundleID, quietMs, timeoutMs, observeMs);
        JSONObject o = new JSONObject();
        o.put("quiet", r.quiet);
        o.put("waitedMs", r.waitedMs);
        o.put("reason", r.reason == null ? JSONObject.NULL : r.reason);
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /** POST /responseCollect(契約は FTCore/BridgeDTO.ResponseCollectResult)。直近の注入の downTime と最初のフレームまでの遅れ。settle は呼ばない */
    private BridgeHttpServer.Response handleResponseCollect() throws JSONException {
        ResponseProbe.Collected r = ResponseProbe.collect(ua(), sessionBundleID);
        JSONObject o = new JSONObject();
        o.put("downTimeMs", r.downTimeMs == null ? JSONObject.NULL : r.downTimeMs);
        o.put("firstFrameDelayMs", r.firstFrameDelayMs == null ? JSONObject.NULL : r.firstFrameDelayMs);
        o.put("reason", r.reason == null ? JSONObject.NULL : r.reason);
        o.put("lastDownTimeMs", r.lastDownTimeMs == null ? JSONObject.NULL : r.lastDownTimeMs);
        o.put("injections", r.injections);
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /** POST /responseObservation(契約は FTCore/ResponseMeasurementWire.ResponseObservation)。締め終わった観測を最初の downTime で返す。settle は呼ばない */
    private BridgeHttpServer.Response handleResponseObservation(JSONObject body) throws JSONException {
        if (!body.has("firstDownTimeMs")) throw new BridgeException(400, "firstDownTimeMs is required");
        return BridgeHttpServer.Response.json(200, ResponseObserver.fetch(ua(), sessionBundleID, body.optLong("firstDownTimeMs", -1)).toString());
    }

    /** POST /responseObservationStop。実行中の観測を止め、記録を全部捨てる。settle は呼ばない */
    private BridgeHttpServer.Response handleResponseObservationStop() {
        ResponseObserver.stopAll();
        return BridgeHttpServer.Response.json(200, "{\"stopped\":true}");
    }

    /**
     * POST /waitForSettle(契約は FTCore/BridgeDTO.WaitForSettleRequest)。スクリーンショットを撮り続け、比べる範囲(region か画面全体の
     * 各辺を WAIT_FOR_SETTLE_REGION_INSET 削った内側)が「前の撮影と違った最後の撮影」から quietMs 経つまで変わらなければ settled。
     * 最初の撮影の時刻が最初の「変わった時刻」(何も動かない画面は窓 1 回分で返る)。上限 timeoutMs も最初の撮影から数える。
     * 撮影の開始時刻は nextCaptureAt(実機は連続・エミュレータは間引く)。Bitmap 同士で比べ(閾値0)、PNG エンコードは挟まない。画像はホストへ出さない。
     * 上限まで変わり続けたら settled=false で、最後に変わった2枚の差の外接矩形(撮影画像の px = snapshot の座標系)を載せる。
     * 撮れない(null)ときは止めて settled=false・矩形なし(整定したことにしない)。Bitmap は必ず recycle する。
     * a11y の静穏待ちは並走させない: 木の同期はホストが静止の後に取る
     */
    private BridgeHttpServer.Response handleWaitForSettle(JSONObject body) throws JSONException {
        if (!body.has("quietMs") || !body.has("timeoutMs")) {
            throw new BridgeException(400, "quietMs and timeoutMs are required");
        }
        double[] region = null;
        JSONObject r = body.optJSONObject("region");
        if (r != null) {
            double x = r.optDouble("x", Double.NaN);
            double y = r.optDouble("y", Double.NaN);
            double w = r.optDouble("width", Double.NaN);
            double h = r.optDouble("height", Double.NaN);
            if (Double.isNaN(x) || Double.isNaN(y) || !(w > 0) || !(h > 0)
                    || Double.isInfinite(x) || Double.isInfinite(y) || Double.isInfinite(w) || Double.isInfinite(h)) {
                throw new BridgeException(400, "region must have x, y and a positive width and height");
            }
            region = new double[]{x, y, w, h};
        }
        final long quietMs = Math.max(WAIT_FOR_SETTLE_QUIET_MIN_MS,
                Math.min(body.optLong("quietMs"), WAIT_FOR_SETTLE_QUIET_MAX_MS));
        final long timeoutMs = Math.max(WAIT_FOR_SETTLE_TIMEOUT_MIN_MS,
                Math.min(body.optLong("timeoutMs"), WAIT_FOR_SETTLE_TIMEOUT_MAX_MS));

        long firstAt = 0;
        long lastAt = 0;
        long lastChangeAt = 0;
        int changeStreak = 0;
        boolean lastChanged = false;
        int frames = 0;
        boolean settled = false;
        boolean shotFailed = false;
        Bitmap latest = null;          // 最後に変わった絵(一致した絵は捨てる)
        Bitmap beforeLastChange = null; // その直前の絵(外接矩形の相手)
        int[] latestOrigin = null;
        int[] beforeOrigin = null;
        int[] changedBounds = null;
        try {
            while (true) {
                if (frames > 0) {
                    long target = Math.min(nextCaptureAt(IS_EMULATOR, frames, firstAt, lastAt, lastChangeAt,
                            changeStreak, lastChanged, quietMs), firstAt + timeoutMs);
                    long wait = target - SystemClock.uptimeMillis();
                    if (wait > 0) SystemClock.sleep(wait);
                }
                Bitmap full = ua().takeScreenshot();
                if (full == null) {
                    assertConnectionAlive(ua());  // 口が死んでいれば 503(ホストが作り直す)。生きていて撮れないだけなら settled=false
                    shotFailed = true;
                    break;
                }
                long now = SystemClock.uptimeMillis();
                int[] cb = waitForSettleCompareBounds(region, full.getWidth(), full.getHeight());
                Bitmap b = Bitmap.createBitmap(full, cb[0], cb[1], cb[2], cb[3]);
                if (b != full) full.recycle();  // 全面一致の矩形は同一インスタンスが返る
                frames++;
                lastAt = now;
                if (frames == 1) {
                    firstAt = now;
                    lastChangeAt = now;
                    lastChanged = false;
                    latest = b;
                    latestOrigin = new int[]{cb[0], cb[1]};
                } else if (!latest.sameAs(b)) {
                    lastChangeAt = now;
                    lastChanged = true;
                    changeStreak++;
                    if (beforeLastChange != null) beforeLastChange.recycle();
                    beforeLastChange = latest;
                    beforeOrigin = latestOrigin;
                    latest = b;
                    latestOrigin = new int[]{cb[0], cb[1]};
                } else {
                    lastChanged = false;
                    changeStreak = 0;
                    b.recycle();
                }
                if (now - lastChangeAt >= quietMs) { settled = true; break; }
                if (now - firstAt >= timeoutMs) break;
            }
            if (!settled && !shotFailed && beforeLastChange != null) {
                changedBounds = differingBounds(beforeLastChange, latest, beforeOrigin, latestOrigin);
            }
        } finally {
            if (latest != null) latest.recycle();
            if (beforeLastChange != null) beforeLastChange.recycle();
        }
        JSONObject o = new JSONObject();
        o.put("settled", settled);
        o.put("elapsedMs", frames > 0 ? lastAt - firstAt : 0);
        o.put("frames", frames);
        if (changedBounds != null) {
            JSONObject rect = new JSONObject();
            rect.put("x", changedBounds[0]);
            rect.put("y", changedBounds[1]);
            rect.put("width", changedBounds[2]);
            rect.put("height", changedBounds[3]);
            o.put("lastChangeRegion", rect);
        }
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    /**
     * waitForSettle の次の撮影開始時刻(uptime ms)。時刻はどれも撮影の終了時刻。実機は待たない(= lastAt)。エミュレータは
     * ①1枚目の FIRST_GAP 後 ②変化が続く間は 50 → MAX_INTERVAL と広げる ③一致したら窓の中間と満了時刻の2点だけ撮る
     * (満了時刻ちょうどに撮るので、窓が満ちてから次の撮影を待つ遅れが無い)。
     * 根拠(密な撮影記録の上の再生・Emulator 4 SUT・平常と CPU 100% 負荷): 固定 100 ms 間隔と同じ撮影枚数で
     * 応答が平常 20〜50 ms・負荷時 50〜100 ms 短い。窓の中で変化して元の絵に戻る(2点では見えない)事象は約 300 操作で 0 件
     */
    static long nextCaptureAt(boolean emulator, int frames, long firstAt, long lastAt, long lastChangeAt,
                              int changeStreak, boolean lastChanged, long quietMs) {
        if (!emulator) return lastAt;
        if (frames == 1) return firstAt + WAIT_FOR_SETTLE_FIRST_GAP_MS;
        if (lastChanged) {
            return lastAt + (changeStreak <= 1 ? WAIT_FOR_SETTLE_FIRST_GAP_MS : WAIT_FOR_SETTLE_MAX_INTERVAL_MS);
        }
        long mid = lastChangeAt + quietMs / 2;
        if (mid > lastAt) return mid;
        return Math.max(lastAt, lastChangeAt + quietMs);
    }

    /**
     * 比べる範囲 {x, y, 幅, 高さ}(撮影画像の px)。region(null = 画面全体)の各辺を WAIT_FOR_SETTLE_REGION_INSET 削って
     * 画像に収める。region が画面に掛からないときは画面全体を比べる(見ていない所の「静止」を黙って返さない側)
     */
    static int[] waitForSettleCompareBounds(double[] region, int imageW, int imageH) {
        double x = 0, y = 0, w = imageW, h = imageH;
        if (region != null && region[0] < imageW && region[1] < imageH
                && region[0] + region[2] > 0 && region[1] + region[3] > 0) {
            x = region[0];
            y = region[1];
            w = region[2];
            h = region[3];
        }
        double dx = w * WAIT_FOR_SETTLE_REGION_INSET;
        double dy = h * WAIT_FOR_SETTLE_REGION_INSET;
        int left = Math.max(0, Math.min((int) Math.round(x + dx), imageW - 1));
        int top = Math.max(0, Math.min((int) Math.round(y + dy), imageH - 1));
        int width = Math.max(1, Math.min((int) Math.round(w - 2 * dx), imageW - left));
        int height = Math.max(1, Math.min((int) Math.round(h - 2 * dy), imageH - top));
        return new int[]{left, top, width, height};
    }

    /** 2枚の差の外接矩形 {x, y, 幅, 高さ}(撮影画像の px)。大きさか切り出しの原点が違う・画素が読めないときは null */
    private static int[] differingBounds(Bitmap a, Bitmap b, int[] originA, int[] originB) {
        if (a.getWidth() != b.getWidth() || a.getHeight() != b.getHeight()
                || originA[0] != originB[0] || originA[1] != originB[1]) return null;
        Bitmap softA = null;
        Bitmap softB = null;
        try {
            // HARDWARE の Bitmap は getPixels できない
            softA = a.getConfig() == Bitmap.Config.HARDWARE ? a.copy(Bitmap.Config.ARGB_8888, false) : a;
            softB = b.getConfig() == Bitmap.Config.HARDWARE ? b.copy(Bitmap.Config.ARGB_8888, false) : b;
            if (softA == null || softB == null) return null;
            int w = a.getWidth();
            int h = a.getHeight();
            int[] rowA = new int[w];
            int[] rowB = new int[w];
            int minX = w, maxX = -1, minY = h, maxY = -1;
            for (int y = 0; y < h; y++) {
                softA.getPixels(rowA, 0, w, 0, y, w, 1);
                softB.getPixels(rowB, 0, w, 0, y, w, 1);
                if (Arrays.equals(rowA, rowB)) continue;
                minY = Math.min(minY, y);
                maxY = Math.max(maxY, y);
                for (int x = 0; x < w; x++) {
                    if (rowA[x] != rowB[x]) {
                        minX = Math.min(minX, x);
                        maxX = Math.max(maxX, x);
                    }
                }
            }
            if (maxX < minX || maxY < minY) return null;
            return new int[]{originA[0] + minX, originA[1] + minY, maxX - minX + 1, maxY - minY + 1};
        } catch (RuntimeException e) {
            return null;  // 外接矩形が求められないだけ。判定(settled)は変えない
        } finally {
            if (softA != null && softA != a) softA.recycle();
            if (softB != null && softB != b) softB.recycle();
        }
    }

    /** 起動できなかったパッケージの事実(無効化・未インストール・起動画面なし)。確かめられないときだけ従来の案内。
     *  monkey が起動口を探す前の検査で止まった回は、アプリの側の理由を言わずに monkey の出力を添える */
    private String launchFailureReason(String bundleID, String monkeyOutput) {
        String exact = "package:" + bundleID;
        for (String line : shell("pm list packages -d " + bundleID).split("\n")) {
            if (line.trim().equals(exact)) {
                return "the package is installed but disabled; enable it with `adb shell pm enable " + bundleID + "`";
            }
        }
        if (monkeyOutput.contains("SYS_KEYS")) {
            return "monkey stopped before sending anything: " + monkeyOutput.trim();
        }
        String path = shell("pm path " + bundleID);
        if (path != null && path.contains("package:")) {
            return "the package is installed but has no launchable activity";
        }
        if (path != null && path.trim().isEmpty()) return "the package is not installed";
        return "check that it is installed";
    }

    /** 1回分の起動試行。前面判定タイムアウトは例外ではなく false */
    private boolean attemptLaunch(String bundleID) {
        shell("am force-stop " + bundleID);
        // ランチャーと同じ intent(MAIN/LAUNCHER + NEW_TASK|RESET_TASK_IF_NEEDED)で起こす。monkey の intent は
        // action・category が無く、タスクの root がランチャー経由の intent と一致しないため、home → アイコンのタップで
        // standard の Activity が積まれた
        String resolve = shell("cmd package resolve-activity --brief "
                + "-c android.intent.category.LAUNCHER " + bundleID);
        String component = null;
        for (String line : resolve.split("\n")) {
            line = line.trim();
            if (line.contains("/")) component = line;
        }
        // 対象のパッケージの起動口に限る(LAUNCHER が複数あると選択画面 android/…ResolverActivity が返る = monkey へ戻す)
        if (component != null && !component.startsWith(bundleID + "/")) component = null;
        String start = component == null ? null : shell("am start -a android.intent.action.MAIN "
                + "-c android.intent.category.LAUNCHER -f 0x10200000 -n " + component);
        // am start の失敗の文は標準エラーへ出て rawShell には届かない(標準出力は Starting: だけ)= ここで拾えるのは解決できない形だけ。
        // 解決できたのに起動しない形は下の前面待ちの上限と handleLaunch の再試行で失敗になる
        if (component == null || start == null || start.contains("Error")) {
            // プロビジョニング直後の AVD などで解決できないことがある(実測 monkey exit 251)。最後の手段として monkey
            // --pct-syskeys 0 を外さない: 物理キーの無い端末では monkey が検査で何も送らずに終わる(ホストの activateMonkeyArguments と同じ引数)
            String output = shell("monkey --pct-syskeys 0 -p " + bundleID + " -c android.intent.category.LAUNCHER 1");
            if (!output.contains("Events injected: 1")) {
                throw new BridgeException(500,
                        "cannot launch the app: " + bundleID + " (" + launchFailureReason(bundleID, output) + ")");
            }
        }
        sessionBundleID = bundleID;

        // root ウィンドウが対象パッケージに切り替わるまで待つ(in-process の短間隔チェック。
        // 50ms 粒度以下。HTTP/snapshot ポーリングではない)。上限超過は例外にせず false を返す
        // (呼び出し元 handleLaunch が前面掃除つきで1回だけ再試行する)
        long deadline = SystemClock.uptimeMillis() + LAUNCH_CAP_MS;
        while (true) {
            AccessibilityNodeInfo root = ua().getRootInActiveWindow();
            String pkg = root != null && root.getPackageName() != null
                    ? root.getPackageName().toString() : null;
            if (bundleID.equals(pkg)) break;
            // アクティブウィンドウはシステムのダイアログだが、その下にアプリのウィンドウが見えている
            // = アプリは前面に来ている(権限ダイアログが起動直後に出る形)。上限まで待たずに成功
            if (pkg != null && SYSTEM_DIALOG_PACKAGES.contains(pkg) && hasWindowOf(bundleID)) {
                android.util.Log.i(BridgeInstrumentation.TAG, "launch: " + bundleID
                        + " is in front under a system dialog (" + pkg + ")");
                break;
            }
            if (SystemClock.uptimeMillis() >= deadline) {
                return false;
            }
            SystemClock.sleep(FOREGROUND_POLL_MS);
        }
        long remaining = Math.max(0, deadline - SystemClock.uptimeMillis());
        quietWaiter.quietWait(bundleID, QuietWaiter.QUIET_MS, remaining);
        return true;
    }

    /** アプリ起動(ホストの AndroidDriver.launch() はこのエンドポイントに一本化されている) */
    private BridgeHttpServer.Response handleLaunch(JSONObject body) {
        String bundleID = body.optString("bundleID");
        if (bundleID.isEmpty()) {
            throw new BridgeException(400, "bundleID is required");
        }
        // attemptLaunch が shell("am force-stop " + bundleID) 等へ連結する。executeShellCommand は sh を
        // 通さず空白で区切るので、空白入りの名前は別の引数に化ける(sessionBundleID にも残る)
        if (!isShellSafePackageName(bundleID)) {
            throw new BridgeException(400, "not a valid Android package name: \"" + bundleID
                    + "\" (letters, digits, '_' and '.' only, starting with a letter)");
        }
        // キーボードの初回シートを、アプリを出す前に済ませる(言語ごとに1回。ImeOnboarding の冒頭コメント)
        ImeOnboarding.primeOnce(instrumentation, ua());
        long launchStartedAt = android.os.SystemClock.uptimeMillis();
        if (attemptLaunch(bundleID)) return ok();
        // 前面判定が別パッケージの居座りで詰んだ。前面を掃除して1回だけ再試行する。
        // force-stop が bundleID しか殺さないと以後の launchApp が全滅する既知の罠(DS-8.7)。
        // 掃除対象は bundleID 自身・ブリッジ自身・HOME ランチャー・システムのダイアログ
        // (SYSTEM_DIALOG_PACKAGES)を除いた前面パッケージのみ。
        String stuck = activePackage();
        if (stuck != null && SYSTEM_DIALOG_PACKAGES.contains(stuck) && hasWindowOf(bundleID)) {
            // 権限ダイアログ・Custom Tab 等がアプリの上に乗っている(アプリの窓は見えている)。
            // 殺すとアプリの権限フローが壊れ、再試行の force-stop がアプリごと畳んで「前面に来ない」を
            // 作る。前面として成功を返し、ダイアログの扱いはホスト(system-alert の注記・操作)に委ねる。
            // **アプリの窓が見えない全画面の居座り**(設定の上の SafetyCenter = DS-8.7)は
            // 従来どおり下の掃除+再試行へ落とす
            android.util.Log.i(BridgeInstrumentation.TAG, "launch: " + bundleID
                    + " reported as in front under a system dialog (" + stuck + "); not force-stopping");
            return ok();
        }
        String self = instrumentation.getContext().getPackageName();
        String home = resolveHomePackage();
        String stoppedForeground = null;   // 応答に載せる事実(前面に居座ったアプリを止めたとき)
        if ("com.android.systemui".equals(stuck)) {
            // systemui は殺さない(通知・アラーム・ジョブを落とす)。**測った状態で手を分ける**: 画面が消えている/キーガードなら
            // 起こして外す。点いていて鍵も無い(通知のシェード・電源メニュー・システムのダイアログ)ならシェードを閉じる。
            // どちらも1回だけ再試行し、失敗の文には測った事実だけを書く(推測の帰属を書かない)
            Context context = instrumentation.getContext();
            PowerManager power = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
            KeyguardManager keyguard = (KeyguardManager) context.getSystemService(Context.KEYGUARD_SERVICE);
            Boolean interactive = power == null ? null : power.isInteractive();
            Boolean locked = keyguard == null ? null : keyguard.isKeyguardLocked();
            String recovery;
            if (Boolean.FALSE.equals(interactive) || Boolean.TRUE.equals(locked)) {
                shell("input keyevent KEYCODE_WAKEUP");
                shell("wm dismiss-keyguard");
                recovery = "wake and keyguard dismissal were requested";
            } else {
                shell("cmd statusbar collapse");
                recovery = "closing the shade was requested";
            }
            if (attemptLaunch(bundleID)) return ok();
            // 言えるのは回復を試す前に測った状態と撃った手だけ(読めなかった欄は書かない)。
            // 状態が読めなくても撃った手は必ず書く
            StringBuilder measured = new StringBuilder("; " + recovery);
            if (interactive != null) measured.append(interactive ? ", before the retry the screen was on" : ", before the retry the screen was off");
            if (locked != null) measured.append(locked ? ", keyguard locked" : ", keyguard not locked");
            throw new BridgeException(500, "the app never came to the foreground: " + bundleID
                    + " (com.android.systemui stayed in front" + measured + "; systemui was not force-stopped)");
        }
        if (stuck != null && !stuck.equals(bundleID) && !stuck.equals(self) && !stuck.equals(home)) {
            shell("am force-stop " + stuck);
            shell("input keyevent KEYCODE_HOME");
            stoppedForeground = stuck;
        }
        if (attemptLaunch(bundleID)) {
            return stoppedForeground == null ? ok() : BridgeHttpServer.Response.json(200,
                    "{\"ok\":true,\"stoppedForeground\":" + JSONObject.quote(stoppedForeground) + "}");
        }
        // 測った事実を添える(失敗の画面ではアプリが前面に居た回がある = 待ちが負けたのか・何が前面に居たのかを後から読む)
        String after = activePackage();
        throw new BridgeException(500, "the app never came to the foreground: " + bundleID
                + " (in front before the retry: " + (stuck == null ? "unknown" : stuck)
                + (stoppedForeground != null ? ", which was force-stopped" : "")
                + "; in front after the retry: " + (after == null ? "unknown" : after)
                + "; " + (android.os.SystemClock.uptimeMillis() - launchStartedAt) + "ms in all)");
    }

    private BridgeHttpServer.Response handleTerminate() {
        if (sessionBundleID != null) {
            shell("am force-stop " + sessionBundleID);
            sessionBundleID = null;
        }
        return ok();
    }

    /**
     * システムロケールの永続変更(Play イメージは root/setprop/-change-locale が全滅のため、
     * shell 権限借用(CHANGE_CONFIGURATION)+ IActivityManager.updatePersistentConfiguration
     * が唯一の非 root 手段。fastlane screengrab と同方式)。
     * 隠し API 反射のため、ホスト側 AndroidBridge.swift(同期相手)がブリッジ起動時に
     * `settings put global hidden_api_policy 1` を設定していることが前提。
     * userSetLocale=true が永続化(再起動後も保持)の鍵。
     * 応答: {"changed": bool, "locale": "<BCP-47>"}(iOS ブリッジに本エンドポイントは無い)
     */
    private BridgeHttpServer.Response handleLocale(JSONObject body) throws JSONException {
        String tag = body.optString("locale", "").replace('_', '-');
        if (tag.isEmpty()) throw new BridgeException(400, "locale is required");
        java.util.Locale target = java.util.Locale.forLanguageTag(tag);
        if (target.getLanguage().isEmpty()) {
            throw new BridgeException(400, "cannot parse the locale: " + tag);
        }
        java.util.Locale current = android.content.res.Resources.getSystem()
                .getConfiguration().getLocales().get(0);
        JSONObject o = new JSONObject();
        if (current.toLanguageTag().equalsIgnoreCase(target.toLanguageTag())) {
            o.put("changed", false);
            o.put("locale", current.toLanguageTag());
            return BridgeHttpServer.Response.json(200, o.toString());
        }
        if (Build.VERSION.SDK_INT < 29) {
            throw new BridgeException(500, "changing the locale requires API 29 or newer");
        }
        UiAutomation ua = ua();
        ua.adoptShellPermissionIdentity();
        try {
            Object am = Class.forName("android.app.ActivityManager")
                    .getMethod("getService").invoke(null);
            android.content.res.Configuration config = new android.content.res.Configuration();
            config.setLocales(new android.os.LocaleList(target));
            config.getClass().getField("userSetLocale").setBoolean(config, true);
            am.getClass().getMethod("updatePersistentConfiguration",
                    android.content.res.Configuration.class).invoke(am, config);
        } catch (ReflectiveOperationException e) {
            throw new BridgeException(500, "changing the locale failed (hidden_api_policy=1 is required): " + e);
        } finally {
            ua.dropShellPermissionIdentity();
        }
        o.put("changed", true);
        o.put("locale", target.toLanguageTag());
        return BridgeHttpServer.Response.json(200, o.toString());
    }

    // MARK: - Helpers

    /** 静穏待ちの対象パッケージ(操作時点のアクティブウィンドウ優先、無ければ現在セッション) */
    private String activePackage() {
        AccessibilityNodeInfo root = ua().getRootInActiveWindow();
        String pkg = root != null && root.getPackageName() != null
                ? root.getPackageName().toString() : null;
        return pkg != null ? pkg : sessionBundleID;
    }

    /** bundleID のウィンドウが可視ウィンドウ一覧(getWindows。FLAG_RETRIEVE_INTERACTIVE_WINDOWS 前提)に
     *  居るか。全画面で覆われたアクティビティは一覧に載らないので「ダイアログ越しに見えている」の証拠になる */
    private boolean hasWindowOf(String bundleID) {
        try {
            List<android.view.accessibility.AccessibilityWindowInfo> windows = ua().getWindows();
            if (windows == null) return false;
            for (android.view.accessibility.AccessibilityWindowInfo window : windows) {
                AccessibilityNodeInfo root = window.getRoot();
                if (root != null && root.getPackageName() != null
                        && bundleID.equals(root.getPackageName().toString())) {
                    return true;
                }
            }
        } catch (RuntimeException ignored) {
            // 一覧が取れない環境では証拠なし(上限まで待つ従来の経路へ)
        }
        return false;
    }

    /**
     * 既定スワイプ・ピンチの基準矩形。直近の /snapshot が報告した screen があればそれ、無ければ
     * (ブリッジ起動後まだ撮っていない `launchApp → swipe` の形)ディスプレイの実寸を引く。
     * 固定の既定値は置かない —— 1080x2400 を仮定すると別解像度の端末で座標が画面外へ出て
     * 黙って空振りしていた。取り方は SnapshotBuilder.displayBounds と同じ
     * (API 30+: getMaximumWindowMetrics / 未満: getRealMetrics。minSdk 26)。どちらも取れなければ
     * アクティブウィンドウの根の矩形、それも無ければ 500(推測で撃たない)。
     */
    private Rect screenRect() {
        if (lastScreen.width() > 0 && lastScreen.height() > 0) return lastScreen;
        try {
            android.content.Context ctx = instrumentation.getContext();
            android.view.WindowManager wm = ctx == null ? null
                    : (android.view.WindowManager) ctx.getSystemService(android.content.Context.WINDOW_SERVICE);
            if (wm != null) {
                if (Build.VERSION.SDK_INT >= 30) {
                    Rect bounds = wm.getMaximumWindowMetrics().getBounds();
                    if (bounds.width() > 0 && bounds.height() > 0) return bounds;
                } else {
                    android.view.Display display = wm.getDefaultDisplay();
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
            // 取れなければウィンドウの根へ
        }
        AccessibilityNodeInfo root = ua().getRootInActiveWindow();
        if (root != null) {
            Rect bounds = new Rect();
            root.getBoundsInScreen(bounds);
            if (bounds.width() > 0 && bounds.height() > 0) return bounds;
        }
        throw new BridgeException(500,
                "cannot determine the display size for the gesture. Run GET /snapshot first");
    }

    /**
     * 先頭が英字・残りが英数字 / `_` / `.` だけ。**同期相手: Sources/FTAndroid/AndroidPackageName.swift の
     * isShellSafe**(AndroidPackageNameTests.testBridgeLaunchUsesTheSameGrammar が正規表現の一致を見る)
     */
    static boolean isShellSafePackageName(String name) {
        return name.matches("[A-Za-z][A-Za-z0-9_.]*");
    }

    /** HOME ランチャーのパッケージ名(復旧時の前面掃除で除外するため)。解決不能なら null */
    private String resolveHomePackage() {
        String resolve = shell("cmd package resolve-activity --brief "
                + "-c android.intent.category.HOME");
        String component = null;
        for (String line : resolve.split("\n")) {
            line = line.trim();
            if (line.contains("/")) component = line;
        }
        return component == null ? null : component.substring(0, component.indexOf('/'));
    }

    /**
     * /tap /type /swipe /press 共通の整定待ち(操作後の固定 sleep の代替)。
     * 操作直後のアクティブパッケージ(stableActivePackage())を初期の静穏対象として
     * quietWaiter.quietWait() を1回呼ぶ。クロスパッケージ遷移(例: 設定→Google サービス
     * のような別パッケージへのハンドオフ)は、QuietWaiter がウィンドウ切替イベント
     * (TYPE_WINDOW_STATE_CHANGED)を検知した瞬間に静穏対象を遷移先パッケージへ追従させる
     * ため、この1回の呼び出しの中で自然に扱われる(多段遷移にも追従する。詳細は
     * QuietWaiter.java 参照)
     */
    private void settle() {
        settle("-");
    }

    /** settle() の内訳を logcat に出す版。tag は呼び出し元(計測時にホスト側 actionMs と突き合わせる)。
     *  ACTION_CAP_MS を超える値が出るなら待ちは quietWait の外にある。 */
    private void settle(String tag) {
        if (skipSettle) return;  // X-FT-Settle: 0(POST /settle 自身もここで即返る)
        long t0 = SystemClock.uptimeMillis();
        String startPackage = stableActivePackage(STABLE_PACKAGE_BUDGET_MS);
        long t1 = SystemClock.uptimeMillis();
        quietWaiter.quietWait(startPackage, QuietWaiter.QUIET_MS, QuietWaiter.ACTION_CAP_MS);
        long t2 = SystemClock.uptimeMillis();
        if (BridgeInstrumentation.timingEnabled) {
            android.util.Log.i(BridgeInstrumentation.TAG, "settleTiming " + tag
                    + " stablePkg=" + (t1 - t0) + " quiet=" + (t2 - t1));
        }
    }

    /**
     * activePackage() が安定するまで待ってから返す(最大 budgetMs)。タップ直後はアクティブ
     * ウィンドウのパッケージがまだ遷移中のことがある(例: 検索のハンドオフ・外部アプリ起動で
     * 別パッケージへ切り替わる)。その瞬間を静穏待ちの対象に選ぶと遷移元パッケージの静穏を
     * 見てしまい、遷移先の描画完了を待たずに早期リターンする。短い間隔で2回連続同じ値を
     * 観測できたら確定させる(in-process の短間隔チェックのみ。50ms 粒度以下。
     * HTTP/snapshot ポーリングではない)。
     */
    private String stableActivePackage(long budgetMs) {
        long deadline = SystemClock.uptimeMillis() + budgetMs;
        String previous = activePackage();
        String current = activePackage();
        // 大半(同一パッケージ内タップ)はここで即確定(sleep なし)。2 回連続で違う場合だけ
        // 遷移中とみなし、間隔を空けて再確認する
        while (!(current == null ? previous == null : current.equals(previous))
                && SystemClock.uptimeMillis() < deadline) {
            previous = current;
            SystemClock.sleep(PACKAGE_RECHECK_MS);
            current = activePackage();
        }
        return current;
    }

    private double[] resolvePoint(JSONObject body) {
        if (body.has("ref")) {
            return centerOf(body.optInt("ref"), body);
        }
        if (body.has("x") && body.has("y")) {
            return new double[]{body.optDouble("x"), body.optDouble("y")};
        }
        throw new BridgeException(400, "ref or x/y is required");
    }

    /**
     * ホストが添えた guardRef の要素が、撃つ点にまだ居るかを節の読み直しで確かめ、居なければ**何も注入せず** stale-ref で断る。
     * guardRef が無い(座標の手)・settle を省く手(XCUITest の DR-358 と同じ)は確かめない。控えの中心が撃つ点と合わない ref
     * (ブリッジの起動し直し・別の木・ホストだけが振った DOM の ref)は確かめられないので撃つ
     */
    private void requireStillThere(JSONObject body, double[] point) {
        if (skipSettle || !body.has("guardRef")) return;
        int ref = body.optInt("guardRef");
        double[] seen = refCenters.get(ref);
        if (seen == null || Math.abs(seen[0] - point[0]) > 1 || Math.abs(seen[1] - point[1]) > 1) return;
        String why = TouchTargetCheck.refusal(touchTargets.get(ref), point[0], point[1]);
        if (why == null) return;
        throw new BridgeException(422, "reference [" + ref + "] changed before it was touched: " + why
                + "; nothing was sent — take a new snapshot and resolve the target again", STALE_REF_REASON);
    }

    /** centerOf + requireExpectedRef。/tap /press /type /clear の ref 解決は必ずここを通す(撃つ前に断るため) */
    private double[] centerOf(int ref, JSONObject body) {
        double[] center = centerOf(ref);
        requireExpectedRef(ref, body.optJSONObject("expect"));
        return center;
    }

    /**
     * ホストが添えた期待({identifier?, type})が直近スナップショットの控えと矛盾するなら、**何も撃たずに**
     * 422 + STALE_REF_REASON で断る。比べるのは identifier(双方にあるとき)と型だけ —— ラベル・位置は
     * 値の表示やスクロールで変わる。期待が無ければ何もしない。
     * 同期相手: Swift の StaleRefGuard.contradicts(判定の定義元)・Runner の requireExpectedRef
     */
    private void requireExpectedRef(int ref, JSONObject expect) {
        if (expect == null) return;
        String storedType = refTypes.get(ref);
        if (storedType == null) return;
        String expectedType = expect.optString("type", "");
        String expectedId = expect.isNull("identifier") ? null : expect.optString("identifier", null);
        String storedId = refIds.get(ref);
        boolean typeDiffers = !normalizedType(expectedType).equals(normalizedType(storedType));
        boolean idDiffers = expectedId != null && !expectedId.isEmpty()
                && storedId != null && !storedId.isEmpty() && !expectedId.equals(storedId);
        if (!typeDiffers && !idDiffers) return;
        throw new BridgeException(422, "reference [" + ref + "] no longer points at the element the last"
                + " snapshot saw (the host expected " + (expectedId == null ? "-" : expectedId)
                + " (" + expectedType + ") but the bridge holds " + (storedId == null ? "-" : storedId)
                + " (" + storedType + ")); nothing was sent — take a new snapshot and resolve the target again",
                STALE_REF_REASON);
    }

    /** Swift の ElementInfo.normalizedType と同じ(先頭が大文字なら小文字にする) */
    private static String normalizedType(String type) {
        if (type.isEmpty() || !Character.isUpperCase(type.charAt(0))) return type;
        return Character.toLowerCase(type.charAt(0)) + type.substring(1);
    }

    private double[] centerOf(int ref) {
        double[] center = refCenters.get(ref);
        if (center == null) {
            // 撃つ前の断り(何も送っていない)= 届いていないと確定。stale-ref でホストの引き直し(waitSeconds 内)に乗せる
            throw new BridgeException(422,
                    "reference number [" + ref + "] is unknown (nothing was sent). Run GET /snapshot first",
                    STALE_REF_REASON);
        }
        return center;
    }

    /** 出力が空なら口の死活を確かめてから返す(死んでいれば 503 + exit。handleStatus の doc) */
    private String shell(String command) {
        String out = rawShell(ua(), command);
        if (out.isEmpty()) assertConnectionAlive(ua());
        return out;
    }

    /** 死活を見ない素の shell。alive の判定自身が使う(shell() 経由だと再帰する) */
    static String rawShell(UiAutomation ua, String command) {
        try {
            ParcelFileDescriptor pfd = ua.executeShellCommand(command);
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            try (InputStream in = new ParcelFileDescriptor.AutoCloseInputStream(pfd)) {
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            }
            return out.toString("UTF-8");
        } catch (Exception e) {
            throw new BridgeException(500, "the shell command failed: " + command + " (" + e + ")");
        }
    }

    /**
     * 口が死んでいれば 503 を投げて自ら exit する。**操作系(shell・screenshot・入力注入)が
     * 黙って通らないための共通の門** —— 死んだ口では executeShellCommand は空・takeScreenshot は
     * null・injectInputEvent は false を返すだけで例外にならない(handleStatus の doc)
     */
    static void assertConnectionAlive(UiAutomation ua) {
        if (uiAutomationConnectionAlive(ua)) return;
        scheduleExit();
        throw new BridgeException(503,
                "the UiAutomation connection is dead (adbd restarted?): the bridge is exiting"
                + " so the host can rebuild it — retry the step");
    }

    private static BridgeHttpServer.Response ok() {
        return BridgeHttpServer.Response.json(200, "{\"ok\":true}");
    }
}
