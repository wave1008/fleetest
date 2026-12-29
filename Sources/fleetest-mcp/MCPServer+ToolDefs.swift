// MCPServer+ToolDefs.swift
// ツール定義(スキーマ)とサーバ説明文。本体は MCPServer.swift(instance 状態はそちらに置く)

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    // MARK: - ツール定義

    // **繰り返し載る説明は短文+詳細は serverInstructions**: 共通引数は約25本、
    // snapshotAfter 系は13本のツールへ複製されるので、1文字が十数倍の費用になる(毎セッションの
    // コンテキスト)。ニュアンスを足したくなったら serverInstructions 側へ(initialize で1回だけ渡る)
    // 以下の JSON スキーマ定数は起動時に1回だけ組み立てる不変リテラル(以後だれも変更しない)なので nonisolated(unsafe)
    nonisolated(unsafe) static let platformProperty: [String: Any] = [
        "type": "string", "enum": ["ios", "android"], "description": "default ios",
    ]
    nonisolated(unsafe) static let portProperty: [String: Any] = [
        "type": "integer", "description": "iOS bridge port",
    ]
    nonisolated(unsafe) static let serialProperty: [String: Any] = [
        "type": "string", "description": "Android device serial",
    ]
    nonisolated(unsafe) static let profileProperty: [String: Any] = [
        "type": "string", "description": "Run profile name (profiles/runs/). It picks that profile's device, so "
            + "it is not combined with udid/serial/port",
    ]
    nonisolated(unsafe) static let projectProperty: [String: Any] = [
        "type": "string", "description": "Test project name",
    ]
    nonisolated(unsafe) static let udidProperty: [String: Any] = [
        "type": "string", "description": "iOS device UDID (from ft_list_devices)",
    ]
    /// 操作系ツールの「結果の木も一緒に返す」スイッチ。**撮り直し不要と言い切る**(言わないと
    /// 読み手は木を受け取ったうえで習慣的に ft_snapshot を撃つ)
    nonisolated(unsafe) static let snapshotAfterProperty: [String: Any] = [
        "type": "boolean",
        "description": "Append the resulting tree — no follow-up ft_snapshot needed",
    ]
    /// 操作系ツールが共有する waitFor/waitSeconds(ft_snapshot と同じ待ちのロジックを流用。
    /// snapshotAfterBody 参照)。**snapshotAfter: true と併用が前提** — 無いときは操作は
    /// 実行したうえで note だけ返す(throw しない。操作自体は成功しているため)。
    /// **説明に `a||b` を残す**(`selectorQuoteStrippedKeys` との同期テストの印)
    nonisolated(unsafe) static let snapshotAfterWaitForProperty: [String: Any] = [
        "type": "string",
        "description": "Needs snapshotAfter. Selector to wait for on the result (#id, label, .type, a||b)"
            + waitForWildcardClause,
    ]
    /// waitFor の `*` は先頭・末尾だけが任意の文字列(途中の `*` は文字そのもの = 入口で断る。`MCPServer+Hints.swift` の断りと同じ規則)
    /// 素のラベルは全体一致(部分一致は `*` を付ける。サーバの instructions と同じ規則)
    static let selectorWholeLabelClause = ". A bare label must equal the whole label: write text* or *text* for part of it"
    static let waitForWildcardClause = ". * matches only at the start or end (text*, *text, *text*); for a gap in the middle write a regex: textMatches=19:.*–"
    nonisolated(unsafe) static let snapshotAfterWaitSecondsProperty: [String: Any] = [
        "type": "number", "description": "Max wait for waitFor/waitForChange (default \(number(defaultWaitSeconds)))",
    ]
    /// **「何かが変わる」を待つ**: 再検索のように**同じセレクタのまま中身だけ入れ替わる**画面では
    /// waitFor が古い結果に即マッチして待ちにならない(実測: Google マップの経路再検索で
    /// `waitFor "*IC 運賃*"` が旧結果へ当たった)。waitFor とは排他(待つ理由が違う)
    nonisolated(unsafe) static let snapshotAfterWaitForChangeProperty: [String: Any] = [
        "type": "boolean",
        "description": "Needs snapshotAfter; not with waitFor. Wait until the tree differs from "
            + "before the action (screens that refresh in place)",
    ]
    /// ft_snapshot と操作系が共有する木の畳み方(2つ目の定義を作らない)。
    /// どのツールでも既定は畳む・隠さないなので、説明文もそのまま通用する
    nonisolated(unsafe) static let expandBulkProperty: [String: Any] = [
        "type": "boolean", "description": "Unfold groups of 20+ same-id elements (folded by default)",
    ]
    nonisolated(unsafe) static let interactiveOnlyProperty: [String: Any] = [
        "type": "boolean", "description": "Hide layout-only lines (refs unchanged; hidden ones stay tappable by selector or ref)",
    ]
    /// 木を返すツールの畳み方2つ
    nonisolated(unsafe) static let foldingProperties: [String: Any] = [
        "expandBulk": expandBulkProperty,
        "interactiveOnly": interactiveOnlyProperty,
    ]
    /// 操作系ツールの snapshotAfter 一式。`waitForChange: false` は ft_launch 用 —— 起動前の木
    /// (前のアプリか、同じ画面へ戻る再起動)と比べても「着地した」とは言えず、同じ画面へ戻る
    /// 再起動では締め切りまで待つだけになる
    static func afterActionProperties(waitForChange: Bool = true) -> [String: Any] {
        var props = foldingProperties
        props["snapshotAfter"] = snapshotAfterProperty
        props["waitFor"] = snapshotAfterWaitForProperty
        props["waitSeconds"] = snapshotAfterWaitSecondsProperty
        if waitForChange { props["waitForChange"] = snapshotAfterWaitForChangeProperty }
        return props
    }
    nonisolated(unsafe) static let refProperty: [String: Any] = ["type": "integer", "description": "ft_snapshot ref"]
    /// ref の代わりの指し方。**説明に `a||b` を残す**(`selectorQuoteStrippedKeys` との同期テストの印)
    /// ft_tap / ft_type / ft_batch が共有する。対象と一緒なら「押してから操作」を1回で(`withSystemAlertPressedFirst`)
    nonisolated(unsafe) static let alertButtonProperty: [String: Any] = ["type": "string", "description": "iOS: first press "
        + "this button of the alert in front of the app — the system alert (SpringBoard), or else the app's own alert — and "
        + "return to the app, then do the rest of this call — one call instead of two. With ft_batch launch: it waits for the alert after the launch. Alone on ft_tap it only presses the button. The alert note names its buttons"]

    nonisolated(unsafe) static let selectorTargetProperty: [String: Any] = [
        "type": "string",
        "description": "Preferred over ref: resolved on a fresh tree like a scenario line (#id, label, .type, a||b)"
            + selectorWholeLabelClause,
    ]
    nonisolated(unsafe) static let pointXProperty: [String: Any] = ["type": "number", "description": "ft_snapshot coordinates"]
    nonisolated(unsafe) static let pointYProperty: [String: Any] = ["type": "number", "description": "ft_snapshot coordinates"]
    nonisolated(unsafe) static let bundleIdProperty: [String: Any] = [
        "type": "string", "description": "bundle ID (iOS) / package name (Android)",
    ]
    nonisolated(unsafe) static let lastLaunchedBundleIdProperty: [String: Any] = [
        "type": "string",
        "description": "bundle ID (iOS) / package name (Android). Default: the last ft_launch",
    ]
    nonisolated(unsafe) static let scenarioIdProperty: [String: Any] = [
        "type": "string", "description": "Scenario ID (Class.method; see ft_list_scenarios) or a class name",
    ]
    nonisolated(unsafe) static let defaultProjectProperty: [String: Any] = [
        "type": "string", "description": "Test project name (default: the default project)",
    ]
    nonisolated(unsafe) static let skipBuildProperty: [String: Any] = ["type": "boolean", "description": "Skip the swift build"]
    /// **MCP は既定で FM と Vision を使わない**(ユーザー決定)。切り方は `MCPServer.withoutFMAndVision`・応答の文言は `MCPServer.fmAndVisionOffNote`
    nonisolated(unsafe) static let fmAndVisionProperty: [String: Any] = ["type": "boolean", "description":
        "Use Foundation Models and Vision (text visibility check, screenLooksLike, the checkIsON classifier, "
        + "OCR) — off by default in MCP"]
    nonisolated(unsafe) static let runPidProperty: [String: Any] = [
        "type": "integer", "description": "pid from ft_start_run (default: the latest)",
    ]
    /// **ft_snapshot にだけ置く**(操作系や scroll_to は木を何度も撮るので、1回限りの指定が
    /// どの取得に効いたのか読み手に説明できない)。上限に当たった応答の注記がこの引数を名指しする
    nonisolated(unsafe) static let maxElementsProperty: [String: Any] = [
        "type": "integer",
        "description": "Element limit (default \(BridgeAPI.maxSnapshotElements),"
            + " max \(BridgeAPI.maxSnapshotElementsCeiling)). Raise it when a note says the limit"
            + " dropped elements — scrolling will never bring them back. A raised limit also applies to the"
            + " re-reads of later actions on this device, until your next ft_snapshot",
    ]
    /// press/drag/pinch が共有する秒数上限の上書き口(既定 `BridgeAPI.defaultMaxGestureSeconds`・
    /// 最大 `BridgeAPI.gestureSecondsCeiling`)
    nonisolated(unsafe) static let maxGestureSecondsProperty: [String: Any] = [
        "type": "number",
        "description": "Raise the \(Int(BridgeAPI.defaultMaxGestureSeconds))s cap on duration/hold"
            + " for THIS call (max \(Int(BridgeAPI.gestureSecondsCeiling))s)",
    ]
    /// 優先の段落を収める字数(Character)。根拠: Claude Code へ届いた本文が 4,081 字目で "[truncated]" に
    /// なった(実測は Bench/measurements.md「ft_batch の案内を…届いていない」)。余裕 約 280 字。優先の段落がはみ出したら `MCPGuidanceTests` が落ちる
    static let deliveredInstructionsPrefix = 3800

    /// initialize の instructions(1回だけ渡る)。**各ツールのプロパティ説明は短文に留め、ニュアンスはここに1本化する**
    /// (プロパティ側に書くと全ツールへ複製され、毎セッションのコンテキスト費用になる)。
    /// **段落の順 = 届く順**: Claude Code は約 4,000 字より後ろを落とす(`deliveredInstructionsPrefix`)。
    /// 手の選び方を変える段落(セレクタ・ft_batch・書き方・推測で待たない)を前に、エラーや引数の説明で補える段落(共通引数・木のオプション)を後ろに置く
    static let serverInstructions = """
        Coordinates (x/y and frames) are always in ft_snapshot units — iOS=pt / Android=px — never \
        screenshot pixels. Selector arguments use the DSL syntax: #id, a label, .type, a||b. A bare label must equal the whole label — \
        write text*, *text or *text* for a prefix, suffix or substring; waitFor on a bare label \
        ignores partial matches and runs to waitSeconds.

        Prefer selectors over refs: ft_tap / ft_type / ft_long_press / ft_double_tap / ft_clear_input / ft_set_picker_value / ft_set_slider_value take \
        `selector` (same syntax and resolution as a scenario line, matched on a fresh tree) and it survives \
        redraws, alerts and scrolls that make refs stale; the passing step is a scenario line as written. \
        Use ref (or x/y) only for parts with no label or id, or when a reply says to. If a selector matches several elements, the one a \
        scenario line would pick is acted on and the reply says so; if it \
        matches none, nothing is sent and the call is refused, naming any alert in front of the app.

        Exploring included (but while writing a scenario, step through unseen screens one call at a time unless the request names the steps): \
        whenever the tree you just read already shows the targets of the next two or \
        more steps, send them as one ft_batch — one call and one approval, and the \
        reply is the screen after the last step. Typical: tap a field (or a box that opens a search screen) and type \
        into it without reading in between \
        (tap '<box>'; type '<text>'; pressEnter — a type without a selector types into the field the tap focused; \
        Enter is a step of its own, not a type argument), or tap a tab \
        and then a control already on screen. If your client loads tool definitions on demand, load ft_batch \
        with ft_tap and ft_type. End the batch before a step whose target you have not seen yet (results that load \
        after typing, a page that opens): a guessed target misses, costs its wait and stops the batch — continue \
        from the screen in its reply. When the request spells out the steps by their on-screen \
        labels, they are given, not guessed: batch them across unseen screens too. Every step after the first takes a selector, not a ref; when \
        a label is on several elements, pick one with 'label&&[2]' (counted in the order of the tree you read; a bare \
        'label[2]' is read as literal text) or \
        a container scope '#list >> label'. The batch stops at the first failure.

        Write scenarios the way a tester does: do not read source code (fleetest's or the \
        app's); the project's own scenarios (TestProjects/<project>/scenarios/) are fine. Learn the app \
        from its screens, the request and the project's docs/testbases/, and ask the user when that is not enough. \
        Learn fleetest from ft_dsl_commands and the docs in the fleetest clone (FT_TOOL_ROOT): \
        docs/user-docs/index.md and docs/commands.md. Before writing a scenario, always read \
        docs/user-docs/reference/writing/known_caveats.md (one line per caveat, including operations that stay \
        green while doing the wrong thing; follow its link when it applies). If the docs do not answer, say \
        so in your report.

        Operation tools take snapshotAfter to append the resulting screen's tree (re-read once if it looks \
        unchanged). If the screen is still changing after that, do not repeat the action: read it with ft_snapshot \
        waitFor. Wait for a label or #id you have already seen in a tree: on a screen you have not read yet, a \
        guessed label misses and costs the whole wait — leave waitFor out or pass waitForChange: true with the \
        action. After you change a filter, date or time, the control showing the new value updates before the \
        results do: wait for something in the results, not the value you just set. On a screen that refreshes in \
        place (a re-run search, a pull-to-refresh) waitFor matches the OLD content immediately — pass \
        waitForChange: true with the action instead. waitForChange means "something changed", not "the final \
        content arrived": a loading or empty intermediate satisfies it early, so check for the expected content. Both waits run to waitSeconds (default \(number(defaultWaitSeconds))s) when they miss, \
        except that a waitFor miss ends early once the tree has stayed still for \(number(waitForQuietCutoffSeconds))s, or sooner when \
        something explains it (an alert or permission dialog in front, the text being an empty field's placeholder); the reply says which — pass a \
        smaller waitSeconds on a wait you expect to miss, a larger one for a slow load. Here waitSeconds bounds only these \
        two waits (given alone it is ignored); it is not the DSL action's waitSeconds:, which is the retry for finding \
        the target. \
        Every tree-returning call (ft_snapshot, snapshotAfter, ft_scroll_to) inherits interactiveOnly/expandBulk from \
        the last call that passed them unless passed explicitly; the first response that inherits a value says so.

        Common arguments accepted by every ft_* device tool: platform (default ios) / project / \
        profile (profiles/runs/<name>; same device as ft_run_scenario — iOS is always driven through XCUITest here; only scenario runs follow the profile's iOS mode) / \
        udid (iOS simulator or physical device, as printed by ft_list_devices — resolved to the bridge running on \
        it; a device with no bridge cannot be driven and says so; if port is also given the two \
        must agree) / serial (Android device) / port (iOS bridge port — normally leave it out and \
        pass udid: the server picks the device's XCUITest bridge) / allowVersionSkew (off by default: a bridge of another \
        version — older, or on Android a newer one left on the device — answers with its own version's behaviour and \
        notes, so selectors written from them are silently wrong; pass it on every call that should go through — a \
        call without it is re-checked and refused while the mismatch remains — and each such response carries a warning). Once a call explicitly gives udid/port (iOS) or \
        serial (Android), or a profile, this server process remembers it for its lifetime: a later call that \
        omits udid, port, AND serial entirely defaults to that same device. Giving udid/port or \
        serial again on a later call overrides the memory for that call and replaces it. \
        That default only applies while the target is unambiguous: once this session has driven \
        a second device (or both platforms, with platform omitted too), a call that names no \
        target is refused with the candidates listed instead of being sent to the most recent \
        one — running against the wrong device changes its real state, which no retry undoes.

        Tree options on tools that return an element list: expandBulk unfolds groups of 20+ \
        non-interactive leaves sharing one id (map pins and the like) that are folded into one \
        line plus a label/ref index by default — turn it on when you need their frames. \
        interactiveOnly hides layout-only lines (no label/value, neither operable nor a scroll \
        container) — typically half to two thirds of a dense screen; refs and frames of the \
        remaining lines are unchanged, and the notes above the tree are computed from the full \
        tree either way.
        """

    /// 全ツール共通のデバイス選択プロパティ。tool() が無条件で足す
    nonisolated(unsafe) static let commonDeviceProperties: [(String, [String: Any])] = [
        ("platform", platformProperty),
        ("port", portProperty),
        ("serial", serialProperty),
        ("profile", profileProperty),
        ("project", projectProperty),
        ("allowVersionSkew", allowVersionSkewProperty),
        ("udid", udidProperty),
    ]

    /// 版ズレの押し通し(G-3)。**押し通した回の応答には毎回警告が付く**ことまで書く ——
    /// 「一度断られたから付けておく」という使い方をされると、拒否そのものが無意味になる
    nonisolated(unsafe) static let allowVersionSkewProperty: [String: Any] = [
        "type": "boolean",
        "description": "Proceed despite a bridge version mismatch (every reply warns)",
    ]

    /// ft_screenshot の既定。**費用は画素数で決まる**(バイト数ではない) —— 平坦な UI では
    /// 原寸 PNG のほうが JPEG より小さいことすらあるので、バイト比較で選ぶと逆に損をする。
    /// 600 は実測で決めた: iPhone 17 Pro(1179px)の E2E 画面で CJK 本文もステータスバーも読め、
    /// 画素は 1/2.4。地図のような密な画面はこれでは潰れうるので maxWidth / fullSize で逃がす
    static let screenshotMaxWidth = 600
    static let screenshotQuality = 0.6

    /// ft_long_press の既定の押下秒数。**DSL に対応する既定は無い**(`tap(holdSeconds:)` の既定は 0、
    /// `hold()` は 3)。OS の長押し判定(iOS・Android とも約 0.5 秒)を確実に越える値。
    /// 下書きには毎回明示で残るので、この値を変えても既存の下書きの意味は変わらない
    static let defaultLongPressHoldSeconds: Double = 1.0
    /// ft_logs の既定の遡り秒数と行数(Android の logcat)。5分 = いま見た落ち方を含む幅・
    /// 100 行 = 応答に載せて読める量。足りなければ呼び手が sinceSeconds / lines で広げる
    static let logsDefaultSinceSeconds = 300
    static let logsDefaultLines = 100

    /// 説明文へ既定値を埋めるときの表記(2.0 → "2"・0.5 → "0.5")。**説明の既定値は定数から作る**
    /// (リテラルで書くと定数を変えた日に説明だけが古い値を言い続ける)
    static func number(_ value: Double) -> String { String(format: "%g", value) }

    nonisolated(unsafe) static let toolDefinitions: [[String: Any]] = [
        tool("ft_status", "Check the device/bridge connection state", [:]),
        tool("ft_list_devices", "List the devices this Mac can drive (simulators, emulators, physical) "
            + "with the udid/serial other tools take. Works before any profile exists (lists what is "
            + "booted or connected). profile: only that run profile's devices — ones on another "
            + "machine are named but not listed", [
            "platform": ["type": "string", "enum": ["ios", "android"],
                         "description": "Only this platform (default: both)"],
            "profile": ["type": "string", "description": "Run profile name (profiles/runs/)"],
        ], scope: .project),
        tool("ft_list_apps", "List installed apps, to find the bundle ID / package name ft_launch takes. "
            + "User apps only by default — Maps, browsers and other preinstalled apps are system apps: "
            + "use filter or includeSystem", [
            "filter": ["type": "string", "description": "Bundle ID or display name contains this "
                + "(case-insensitive); also searches system apps unless includeSystem: false"],
            "includeSystem": ["type": "boolean", "description": "Also list system apps, marked "
                + "[system] (display names are iOS-only)"],
        ]),
        tool("ft_logs", "Read why the app died. iOS: the crash report summary and .ips path (no runtime "
            + "log, so a running app yields nothing). Android: recent logcat. Never contacts the bridge, "
            + "so it works after a crash killed it. A physical iPhone keeps its reports on the device — "
            + "pass udid or port (or have driven it this session) so it says so instead of reporting no crash", [
            "bundleId": lastLaunchedBundleIdProperty,
            "platform": platformProperty,
            "serial": serialProperty,
            "udid": ["type": "string", "description": "iOS device UDID — resolved without the bridge "
                + "(works after it died); narrows a simulator's reports to it"],
            "port": ["type": "integer", "description": "iOS bridge port the device had — read "
                + "without contacting it"],
            "lines": ["type": "integer", "description": "Android: recent lines to return (default \(logsDefaultLines))"],
            "sinceSeconds": ["type": "integer", "description": "How far back to look (default \(logsDefaultSinceSeconds))"],
            "all": ["type": "boolean", "description": "Android: read the main buffer too, not just crashes"],
        ], scope: .none),
        tool("ft_release_device", "Let go of a device you are done driving, so `fleetest bridge down` and other "
            + "stops stop treating this MCP session as holding it (without this they refuse until the session "
            + "ends, or --force). Drops this session's hold mark and its memory of the device (snapshots, refs, "
            + "launched app, default target). Does NOT stop the bridge, the app or the device, and does not need the bridge to "
            + "be alive. Only this session's own hold is removed, never another session's. Afterwards a call naming no "
            + "target goes to another device this session still remembers, or is refused if none is left (a session "
            + "that never named a target falls back to the running bridge as usual). Any later call that reaches the "
            + "device takes the hold again", [:]),
        tool("ft_install", "Install a package (iOS: .app / Android: .apk, or .apks via bundletool)", [
            "packagePath": ["type": "string", "description": "Absolute path"],
        ], required: ["packagePath"]),
        tool("ft_launch", "Launch the app, terminating it first if running. Apps (Maps etc.) may restore "
            + "their previous UI, so do not assume the first screen — check with ft_snapshot, or pass "
            + "snapshotAfter + waitFor an element only the expected screen has (right after launch can "
            + "still be the splash). iOS: com.apple.springboard attaches to the home screen without "
            + "launching — use it to read the home screen or a system dialog. When the request names the steps "
            + "after launch (\"open General, then About\"), use ft_batch with launch: instead (one call for both)", [
            "bundleId": bundleIdProperty,
            "resume": ["type": "boolean", "description": "Bring it to front WITHOUT terminating (state "
                + "kept)"],
        ], extra: afterActionProperties(waitForChange: false), required: ["bundleId"]),
        tool("ft_open_url", "Deliver a URL/deep link WITHOUT restarting the app (unlike ft_launch); the "
            + "destination is pushed over the current screen. Delivery is async, so snapshotAfter waits "
            + "for a change before reading (waitFor for a specific destination, waitForChange: false to "
            + "read immediately)", [
            "url": ["type": "string", "description": "URL / deep link"],
            "bundleId": ["type": "string", "description": "bundle ID (iOS) / package name (the Android "
                + "intent target). Default: the last ft_launch"],
        ], extra: afterActionProperties(), required: ["url"]),
        tool("ft_snapshot", "Get the current screen's element list. Line: [ref] Type \"label\" id=... (x,y WxH); "
            + "lines marked scroll are containers usable as scrollFrame. Act by selector (#id / label) when the "
            + "line has one — refs only for unlabeled parts. "
            + "waitFor polls for you", [
            "waitFor": ["type": "string", "description": "Wait until this selector is on screen (#id, label, .type, a||b)"
                + waitForWildcardClause],
            "waitSeconds": ["type": "number", "description": "Max wait for waitFor (default \(number(defaultWaitSeconds)))"],
            "maxElements": maxElementsProperty,
        ], extra: foldingProperties),
        tool("ft_tap", "Tap an element by selector (preferred: survives redraws, and the step becomes a scenario line), "
            + "by ref (unlabeled parts), or a point (x,y). A ref is re-checked against a fresh tree: "
            + "moved → retargeted, gone → refused, scroll leftover → tapped with a warning. " + coordinateCaveat, [
            "selector": selectorTargetProperty, "ref": refProperty, "x": pointXProperty, "y": pointYProperty,
            "alertButton": alertButtonProperty,
            "linkText": ["type": "string", "description": "Press where this text is drawn inside the selector/ref element "
                + "(an inline link in a paragraph) — same as tap(selector, linkText:) in a scenario. Found in the tree's "
                + "descendants; reading the pixels (OCR) needs fmAndVision: true"],
            "fmAndVision": fmAndVisionProperty,
        ], extra: afterActionProperties()),
        tool("ft_type", "Type text; with selector (preferred) or ref it taps the field and waits for focus. REPLACES the field's content by default — "
            + "replace: false to append. Typing never closes the keyboard; Enter "
            + "usually does on UIKit/SwiftUI but not on Compose/Flutter — do not retry pressEnter to close it. "
            + "To tap something that opens a field and type into it, use one ft_batch instead of ft_tap + ft_type: "
            + "tap '<what you tap>'; type '<text>' (no selector = the field the tap focused; add '; pressEnter' to submit). "
            + "Not while writing a scenario, unless the request names the steps: there, check each new screen", [
            "text": ["type": "string", "description": "Omit to fire Enter only (the field is not cleared); \"\" empties the field (the default replace), then fires Enter if pressEnter"],
            "pressEnter": ["type": "boolean", "description": "Fire the Enter/IME action (search, submit)"],
            "selector": selectorTargetProperty,
            "ref": ["type": "integer", "description": "Input field ref (default: the focused element)"],
            "alertButton": alertButtonProperty,
            // **値段と、二重払いの避け方まで書く**: replace は素の type の
            // 約2倍かかる(実測 6.1s 対 2.3s)。内訳は clear の1往復と、**打った結果の読み返し**
            // (in-app iOS は clear/type の成否を検証せず YES を返すので、読み返さないと
            // 「replaced」が嘘になる)。snapshotAfter を付ければその1枚と共有する
            "replace": ["type": "boolean", "description": "Default true: the text replaces the content. false appends to the existing content. Costs a clear plus a "
                + "verifying read-back — with snapshotAfter (no pressEnter) that read is shared, so "
                + "prefer it over a separate ft_snapshot"],
            "fastReplace": ["type": "boolean", "description": "Default true: when the field reads as empty before typing, it is not cleared first "
                + "(the run profile's fastReplace can turn this off for the whole session). false always clears first"],
        ], extra: afterActionProperties()),
        // **引数名が「指の向き」と言い切っていること**: 隣の ft_scroll_to の `direction` はコンテンツの向きで
        // 意味が逆。説明を遅延ロードするクライアントは名前だけで書くので、同じ名前にしない
        tool("ft_swipe", "Swipe one screenful by finger direction (finger up = content scrolls down). "
            + "To reach an element use ft_scroll_to — it stops on it and returns fresh refs", [
            "finger": ["type": "string", "enum": ["up", "down", "left", "right"],
                       "description": "Finger direction (as the DSL's swipe) — the opposite of "
                           + "ft_scroll_to's direction, which names where the content goes"],
            "scrollFrame": ["type": ["string", "integer"],
                            "description": "Swipe inside this container instead of the whole screen: "
                                + "a selector (#id, label, .type, a||b) of a line marked scroll, or any "
                                + "ft_snapshot ref with a non-zero frame (e.g. a chip row interactiveOnly "
                                + "hides). A ref is passed as a number (scrollFrame: 54); a string is always "
                                + "read as a selector. Use it when there is nothing to ft_scroll_to (a horizontal "
                                + "table) or several scroll areas. An area absent from the tree (a web "
                                + "page's inner scroller) will not move — use ft_drag"],
        ], extra: afterActionProperties(), required: ["finger"]),
        tool("ft_scroll_to", "Scroll until a selector is on screen and return the fresh tree — the DSL's "
            + "scrollTo search (settling, container-sized steps, overshoot recovery). Use it instead of "
            + "repeating ft_swipe + ft_snapshot", [
            "selector": ["type": "string", "description": "#id, label, .type, a||b (write a label bare)"
                + selectorWholeLabelClause],
            "direction": ["type": "string", "enum": ["down", "up", "right", "left"],
                          "description": "Content direction to read towards (default down)"],
            "scrollFrame": ["type": ["string", "integer"],
                            "description": "Container to search inside when the screen has several "
                                + "scroll areas: a selector (#id, label, .type, a||b) of a line marked "
                                + "scroll, or any ft_snapshot ref with a non-zero frame (use a ref when "
                                + "the id is missing or duplicated, or for a row interactiveOnly hides). "
                                + "A ref is passed as a number (scrollFrame: 54); a string is always read "
                                + "as a selector"],
            "waitSeconds": ["type": "number",
                            "description": "Keep searching for this many seconds while nothing on screen moves "
                                + "(a list still loading, so the end is not claimed early). Default: stop after "
                                + "two unmoved rounds"],
            "maxSwipes": ["type": "integer", "description": "Swipe limit (default \(FlowStep.defaultMaxSwipes))"],
        ], extra: foldingProperties, required: ["selector"]),
        tool("ft_batch", "Run several operation/scroll DSL steps (tap, type, setPickerValue, scroll …) in one call and one approval, "
            + "stopping at the first failure; replies with the screen after the last step. When the request names the "
            + "steps (\"open General, then About\"), send them as one call even across screens you have not read: "
            + "launch: '<app>', steps: \"tap 'General' scroll: .down; tap 'About' scroll: .down\" — scroll: .down on a "
            + "target you have not seen taps it at once if in view and scrolls down to it if it sits lower in the list "
            + "(without it a hidden target misses and stops the batch). Arguments are quoted and "
            + "space-separated, no parentheses or commas: type '#field' 'abc'; scrollTo '#item' "
            + "direction: .down (argument names as ft_dsl_commands prints). A passing batch converts "
            + "1:1 into scenario lines. Lifecycle/data-wiping commands and assertions are rejected. "
            + "irregularHandler '<interruption>' dismiss: '<button>' declares a dialog that may pop up: a later "
            + "step of this call closes it if it is showing before that step acts, and so does the read after the last step (not carried over to the next call). It watches "
            + "the app's own tree only: an iOS system alert (a location or notification permission) is not closed by it. For one that "
            + "may come up, start with iosAlertHandler alert: '*<part of its title>*' button: '<button>' (nothing happens if it never "
            + "appears; one declaration answers up to \(SystemAlertRule.defaultTimes) alerts; times: changes that); for one that is certain to, tap '<its button>' as a step also works. "
            + "Only the FIRST step may use ref: N (re-checked, then converted to its selector; refused "
            + "when no unique selector exists — ft_tap it instead, or write the selector yourself); later steps need selectors, since "
            + "an earlier step can make a ref stale. A selector on several elements acts on the first and says so; "
            + "pick another with 'label&&[2]' (not 'label[2]', which is literal text) or '#list >> label'", [
            "steps": ["type": "string",
                      "description": "Up to \(batchStepLimit) DSL lines separated by ';' or newlines, "
                        + "e.g. \"tap '#btn_next'; type '#field' 'batch'\""],
            "alertButton": alertButtonProperty,
            "launch": ["type": "string",
                       "description": "bundle ID / package to (re)launch before the steps, as ft_launch does "
                        + "(saves a call). The first step then needs a selector, not a ref; give it "
                        + "waitSeconds: if the first screen takes a while"],
            "waitFor": ["type": "string",
                        "description": "Selector to wait for before reading the final screen (a result "
                         + "that loads after the last step)" + waitForWildcardClause],
            "waitSeconds": ["type": "number",
                            "description": "Max wait for waitFor (default \(number(defaultWaitSeconds)))"],
        ], extra: foldingProperties, required: ["steps"]),
        tool("ft_rotate", "Rotate the device and return the settled tree in the new orientation (new "
            + "coordinates; earlier refs are matched to elements again by identity, not position — use the "
            + "new refs below; a note says if settling was not confirmed). "
            + "Android: turns auto-rotate off; rotating back to the device's natural orientation restores it, but only on this "
            + "same connection", [
            "orientation": ["type": "string", "enum": ["portrait", "landscape"]],
        ], extra: foldingProperties, required: ["orientation"]),
        tool("ft_fold", "Fold or unfold a foldable device and return the settled tree of the screen that "
            + "is showing now (new coordinates; earlier refs are matched to elements again by identity, not "
            + "position — use the new refs below). Give exactly one of state "
            + "or degrees. state fold/unfold waits (waitSeconds) until the device reports it switched; "
            + "degrees (0 = folded, 180 = unfolded) sets the hinge angle without checking which screen "
            + "shows — in-between angles depend on the previous state. Needs a foldable device: the iPhone "
            + "Duo simulator or a foldable Android Emulator (a physical iPhone cannot be folded by a tool)", [
            "state": ["type": "string", "enum": ["fold", "unfold"]],
            "degrees": ["type": "number", "description": "Hinge angle, 0 (folded) to 180 (unfolded)"],
            "waitSeconds": ["type": "number",
                            "description": "state only: max wait for the switch (default \(number(defaultWaitSeconds)))"],
        ], extra: foldingProperties),
        tool("ft_navigate", "Go back / to the home screen / to the app switcher", [
            "target": ["type": "string", "enum": ["back", "home", "appSwitcher"]],
        ], extra: afterActionProperties(), required: ["target"]),
        tool("ft_hide_keyboard", "Close the soft keyboard (no-op when none is up). Android sends back and waits "
            + "until the tree stops reporting it. iOS taps an empty spot above the keyboard (nothing operable "
            + "there); if that does not close it and no field in the tree reports keyboard focus, it goes to the home screen and "
            + "back (the app is not relaunched). With a focused field it fails without sending Return — ft_type "
            + "pressEnter: true may close it but also fires the field's action (submit, search, next field)",
            afterActionProperties()),
        tool("ft_clear_app_data", "Wipe the app's data and permissions; stops the app (ft_launch after). "
            + "A scenario that needs a clean start should call clearAppData() itself (runs do not reset app data); "
            + "explore from the same state it starts in. An iOS physical device "
            + "reinstalls instead — pass packagePath or ft_install first. Apple apps (com.apple.*): Simulator "
            + "only — the data container and its app group containers are emptied (the reply lists what was "
            + "and was not wiped); refused on a physical iPhone, for SpringBoard, and when the target cannot be confirmed "
            + "as a Simulator (pass udid). Android preinstalled (system) apps such as Maps: wiped only after ft_launch "
            + "has started them in this session, else refused — ft_launch, ft_clear_app_data, then ft_launch again", [
            "bundleId": bundleIdProperty,
            "packagePath": ["type": "string", "description": "iOS physical device: .app/.ipa to "
                + "reinstall (default: the last ft_install)"],
        ], required: ["bundleId"]),
        tool("ft_clear_input", "Empty an input field (ft_type replaces by default; use this to empty a field without typing)", [
            "selector": selectorTargetProperty,
            "ref": ["type": "integer", "description": "Field ref (default: the focused one)"],
            "fmAndVision": fmAndVisionProperty,
        ], extra: afterActionProperties()),
        tool("ft_draft_scenario", "Turn the ft_* operations you performed into a Swift scenario draft "
            + "(text only — save it under TestProjects/<project>/scenarios/ yourself). Steps taken by "
            + "selector use the selector you passed; steps taken by ref or x/y use the recommended one; ones without a stable selector become TODO comments. Expectation "
            + "blocks are left EMPTY on purpose (ft_dry_run flags them). The reply numbers the steps "
            + "— call again with drop:/lastN: to cut detours. Every command line gets a one-line comment above it "
            + "(what it does or checks, in the words shown on screen); check those comments against the screen, "
            + "and resolve every TODO line", [
            "source": ["type": "string", "enum": ["mcp", "live"],
                       "description": "mcp (default) = the ft_* operations you performed in this session. live = the operation log "
                       + "of the VSCode monitor's live control (the rows a person did by hand), read from "
                       + ".fleetest/live-oplog/ — needs no device; with several logged devices the most recently "
                       + "operated one is used unless device: names it. Clearing the log in the monitor deletes it"],
            "all": ["type": "boolean", "description": "Use every recorded interaction, not only "
                + "those since the last ft_launch and the data clear, rotation or fold right before it (live: since the last restartApp)"],
            "commentLanguage": ["type": "string", "enum": ["ja", "en"],
                                "description": "Language of the per-line comments. Pass the language the user writes in "
                                + "(or the language of the comments in the user's existing scenarios)"],
            "className": ["type": "string", "description": "Class name (default DraftedScenario)"],
            "device": ["type": "string", "description": "Draft this device's steps instead of the one you "
                + "drove last, written as the reply names it: android:<serial> or ios:<udid> (a bare udid / serial also works)"],
            "drop": ["type": "array", "items": ["type": "integer"],
                     "description": "Step numbers to omit (dead ends, retries); applied after lastN"],
            "lastN": ["type": "integer", "description": "Keep only the last N steps (before drop)"],
            "scenes": ["type": "array", "items": ["type": "integer"],
                       "description": "Step numbers that START a new scene — e.g. [9, 13] gives "
                        + "1-8, 9-12, 13-end; each gets its own empty expectation"],
            "title": ["type": "string", "description": "Text put in @Test(...)"],
        ], required: ["commentLanguage"], scope: .none),
        tool("ft_dsl_commands", "List the Swift DSL commands with signatures — call it before writing "
            + "scenarios so you do not invent commands. Also lists the project's @FTCommand helpers in "
            + "scenarios/ (marked [project: file:line]): prefer them when they fit; they run only "
            + "inside a scenario, not via MCP", [
            "category": ["type": "string", "description": "Only this category (operation/scroll/existence/text/value/app/control/…/project)"],
            "name": ["type": "string", "description": "Only this command, with its full summary"],
            "project": ["type": "string", "description": "Project whose helpers to list (default: "
                + "the only or default project)"],
        ], scope: .none),
        tool("ft_double_tap", "Double-tap an element (selector preferred, or ref) or a point (x,y); two ft_tap calls miss the OS "
            + "double-tap window. MCP drives iOS through XCUITest only, where Compose apps never receive the "
            + "double tap — a scenario in the default inapp-boost mode delivers it. " + coordinateCaveat, [
            "selector": selectorTargetProperty, "ref": refProperty, "x": pointXProperty, "y": pointYProperty,
        ], extra: afterActionProperties()),
        tool("ft_set_picker_value", "Set one picker wheel (iOS pickerWheel of a date/time picker or UIPickerView; Android "
            + "NumberPicker, shown as pickerWheel) to a value in one call — instead of dragging or typing. value = the text "
            + "the wheel shows (\"09\", \"30 minutes\"), or digits only to match its leading number (\"19\" also matches "
            + "\"19 o’clock\"). Name ONE wheel (the picker's inner wheel, not the picker); anything but a pickerWheel is refused "
            + "without sending. Fails with the value it stopped at.", [
            "selector": selectorTargetProperty, "ref": refProperty,
            "value": ["type": "string", "description": "Text or number to set the wheel to"],
        ], extra: afterActionProperties(), required: ["value"]),
        tool("ft_set_slider_value", "Set a slider to a number in one call — instead of dragging its thumb. value = the number "
            + "the slider's value shows in ft_snapshot (\"75%\" on iOS UIKit/SwiftUI/React Native, \"75.0\" on Compose for iOS, "
            + "\"75\" on Android in its own range; a % sign is ignored). A container with ONE slider inside moves that slider. "
            + "Fails with the value it stopped at when the slider cannot land on it (steps that skip it, out of range). "
            + "iOS here drives XCUITest, which can only move slider-type elements.", [
            "selector": selectorTargetProperty, "ref": refProperty,
            "value": ["type": "number", "description": "Number to set the slider to"],
        ], extra: afterActionProperties(), required: ["value"]),
        tool("ft_drag", "Drag between points — for diagonal pans, and to expand a bottom sheet (drag its "
            + "grabber up). Start at fromRef (re-checked) or fromX/fromY; end at toX/toY or move by "
            + "dx/dy. A long durationSeconds drags slowly with no inertia; a short one flicks. "
            + coordinateCaveat, [
            "fromRef": ["type": "integer", "description": "Start at this ref's centre (e.g. a sheet grabber)"],
            "fromX": ["type": "number"],
            "fromY": ["type": "number"],
            "toX": ["type": "number"],
            "toY": ["type": "number"],
            "dx": ["type": "number", "description": "Horizontal travel (instead of toX)"],
            "dy": ["type": "number", "description": "Vertical travel, negative = up (instead of toY)"],
            "durationSeconds": ["type": "number", "description": "Travel time (default \(number(FlowStep.defaultSwipeDurationSeconds)))"],
            "maxGestureSeconds": maxGestureSecondsProperty,
        ], extra: afterActionProperties()),
        tool("ft_pinch", "Pinch to zoom: scale > 1 zooms in, < 1 out. Target a ref, or x/y on a map or "
            + "canvas; with neither it pinches the content at the screen centre (a bottom sheet on top "
            + "may take it). The zoom can fall short (fingers stay inside the target)", [
            "ref": refProperty,
            "x": ["type": "number", "description": "Pinch centre (ft_snapshot coordinates)"],
            "y": ["type": "number", "description": "Pinch centre (ft_snapshot coordinates)"],
            "radius": ["type": "number", "description": "Half-width of the pinched area (default \(Int(pinchRadiusScreenRatio * 100))% "
                + "of the screen's short side)"],
            "scale": ["type": "number", "description": "Zoom factor (default \(number(FlowStep.defaultPinchOutScale)))"],
            "durationSeconds": ["type": "number", "description": "Duration (default \(number(FlowStep.defaultPinchDurationSeconds)))"],
            "maxGestureSeconds": maxGestureSecondsProperty,
        ], extra: afterActionProperties()),
        tool("ft_gesture", "Replay several fingers' timed paths as ONE continuous touch — no lifting "
            + "between segments, unlike repeated ft_tap/ft_drag/ft_pinch. For pattern locks, "
            + "press-then-drag, custom rotations, 3+ fingers. Coordinates only (no selector form). "
            + "Each finger touches down at (x, y) after startSeconds, runs its steps in order — moves "
            + "{x, y, durationSeconds} or holds {holdSeconds} — and lifts at the end; no steps = a tap. "
            + coordinateCaveat, [
            "fingers": [
                "type": "array", "minItems": 1, "maxItems": TouchGesture.maxFingers,
                "description": "1-\(TouchGesture.maxFingers) finger paths, touching down together",
                "items": [
                    "type": "object",
                    "properties": [
                        "x": ["type": "number", "description": "Touch-down point"],
                        "y": ["type": "number", "description": "Touch-down point"],
                        "startSeconds": ["type": "number", "description": "Delay before touch-down (default 0)"],
                        "steps": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "description": "A move ({x, y, durationSeconds}) or a hold ({holdSeconds}), not both",
                                "properties": [
                                    "x": ["type": "number"],
                                    "y": ["type": "number"],
                                    "durationSeconds": ["type": "number"],
                                    "holdSeconds": ["type": "number"],
                                ],
                            ],
                        ],
                    ],
                    "required": ["x", "y"],
                ],
            ],
            "maxGestureSeconds": maxGestureSecondsProperty,
        ], extra: afterActionProperties(), required: ["fingers"]),
        // **名前が「長押し」と言い切っていること**。ツールの説明が
        // 遅延ロードされるクライアントでは、呼ぶかどうかを**名前だけ**で決める瞬間があり、
        // 「press」だけだと「ハードウェアキーを押す」と読まれる
        tool("ft_long_press", "Long-press (press and hold — NOT a hardware key) an element (selector preferred, or ref) or a "
            + "point (x,y — e.g. on a map, where the point has no element). " + coordinateCaveat, [
            "selector": selectorTargetProperty, "ref": refProperty, "x": pointXProperty, "y": pointYProperty,
            "holdSeconds": ["type": "number", "description": "Hold time (default \(number(defaultLongPressHoldSeconds)), as the DSL's "
                + "tap(holdSeconds:))"],
            "maxGestureSeconds": maxGestureSecondsProperty,
        ], extra: afterActionProperties()),
        tool("ft_screenshot", "Take a screenshot for visual checks. It is downscaled — never read x/y "
            + "off it; use ft_snapshot coordinates", [
            "maxWidth": ["type": "integer", "description": "Width limit in px (default \(screenshotMaxWidth)); raise it "
                + "for dense screens"],
            "quality": ["type": "number", "description": "JPEG quality 0-1 (default \(number(screenshotQuality)))"],
            "fullSize": ["type": "boolean", "description": "Return the full-resolution PNG"],
        ]),
        tool("ft_capture_element", "Save an element's crop as an image-classifier sample under "
            + "vision/classifiers/<classifier>/<label>/ — cropped by its accessibility frame exactly as "
            + "checkIsON/checkIsOFF and imageIs crop it. Retrains if needed and reports samples it "
            + "cannot tell apart", [
            "ref": ["type": "integer", "description": "ft_snapshot ref (or selector)"],
            "selector": ["type": "string", "description": "Element selector (or ref)"],
            "classifier": ["type": "string", "enum": ["CheckStateClassifier", "DefaultClassifier"],
                           "description": "CheckStateClassifier (labels [ON] / [OFF] / [INDETERMINATE]) or "
                               + "DefaultClassifier (any folder ending with a bracketed name, e.g. @i/Settings/[Camera Icon])"],
            "label": ["type": "string", "description": "Label folder under the classifier"],
            "name": ["type": "string", "description": "Sample file name (default capture-<date>.png)"],
            "variant": ["type": "string", "description": "A variant (name) declared by the run profile (pass profile; selector "
                + "required, ref refused; appearance / textSize only): the device is set to that variant's display settings, "
                + "the screen is waited on until still and the element found again by selector, the crop is saved as "
                + "<date>-variant-<name>.png, "
                + "and the display settings go back to what they were at the start. Add it only when the label folder has no "
                + "image for this variant yet"],
            "project": projectProperty,
        ], required: ["classifier", "label"]),
        tool("ft_terminate", "Terminate the app (fails if neither bundleId nor a prior ft_launch names it)", [
            "bundleId": lastLaunchedBundleIdProperty,
        ]),
        tool("ft_list_scenarios", "List the scenarios (TestProjects/<name>/scenarios/). Builds first; "
            + "compile errors are returned as-is", [
            "project": defaultProjectProperty,
            "skipBuild": skipBuildProperty,
        ], scope: .project),
        tool("ft_dry_run", "Check a scenario without a device, in seconds: errors on selector syntax; "
            + "warns (⚠️) on empty expectation blocks and #ids never seen in ft_snapshot — fix those too "
            + "(silent when over a third of the scenario's #ids were never captured, so no warning does not prove an id right). "
            + "Run it after ft_list_scenarios and before ft_run_scenario; it cannot tell whether a "
            + "selector matches. A class name runs all its scenarios except @Deleted/@Draft", [
            "id": scenarioIdProperty,
            "project": defaultProjectProperty,
            "skipBuild": skipBuildProperty,
            "platform": ["type": "string", "enum": ["ios", "android"],
                        "description": "For a scenario that declares none: which ios { } / android { } "
                            + "branch and #id ledger to check (default ios)"],
        ], required: ["id"], scope: .project),
        tool("ft_run_scenario", "Quick check of a scenario (or a class, minus @Deleted/@Draft) while "
            + "writing it; builds first. On failure returns the failing step's error, tree, screenshot "
            + "and report path. Unlike ft_start_run it skips the setup/teardown scripts, the home press at the "
            + "start and results/, but runs @RunHooks beforeRun()/afterRun() once per call. A class name as id "
            + "runs the class (@RunInOrder: in @Order, app state carried over between its tests). "
            + "It installs the app only for an iOS profile with autoInstall (else ft_install). "
            + "When the user asks to run tests, use ft_start_run", [
            "id": scenarioIdProperty,
            "project": defaultProjectProperty,
            "profile": ["type": "string", "description": "Run profile (picks device, heal and report "
                + "destination); not with port/serial/udid, and platform only if the profile has that OS"],
            "heal": ["type": "boolean", "description": "Override fingerprint-based locator self-healing "
                + "(default: the profile's setting, else false). A healed step's selector is written back to the"
                + " scenario source at the end (review with git diff)"],
            "variant": ["type": "string", "description": "With a profile that declares variants: the variant (name) to run "
                + "once. Omitted = the first declared variant (the response says so). Refused for a profile without variants"],
            "skipBuild": skipBuildProperty,
            "fmAndVision": fmAndVisionProperty,
        ], required: ["id"]),
        tool("ft_start_run", "Start a full test run (= fleetest run --profile) in the background and "
            + "return at once; records history, reports and recordings. Poll with ft_run_status, stop "
            + "with ft_stop_run. Use this when the user asks to run tests. One active run at a time", [
            "profile": ["type": "string", "description": "Run profile (profiles/runs/<name>.json); it picks the devices"],
            "project": defaultProjectProperty,
            "runner": ["type": "string", "description": "Run on this machine registered with `fleetest "
                + "remote machines add`, or local (raw hosts are refused)"],
            "scenario": ["type": "array", "items": ["type": "string"],
                         "description": "Only these (class, Class.method, or Class.method@variant for one variant unit; default all)"],
            "folder": ["type": "array", "items": ["type": "string"],
                       "description": "Only scenarios under these folders of scenarios/"],
            "variant": ["type": "array", "items": ["type": "string"],
                        "description": "Only these variants of the run profile's \"variants\" (names; default every variant). "
                            + "An unknown name, or a profile without variants, is refused before the run"],
            "failed": ["type": "boolean", "description": "Only the scenarios that failed last time"],
            "broadcast": ["type": "boolean", "description": "Run each selected scenario on every device "
                + "instead of splitting them"],
            "fmAndVision": fmAndVisionProperty,
            "waitLockSeconds": ["type": "integer", "description": "If another run holds this Mac, queue behind it for "
                + "up to this many seconds instead of exiting at once (= fleetest run --wait-lock; ft_stop_run cancels a queued run)"],
        ], required: ["profile"], scope: .project),
        tool("ft_run_status", "State of an ft_start_run run: progress while running; exit code, totals, "
            + "failed scenarios with report paths and the results directory once finished; plus the log tail", [
            "pid": runPidProperty,
            "waitSeconds": ["type": "number", "description": "While the run is still going, wait up to this many seconds "
                + "(at most \(MCPRunJobs.advisedWaitSeconds())) for it to finish before answering — pass it instead "
                + "of calling ft_run_status over and over. It answers as soon as the run ends. Other ft_* calls (ft_stop_run too) "
                + "wait until it answers"],
        ], scope: .none),
        tool("ft_stop_run", "Stop an ft_start_run run (SIGTERM; teardown may take a while — wait with "
            + "ft_run_status and waitSeconds)", [
            "pid": runPidProperty,
        ], scope: .none),
        tool("ft_services", "Start, stop or inspect the services a workspace declares in scripts/compose.yaml "
            + "(= fleetest services up|down|status). up starts them for exploration and scenario writing and keeps "
            + "them running until down; a real run (ft_start_run) takes them over and restarts them. Nothing happens "
            + "for a workspace without compose.yaml. status reads with the already-built fleetest (no rebuild, so it can be "
            + "an older build than the sources); up and down rebuild first. Requires approval like ft_start_run.", [
            "action": ["type": "string", "enum": ["up", "down", "status"],
                       "description": "up starts, down stops, status inspects"],
            "profile": ["type": "string", "description": "Run profile (profiles/runs/<name>.json), used only to find the "
                + "workspace; omit it when every run profile uses the same workspace (any of them gives the same services)"],
            "project": defaultProjectProperty,
            "physical": ["type": "boolean", "description": "up only: also publish the ports on this Mac's LAN address "
                + "(services.publishForPhysicalDevices in the machine settings) so physical devices can reach them"],
            "androidSerials": ["type": "array", "items": ["type": "string"], "description": "up only: Android physical "
                + "devices (adb serials) that receive `adb reverse` for each published TCP port"],
        ], required: ["action"], scope: .project),
        tool("ft_results", "Read a project's results history (= fleetest results <query>, text). query: "
            + "list, summary (pass rate, duration), flaky, trend (needs scenario), devices, slow, insights "
            + "(regressions, repeated failures, stale selectors), log (a run's execution log)", [
            "query": ["type": "string", "enum": MCPResultsRequest.queries],
            "since": ["type": "string", "description": "Period start: 90s/30m/2h/30d, YYYY-MM-DD or "
                + "@epoch (default \(ResultsRendering.defaultSince); not for log)"],
            "scenario": ["type": "string", "description": "Class.method: filters summary/log; required for trend"],
            "runId": ["type": "string", "description": "log: run ID or latest (default)"],
            "limit": ["type": "integer", "description": "Rows for list (default \(ResultsRendering.defaultListLimit)) / slow (default \(ResultsRendering.defaultSlowLimit))"],
            "minRuns": ["type": "integer", "description": "flaky: minimum runs to count (default \(ResultsRendering.defaultMinRuns))"],
        ], required: ["query"], scope: .project),
        tool("ft_list_projects", "List the test projects (TestProjects/) and their run profiles", [:],
             scope: .none),
        tool("ft_doctor", "Check Foundation Models, Vision and OCR availability (only with fmAndVision: true — "
            + "MCP does not use them by default). It checks only FM / Vision availability; for the whole environment "
            + "(Xcode version, Simulator, adb, tool root) run the CLI `fleetest doctor`", ["fmAndVision": fmAndVisionProperty], scope: .none),
    ]

    /// ツールがどの引数群を要るか。**デバイスに触らないツールへ5つ足さない**のが要点 ——
    /// 共通引数はツール定義全体の過半を占めており(実測 57%)、
    /// 使えない引数を並べるとコンテキストを食うだけでなく「渡せば効く」と誤解させる
    enum ToolScope {
        /// デバイスを掴む(platform/port/serial/profile/project)
        case device
        /// プロジェクトだけ要る(ビルド・シナリオ解決。デバイスには触らない)
        case project
        /// どちらも要らない
        case none
    }

    /// 木に焦点のある要素が無いときの文言。**「どこにも行っていないかも」と言えるのはキーボードも出ていないときだけ**。
    /// キーボードが出ている(= 入力接続がある)か木が空のとき(横向きの全画面 IME・WebView の中の欄・木に載らない隠れた入力欄)は、
    /// 入っていても焦点が木に出ない —— 警告すると読み手が打ち直して二重に入力する。確かめられなかった事実だけを言う
    /// `typedNewline` = 打った文字に改行がある: 改行(IME アクション)は送信・次の欄への移動で焦点を外すので、焦点が無いのは
    /// 入らなかった印ではない(DSL も改行入りは見ない = StepExecutor+DirectActions)。警告すると打ち直して二重に送る
    static func noFocusNote(_ snapshot: SnapshotResponse, typedNewline: Bool) -> String {
        if typedNewline {
            return " (the text ended a line, which submits or moves focus, so no field holds input focus now and where it went"
                + " cannot be confirmed from the tree — check the screen; do not type it again blindly)"
        }
        if TypeFocusConfirmation.verdict(snapshot) != .nowhere {
            return " (no element reports input focus in the tree (keyboard up, tree empty or a WebView on screen), so where the text went could not"
                + " be confirmed — the field may be hidden from the tree: full-screen keyboard, WebView, hidden input; check the screen)"
        }
        return " (warning: nothing has input focus now, so the text may have gone nowhere"
            + " — pass the field to ft_type as selector (or ref), or tap it first)"
    }

    /// ref なしで入力したあと、**実際にどの欄へ入ったか**を名指しする。
    /// 焦点が無ければそれ自体が答え(撃った先が無かった = 沈黙した誤り)。
    /// 値が読めるなら期待した文字列が入っているかまで見る
    static func typedIntoNote(driver: AppDriver, expected: String?,
                              snapshot: SnapshotResponse?) async -> String {
        guard let snapshot else { return " (could not re-read the screen to confirm where it went)" }
        guard let field = snapshot.elements.first(where: { $0.focused == true }) else {
            return noFocusNote(snapshot, typedNewline: expected?.contains("\n") ?? false)
        }
        let name = RefGuard.describe(field)
        // **改行は送信・次の欄への移動になりうる**: いま焦点のある欄が打った欄とは限らず、空にもなりうるので、
        // 入っていると読めたときだけ言い切る(警告すると打ち直されて二重に送信される。DSL の `TypedInputVerdict` も改行入りは見ない)
        if let expected, expected.contains("\n") {
            let typed = withoutTrailingNewlines(FlowMatchMode.normalizeInvisibleCharacters(expected))
            if !typed.isEmpty, let value = field.value.map(FlowMatchMode.normalizeInvisibleCharacters),
               value.contains(typed) {
                return " (into \(name), which now reads \"\(SnapshotRenderer.truncate(value, 40))\")"
            }
            return " (the text contains a newline, which may have submitted it or moved focus; focus is now on"
                + " \(name), and where the text landed was not checked)"
        }
        guard let value = field.value.map(FlowMatchMode.normalizeInvisibleCharacters), !value.isEmpty
        else { return " (into \(name); its value could not be read back)" }
        // expected も同じ正規化をかける(replaceVerificationNote と同じ。無いとゼロ幅文字入りの入力が
        // 正しく入っていても「landed していない」と警告する)
        guard let expected else {
            return " (into \(name), which now reads \"\(SnapshotRenderer.truncate(value, 40))\")"
        }
        let normalizedExpected = FlowMatchMode.normalizeInvisibleCharacters(expected)
        // **見えない文字だけの入力は確かめようがない**(正規化すると空 = どんな値も「含む」になり、入らなくても入ったと言う)
        guard !normalizedExpected.isEmpty else {
            return " (into \(name), which now reads \"\(SnapshotRenderer.truncate(value, 40))\"; the text was only invisible"
                + " characters, so whether it landed was not checked)"
        }
        // **伏せ字(または secure 欄)の値は包含で照合しない**(中身は読めない。数の照合は呼び手が `TypedInputVerdict` で行う)。
        // ref 付きの経路は `looksMasked` を中立に扱うので揃える(正しく入っているのに「landed していない」と警告していた)
        if TypeReadback.isMaskedInput(field)
            || (TypedInputVerdict.looksMasked(value) && !TypedInputVerdict.looksMasked(normalizedExpected)) {
            return " (into \(name); the field reads back masked, so what landed could not be read)"
        }
        guard !value.contains(normalizedExpected) else {
            return " (into \(name), which now reads \"\(SnapshotRenderer.truncate(value, 40))\")"
        }
        return " (warning: it went into \(name), but that field reads"
            + " \"\(SnapshotRenderer.truncate(value, 40))\" — the text may not have landed)"
    }

    private static func withoutTrailingNewlines(_ text: String) -> String {
        var result = text
        while result.hasSuffix("\n") { result.removeLast() }
        return result
    }

    /// `ft_type(replace: true)` 後の読み返し。**無条件の「replaced」を断言しない** ——
    /// in-app iOS の UIKit 経路は clearInput の成否を検証なしで YES と返すので、旧値が残ったまま
    /// 新しい文字が連結されても黙って「replaced」と言ってしまう(実害の型は typedIntoNote と同じ)。
    /// `target` は clear 前の要素(ref 指定時)—— RefGuard.relocate で同一性追跡する。
    /// ref 無指定(フォーカス任せ)のときは nil を渡し、focused な要素を見る(typedIntoNote と同じ規約)。
    /// `expected` が空文字なら **clear-only**({replace:true, text:"" or 省略})の検証 ——
    /// 一致すれば "(cleared the field)"、残存していれば警告にする。
    ///
    /// **`requestedAs`**: 判定は `ft_type(replace:true)` と `ft_clear_input` の
    /// 両方が共有するが、**文言は呼び手ごとに持つ**(CLAUDE.md の規律)—— `ft_clear_input` は
    /// 一度も「replace」を頼んでいないのに、既定の文言のまま使うと「replace requested」と
    /// 事実と違うことを言う。呼び手が自分の動詞を渡す(既定は "replace")
    static func replaceVerificationNote(target: ElementInfo?, expected: String,
                                        fresh: SnapshotResponse?,
                                        requestedAs: String = "replace") -> String {
        guard let fresh else {
            return " (\(requestedAs) requested; the field could not be read back)"
        }
        let found: ElementInfo?
        if let target {
            switch RefGuard.relocate(target, in: fresh.elements, screen: fresh.screen) {
            case .found(let f, _), .ghost(let f): found = f
            case .gone: found = nil
            }
        } else {
            found = fresh.elements.first { $0.focused == true }
        }
        guard let found else {
            return target == nil
                ? noFocusNote(fresh, typedNewline: expected.contains("\n"))
                : " (\(requestedAs) requested; the field could not be read back)"
        }
        // 改行は送信・次の欄への移動になりうる(typedIntoNote と同じ)。焦点頼みの欄は打った欄とは限らず、
        // 欄を名指した回も末尾の改行で空になりうるので、不一致は警告にしない
        if expected.contains("\n") {
            let verbatim = FlowMatchMode.normalizeInvisibleCharacters(expected)
            let typed = withoutTrailingNewlines(verbatim)
            let value = found.value.map(FlowMatchMode.normalizeInvisibleCharacters)
            let submitted = expected.hasSuffix("\n") && (value ?? "").isEmpty
            if !typed.isEmpty, value != typed, value != verbatim, target == nil || submitted {
                return " (\(requestedAs) requested; the newline may have submitted the text or moved focus, so the"
                    + " result was not checked)"
            }
        }
        guard let rawValue = found.value else {
            // **値が無い = 空、であって「読めない」ではない**: Android の空の EditText は
            // value 属性そのものを省き、iOS も空欄は nil を返す(空文字ではなく nil)。
            // expected も空(clear-only)ならこれは成功 —— 非空を期待するとき
            // (実際に置き換える文字列がある)だけ、本当に読めないので保留のまま返す。
            // **ただし「空」と読めるのは入力欄だけ** —— 容器など入力欄でない要素はそもそも値を出さないので、
            // nil は消えた証拠にならない(容器の ref を受け付けた回に「cleared」と言っていた)
            guard expected.isEmpty, TypeReadback.isTextInput(found) else {
                return " (\(requestedAs) requested; its value could not be read back)"
            }
            return " (cleared the field)"
        }
        // **secure 欄が伏せ字でなく本文を返す形**(Flutter の Android は改行入りの SET_TEXT の本文を a11y の値に持ち続ける)。
        // 実値と違うまま「replaced」と言わず、値をここへ繰り返さない
        if TypeReadback.isMaskedInput(found), !rawValue.isEmpty, !Self.looksMasked(rawValue) {
            return " (\(requestedAs) requested; the masked field reads back its text instead of dots, so the result could not be"
                + " verified — the value is not repeated here)"
        }
        // **正規化してから比較する**: typedIntoNote と同じゼロ幅文字の扱いを
        // expected 側にもかける —— これが無いと、両辺が実質同じ文字列でも不一致の警告が出る
        let value = FlowMatchMode.normalizeInvisibleCharacters(rawValue)
        // **末尾の改行は IME アクション(撃たれて欄の値には残らない)**: そのまま比べると、正しく置き換わった欄を
        // 「does not match what was typed」と警告し、読み手が打ち直して送信・検索を二重に撃つ
        let verbatimExpected = FlowMatchMode.normalizeInvisibleCharacters(expected)
        let normalizedExpected = withoutTrailingNewlines(verbatimExpected)
        let clearOnly = normalizedExpected.isEmpty
        if value == normalizedExpected || value == verbatimExpected {
            return clearOnly ? " (cleared the field)" : " (replaced the field's prior content)"
        }
        // **マスク欄は偽警告にしない**: パスワード欄の読み返しは伏せ字(•/●/*…)なので、
        // 期待値自体がマスク文字でない限り不一致は「違う」ではなく「確かめようがない」
        if Self.looksMasked(value), !Self.looksMasked(normalizedExpected) {
            if let short = Self.maskedShortfallWarning(held: value.count, atLeast: normalizedExpected.count) { return short }
            return " (\(requestedAs) requested; the field reads back masked, so the result could not be"
                + " verified)"
        }
        if clearOnly {
            return " (warning: \(requestedAs) was requested to clear the field, but it still reads"
                + " \"\(SnapshotRenderer.truncate(value, 40))\" — the clear may not have taken)"
        }
        if value.hasSuffix(normalizedExpected) {
            return " (warning: the field now reads \"\(SnapshotRenderer.truncate(value, 40))\""
                + " — the old content does not look cleared, so this may have appended instead"
                + " of replacing it. Call ft_clear_input and retry if so)"
        }
        return " (warning: \(requestedAs) was requested, but the field now reads"
            + " \"\(SnapshotRenderer.truncate(value, 40))\" — this does not match what was typed)"
    }

    /// `ft_type(replace: false)` で既存値へ追記したときの読み返し。
    /// **連結後の値を予告しない** —— 空欄のヒント文字列が `value` に載るアプリでは撃つ前の値が
    /// 実在の内容ではないので、「今は "ヒント+入力" と読める」は**同じ応答が返す木に否定される**。
    /// witness は Google メッセージの宛先欄(`ContactSearchField`。撃つ前 value="名前、電話番号、
    /// メールアドレスのいずれかを入力" → 撃った後 value="5551234567")。`isShowingHintText()` が
    /// false なのでブリッジは `placeholder` を出さず、DSL 側の `TypeReadback.normalizedValue`
    /// (value == placeholder を落とす)でも取り切れない —— **読み返す以外に区別する手が無い**。
    /// 引数の規約は `replaceVerificationNote` と同じ(target 無指定なら focused を見る)。
    static func appendVerificationNote(target: ElementInfo?, typed: String, prior: String,
                                       fresh: SnapshotResponse?) -> String {
        let unread = " (the field showed \"\(SnapshotRenderer.truncate(prior, 30))\" before this;"
            + " ft_type(replace: false) appends rather than replacing, but the result could not be read back"
            + " — check it with ft_snapshot)"
        guard let fresh else { return unread }
        let found: ElementInfo?
        if let target {
            switch RefGuard.relocate(target, in: fresh.elements, screen: fresh.screen) {
            case .found(let f, _), .ghost(let f): found = f
            case .gone: found = nil
            }
        } else {
            found = fresh.elements.first { $0.focused == true }
        }
        guard let found, let rawValue = found.value else { return unread }
        let value = FlowMatchMode.normalizeInvisibleCharacters(rawValue)
        let normalizedTyped = FlowMatchMode.normalizeInvisibleCharacters(typed)
        // **撃った文字だけが残っているなら、撃つ前の値は実在の内容ではなかった**(ヒント/
        // プレースホルダ)。DSL は normalizedValue が空を返して黙るので、こちらも黙る
        if value == normalizedTyped { return "" }
        if Self.looksMasked(value), !Self.looksMasked(normalizedTyped) {
            // 前の伏せ字の数を足さない(焦点を取り戻した secure 欄は打つと全部置き換わる)
            if let short = Self.maskedShortfallWarning(held: value.count, atLeast: normalizedTyped.count) {
                return short
            }
            return " (the field held a value before this and ft_type(replace: false) appends, but it reads back"
                + " masked, so the result could not be verified)"
        }
        return " (the field already held \"\(SnapshotRenderer.truncate(prior, 30))\";"
            + " ft_type(replace: false) appends, so it now reads"
            + " \"\(SnapshotRenderer.truncate(value, 60))\"."
            + " Drop replace: false if you meant to replace it)"
    }

    /// 伏せ字の数は読める: 打った文字数に届かないなら、欄が一部の文字を受けなかった(iOS の secure 欄は非 ASCII を捨てる)。
    /// 同数・多いは何も言わない(欄が文字を分けて数える差で誤って警告しない)
    static func maskedShortfallWarning(held: Int, atLeast: Int) -> String? {
        guard held < atLeast else { return nil }
        return " (warning: the masked field holds \(held) character(s) but at least \(atLeast) were typed —"
            + " the field did not accept some of the characters, e.g. non-ASCII text in a secure field)"
    }

    /// パスワード欄などの読み返しが伏せ字だけで構成されているか。**1文字でも非マスクなら false**
    /// —— 実データが読めている可能性を残し、誤って中立扱いにしない
    private static func looksMasked(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let maskCharacters: Set<Character> = ["•", "●", "*"]
        return value.allSatisfy { maskCharacters.contains($0) }
    }

    /// 座標形は ref の安全網(遮蔽・残像・中身外し)を1つも通らない。**設計上そうなる**が、
    /// 説明に書いていないと読み手が ref 形と同じ信頼度だと思い込む(棚卸しで判明)
    static let coordinateCaveat = "Coordinates skip the ref safety checks (occlusion, scroll"
        + " leftovers, off-content centres) — prefer a selector or ref."

    static func tool(_ name: String, _ description: String,
                     _ properties: [String: Any], extra: [String: Any] = [:],
                     required: [String] = [],
                     scope: ToolScope = .device) -> [String: Any] {
        var props = properties.merging(extra) { own, _ in own }
        // 個別宣言・extra があればそちらを優先する(ft_run_scenario の profile・ft_logs の udid/port は独自の説明を持つ)
        switch scope {
        case .device:
            for (key, value) in commonDeviceProperties where props[key] == nil {
                props[key] = value
            }
        case .project:
            if props["project"] == nil { props["project"] = projectProperty }
        case .none:
            break
        }
        var schema: [String: Any] = ["type": "object", "properties": props]
        if !required.isEmpty { schema["required"] = required }
        var definition: [String: Any] = ["name": name, "description": description, "inputSchema": schema]
        // 表に無いツールは annotations を持たない(ToolAnnotationsTests が落とす)
        if let effect = toolEffects[name] { definition["annotations"] = annotations(for: effect) }
        if alwaysLoadedTools.contains(name) { definition["_meta"] = ["anthropic/alwaysLoad": true] }
        return definition
    }

    /// Claude Code のツールの遅延読み込み(tool search)でも最初から定義を読ませるツール(`_meta` の印)。
    /// 利用者の `.mcp.json` は install.sh がサーバの欄に `"alwaysLoad": true` を書き全ツールを最初から読ませる(DR-356。欄の値が印より勝つ)ので、
    /// この印は利用者が欄を外したときの保険。最初から読むツールの説明は 4,096 字で切られる(`MCPGuidanceTests` が全ツールで固定)
    static let alwaysLoadedTools: Set<String> = ["ft_batch"]
}
