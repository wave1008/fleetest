// バッチD 辞書。namespace: live.
// 対象ソース: monitorLiveController.ts, liveModel.ts, deviceStream.ts
// キーは "live." 始まり。ja は元の日本語と byte-identical(既存テスト互換)。
import type { MessageDict } from "../core";

export const liveStrings = {
  // ---- monitorLiveController.ts: serve 常駐プロセス・デバイス起動・エラー文言 ----
  "live.serveUnavailableMessage": {
    ja: "ライブ操作の常駐プロセスが起動していません。デバイスを選び直してください。",
    en: "The Live Control resident process is not running. Please reselect the device.",
  },
  "live.orientationMismatch": {
    ja: "画面の画像と画面サイズの向きが合わないため、操作を送りませんでした。画面が更新されてからもう一度操作してください。",
    en: "The picture and the screen size have different orientations, so the action was not sent. Try again after the screen updates.",
  },
  "live.busyRetry": {
    ja: "別の操作を処理中です。少し待ってからもう一度お試しください。",
    en: "Another action is still running. Please try again in a moment.",
  },
  "live.serveTimeoutMessage": {
    ja: "ライブ操作の応答がタイムアウトしました(常駐プロセスが応答していません)。",
    en: "The Live Control response timed out (the resident process is not responding).",
  },
  "live.deliveryUnknownHint": {
    ja: "操作は届いている可能性があります。もう一度操作する前に画面を確認してください。",
    en: " The action may already have taken effect — check the screen before doing it again.",
  },
  "live.serveClosedMessage": {
    ja: "ライブ操作の常駐プロセスが終了しました。",
    en: "The Live Control resident process has exited.",
  },
  "live.projectUnresolved": {
    ja: "対象のテストプロジェクトを解決できませんでした。fleetest.project 設定を確認してください。",
    en: "Could not resolve the target test project. Check the fleetest.project setting.",
  },
  "live.deviceNotOpenable": {
    ja: "{id} はこの Mac のライブ操作の一覧に無いため開けません(ライブ操作で扱えるのはこの Mac につながっているデバイスだけです)。",
    en: "{id} is not in this Mac's Live Control device list, so it cannot be opened (Live Control only drives devices connected to this Mac).",
  },
  "live.deviceListFailedDetail": {
    ja: "デバイス一覧の取得に失敗しました。実行プロファイルの devices 設定を確認してください({detail})",
    en: "Failed to fetch the device list. Check the run profile's devices setting ({detail})",
  },
  "live.deviceListFailedError": {
    ja: "デバイス一覧の取得に失敗しました: {error}",
    en: "Failed to fetch the device list: {error}",
  },
  "live.serveTargetGone": {
    ja: "デバイス「{name}」が一覧にありません。実行プロファイルの devices 設定を確認して、デバイスを選び直してください。",
    en: "Device \"{name}\" is not in the device list. Check the run profile's devices setting and reselect the device.",
  },
  "live.serveTargetNotRunning": {
    ja: "デバイス「{name}」が起動していません。起動してから、もう一度操作してください。",
    en: "Device \"{name}\" is not running. Boot it, then try again.",
  },
  "live.serveTargetSwapped": {
    ja: "デバイス「{name}」があった場所では、いま別のデバイスが動いています。デバイスモニターの表示が更新されてから、もう一度操作してください。",
    en: "Another device is now running where \"{name}\" was. Try again after the device monitor updates.",
  },
  "live.serveSpawnFailed": {
    ja: "[live serve] プロセスの起動に失敗しました: {error}",
    en: "[live serve] Failed to start process: {error}",
  },
  "live.serveProcessError": {
    ja: "[live serve] プロセスでエラーが発生しました: {error}",
    en: "[live serve] Process error: {error}",
  },
  "live.serveGiveUpEarlyExit": {
    ja: "[live serve] 起動直後の異常終了が続いたため自動再起動を停止しました。デバイスを選び直すか、パネルを開き直すと再試行します。",
    en: "[live serve] Stopped automatic restart after repeated early exits. Reselect the device or reopen the panel to retry.",
  },
  "live.serveGiveUpTimeout": {
    ja: "[live serve] 応答タイムアウトによる再起動が連続したため自動再起動を停止しました。デバイスを選び直すか、パネルを開き直してください。",
    en: "[live serve] Stopped automatic restart after repeated response-timeout restarts. Reselect the device or reopen the panel.",
  },
  "live.serveTimeoutRestart": {
    ja: "[live serve] 応答が{seconds}秒返らないため常駐プロセスを再起動します。",
    en: "[live serve] No response for {seconds}s. Restarting the resident process.",
  },
  "live.serveUnknownLine": {
    ja: "[live serve] 未知の形式の行を無視しました: {value}",
    en: "[live serve] Ignored a line in unknown format: {value}",
  },
  "live.serveNoPendingRequest": {
    ja: "[live serve] 対応するリクエストが無いイベントを受信しました({kind})",
    en: "[live serve] Received an event with no matching pending request ({kind})",
  },
  "live.internalErrorSnapshotMissing": {
    ja: "内部エラー: snapshot が届きませんでした。",
    en: "Internal error: snapshot was not received.",
  },
  "live.noDeviceSelected": {
    ja: "デバイスが選択されていません。",
    en: "No device is selected.",
  },
  "live.snapshotFailed": {
    ja: "snapshot の実行に失敗しました: {error}",
    en: "Failed to run snapshot: {error}",
  },
  "live.actionFailed": {
    ja: "操作の実行に失敗しました: {error}",
    en: "Failed to run the action: {error}",
  },
  // ブリッジの自動起動が進行中(bridgeStarting)のときの操作失敗。エラーではなく中立の案内
  // (撃ち直しはしない。ApiLiveCommand.swift の bridgeStarting フィールド参照)
  "live.bridgeStartingActionNotice": {
    ja: "デバイスの準備中です。表示されたら操作してください",
    en: "The device is still getting ready — try again once the screen appears",
  },
  "live.traceTooLong": {
    ja: "軌跡が長すぎるため再生しませんでした（{seconds} 秒。再生できるのは {max} 秒まで）。",
    en: "The trace was not replayed because it is too long ({seconds}s; up to {max}s can be replayed).",
  },
  "live.refreshFirst": {
    ja: "先に要素一覧の「更新」で画面を取得してください。",
    en: 'Fetch the screen with "Refresh" first.',
  },
  "live.typeTextEmpty": {
    ja: "入力するテキストを入力してください。",
    en: "Enter the text to type.",
  },

  // ---- 「操作記録」ラベル(monitorLiveController.ts の手動操作) ----
  "live.opLabel.tap": { ja: "タップ: {target}", en: "Tap: {target}" },
  "live.opLabel.press": { ja: "ロングプレス: {target}", en: "Long press: {target}" },
  "live.opLabel.doubleTap": { ja: "ダブルタップ: {target}", en: "Double tap: {target}" },
  "live.opLabel.pinchOut": { ja: "ピンチで拡大", en: "Pinch to zoom in" },
  "live.opLabel.pinchIn": { ja: "ピンチで縮小", en: "Pinch to zoom out" },
  "live.opLabel.type": { ja: "入力: {text}", en: "Input: {text}" },
  "live.opLabel.typeWithoutText": { ja: "入力", en: "Input" },
  // 操作記録の DSL の行末コメント(serve の LiveDSLNote の kind ごと。英語は serve の DraftNotes と同じ文)
  "live.dslNote.coordinates": {
    ja: "座標 — 残す前にセレクタへ置き換える。レイアウトが変わると別の物に当たる",
    en: "coordinates — replace with a selector before keeping this; a layout change makes it hit something else",
  },
  "live.dslNote.pressedPoint": {
    ja: "({x}, {y}) を押した。セレクタの形では要素の中心を押す",
    en: "pressed at ({x}, {y}); the selector form presses the centre of the element",
  },
  "live.dslNote.indexedSelector": {
    ja: "番号で指すセレクタ — 同じ型の兄弟の数が変わると別の要素を指す",
    en: "index-based selector — breaks if the number of same-type siblings changes",
  },
  "live.dslNote.relativeSelector": {
    ja: "相対セレクタ — 周りのレイアウトが変わると別の要素を指す",
    en: "relative selector — breaks if the layout around it changes",
  },
  "live.dslNote.typedValue": {
    ja: "TODO: 入力した値は記録していない(パスワードかもしれない)— 値を埋める",
    en: "TODO: the typed value is not recorded (it may be a password) — fill it in",
  },
  "live.oplogFileReasonOmitted": { ja: "入力に失敗しました(理由は入力した文字を含みうるので記録しません)", en: "Input failed (the reason is not recorded because it may contain the typed text)" },
  "live.maskedInputFailed": { ja: "入力に失敗しました(理由は入力した文字を含みうるので表示しません)", en: "Input failed (the reason is not shown because it may contain the typed text)" },
  "live.maskedInputFailedDeliveryUnknown": {
    ja: "入力に失敗しました。入力が届いた可能性があります。もう一度入力する前に画面を確認してください(理由は入力した文字を含みうるので表示しません)",
    en: "Input failed. The input may already have arrived — check the screen before typing again (the reason is not shown because it may contain the typed text)",
  },
  "live.opLabel.swipe": { ja: "スワイプ: {direction}", en: "Swipe: {direction}" },
  "live.opLabel.trace": { ja: "なぞる", en: "Trace" },
  "live.opLabel.home": { ja: "ホーム", en: "Home" },
  "live.opLabel.scrollUp": { ja: "上へスクロール", en: "Scroll up" },
  "live.opLabel.scrollDown": { ja: "下へスクロール", en: "Scroll down" },
  "live.opLabel.fold": { ja: "折りたたむ", en: "Fold" },
  "live.opLabel.unfold": { ja: "開く", en: "Unfold" },
  "live.opLabel.appSwitcher": { ja: "タスク切替", en: "App Switcher" },
  "live.opLabel.restartApp": { ja: "アプリを再起動", en: "Restart App" },
  "live.actionFailedSeeOplog": {
    ja: "操作に失敗しました(理由は操作記録)",
    en: "The operation failed (see the operation log for the reason)",
  },
  "live.aiScenarioRequest": {
    ja: "fleetest のライブ操作の操作記録(デバイス「{name}」)を参考にテストシナリオを作ってください。ft_draft_scenario を source: \"live\", device: \"{key}\" で呼ぶと記録から下書きが取れます。",
    en: "Please build a test scenario based on the fleetest live-control operation log (device \"{name}\"). Calling ft_draft_scenario with source: \"live\", device: \"{key}\" returns a draft from the log.",
  },
  "live.direction.up": { ja: "上", en: "Up" },
  "live.direction.down": { ja: "下", en: "Down" },
  "live.direction.left": { ja: "左", en: "Left" },
  "live.direction.right": { ja: "右", en: "Right" },

  // ---- liveModel.ts: フォールバックデバイス・要素一覧表示 ----
  "live.fallbackDeviceName": {
    ja: "設定のデバイス",
    en: "Configured device",
  },
  "live.fallbackDeviceDetail": {
    ja: "fleetest.platform/port/serial 設定から作成",
    en: "Created from fleetest.platform/port/serial settings",
  },
  "live.elementLine.label": {
    ja: '"{label}"',
    en: '"{label}"',
  },

  // ---- deviceStream.ts: helper プロセス管理ログ(helper 自身の stdout/stderr 内容ではなく、
  // このモジュール自身が生成する診断メッセージのみ。契約はファイル冒頭コメント参照) ----
  "live.stream.spawnFailed": {
    ja: "起動に失敗しました: {error}",
    en: "Failed to start: {error}",
  },
  "live.stream.processError": {
    ja: "[{prefix}] プロセスエラー: {error}",
    en: "[{prefix}] Process error: {error}",
  },
  "live.stream.unknownKind": {
    ja: "[{prefix}] 未知の KIND({kind})を受信しました(プロトコル不整合)。helper を再起動します。",
    en: "[{prefix}] Received unknown KIND ({kind}) (protocol mismatch). Restarting helper.",
  },
  "live.stream.desync": {
    ja: "[{prefix}] フレームの境界がずれています({detail})。helper を再起動します。",
    en: "[{prefix}] Frame boundary desynchronized ({detail}). Restarting helper.",
  },
  "live.stream.gaveUp": {
    ja: "[{prefix}] 起動直後の異常終了が続いたため画面ストリーミングを停止します({reason})。",
    en: "[{prefix}] Stopping screen streaming after repeated early exits ({reason}).",
  },
  "live.stream.failureMessage": {
    ja: "画面ストリーミングを継続できませんでした({reason})。",
    en: "Could not continue screen streaming ({reason}).",
  },
  "live.stream.timeLimitRestart": {
    ja: "[{prefix}] 画面録画の時間上限に達したので張り直します。",
    en: "[{prefix}] Screen recording reached its time limit. Restarting.",
  },
  "live.stream.displaySwitchedRestart": {
    ja: "[{prefix}] 表示中の画面が替わった(折りたたみの開閉)ので、新しい画面で張り直します。",
    en: "[{prefix}] The shown display switched (fold/unfold). Restarting on the new display.",
  },
  "live.stream.restarting": {
    ja: "[{prefix}] 予期しない終了({reason})。{delay}ms 後に再起動します。",
    en: "[{prefix}] Unexpected exit ({reason}). Restarting in {delay}ms.",
  },
  "live.stream.noFrameGaveUp": {
    ja: "[{prefix}] {seconds}秒×{count}回のあいだ1フレームも届かなかったため配信を諦めます(ホストがエンコードをこなせていない可能性があります。配信するタイルを減らしてください)",
    en: "[{prefix}] No frame arrived across {count} × {seconds}s — giving up on streaming (the host may be unable to encode; stream fewer tiles)",
  },
  "live.stream.noFrameMessage": {
    ja: "{seconds}秒待っても1フレームも届きませんでした",
    en: "no frame arrived within {seconds}s",
  },
  "live.stream.codecUnavailable": {
    ja: "h264 のエンコードがセッションを作り直しても失敗したため MJPEG で張り直します(MJPEG も失敗するなら原因はホストではなく、このシミュレータのフレーム側です)",
    en: "h264 encoding kept failing even after recreating the session — restarting the stream with MJPEG (if MJPEG fails too, the frames from this simulator are the problem, not the host)",
  },
  "live.stream.wedgeRestart": {
    ja: "[{prefix}] {seconds}秒フレームが届かないため helper を再起動します。",
    en: "[{prefix}] No frame received for {seconds}s. Restarting helper.",
  },
} satisfies MessageDict;
