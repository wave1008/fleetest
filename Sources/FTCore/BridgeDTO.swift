// BridgeDTO.swift
// ホスト(macOS CLI)とXCUITestランナー(iOSシミュレータ)の間で共有するAPI型。
// このファイルは Runner/FleetestRunnerUITests ターゲットにも直接コンパイルされるため、
// Foundation 以外に依存してはならない。

import Foundation

public enum BridgeAPI {
    public static let defaultPort: UInt16 = 8123
    /// in-app ブリッジが**メインスレッドの実行を待つ上限**(ms)。尽きたら 504(未実行の 200 を
    /// 返さない)。根拠: ホストの操作系 HTTP 上限 `BridgeClient.Timeout.interaction`(20 秒)より
    /// 短く、往復と応答の組み立てに 5 秒残す。「整定の cap + 余裕」のような小さい見積りにすると、
    /// 8 台並列で main が遅いだけの回(操作は実際に完了する)を 504 にしてしまう
    /// (E2E-CMP で 4,000ms が実際に尽きた実測がある)。`BridgeMainThreadBudgetTests` が上限の順序を守る
    public static let inAppMainThreadWaitMs = 15_000
    /// `type` で1回に打てる文字数(書記素)の上限。根拠: XCUITest ランナーの `typeText` は約 18〜28ms/字(実測は
    /// `BridgeClient.typeSecondsPerCharacter`)で、読み返しの不一致があれば**打ち直す = 最大2倍**。
    /// 28ms × 1000 字 × 2 = 56 秒 < ランナーの見張り 75 秒(超えると exit(70) でブリッジごと落ちる)。
    /// 天井を伸ばさず字数で断る(ホストの待ち 20 秒 + 0.05 秒/字・ランナーの見張り・シナリオの watchdog の3段が揃わない)。
    /// **尽きたとき**: 打つ前に断る(`ArgumentBounds.typedTextViolation`)。長文は分けて `type` する
    public static let maxTypeCharacters = 1000
    /// 1回のスナップショットで返す要素数の上限(4Kトークン対策の第一段)
    public static let maxSnapshotElements = 120

    /// `GET /snapshot?max=<n>` で引き上げられる上限の天井。
    ///
    /// **既定を上げるのではなく、呼び手が1回だけ上げる**(ブラウザ監査): web ページは広告リンクだけで tier0 が枠を埋め、
    /// 間引きは tier1(ラベル付きの本文)から捨てるので**画面に写っている表の行が丸ごと消える**(実測 299 候補中 179 件が脱落・全部 labelled、
    /// 落ちた行を `ft_scroll_to` が2回で 101 秒探した)。間引きの優先度を変える案は採らない(同じ規則がネイティブのリスト行にも当たる)。
    /// 天井の根拠: 出力は要素あたり約1行なので、これ以上は読み手側が読み切れない
    public static let maxSnapshotElementsCeiling = 400
    /// `SnapshotResponse.framelessTexts` の上限(件)。根拠: 読み手は MCP の注記1行で、実測は1画面2件(Apple マップの運賃)・
    /// 他の5アプリで0件。尽きたら超えた分を送らず、読み手は件数がこの値に達したら「まだあるかもしれない」と言う(超えたかどうかは送らない)
    public static let maxFramelessTexts = 20

    /// `max=` クエリの唯一の解釈者(ホスト・3ブリッジで同じ規則)。
    /// nil・0以下・非整数 = 既定、天井超え = 天井へ丸める。**呼び手の指定を黙って捨てない**
    /// ためにホスト側でも同じ関数を通す(丸めた事実は MCP が応答で名乗る)
    public static func resolvedSnapshotElementLimit(_ raw: Int?) -> Int {
        guard let raw, raw > 0 else { return maxSnapshotElements }
        return min(raw, maxSnapshotElementsCeiling)
    }
    /// ブリッジ HTTP API のプロトコルバージョン(in-app dylib と XCUITest ランナーの共通定数)。
    /// /status で返り、ホストは不一致のブリッジを再利用せず入れ替える(nil = この定数導入前のビルド = 旧版扱い)。
    /// **上げる条件**: エンドポイント・リクエスト/レスポンスの形・**ハンドラの挙動**のどれかを変えたとき
    /// (`BridgeContractTests` がルート表とソース指紋で検出する)。上げないと稼働中の旧ブリッジが再利用され、
    /// **変更が効いていないのに緑になる**(旧ブリッジは未知のフィールドを黙って無視する・新ルートに 404 を返す)。
    /// - optional フィールドの追加だけでも、それで**挙動が変わるなら上げる**(黙って縮退する経路を残さない)。
    ///   純粋な追加で旧ブリッジの無視が安全なときだけ据え置いてよい(該当フィールドの doc にそう書く)
    /// - ソースの分割・コメントだけの変更は指紋の貼り替えだけでよい(版は据え置き)
    /// - **撤去した版の番号は再利用しない**(37・48 は欠番): その版が稼働中の環境を確実に入れ替えるため
    /// 各版で何を変えたかは `git log -L '/bridgeProtocolVersion =/,+1:Sources/FTCore/BridgeDTO.swift'` で引く
    public static let bridgeProtocolVersion = 440

    /// `ErrorResponse.reason` の値: ref が指していた要素が、撃つ時点でもう同じ場所に居ない(古い ref)。
    /// **何も撃たずに断った**ことを保証する(422)。ホストは新しい木から引き直して撃ち直してよい。
    /// 同期相手: Runner/.../BridgeRouter+TextInput.swift・BridgeRouter.swift(`refuseStaleRef`)・
    /// `DriverError.staleRef`(BridgeClient.check が写す)
    public static let staleRefReason = "stale-ref"
    /// `ErrorResponse.reason` の値: 焦点の欄への入力(ref なしの /type・/clear、/pressEnter)を、**文字も Enter も送らずに**断った
    /// (Android だけ。IME を出すための、焦点の欄へのタップは済んでいることがある。ref つきの /type が焦点の欄へ回った断りにも付くが、ホストは数えない)。DriverError の case にはせず `FocusedInputProbe` が受ける(番号と本文で分岐する既存の判定を変えない)。
    /// 同期相手: BridgeRouter.java(`INPUT_NOT_SENT_REASON`)
    public static let inputNotSentReason = "input-not-sent"

    /// `ErrorResponse.reason` の値: 押す点が対象を切り取る祖先の描画域の外で、代わりに押せる可視域(`FocusLanding.visibleTouchPoint`)も
    /// 無く、**何も撃たずに**断った(in-app の ref タップ・422)。
    /// 木が古い場合(開く途中のメニュー等)と、容器が恒久的に潰れて押せる部分が無い場合の両方で出る = ブリッジは区別できない。
    /// 木を撮り直せば前者は押せるので撃ち直しの対象には数える(`DriverError.isRetryableStaleRef`)が、失敗文は stale-ref と言わない。
    /// 同期相手: InAppBridge.swift(`tapByRef`)・`DriverError.clippedOut`(BridgeClient.check が写す)
    public static let clippedOutReason = "clipped-out"
    /// `TypeRequest.clearFirst` を XCUITest ランナーが引き受けられず、**何も送らずに**断った。`BridgeClient.type` が `ClearFirstRefused` を投げる
    public static let clearFirstRefusedReason = "clear-first-refused"

    /// in-app の `/swipe` の 501 の本文の接頭辞: 指の下に、アプリがスクロールを止めた(`isScrollEnabled == false`)一覧しか無い。
    /// 同期相手: InAppBridge.swift(`heldScrollError`)・`DriverError.isOneOffScrollRefusal`
    public static let scrollHeldPrefix = "the app has disabled scrolling"
    /// in-app の swipe が、指の下の手前の面に覆われて裏の一覧を動かさなかった 501 の本文の接頭辞。扱いは `scrollHeldPrefix` と同じ(この1回だけ XCUITest へ回す)
    public static let scrollCoveredPrefix = "another view covers the scroll view under the finger"
    /// in-app の swipe が、指で送らないとアプリの状態が追いつかない SwiftUI の一覧(`SwiftUIScrollFinger`)を動かさなかった 501 の本文の接頭辞。
    /// 扱いは `scrollHeldPrefix` と同じ(その一覧だけの事情 = 縦の一覧の送りまで XCUITest へ固定しない)
    public static let scrollNeedsFingerPrefix = "this SwiftUI scroll view needs a real finger"

    /// `ErrorResponse.reason` の値: システムアラートが前面にあって、**撃たずに断った / XCTest が合成せずに諦めた**(422)。
    /// 付くのは届いていないと確定できる要求だけ(XCUITest ランナーの `/tap`。`InterruptionGuard.notDeliveredReason`)——
    /// 入力・ダブルタップ・ドラッグは途中まで届いた可能性が残るので付けない。ホストは登録(iosAlertHandler)で閉じてから撃ち直してよい。
    /// 同期相手: Runner/.../InterruptionGuard.swift・BridgeRouter.swift(`handle`)・CoordinatePinch.swift・
    /// `DriverError.systemAlertBlocked`(BridgeClient.check が写す)
    public static let systemAlertBlockedReason = "system-alert-blocked"

    /// `ErrorResponse.reason` の値: in-app の ref タップが押す前の当たり判定(`.receivedBy`)で**何も押さずに**断った(`TapRequest.handOffWhenHitElsewhere`
    /// のときだけ)= ホストは同じ点へ XCUITest の本物のタッチを送ってよい。同期相手: InAppBridge.swift(`tapByRef`)・`DriverError.realTouchElsewhere`
    public static let realTouchElsewhereReason = "real-touch-elsewhere"

    /// `ErrorResponse.reason` の値: **要求の値だけで撃つ前に断った**(今は in-app の座標の tap が画面の外)。デバイスの状態に
    /// よらず同じ要求は同じ断りになるので、ホストは撃ち直さず、レーンの連続失敗にも数えない(`DriverError.argumentRejected` →
    /// `StepFailureKind.argumentRejected`)。今は in-app の座標の tap が画面の外 / `/pressEnter` が Return の無いキーボード(数字・電話・小数のパッド)の欄。
    /// 同期相手: InAppBridge/Sources/InAppBridge.swift(画面の外の座標・`handlePressEnter`)・BridgeClient.check
    public static let invalidArgumentReason = "invalid-argument"
    /// `ErrorResponse.reason`: 焦点の Flutter の欄のリターンキーが既定(↵ = 改行)で**何も撃たずに**断った 409(`DriverError.returnKeyInsertsLine`。同期相手: InAppBridge.swift `handlePressEnter`)
    public static let returnKeyInsertsLineReason = "return-key-inserts-line"
    /// `ErrorResponse.reason` の値: セッションのアプリのプロセスが居ない(XCUITest の `state == .notRunning`)ので、XCUI に触る前に断った 503。
    /// `state` が `.unknown` の 503 には付けない(居ないと確かめていない)。同期相手: BridgeRouter.swift(`requireLiveApp`)・`DriverError.appNotRunning`
    public static let appNotRunningReason = "app-not-running"

    /// **アラートのボタンのラベルを、ラベルと枠の組で重複を除いて最初の出現の順に並べる**。XCUITest はアラートの各ボタンを
    /// 2 つずつ返す(`alert.buttons` が 4 件・ログ `Element at index 0…3`)ので、そのまま並べると文言のボタンが2回ずつ出た。
    /// 枠も鍵に入れる = 同じラベルの別の位置のボタンは残す。同期相手: Runner/.../InterruptionGuard.swift(読みの1箇所)
    public static func uniqueAlertButtonLabels(_ buttons: [(label: String, frame: FTRect)]) -> [String] {
        var seen = Set<String>()
        return buttons.compactMap { button in
            guard !button.label.isEmpty else { return nil }
            let f = button.frame
            return seen.insert("\(button.label)|\(f.x),\(f.y),\(f.width),\(f.height)").inserted ? button.label : nil
        }
    }

    /// **ホームボタンの iPhone か**(画面の寸法だけで決まる純粋判定)。
    ///
    /// なぜ要るか: ホームボタン機では画面下端から上へのスワイプが**仕様上コントロールセンター**で、
    /// アプリスイッチャーはハードウェアボタンの2度押し。Face ID 機のジェスチャをそのまま撃つと
    /// **黙って別の面が開いたまま ok を返す**(実機 iPhone SE 第3世代で実測。
    /// `ft_navigate appSwitcher` がコントロールセンターを開いていた)。
    ///
    /// **縦横比で判定しない** —— 折りたたみの iPhone Duo(外側 466x678 = 1.46)は Face ID 機と同じ
    /// ホームボタン無し(`HomeButtonType=2`・Dynamic Island あり)なのに、比が SE3(1.78)より小さい。
    /// ホームボタンの iPhone は製造が終わっているので**寸法の表は閉じている**: 320x480(4s)/
    /// 320x568(5s・SE 第1世代・6〜8/SE2/SE3 の拡大表示)/ 375x667(6〜8・SE2/SE3・Plus の拡大表示)/
    /// 414x736(6〜8 Plus)。Face ID 機に同じ寸法は無い(mini は 375x812・拡大表示でも 320x693)。
    /// **iPad は対象外**(表に iPad の寸法が無い)—— Face ID iPad は下端スワイプでスイッチャーが
    /// 開くのでそのままでよく、ホームボタン iPad は未実測なので勝手に挙動を変えない。
    ///
    /// **XCUITest ランナーもこの定義を使う**(BridgeDTO.swift はランナーの入力集合に入っている)。
    /// 2つ目の表を作らないこと
    public static let homeButtonPhoneScreenSizes: [(short: Double, long: Double)] = [
        (320, 480), (320, 568), (375, 667), (414, 736),
    ]

    /// 横向き既定 swipe(XCUITest ランナーの `landscapeDefaultSwipe`)のマージン比。
    /// `Sources/FTCore/ScrollGeometry.swift` の `FTScrollDefaults` の `.search` と同じ値
    /// (スパン0.5・重なり50%)を写したもの——ScrollGeometry.swift はランナーの入力集合に
    /// 無いため定数はここに置く。
    /// 0.25(0.2 でなく)である理由: 横向きの高さは実測 ~390pt で下部バー+セーフエリアが
    /// ~y=341 から始まる。0.2 の始点(y≈312)はそこを ~30pt しかクリアしない
    /// (docs/performance-tuning/:798-801 に、全画面 swipe がタブバー上で始まり 0pt しか
    /// 動かなかった実測が残る)。それでもバーに乗れば動かない——そのときは
    /// host 側の「何も動いていない」判定がそのまま報告する
    public static let defaultSwipeMarginRatio = 0.25

    /// **下部 chrome(タブバー・ツールバー)の上に指を置かないための、画面下端からの最小距離**
    /// (pt/dp)。比だけで決めると窓が低いほど始点が下端へ寄るので、**絶対距離の床**を併せる。
    /// ランナーの `landscapeDefaultSwipe` と host の `ScrollGeometry` が共有する
    /// (ScrollGeometry.swift はランナーの入力集合に無いため定数はここに置く)。
    ///
    /// 根拠: iOS のタブバー 49pt + home indicator のセーフエリア 34pt = 83pt が標準だが、
    /// **アイコン+ラベルのタブバーは実測 80pt** で、下端 20pt のインセットと合わせて
    /// **下端から 100pt** を占める(実機 iPhone 13 横向き 844x390 の実測。
    /// `defaultSwipeMarginRatio` の始点 0.75×390=292.5pt はバーの上端 290pt の内側に落ち、
    /// scrollTo / swipe / scrollFrame 指定のすべてが「nothing moved」で終わった。
    /// 座標ドラッグを 250→60 に変えると同じ画面が 137pt 動く)。
    /// 120 はその 100pt を超える最小の切りのよい値。
    ///
    /// **尽きたとき**(これより高い下部 chrome を持つ画面で動かない)は数字を上げるのではなく、
    /// 木を持っている host 側で実際のバーを測って `scrollFrame` を絞ること —— ランナーは
    /// 木を持たないので、ここは「標準的なバーを外す」以上の約束をしない
    public static let bottomChromeClearance: Double = 120

    /// **SpringBoard の面がアプリを覆っていることの目印**(`GET /systemui/covering`)。
    ///
    /// 実測(実機 iPhone SE3 / iOS 26.6。SpringBoard の木の要素数):
    /// **素の状態 6 件 → コントロールセンター 56 件 → 通知センター 9 件**。
    /// 素の状態にはここに挙げた識別子が**1つも無い**ので、存在そのものが信号になる。
    ///
    /// - `cc-brightness-slider` / `cc-volume-slider`: コントロールセンター(SE3)。`cc-` 接頭辞は
    ///   CC 固有で**ローカライズされない**(同時に出る `mode-おやすみモード` のような
    ///   ローカライズされる名前は使わない)
    /// - `cc-root-folder-view`: コントロールセンターの根。**Simulator(iPhone 17 Pro / iOS 27.0)の CC には
    ///   スライダーが無く**(木は「コントロールを追加」「電源」とこの根だけ)、SE3 では3つとも出る。
    ///   閉じかけの CC に根だけが残る瞬間が SE3 であった(スライダー 0 件・根 hittable)
    /// - `SBCoverSheetWindow`: 通知センター(カバーシート)。ロック画面もこれなので、
    ///   **ロック中もアプリは覆われている**という意味で正しい
    /// - `SBSwitcherWindow`: アプリスイッチャー(タスク一覧)。**アプリは前面と答え続ける**
    ///   (実測: スイッチャー表示中に Safari が foreground:true、木もページのまま)
    ///   ので、ここに無いとライブ操作の前面追従がアプリへ activate を撃ち、
    ///   **開いたスイッチャーが閉じてアプリに戻る**
    ///
    /// **窓 `SBSwitcherWindow:Main` は CC・通知センターが開いていても木に居続け、木の順で最初に来る**
    /// (実測: Simulator は常に isHittable=false・SE3 は平常時 true、CC を開くと false)。
    /// OR 述語の `firstMatch` 1件で判定すると、触れないこの窓が先に当たって `nil` を返し
    /// **CC が覆いと言えなかった**(Simulator 6/6・SE3 5/5)。**目印は `coveringCandidateOrder` の順に1つずつ見る**
    ///
    /// **iOS の版が変わると識別子は変わりうる**。増減させるときは実機で
    /// 「素の状態に出ないこと」と「その面で出ること」の両方を測ること
    public static let systemUICoveringMarkers: [String] = [
        "cc-brightness-slider", "cc-volume-slider", "cc-root-folder-view", "SBCoverSheetWindow", "SBSwitcherWindow",
    ]

    /// 一致した要素の identifier を、覆いの判定で調べる順に並べた添字。**スイッチャーの窓は最後**
    /// (常に木に居て触れる/触れないが状況で変わるので、他の面が先に言えるときは他を採る)。
    /// それ以外は木の順のまま(安定)
    public static func coveringCandidateOrder(identifiers: [String]) -> [Int] {
        let indices = Array(identifiers.indices)
        return indices.filter { !identifiers[$0].hasPrefix(appSwitcherMarkerPrefix) }
            + indices.filter { identifiers[$0].hasPrefix(appSwitcherMarkerPrefix) }
    }
    /// `systemUICoveringMarkers` のうちアプリスイッチャーの窓。**この窓だけは「触れる」では足りず、
    /// 中にカード(`appSwitcherCardPrefix`)が載っているときだけ覆いと見る**(BridgeRouter.handleSystemUICovering。
    /// ホームボタン機はアプリが前面でも窓を isHittable と答える。実測 iPhone SE3)
    public static let appSwitcherMarkerPrefix = "SBSwitcherWindow"
    /// XCUITest でキーボードを載せた窓の目印(この identifier か型 keyboard を中に持つ窓は手前の窓に数えない。
    /// BridgeRouter.overlayWindows)。実測: iPhone 17 Pro / iOS 27.0 で、キーボード表示中に増える2枚の窓の中身が
    /// `inputView` と `SystemInputAssistantView`(+ キー)だった
    /// `Toolbar` は WebView の入力欄に付く前後・完了のバー(キーボードと同じ窓に載る。実測 0,480 402x48)
    public static let keyboardWindowMarkers: Set<String> = ["inputView", "SystemInputAssistantView", "Toolbar"]
    /// スイッチャーのアプリのカードの identifier(`card:<bundle>:sceneID:<bundle>-default`)。
    /// 実測: 開いているとき(iPhone 17 Pro / iOS 27.0 シミュレータ)は縮んだカードが並ぶ
    /// (281×612 が 5 枚)。閉じたあと、Face ID 機・シミュレータの窓には 1 枚も残らないが、
    /// **ホームボタン機(iPhone SE3 / iOS 26)は前面アプリのカードが窓いっぱい(375×667)のまま 1 枚残り、
    /// isHittable も true** —— だから有無では切れず、`appSwitcherCardIsShrunken` で切る
    public static let appSwitcherCardPrefix = "card:"

    /// スイッチャーの窓が**本当に開いている**ことの判定(BridgeRouter.handleSystemUICovering):
    /// カードが窓より縮んでいるときだけ true。窓いっぱいのカードは「前面アプリの面をスイッチャーの窓が
    /// 抱えている」形(ホームボタン機の平常時)で、覆いではない。1pt の許容は端数(SE3 は整数、
    /// シミュレータは 1/3pt 刻み)のため
    public static func appSwitcherCardIsShrunken(cardWidth: Double, cardHeight: Double,
                                                 windowWidth: Double, windowHeight: Double) -> Bool {
        guard cardWidth > 0, cardHeight > 0 else { return false }
        return cardWidth < windowWidth - 1 || cardHeight < windowHeight - 1
    }

    /// `/systemui/tap` が押す枠。横向きで出た権限アラートは、縦へ戻した後もボタンの枠がアラートの下へはみ出す。中心がアラートの外に
    /// 落ちるなら、アラートの中に見えている部分だけを返す(その中心を押せば閉じる)。重ならない・薄すぎる(8pt 未満)なら元の枠
    public static func pressableSystemFrame(_ frame: FTRect, inAlert alert: FTRect) -> FTRect {
        let centreX = frame.x + frame.width / 2, centreY = frame.y + frame.height / 2
        if centreX >= alert.x, centreX <= alert.x + alert.width, centreY >= alert.y, centreY <= alert.y + alert.height { return frame }
        let left = max(frame.x, alert.x), top = max(frame.y, alert.y)
        let width = min(frame.x + frame.width, alert.x + alert.width) - left
        let height = min(frame.y + frame.height, alert.y + alert.height) - top
        guard width >= 8, height >= 8 else { return frame }
        return FTRect(x: left, y: top, width: width, height: height)
    }

    /// **`accessibilityViewIsModal` の view が兄弟の中にあるとき、AX が見せる子の先頭の添字**(その view と、それより手前
    /// = 後ろの兄弟だけが残り、奥の兄弟は AX から外れる。旗付きが複数なら最後のもの)。無ければ nil。
    /// **旗付き以降を全部残す**のは、popover 形式の確認ダイアログが旗付きの暗幕(`_UIPopoverDimmingView`)の**次の兄弟**に
    /// 本体を載せるため(旗付きの1つだけを残すと選択肢が木から消える。実測)。
    /// in-app の木はこれを知らず、確認ダイアログ・全画面カバー・アラート・メニューの背面の要素を木に載せ続けて
    /// exist / tap が XCUITest と逆になった(実測 Simulator iOS 27.0 / E2EX-iOS: 4形とも背面の兄弟
    /// `UITransitionView` / `_UIContextMenuContainerView` が `accessibilityViewIsModal == true`。
    /// 確認ダイアログは popover 形式で hitTest が背面のボタンに当たる = hit view では見分けられない)。
    /// 見えない(hidden / alpha < 0.01)view の旗は数えない(メニューの出入りで alpha 0 の旗付き view が残る)。
    /// `accessibilityElementsHidden` の view の旗も数えない(閉じ始めたメニューの `_UIContextMenuContainerView` は不透明のまま約 1.2 秒
    /// これが true になる。数えると背面を落とし、自分の中身も出ないので木が0要素になる。開いている間は false = iOS 27.3 で実測)
    public static func visibleModalChildStart(isModal: [Bool], isVisible: [Bool]) -> Int? {
        precondition(isModal.count == isVisible.count)
        return isModal.indices.last { isModal[$0] && isVisible[$0] }
    }

    /// in-app の木: 祖先の view(`superview` の連なり。自分は含めない)に隠れた(`isHidden`)か透明(alpha < 0.01)なものがあれば、その要素は
    /// 描かれていないので木に載せない。`accessibilityElements` は祖先を飛ばして子孫を直接返す(UINavigationBar がボタンを直接返す)ので、
    /// 走査が通った view だけを検めると、透明な祖先の下の要素が残る。遷移の途中の前の画面のバーボタン(祖先の alpha が 0)が、新しい画面の
    /// ボタンと同じ位置に重なって手前と読まれ、撃たずに赤になった(標準アプリのリマインダー・Simulator iOS 27.2 で測定)。
    /// 祖先が透明なら子孫は合成されない(UIKit の層の合成)ので、アプリの作りに依らない
    public static func hiddenByAncestor(ancestors: [(hidden: Bool, alpha: Double)]) -> Bool {
        ancestors.contains { $0.hidden || $0.alpha < 0.01 }
    }

    /// 一覧(UITableView / UICollectionView)の子の並べ替え: セル(`isCell`。呼び手は隠れた再利用待ちのセルを含めない =
    /// 最後の枠のまま残り、見えているセルと重なって並べ替えを止める)同士だけを**画面上の位置**(`screenFrames`。上から・同じ高さなら
    /// 左から)の順に並べ、セルが占めていた位置へ戻した添字の列。nil = そのまま(セルが2つ未満・セル同士が1組でも重なる)。
    /// 再利用されたセルは subviews の順が表示の順にならず、`[n]` を書かないセレクタが見えていない行を掴んだ(in-app の木だけ。
    /// XCUITest・Android の木は表示の順)。**画面上の位置で並べる**のは、上下を反転した一覧(チャット)ではセルの枠と画面上の位置が逆だから。
    /// **重なりがあれば並べ替えない** —— 木の順は手前・奥の判定(`PaintOrder`)の代用で、UICollectionView の重なるセル(重ねたカード)は
    /// zIndex の順に並んでいる。セル以外(見出し)の位置も同じ理由で変えない。呼び手は in-app の `InAppSnapshot.cellsInDisplayOrder`
    /// セル同士が「重なる」とみなす重なりの幅・高さの下限(pt)。隣り合うセルは枠の端を 1 物理画素以下で共有する(自己サイズの
    /// セルの小数の枠・3x 画面の 1/3pt)ので、それを重なりに数えない。半 pt を超える重なりは重ねた配置(カード)とみなす
    public static let cellOverlapTolerance: CGFloat = 0.5

    /// `listVisible` = 一覧の見える範囲(画面座標。呼び手は内側の余白 `adjustedContentInset` を除く = 余白の帯に回った行は描かれない)。**その範囲と交わらないセル(見える範囲の上・下に回った再利用待ちでない行)は、
    /// 見えているセルの後ろへ回す** —— UITableView は見える範囲のすぐ外の行もセルとして持ち、位置の順の先頭が見えていない上の行に
    /// なった(`.clickable` が最上段の1〜2行上を撃った = 9周目の探索 ilocal F4)。描かれていないセルは「表示」の順に入らない
    public static func cellDisplayOrder(screenFrames: [CGRect], isCell: [Bool], listVisible: CGRect) -> [Int]? {
        precondition(screenFrames.count == isCell.count)
        let slots = isCell.indices.filter { isCell[$0] }
        guard slots.count > 1 else { return nil }
        for (n, a) in slots.enumerated() {
            for b in slots[(n + 1)...] {
                let overlap = screenFrames[a].intersection(screenFrames[b])
                if overlap.width > cellOverlapTolerance && overlap.height > cellOverlapTolerance { return nil }
            }
        }
        func hidden(_ i: Int) -> Int { screenFrames[i].intersects(listVisible) ? 0 : 1 }
        let ordered = slots.sorted {
            (hidden($0), screenFrames[$0].minY, screenFrames[$0].minX) < (hidden($1), screenFrames[$1].minY, screenFrames[$1].minX)
        }
        var order = Array(isCell.indices)
        for (slot, cell) in zip(slots, ordered) { order[slot] = cell }
        return order
    }

    /// 塗り順(`ElementInfo.z`)を振るとき、兄弟ビューを描く順に並べた添字列。`layer.zPosition` の昇順(負が先 = 奥)で、
    /// 同値は元の順(subviews の順 = 後ろほど手前)を保つ。RN の zIndex は zPosition になる。
    /// 標準の sort は安定を約束しないので添字を第2キーに持つ。呼び手は in-app の `InAppSnapshot.paintOrderTable`
    public static func paintSiblingOrder(zPositions: [Double]) -> [Int] {
        zPositions.indices.sorted { (zPositions[$0], $0) < (zPositions[$1], $1) }
    }

    /// 塗り順の**全か無か**: 要素ごとの通し番号(`nil` = 番号を決められない要素)を受け、
    /// 1つでも nil があれば全要素 nil を返す。ホストの判定(`PaintOrder` / `OcclusionGeometry` 等)は
    /// 「木に z がある = 木全体の塗り順が真値」と読むので、真値のある要素とない要素を混ぜて送らない
    public static func allOrNothingPaintOrder(_ numbers: [Int?]) -> [Int?] {
        numbers.allSatisfy { $0 != nil } ? numbers : Array(repeating: nil, count: numbers.count)
    }

    /// 要素1つの塗り順の番号。UIView ならその番号(`own`)。UIView でない a11y 要素は、`accessibilityContainer` の
    /// UIView が**それ自体も木の要素**のときだけその番号を継ぐ(RN の Text の文字の断片 = 段落のビューと一緒に描かれる。
    /// 実測 E2EY-RN: 文字の要素はほぼ全部この形で、継がないと全か無かで木全体が nil になった)。
    /// 容器が要素でない(SwiftUI のホストのビュー等)なら nil = 全か無かで木全体が nil
    public static func paintNumber(own: Int?, isView: Bool, container: Int?, containerIsElement: Bool) -> Int? {
        if isView { return own }
        return containerIsElement ? container : nil
    }

    /// 下端のホームインジケータの帯(pt)。Face ID iPhone の下端セーフエリアは 34pt。ここを叩くと
    /// 下端ジェスチャの起点に近く、空き領域のタップにならない
    public static let appSwitcherHomeIndicatorStrip = 34.0
    /// 空き領域として使う帯の最小の高さ(pt)。タップ対象の最小サイズの目安(Apple HIG の 44pt)に満たない帯は使わない
    public static let appSwitcherMinEmptyBand = 44.0

    /// 開いているアプリスイッチャーを閉じるためのタップ点 = カード列の下端とホームインジケータの帯の間の
    /// 帯の中央(x は画面中央)。カードの下に空きが無い・帯が `appSwitcherMinEmptyBand` 未満なら nil
    /// (座標を決め打ちで撃たず、呼び手は既存のジェスチャへ倒す)。
    /// BridgeRouter.handleHome が呼ぶ。スイッチャーの空きを叩くとホームへ戻る(iPhone 13 実機)
    public static func appSwitcherEmptyTapPoint(cardFrames: [FTRect], screenWidth: Double,
                                                screenHeight: Double) -> (x: Double, y: Double)? {
        guard screenWidth > 0, screenHeight > 0, !cardFrames.isEmpty else { return nil }
        let cardsBottom = cardFrames.map { $0.y + $0.height }.max() ?? 0
        let bandTop = max(cardsBottom, 0)
        let bandBottom = screenHeight - appSwitcherHomeIndicatorStrip
        guard bandBottom - bandTop >= appSwitcherMinEmptyBand else { return nil }
        return (screenWidth / 2, (bandTop + bandBottom) / 2)
    }

    /// XCUITest ランナーが SpringBoard へのタップを撃たずに断るか(当たらないと分かっている)。
    /// 横向きの SpringBoard は枠を縦の座標系のまま返すので座標は空振りし、要素で叩いても XCTest が
    /// 「遮られている」と諦める(自アプリは枠とタップの座標系が揃うので対象外)。
    /// BridgeRouter.handleTap / handleSystemUITap が呼ぶ。条件を広げると他経路の挙動が変わる
    public static func springBoardTapWouldMiss(bundleID: String?, isLandscape: Bool) -> Bool {
        isLandscape && bundleID == "com.apple.springboard"
    }

    public static func isHomeButtonPhoneScreen(width: Double, height: Double) -> Bool {
        let shortSide = min(width, height)
        let longSide = max(width, height)
        // 枠は pt の浮動小数で来る(XCUITest の frame)ので 0.5pt まで許す
        return homeButtonPhoneScreenSizes.contains {
            abs($0.short - shortSide) < 0.5 && abs($0.long - longSide) < 0.5
        }
    }

    /// 無通信 TTL の既定値(秒)。この時間リクエストが無いブリッジは自主終了する。
    /// 同期相手: AndroidRunner/src/com/example/ftbridge/BridgeInstrumentation.java の
    /// TTL_DEFAULT_SECONDS(AndroidBridgeVersionSyncTests が不一致を検出)
    public static let bridgeTTLSecondsDefault = 7200

    /// FT_BRIDGE_TTL(秒)の唯一の解釈者。0 = 無効(無期限)、未設定・空・非整数・負 = 既定値。
    /// Java 側 BridgeInstrumentation.parseTTL も同じ規則
    public static func resolvedBridgeTTLSeconds(_ raw: String?) -> Int {
        guard let raw, let value = Int(raw), value >= 0 else { return bridgeTTLSecondsDefault }
        return value
    }

    // MARK: - LAN トークン認証(実機バインド時のみ要求)
    //
    // 不変条件: 「.fleetest/bridge-<port>.endpoint が在る」⟺「非ループバック(実機 LAN)」⟺
    // 「FT_BIND_ALL=1」⟺「トークンが要る」。この一致を壊さないこと。
    /// 実機だけ全インターフェースに bind する環境変数(ホスト側が注入起動で渡す。値 "1")。同期相手:
    /// Runner の BridgeHTTPServer / InAppBridge の InAppHTTPServer(どちらも生文字列で読む = 別モジュール)
    public static let bindAllEnvKey = "FT_BIND_ALL"
    // 同期相手: Runner/FleetestRunnerUITests/BridgeHTTPServer.swift(要求側)⇄
    // Sources/FTBridgeClient/BridgeLauncher.swift(注入)⇄
    // Sources/FTBridgeClient/BridgeClient.swift・Sources/fleetest-devicepoll/main.swift(送信側)

    /// xctestrun へ注入する env の鍵。ランナーはこれを読んで要求トークンとする
    public static let bridgeTokenEnvKey = "FT_BRIDGE_TOKEN"
    /// トークンを運ぶ HTTP ヘッダ名
    public static let bridgeTokenHeader = "X-FT-Token"
    /// `X-FT-Settle: 0` = このリクエストの操作後の待ち(画面の整定待ち)を全部飛ばす。無ければ従来どおり整定する。
    /// BridgeClient が `SettleOverride.skip` の間だけ全リクエストに載せる。読み手は3つ: XCUITest ランナー(BridgeRouter)・
    /// in-app ブリッジ(InAppHTTPServer)・Android ブリッジ(BridgeHttpServer.java = 文字列を複製。同期相手)。
    /// 検証の待ち(回転到達・ホーム到達・打鍵の読み戻し・前面待ち)と操作前の待ちは飛ばさない
    public static let settleHeader = "X-FT-Settle"
    /// タップ・ダブルタップ・長押しの直前に「木が変わっていない」を待つ秒数(`StableBeforeTouch`)。
    /// BridgeClient が全リクエストに載せ、読むのは XCUITest ランナーだけ(in-app・Android は無視する)
    public static let stableBeforeTouchHeader = "X-FT-Stable-Before-Touch"
    /// `1` なら、ランナーはそれまでの木の履歴を捨て、撃つ前の読みから数え直す(`StableBeforeTouchOverride.ignoreEarlierReads`)
    public static let stableBeforeTouchFreshHeader = "X-FT-Stable-Before-Touch-Fresh"

    /// 暗号論的乱数 32 バイトを16進(64文字)にしたもの
    public static func makeBridgeToken() -> String {
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: 32)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255, using: &generator) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// トークンを要求するか。判定を1箇所に置くための薄いラッパー(現状は bindAll と同義 ——
    /// 「非ループバック ⟺ トークン要」の不変条件そのもの)
    public static func bridgeTokenRequired(bindAll: Bool) -> Bool { bindAll }

    /// **定数時間比較**。長さの違いを含め早期 return せず、タイミングでトークンの手掛かりを
    /// 与えない(LAN 上の総当たりが唯一の攻撃経路であるヘッダ照合のため)
    public static func bridgeTokenMatches(expected: String, provided: String?) -> Bool {
        // 空の expected は「未設定」であって「何もかも一致」ではない。start() は空トークンでの
        // 起動そのものを拒む(fail closed)が、ここでも二重に塞ぐ
        guard let provided, !expected.isEmpty else { return false }
        let expectedBytes = Array(expected.utf8)
        let providedBytes = Array(provided.utf8)
        var diff: UInt8 = expectedBytes.count == providedBytes.count ? 0 : 1
        let length = max(expectedBytes.count, providedBytes.count)
        for i in 0..<length {
            let a = i < expectedBytes.count ? expectedBytes[i] : 0
            let b = i < providedBytes.count ? providedBytes[i] : 0
            diff |= a ^ b
        }
        return diff == 0
    }

    /// ブラウザが送った要求を断る(nil = 通す)。ループバックの待受に認証は無いので、閲覧中のページが
    /// `http://127.0.0.1:<port>` へ送る要求(応答を読まない POST でも操作は届く)と DNS リバインディング
    /// (ホスト名を 127.0.0.1 に向け直して応答まで読む)をここで止める。正規の呼び手(URLSession・
    /// ブリッジの Java・curl)は `Origin` も `Sec-Fetch-Site` も付けない。`Sec-Fetch-Site: none` は
    /// 人がアドレス欄に打った要求なので通す。`requireLoopbackHost` はトークンの無い待受だけ true
    /// (LAN の実機は Host が端末の IP になり、そちらはトークンが守る)。Host の無い要求は通す
    /// (ブラウザは必ず付ける)。**同期相手: AndroidRunner の BridgeHttpServer.browserRequestRefusal**
    /// (`BridgeBrowserGuardJavaSyncTests`)
    public static func browserRequestRefusal(origin: String?, secFetchSite: String?, host: String?,
                                             requireLoopbackHost: Bool) -> String? {
        if origin != nil { return "requests from a web page are not accepted (Origin header)" }
        if let site = secFetchSite,
           site.trimmingCharacters(in: .whitespaces).lowercased() != "none" {
            return "requests from a web page are not accepted (Sec-Fetch-Site: \(site))"
        }
        guard requireLoopbackHost, let host else { return nil }
        let name = loopbackHostName(host)
        guard browserGuardLoopbackHosts.contains(name) else {
            return "requests must address the loopback interface (Host: \(host))"
        }
        return nil
    }

    /// Host ヘッダから名前だけを取る(`[::1]:8123` → `::1`・`127.0.0.1:8123` → `127.0.0.1`)。小文字
    static func loopbackHostName(_ host: String) -> String {
        let trimmed = host.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") {
            return String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
        }
        // コロンが2つ以上 = 括弧なしの IPv6(ポート無し)
        if trimmed.filter({ $0 == ":" }).count > 1 { return trimmed }
        return trimmed.split(separator: ":", maxSplits: 1).first.map(String.init) ?? trimmed
    }

    public static let browserGuardLoopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1"]

    /// press/drag/swipe/pinch が iOS で XCTest に合成させる時間の**既定**上限(秒)。Android の
    /// 注入丸め(10 秒)と同じ値。**唯一の定義元**(`ArgumentBounds.numeric` の
    /// holdSeconds/durationSeconds/duration/press はこれを既定として参照する)。
    /// コマンドの `maxGestureSeconds:` 引数で1コマンドだけ `gestureSecondsCeiling` まで上書きできる
    /// (ユーザー決定)。根拠は `gestureSecondsCeiling` のコメント参照
    public static let defaultMaxGestureSeconds: Double = 10

    /// `maxGestureSeconds:` で上書きできる**絶対上限**(秒)。ランナー(iOS)と Android の注入層が
    /// 最後の砦として断るのもこの値 —— ホスト側(StepExecutor / ArgumentBounds)の門をどちらも
    /// 通らない経路(DSL からランナーへ直接・ライブ操作)が残っていても、ここで必ず止まる。
    /// 根拠: これを超えて素通しすると、シミュレータ内の testmanagerd が合成タッチ列
    /// (RCPSyntheticEventStream)を作り続けて約15MB/秒で肥大化する(実測: press
    /// duration=1e9 でランナーは3秒で ok を返すが testmanagerd は残り続け、数時間で170〜280GB。
    /// 止めるには testmanagerd 自体を kill するしかない。→ MN-49.1)
    public static let gestureSecondsCeiling: Double = 60

    /// waitForSettle で比べる範囲を各辺この割合だけ内側へ削る(100×200 → 内側 80×160)。縁で止まった後も変わり続ける
    /// もの(スクロールバー・インジケータのフェード = 停止の約 0.3〜1.5 秒後、画面全体ならステータスバー・ホームインジケータ)を
    /// 拾わないため。同期相手: AndroidRunner/…/BridgeRouter.java の WAIT_FOR_SETTLE_REGION_INSET(XCUITest ランナーは FTCore を共有)
    public static let waitForSettleRegionInsetRatio = 0.1
    /// `waitForSettleRegionInsetRatio` を適用した比較範囲
    public static func waitForSettleCompareRect(_ region: FTRect) -> FTRect {
        let dx = region.width * waitForSettleRegionInsetRatio
        let dy = region.height * waitForSettleRegionInsetRatio
        return FTRect(x: region.x + dx, y: region.y + dy, width: region.width - 2 * dx, height: region.height - 2 * dy)
    }
    /// 要素を範囲にした waitForSettle で送る範囲。文字だけの要素は、削った後がちょうど枠になるよう先に広げる ——
    /// 縁のインジケータを持たず、最後の桁は枠の右端の数 pt にしか無い(実測: `ticker=85` の比較範囲に入る桁は幅 2pt)
    public static func waitForSettleRegion(for element: ElementInfo) -> FTRect {
        let f = element.frame
        guard ElementInfo.normalizedType(element.type) == "staticText" else { return f }
        let grow = waitForSettleRegionInsetRatio / (1 - 2 * waitForSettleRegionInsetRatio)
        return FTRect(x: f.x - f.width * grow, y: f.y - f.height * grow,
                      width: f.width * (1 + 2 * grow), height: f.height * (1 + 2 * grow))
    }
    /// waitForSettle の静止の窓の受け付け範囲(ms)。ホストの門(DSL・ft_batch)とブリッジの両方がこの範囲で断る/丸める。
    /// 下限 = 撮影の間隔(Simulator 約 100ms)より短い窓は判定にならない・上限 = 窓は「止まった」の基準で待ちの上限ではない
    public static let waitForSettleQuietRangeMs = 100...5_000
    /// waitForSettle の待ちの上限の受け付け範囲(ms)。上限はジェスチャの絶対上限と同じ 60 秒(撮影を続ける時間の天井)
    public static let waitForSettleTimeoutRangeMs = 0...60_000

    /// `/gesture` の指の本数の上限。**装置の上限ではなく操作の意味から決めた値**(片手の指の本数。
    /// 6本以上を要する UI は無い)。ホストの門(`TouchGesture.validate`)と XCUITest ランナーの
    /// 最後の砦が共有する。Android(Java)は写しを持ち、`GestureLimitsSyncTests` が一致を固定する
    public static let gestureMaxFingers = 5

    /// `/gesture` の1本の指に置ける点の上限。根拠: Android の注入器は 16ms 刻みで再生するので、
    /// 既定の上限 10 秒では 10 / 0.016 = 625 刻み。これより細かい点は再生で間引かれて意味を持たない
    /// (`maxGestureSeconds:` で延ばしたときも点の数はこの値で縛る = 要求の大きさを抑える)
    public static let gestureMaxPointsPerFinger = 625

    /// ジェスチャの見積もり所要(秒)が `cap` を超えるか、非有限・負か。
    /// **XCUITest ランナーが合成タッチを送る前に呼ぶ**(BridgeRouter の press/drag/swipe/pinch。
    /// `cap` は常に `gestureSecondsCeiling` を渡す —— ランナーは要求ごとの上書き値を受け取らず、
    /// 方針の判定(既定 10 秒・上書き上限 60 秒)はホスト側(StepExecutor / ArgumentBounds)が持つ。
    /// ランナー自身が断るのは、DSL からランナーへ直接届く経路がホストの門を通らないため)。
    /// **cap が `gestureSecondsCeiling` 未満のときだけ**「`maxGestureSeconds:` で上書きできる」と
    /// 案内する(ちょうど絶対上限のときはもう上げようが無い)。違反なら英語の文言、OK なら nil
    public static func gestureDurationViolation(_ what: String, seconds: Double, cap: Double) -> String? {
        gestureSecondsViolation(subject: "\(what) duration", seconds: seconds, cap: cap)
    }

    /// 同じ判定を**利用者が渡した引数の名前**で言う版(MCP・ライブ操作・DSL = ホスト側の門)。
    /// `subject` は文言の主語そのもの(`holdSeconds` / `holdSeconds of tap` 等)。
    /// 引数名に " duration" を足すと「holdSeconds duration」になるので `gestureDurationViolation` と分ける
    public static func gestureSecondsViolation(subject: String, seconds: Double, cap: Double) -> String? {
        guard seconds.isFinite, seconds >= 0 else {
            return "\(subject) must be a finite, non-negative number of seconds"
                + " (got \(gestureSecondsFormat(seconds)))"
        }
        guard seconds <= cap else {
            let base = "\(subject) must be \(gestureSecondsFormat(cap)) seconds or"
                + " less (got \(gestureSecondsFormat(seconds)))"
            guard cap < gestureSecondsCeiling else { return base }
            return base + "; pass maxGestureSeconds: (up to \(gestureSecondsFormat(gestureSecondsCeiling)))"
                + " to allow longer"
        }
        return nil
    }

    /// `maxGestureSeconds:` の上書き値そのものの検査(非有限・0以下・`gestureSecondsCeiling` 超を断る)。
    /// **唯一の定義元**(`ArgumentBounds` の入口・DSL の StepExecutor 入口が両方これを呼ぶ)
    public static func maxGestureSecondsViolation(_ value: Double) -> String? {
        guard value.isFinite, value > 0 else {
            return "maxGestureSeconds must be a finite, positive number of seconds"
                + " (got \(gestureSecondsFormat(value)))"
        }
        guard value <= gestureSecondsCeiling else {
            return "maxGestureSeconds must be \(gestureSecondsFormat(gestureSecondsCeiling))"
                + " seconds or less (got \(gestureSecondsFormat(value)))"
        }
        return nil
    }

    /// "got 10" であって "got 10.0" ではなく、桁外れの値でも `Int` へ変換して trap しない
    /// (`ArgumentBounds.format` と同種だが独立: あちらは値域違反、こちらは秒数の見積もり)
    private static func gestureSecondsFormat(_ value: Double) -> String {
        String(format: "%g", value)
    }
}

/// CGRect の代わりに使うプラットフォーム非依存の矩形(エンコード形式を固定する)
public struct FTRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }

    /// inner の中心がこの矩形の内側にあるか(1px の丸めに強い中心点判定)。
    /// システムアラートの「そのアラートに属するボタンか」の絞り込みに使う
    public func contains(_ inner: FTRect) -> Bool {
        inner.centerX >= x && inner.centerX <= x + width
            && inner.centerY >= y && inner.centerY <= y + height
    }
}

public struct StatusResponse: Codable, Sendable {
    public var ready: Bool
    public var device: String
    public var osVersion: String
    public var sessionBundleID: String?
    /// ブリッジの種類("inapp" / "xcuitest")。inapp-boost モードでは同一デバイス(UDID)に2本のブリッジが
    /// 共存するので、ホストがどちらかを /status で区別するために使う。nil = 不明。
    public var bridge: String?
    /// BridgeAPI.bridgeProtocolVersion。旧ブリッジは返さない → nil 許容(=旧版扱い)。
    public var protocolVersion: Int?
    /// このブリッジが載っているシミュレータの UDID(`SIMULATOR_UDID`)。ツールをポートではなく udid で指すための申告
    /// (ft_list_devices は udid と port を両方出すが、操作系は port しか受けず、port から udid を確定できなかった)。
    /// **実機とシミュレータ以外では nil**。追加 optional のみなので単独なら版は不要だが 61 に相乗りさせている
    public var udid: String?
    /// UIApplication.applicationState の文字列化("active"/"inactive"/"background")。
    /// inapp 専用診断(背面 suspend でハングしていないかの申告)。xcuitest ブリッジは返さない → nil 許容。
    public var applicationState: String?
    /// in-app ブリッジが自己申告する UI フレームワーク(AppUIFramework の rawValue。規則は UIFrameworkMarkers)。
    /// xcuitest/Android ブリッジは返さない → nil 許容。**直接読まない** —— AppUIFrameworkQuery.bridgeReport(_:about:)
    /// を通す(申告は注入先アプリのもの)
    public var uiFramework: String?
    /// **最後に画面が進んでからの秒数**(iOS=CADisplayLink / Android=Choreographer の tick)。
    /// **ホストは凍結判定に使わない。採り直さないこと** —— 本物の wedge でも拍動は回り続ける(測っているのは
    /// 「vsync を要求しているか」で「表示が進んだか」ではない。反証の実測は docs/verification/)。計器の撤去は
    /// 版上げを伴うので次のブリッジ変更に便乗する。持たない・旧ブリッジは nil。通信の `idleSeconds`(下)とは別物
    public var displayIdleSeconds: Double?
    /// Android ブリッジ APK の versionCode(BridgeRouter.java handleStatus)。稼働中の旧ブリッジを
    /// probe 時に検知して自動更新するために使う。iOS ブリッジ・旧 Android ブリッジは返さない → nil 許容。
    public var bridgeVersionCode: Int?
    /// xcuitest ランナーが quiescence 待ちの swizzle(飛ばす・上限を縮める)の導入に成功したか(QuiescenceWait.swift)。
    /// 旧ランナー・他ブリッジは返さない → nil 許容(=非対応)
    public var quiescenceControlAvailable: Bool?
    /// このブリッジが**この対象アプリでは実行できない**アクション名(FlowStep.action と同じ語:
    /// "swipe" / "press" 等)。ホストはこれを見て代替ドライバへ回す/明示的に失敗させる。
    /// 「compose なら swipe 不可」のような知識をホストへ散らかさず、ブリッジ側に集約する申告。返さない実装は nil(=制約なし)。
    public var unsupportedActions: [String]?
    /// 起動元リポジトリのルートパス(iOS=FT_OWNER_REPO / Android=-e owner)。doctor の刈り取りが依存
    /// (パスが実在しなければ確定ゾンビとして自動停止)。旧ブリッジは nil(=起動元不明・報告のみ)
    public var ownerRepo: String?
    /// ランナープロセスの pid(iOS のみ。ホスト上のプロセスなので doctor が直接停止できる)。
    /// Android は device 内 pid になり意味が違うため返さない
    public var ownerPid: Int?
    /// このリクエストの直前の無通信秒数(「いつから放置されていたか」の診断用)
    public var idleSeconds: Double?
    /// 所要内訳ログ(tapTiming/settleTiming/reqTiming)が有効な状態で起動しているか。
    /// **起動時にしか切り替わらない**ので、ホストは希望状態と食い違うときブリッジを起動し直す
    /// (Android: AndroidBridge.startBridge)。返さない実装は nil(=off とみなす)
    public var timingEnabled: Bool?
    /// Current device orientation. **Only the 2 iOS bridges populate this** (used by the host to
    /// capture the pre-rotation orientation before the first rotate, for scenario-end restore).
    /// Android's orientation is read via adb host-side (AndroidDriver), not through this field.
    /// Omitted by old bridges and by bridges that can't currently determine it → nil = unknown.
    public var orientation: FTOrientation?
    /// 内蔵画面が2枚以上ある Simulator(折りたたみの iPhone Duo)の XCUITest ランナーだけ true。**true のとき
    /// `/screenshot` は `display=<表示中の displayId>` を要求する**(ランナーはどちらが表示中か確かに言えず、主画面を撮ると
    /// 開いている間は外側の絵になる。Runner/.../DisplayRouting.swift)。他は nil(= 1枚)
    public var multiDisplay: Bool?
    /// 端末の外観("light"/"dark")。in-app だけ(画面の trait = アプリの overrideUserInterfaceStyle に左右されない)。省く = 読んでいない
    public var screenAppearance: String?
    /// アプリが受け取っている文字サイズ(`preferredContentSizeCategory.rawValue`)。in-app だけ。省く = 読んでいない
    public var contentSizeCategory: String?
    /// XCUITest ランナーだけ。`POST /renderer` が使う XCTest の非公開属性の問い合わせが直近で通ったか
    /// (true = 要素の本当のクラス名が取れた / false = 取れなかった = Xcode の版で変わった等)。nil = まだ問い合わせていない
    public var elementClassQuery: Bool?

    public init(ready: Bool, device: String, osVersion: String, sessionBundleID: String?,
                bridge: String? = nil, protocolVersion: Int? = nil, applicationState: String? = nil,
                uiFramework: String? = nil, displayIdleSeconds: Double? = nil,
                bridgeVersionCode: Int? = nil,
                quiescenceControlAvailable: Bool? = nil, unsupportedActions: [String]? = nil,
                ownerRepo: String? = nil, ownerPid: Int? = nil, idleSeconds: Double? = nil,
                timingEnabled: Bool? = nil, udid: String? = nil,
                orientation: FTOrientation? = nil, multiDisplay: Bool? = nil, screenAppearance: String? = nil, contentSizeCategory: String? = nil,
                elementClassQuery: Bool? = nil) {
        self.ready = ready
        self.device = device
        self.osVersion = osVersion
        self.sessionBundleID = sessionBundleID
        self.bridge = bridge
        self.protocolVersion = protocolVersion
        self.applicationState = applicationState
        self.uiFramework = uiFramework
        self.displayIdleSeconds = displayIdleSeconds
        self.bridgeVersionCode = bridgeVersionCode
        self.quiescenceControlAvailable = quiescenceControlAvailable
        self.unsupportedActions = unsupportedActions
        self.ownerRepo = ownerRepo
        self.ownerPid = ownerPid
        self.idleSeconds = idleSeconds
        self.timingEnabled = timingEnabled
        self.udid = udid
        self.orientation = orientation
        self.multiDisplay = multiDisplay
        self.screenAppearance = screenAppearance
        self.contentSizeCategory = contentSizeCategory
        self.elementClassQuery = elementClassQuery
    }
}

/// POST /home(XCUITest ランナー)。`bundleID` = 対象アプリ。inapp-boost の DSL ではランナーのセッションが無い(`app` が nil)ので、
/// ホームジェスチャを遮ったアラートが対象アプリ自身のものかを、この bundle ID の XCUIApplication で読む。
/// 呼び手が対象を持たない(SystemUIDriver)ときは nil = 従来の判定(セッションのアプリだけ)
public struct HomeRequest: Codable, Sendable {
    public var bundleID: String?
    public init(bundleID: String? = nil) { self.bundleID = bundleID }
}

public struct LaunchRequest: Codable {
    public var bundleID: String
    /// true なら XCUIApplication.activate()(起動中は状態保持で前面化、未起動なら起動)。
    /// nil/false は launch(再起動)する。旧ランナーは本フィールドを無視して launch する。
    public var activate: Bool?
    /// true ならプロキシ接続のみ(XCUIApplication を生成・保持するだけで launch/activate を呼ばない。
    /// simctl で起動済みのアプリに使う=FastLaunchDriver)。activate より優先。
    /// 旧ランナーは無視して launch する(追加 optional のため版は据え置き)
    public var attachOnly: Bool?
    public init(bundleID: String, activate: Bool? = nil, attachOnly: Bool? = nil) {
        self.bundleID = bundleID
        self.activate = activate
        self.attachOnly = attachOnly
    }
}

/// アクセシビリティツリーの1要素(ランナー側でフィルタ済み)
public struct ElementInfo: Codable, Sendable {
    /// set-of-mark 参照番号(スナップショット毎に振り直す)
    public var ref: Int
    /// 型名。**ホスト側では常に先頭小文字**(`button` / `staticText`)。
    /// ブリッジは歴史的経緯で `Button` を送ってくるので、デコード時に normalizedType で畳む。
    /// セレクタ記法 `.button` と、スナップショット表示・生成コードの型名を一致させるための唯一の変換点
    /// (3ブリッジの wire 形式は変えない = APK versionCode もプロトコル版も上げなくてよい)。
    public var type: String
    public var identifier: String?
    public var label: String?
    public var value: String?
    public var placeholder: String?
    public var enabled: Bool
    /// チェック状態の生の申告(true のときだけ送る = 省略は「オフ、または状態を持たない要素」)。
    /// 取得元は iOS=`isSelected` / Android=`isChecked || isSelected`。**直接読まない** ——
    /// value に載ったオフ/mixed と合わせて判定する `CheckStateReading` を通す
    public var checked: Bool?
    public var frame: FTRect
    public var depth: Int
    /// **DOM から読んだ Web コンテンツか**(true のときだけ送る)。in-app ブリッジが WKWebView の
    /// 中身を読めたときに立てる。ホストは「in-app で中身が読めているか」をこれで判定する
    /// (幾何で判定すると WebView と同じ矩形を持つ interop 容器を中身と誤認する実害があった)
    public var web: Bool?
    /// **Web の文の一部だけを写した要素**(太字・`<br>` の1行。true のときだけ送る)。同じ文字は文の全体にも載っている =
    /// 選ぶ・数える側は、ほかに一致があれば外す(`LocatorResolver.droppingSentenceParts`)
    public var sentencePart: Bool?
    /// **スクロールできる容器か**(true のときだけ送る = checked/web と同じ省略規約)。
    /// 取得元: Android=`AccessibilityNodeInfo.isScrollable` / iOS xcuitest=要素の型
    /// (scrollView / table / collectionView)/ iOS in-app=`UIScrollView` かどうか。
    /// **Compose/Flutter の in-app では申告できない**(自前描画で UIScrollView を持たず、
    /// AX の scroll 可否は**呼ぶと実際にスクロールしてしまう**ので非破壊に判定できない)。
    /// だから「false = スクロールできない」と読んではいけない —— 使ってよいのは
    /// **true を見つけたときだけ**(scrollFrame の指定が空振りかの判定に使う)
    public var scrollable: Bool?
    /// **入力フォーカスを持つか**(true のときだけ送る = checked/web と同じ省略規約)。
    /// clearInput(ref なし)の事後検証(StepExecutor)が、クリア前後のスナップショットで
    /// 同一要素を突き合わせるための唯一の手がかり。取得元: iOS xcuitest=`hasKeyboardFocus` /
    /// iOS in-app=`isFirstResponder` / Android=`AccessibilityNodeInfo.isFocused`
    public var focused: Bool?
    /// **塗り順**(0 起点の通し番号。大きいほど手前)。nil = ブリッジが申告しない
    /// (iOS の XCUITest には描画順を読む API が無い。in-app は木の全要素が UIView のとき=UIKit と RN だけ
    /// ビュー階層の前順 + zPosition で送り、1つでも UIView でない要素(SwiftUI / Compose / Flutter / WebView の DOM)が
    /// 混じれば全要素 nil = 全か無か。`BridgeAPI.allOrNothingPaintOrder`)。
    ///
    /// **preorder は描画順ではない**ので、遮蔽の判定にツリー順を代理で使うと裏返る ——
    /// Google マップは地図の FAB をシートより後に出すが、描画はシートが手前で、
    /// 「シートの裏の要素」を無警告でタップして別アプリを起動していた(実測)。
    ///
    /// **ホストでは合成できないのでブリッジが1本の整数にして送る**: 出力ツリーは中間ノードを
    /// 間引くため、2要素の共通祖先が木に残っておらず、段ごとの `getDrawingOrder` を
    /// 突き合わせられない(実測: `#mylocation_button` の祖先鎖は3段で、シート側と1つも共有が無い)。
    /// 生成は SnapshotBuilder.assignPaintOrder。**nil のときは ref 順へ落ちる**
    public var z: Int?

    /// スライダー/プログレスの**取り得る範囲**(`"0-100"`)。nil = 範囲を持たない要素・申告なし。現在値は `value`。**パーセントへ正規化しない**
    /// (0..10 で current=3 を "30%" と言うと生値を読みたい側に嘘に近い)。取得元: Android=`getRangeInfo`。**iOS はまだ出さない**(value が `"50%"`)
    public var range: String?

    /// **その要素を実装しているクラス名**(XCUITest ランナーだけが出す。in-app / Android は nil)。
    /// 取得元は XCTest の非公開辞書 `XCElementSnapshot.additionalAttributes` の属性番号 5004
    /// (反射で確認。根の snapshot から children を辿るだけで全要素に付き、追加の往復は無い)。
    /// 値はフレームワーク名ではない —— Compose / Flutter の要素は `UIAccessibilityElement`(自前描画の上の
    /// a11y 要素)、React Native は `UIView`、SwiftUI は `NSObject`、UIKit は実クラス名。読み手は
    /// `AccessibilityClassHint`(空打ちの第3段)だけ。**非公開属性なので取れなければ nil = 不明**。
    /// 追加 optional フィールドのみなので bridgeProtocolVersion は据え置き(webViewPath と同じ方針)
    public var axClass: String?

    /// **scrollable な容器がこの瞬間に動かせる方向**(非scrollableは省略)。**Android だけが埋める**(action 一覧の
    /// `ACTION_SCROLL_BACKWARD`/`FORWARD`/`UP`/`DOWN`/`LEFT`/`RIGHT` のうち持つものの名前。空配列 = 今はどちらへも動けない・nil = 非scrollable か申告なし)。
    /// **iOS の2ブリッジは送らない**ので **nil を「まだ動かせる」と読まない**(使うのは値があるときだけ = `ScrollActionAvailability`)。
    /// 追加 optional なので iOS の bridgeProtocolVersion は据え置き(Android は AndroidBridge.expectedBridgeVersionCode を上げる)
    public var scrollActions: [String]?

    /// scrollable な容器の軸(`"vertical"` / `"horizontal"`)。Android ブリッジだけが送る(`BridgeRouter.snapshotScrollAxis`)。省略 = 申告なし(軸が分からない)。Android だけの省略可の欄なので iOS の bridgeProtocolVersion は据え置き(stateActions・activeWindowFrame も同じ)
    public var scrollAxis: String?

    /// ノードが持つ状態系アクション(`expand` / `collapse` / `dismiss` のうち実際に持つもの)。Android ブリッジだけが送り、1つも無ければ省略 = 申告なし
    public var stateActions: [String]?

    /// **アクティブウィンドウより手前の別ウィンドウ(ポップアップ)から集めた要素か**(true のときだけ送る)。Android は木の根が
    /// アクティブウィンドウ1枚なので、フォーカスを取らないポップアップ(ExposedDropdownMenu の選択肢・`PopupWindow` 等)を
    /// SnapshotBuilder が `overlayWindowFrames` と同じ手前判定(layer)+ 同じ package で集めて末尾に足す。iOS は XCUITest が手前の別 UIWindow の要素に付ける
    /// (in-app は送らない)。**この要素自身は `OverlayWindowOcclusion` の遮蔽対象にしない**(覆いではなくオーバーレイの中身)
    public var inOverlayWindow: Bool?

    /// **押せるノードか**(`AccessibilityNodeInfo.isClickable`。true のときだけ送る)。**Android だけが埋める** —— `setOnClickListener` を付けた
    /// TextView は `staticText` に写り型では押せると言えない。`TapTargetGeometry.isOperableCover` が押せる覆いとして扱う。iOS は送らないので nil を「押せない」と読まない
    public var clickable: Bool?

    /// **木に出した祖先の数**(出さなかった入れ物を数えない深さ。根 = 0)。in-app・XCUITest・Android のブリッジが全要素に送る。
    /// XCUITest は Flutter の容器(先頭の子が容器自身で、中身はその後ろの兄弟。木に出ない)を、属性 5004(`UIAccessibilityElement` と返す)でなく
    /// `XC_kAXXCAttributeElementType` の本当のクラス名で見分ける(`SemanticsContainerChildren`)。
    /// `depth` は元の木の深さで、名前も id も無い入れ物を木に出さなくても詰めない —— そのため葉の直後に並ぶ
    /// 「出さなかった兄弟の入れ物」の中身が depth の上では葉の子孫に見える(Flutter の文字を容器にした
    /// `>>` が隣の一覧のカードを押して ✅)。スコープの子孫(`LocatorResolver.scopeDescendants`)はこちらで引く。
    /// `depth` は同じ深さの兄弟の照合(`ContainerGeometry` 等)が使うので変えない。
    /// nil = ホストで組んだ木(固定コーパス・テストの木)で申告が無い。木に1つでも nil があれば `depth` で引く
    public var keptDepth: Int?

    /// **ラベルの出どころ**。`"desc"` = ラベルが `contentDescription` から来て、`text` は空だった
    /// (**Android だけが、その形のときだけ送る**。省略 = 描かれた文字から来た・iOS・旧形式)。
    /// 読み上げ用の説明は画面に描かれないことがある(電卓の空の数式欄の `No formula`・アイコンのボタンの名前)ので、
    /// 可視性検証が描かれた文字を求めてよいかの材料(`DescriptionOnlyLabel`)。
    /// **Flutter は描く文字も説明にだけ入れる**ので、`"desc"` だけでは「描かれない」と言えない(判定側がフレームワークで分ける)。
    /// 追加 optional フィールド(省略に「desc ではない」の意味がある)なので bridgeProtocolVersion は据え置き
    /// (Android は AndroidBridge.expectedBridgeVersionCode を上げる)
    public var labelSource: String?

    /// **要素の出どころの申告**(Android ブリッジだけが送る。省略 = 測っていない・iOS・旧ブリッジ = DR-75 の省略)。
    /// `"view"`(実体の View)/ `"compose"` / `"web"` / `"virtual"`(Flutter・独自エンジン等の仮想ノード)。
    /// 取得元は `AccessibilityNodeInfo.getSourceNodeId`(隠し API の反射。取れない端末は全要素で省略)。
    /// **既存の `web`(in-app が DOM から作った要素)とは別物**。知らない値は読み手が nil 扱いにする。
    /// 追加 optional フィールドなので bridgeProtocolVersion は据え置き(labelSource と同じ方針。
    /// Android は AndroidBridge.expectedBridgeVersionCode を上げる)。DR-230
    public var renderer: String?

    /// 仮想ノードの、最も近い実体の祖先(`renderer == "view"`)の `z`。**同じ1枚の木の中でだけ比べてよい**
    /// (z は撮るたびに振り直す)。実体の祖先が無い・実体のノード自身は省略
    public var renderHost: Int?

    /// **ボタンがタイトルとして実際に描いている文字**(iOS の in-app ブリッジだけが、UIKit の `UIButton` の `titleLabel` と
    /// RN のボタン配下の表示中の文字から、読めたときだけ送る。省略 = 測っていない: SwiftUI・CMP・Flutter・xcuitest・Android・アイコンだけのボタン)。
    /// ボタンの a11y ラベルは説明文のことがあり描かれた文字と限らないので、可視性検証がボタンを対象に入れてよいかの材料
    /// (`OcclusionEligibility.drawsOwnTitle`)。省略に「描かない」の意味は無い
    public var drawnTitle: String?

    /// **スクロール容器の内容の広さ**(iOS の in-app ブリッジだけが、`UIScrollView` / `UIFocusItemScrollableContainer` が読めたときに送る。
    /// 省略 = 測っていない: Android・xcuitest・容器でない要素。DR-75)。in-app の木は容器の子を画面の縁で切るので、
    /// 縁をまたぐ子が木に載らず横の棚の「先がある」は子の枠からは分からない。`scrollActions` の代わりではない(iOS はそれを送らない)。
    /// 追加 optional フィールドなので bridgeProtocolVersion の判断は変更側(`drawnTitle` と同じ方針)
    public var scrollExtent: ScrollExtent?

    /// **祖先の枠で切った後の見えている部分**(XCUITest ランナーだけが、祖先の枠で切った可視域(XCTest の `visibleFrame` と同じ値をランナーが自分で計算する)を画面で切った形が、画面で切った枠と `BridgeCoordinateTapTarget.clipTolerance` を越えて違うときに送る。
    /// 大きさ 0 = 可視域が空(丸ごと切られた。読み手は使わない)。省略 = 違わない・測っていない: in-app・Android)。塗り順ではない。読み方は `DeclaredVisibleFrame`
    public var visibleFrame: FTRect?

    /// **入力欄の文字が空だと、実物を読んで確定したか**(true のときだけ送る。省略 = 空かどうか分からない・空でない・入力欄でない = DR-75 の省略)。
    /// `value` が nil なのは空の欄と「中身があっても value を出さない欄」の両方なので、空は `value` からは言えない。**申告するのは実物が読める所だけ**:
    /// iOS の in-app = `UITextField` / `UITextView` の `text` が空 / Android = 編集可能で `text` が空(ヒント表示中を含む)の欄のうち、出どころが
    /// `view` または `compose` のもの(Flutter の仮想ノード・WebView の DOM は a11y の木が実物と食い違いうる = 申告しない)。
    /// **XCUITest ランナーは申告しない**(XCUIElement の value は placeholder と区別できない)。伏せ字欄にも立つので、読み手は `TypeReadback.isMaskedInput` を別に見る。
    /// 読み手は `ReplaceClearSkip.fieldIsEmpty`(DR-361)だけ。比較・指紋・木の表示には入れない。
    /// 追加 optional フィールドだが読み手が挙動を変えるので iOS は bridgeProtocolVersion・Android は AndroidBridge.expectedBridgeVersionCode を上げた
    public var inputEmpty: Bool?

    /// Android の web ページの中の数値の欄(`<input type="number">`)。Chrome は値があるとき `value` を空に、空のとき欄の名前にするので、
    /// `value` を中身の根拠にできない。読み手は `AndroidWebNumberField` だけ(省略 = 違う・分からない)
    public var webNumber: Bool?

    /// **枠の縁で `frame` を見えている部分へ詰めた Web の要素の、詰める前の枠**(`WebViewDOM.javaScript` の `fit` が、中心の隠れた部品にだけ付ける。
    /// 省略 = 詰めていない)。`frame` は操作する点のための枠なので変えない。読み手は探索の見切れの判定(`TrimmedWebTarget`)だけ
    public var untrimmedFrame: FTRect?

    public init(ref: Int, type: String, identifier: String?, label: String?, value: String?,
                placeholder: String?, enabled: Bool, frame: FTRect, depth: Int,
                checked: Bool? = nil, web: Bool? = nil, focused: Bool? = nil,
                scrollable: Bool? = nil, z: Int? = nil, range: String? = nil,
                axClass: String? = nil, scrollActions: [String]? = nil,
                scrollAxis: String? = nil, stateActions: [String]? = nil,
                inOverlayWindow: Bool? = nil, clickable: Bool? = nil, keptDepth: Int? = nil,
                labelSource: String? = nil, renderer: String? = nil, renderHost: Int? = nil,
                drawnTitle: String? = nil, scrollExtent: ScrollExtent? = nil, visibleFrame: FTRect? = nil,
                inputEmpty: Bool? = nil, untrimmedFrame: FTRect? = nil, sentencePart: Bool? = nil,
                webNumber: Bool? = nil) {
        self.webNumber = webNumber
        self.sentencePart = sentencePart
        self.untrimmedFrame = untrimmedFrame
        self.inputEmpty = inputEmpty
        self.scrollExtent = scrollExtent
        self.visibleFrame = visibleFrame
        self.drawnTitle = drawnTitle
        self.renderer = renderer
        self.renderHost = renderHost
        self.labelSource = labelSource
        self.clickable = clickable
        self.keptDepth = keptDepth
        self.range = range
        self.axClass = axClass
        self.scrollable = scrollable
        self.scrollActions = scrollActions
        self.scrollAxis = scrollAxis
        self.stateActions = stateActions
        self.inOverlayWindow = inOverlayWindow
        self.z = z
        self.ref = ref
        self.type = Self.normalizedType(type)
        self.identifier = identifier
        self.label = label
        self.value = value
        self.placeholder = placeholder
        self.enabled = enabled
        self.checked = checked
        self.frame = frame
        self.depth = depth
        self.web = web
        self.focused = focused
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ref = try container.decode(Int.self, forKey: .ref)
        type = Self.normalizedType(try container.decode(String.self, forKey: .type))
        identifier = try container.decodeIfPresent(String.self, forKey: .identifier)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        value = try container.decodeIfPresent(String.self, forKey: .value)
        placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        checked = try container.decodeIfPresent(Bool.self, forKey: .checked)
        frame = try container.decode(FTRect.self, forKey: .frame)
        depth = try container.decode(Int.self, forKey: .depth)
        web = try container.decodeIfPresent(Bool.self, forKey: .web)
        focused = try container.decodeIfPresent(Bool.self, forKey: .focused)
        scrollable = try container.decodeIfPresent(Bool.self, forKey: .scrollable)
        z = try container.decodeIfPresent(Int.self, forKey: .z)
        range = try container.decodeIfPresent(String.self, forKey: .range)
        axClass = try container.decodeIfPresent(String.self, forKey: .axClass)
        scrollActions = try container.decodeIfPresent([String].self, forKey: .scrollActions)
        scrollAxis = try container.decodeIfPresent(String.self, forKey: .scrollAxis)
        stateActions = try container.decodeIfPresent([String].self, forKey: .stateActions)
        inOverlayWindow = try container.decodeIfPresent(Bool.self, forKey: .inOverlayWindow)
        clickable = try container.decodeIfPresent(Bool.self, forKey: .clickable)
        keptDepth = try container.decodeIfPresent(Int.self, forKey: .keptDepth)
        labelSource = try container.decodeIfPresent(String.self, forKey: .labelSource)
        renderer = try container.decodeIfPresent(String.self, forKey: .renderer)
        renderHost = try container.decodeIfPresent(Int.self, forKey: .renderHost)
        drawnTitle = try container.decodeIfPresent(String.self, forKey: .drawnTitle)
        scrollExtent = try container.decodeIfPresent(ScrollExtent.self, forKey: .scrollExtent)
        visibleFrame = try container.decodeIfPresent(FTRect.self, forKey: .visibleFrame)
        webNumber = try container.decodeIfPresent(Bool.self, forKey: .webNumber)
        inputEmpty = try container.decodeIfPresent(Bool.self, forKey: .inputEmpty)
        untrimmedFrame = try container.decodeIfPresent(FTRect.self, forKey: .untrimmedFrame)
        sentencePart = try container.decodeIfPresent(Bool.self, forKey: .sentencePart)
    }

    /// 先頭 1 文字だけ小文字化する(`StaticText` → `staticText`)。冪等なので二重適用しても安全
    public static func normalizedType(_ type: String) -> String {
        guard let first = type.first, first.isUppercase else { return type }
        return first.lowercased() + type.dropFirst()
    }
}

/// `ElementInfo.scrollExtent` の中身(pt。枠と同じ座標系)。実測(iOS 27.2 Simulator): CMP の横の棚 = offset (0,0)・content 435.3x120・
/// visible 402x120(`UIFocusItemScrollableContainer`)/ Flutter の棚 = content 2132x120・bounds 402x120(`UIScrollView`)
public struct ScrollExtent: Codable, Sendable, Equatable {
    public var offsetX: Double
    public var offsetY: Double
    public var contentWidth: Double
    public var contentHeight: Double
    public var visibleWidth: Double
    public var visibleHeight: Double
    public init(offsetX: Double, offsetY: Double, contentWidth: Double, contentHeight: Double,
                visibleWidth: Double, visibleHeight: Double) {
        self.offsetX = offsetX; self.offsetY = offsetY
        self.contentWidth = contentWidth; self.contentHeight = contentHeight
        self.visibleWidth = visibleWidth; self.visibleHeight = visibleHeight
    }
}

public struct SnapshotResponse: Codable, Sendable {
    public var sessionBundleID: String?
    public var screen: FTRect
    public var elements: [ElementInfo]
    /// 上限超過で切り捨てた要素数(FMへのプロンプトにも明記する)
    public var truncatedCount: Int
    /// このスナップショットで**取りこぼしがある**ことの申告(例: クロスオリジン iframe は
    /// main frame の JS から読めない)。旧ブリッジは返さない → nil 許容。
    /// 黙って要素ゼロにしないための経路で、ホストは lastActionNote として記録に載せる
    public var note: String?
    /// WebView 内の**画面外**ノード(スクロールヒント)。frame はクランプ前の実座標
    /// (Chromium は全ドキュメントをツリーに載せる。Android ブリッジ v18 以降のみ・他は nil)。
    /// スクロール探索が「目的の要素がどの方向・何 px 先か」を知り、盲目的スワイプを
    /// 長距離ドラッグへ置き換えるために使う(StepExecutor.offscreenJump)。
    /// **要素解決には決して使わない**(見えない要素へ exist/tap が当たる)。ref は全て 0
    public var offscreen: [ElementInfo]?
    /// WebView の中身を**どの経路で読んだか**の申告。`"dom"` = in-app が DOM を JS で走査 /
    /// `"dom-interop"` = DOM は読めたが interop(Compose/Flutter)ホスト配下 = 操作はホスト側
    /// (WebViewDelegatingDriver)が座標へ解決して XCUITest の実タッチへ回す /
    /// `"delegated"` = XCUITest へ画面ごと委譲(ホスト側の WebViewDelegatingDriver が入れる)。
    /// **要素の形から推測してはいけない**: Android は webView 型を出すが web フラグを持たないため、
    /// 推測すると「XCUITest へ委譲」と名乗って Android のデバッグを誤誘導する実害がある。
    /// 経路を知っているのは snapshot を返した本人だけなので、そこに申告させる。
    /// 追加 optional フィールドのみなので bridgeProtocolVersion は据え置き(webViewPath と同じ方針。
    /// 旧ブリッジは返さず nil = 申告なし = 注記も出ない、で安全に縮退する)
    public var webViewPath: String?
    /// **ソフトキーボードが表示中か**。iOS の両ブリッジは木を走査した回は false も送る(省略 = 測っていない。
    /// XCUITest が true だけ送っていた頃は keyboardIsNotShown が常に「判定できない」で赤だった)。要素単位ではなくスナップショット全体の状態。
    /// 取得元は iOS xcuitest=ツリー走査中に `.keyboard` ノードを見たか / iOS in-app=同走査中に
    /// `.keyboardKey` ノードを見たか / Android=オンデバイスのブリッジではなくホスト側の
    /// `AndroidDriver.snapshot()` が `dumpsys window windows` から算出(dumpsys の固定費を避けるため
    /// `captureKeyboardStateOnNextSnapshot()` で立てた回だけ。それ以外は nil)。
    public var keyboardShown: Bool?
    /// ソフトキーボードが覆っている矩形(画面座標)。省略は「非表示、または旧ブリッジ」。
    /// 取得元は iOS xcuitest=走査中に見た `.keyboard` ノードの frame /
    /// iOS in-app=`keyboardWillChangeFrame` 通知の最新値(**TextEffects window の frame は
    /// 使わない** — 開いていても全画面で、画面上部の要素まで誤警告する。実測)/
    /// Android=UiAutomation.getWindows() の TYPE_INPUT_METHOD ウィンドウ bounds。
    /// 読み手はホストの遮蔽警告(TapTargetGeometry)。
    public var keyboardFrame: FTRect?
    /// 木の根の窓(`AccessibilityWindowInfo` の id が根と一致する窓)の枠(画面座標・px)。Android ブリッジだけが送る(窓が読めなければ根ノードの枠)。省略 = 申告なし
    public var activeWindowFrame: FTRect?
    /// **木に出ないオーバーレイ・ウィンドウ**が覆っている矩形(画面座標)。省略は「無し、
    /// または旧ブリッジ」。読み手はホストの遮蔽警告(`OverlayWindowOcclusion`)。
    ///
    /// **Android と iOS の XCUITest が申告する**。Android の木は `getRootInActiveWindow()` = アクティブ
    /// ウィンドウ1枚だけなので、その手前に居るポップアップ(メニュー・ツールチップ・
    /// テキスト選択のフローティングツールバー)は木に1要素も載らず、木由来の遮蔽判定では
    /// 原理的に拾えない —— `keyboardFrame` と同じ理由・同じ形の申告。
    /// iOS の XCUITest は手前の別 UIWindow の中身は木に載せるが窓の枠は載せないので、窓の背景がタップを受け止める
    /// 帯を言えない(`BridgeRouter.overlayWindows`)。**in-app は申告しない** —— タップは要素の activate で手前の窓に
    /// 吸われない(申告すると「タップは手前の窓に当たる」が事実と食い違う)
    ///
    /// 何を数えるかの境界は `SnapshotBuilder.hiddenWindowRects` が唯一の定義元
    /// (ステータス/ナビゲーションバーは常設なので数えない、等)
    public var overlayWindowFrames: [FTRect]?
    /// アプリの窓より手前のシステムの窓(TYPE_SYSTEM)の生の申告。**Android だけ**(無ければ nil)。常設のバーも入ったまま送るので、
    /// 浮いた窓だけに絞るのは `FloatingSystemWindows`。**注記だけの材料**(`overlayWindowFrames` と違い、打つ前の断り・文中リンク・
    /// キーボードを閉じる点の判定には使わない = 合否を変えない)
    public var systemWindows: SystemWindowReport?
    /// **手前の窓に覆われて木から落とした要素**の申告。**in-app だけが申告する**。in-app は可視な窓を奥から手前へ
    /// 歩き、手前の窓の `hitTest` が中心を受ける要素を木から落とす(`InAppSnapshot.capture`)ので、ホストから見ると
    /// 「対象が木に無い」と区別できなかった。落とした物が無ければ nil。**`overlayWindowFrames` とは別の欄**(意味が逆):
    /// あちらは「木に載る要素へのタップが吸われる帯」で in-app は申告しない(要素の activate は手前の窓に吸われない)。
    /// in-app の木の要素へのタップの判定には使わない。読み手は、失敗の文で「手前の窓が覆っている」と名指す所と、
    /// XCUITest の木から採った要素を押さない判定(`FrontWindowCoverMatch`。XCUITest は覆われた要素も押せると答える)
    public var coveredByFrontWindow: FrontWindowCover?
    /// **`accessibilityViewIsModal` の view があって、その外(奥の兄弟)を木から外した**申告。**in-app だけが申告する**
    /// (`InAppSnapshot.modalChildOnly`。XCUITest は OS が外した木をそのまま返すので外した事実を知らない)。
    /// 失敗の文で「対象はモーダルの外にあるので木に無い」と名指すためだけの材料(タップ判定には使わない)。外した物が無ければ nil
    /// 出どころは `accessibilityViewIsModal` の view か、Compose の popup/dialog の層(`ModalScopeCover` 参照)
    public var modalScope: ModalScopeCover?
    /// **何を捨てたか**の内訳(`BridgeSnapshotThinning.tierKey` の値 → 件数)。`truncatedCount` だけでは選べる物と飾りのどちらが消えたかを
    /// 区別できない(落とした本人だけが知る)。**iOS の2ブリッジだけが申告する**(Android の SnapshotBuilder は tier3 を持たず語彙が揃わない)
    public var truncatedTiers: [String: Int]?

    /// **要素上限の外で送った bulk 要素の数**(61。`BridgeSnapshotThinning.bulkExemptCount`)。
    /// これが非 0 なら「`elements.count` が上限を超えているのは異常ではない」ことを意味し、
    /// ホストはそれを読み手へ言える。**申告が無い(nil)= 旧ブリッジ or Android** ——
    /// Android の SnapshotBuilder は tier3 を持たないので常に nil で、件数だけの報告に縮退する
    public var bulkExemptCount: Int?

    /// **画面の上端の安全領域の高さ**(ステータスバー・ノッチ・Dynamic Island の帯。座標系は screen と同じ = iOS pt / Android px)。
    /// **省略できない欄**: 3つのブリッジは必ず送り、測れないときは `.unknown` を明示する(欄の欠落と「不明」を混ぜない)。
    /// 取得元は iOS in-app=キーウィンドウの `safeAreaInsets.top` / Android=`WindowMetrics` の
    /// `getInsetsIgnoringVisibility(statusBars | displayCutout).top`(API 30 以上。それ未満は不明)/
    /// iOS XCUITest=測る API が無いので常に不明(推定の定数を置かない)。
    /// 読み手はホストのタップ警告(`TapTargetGeometry.topSafeAreaAdvisory`)。
    public var safeAreaTop: SafeAreaTop

    /// **枠を持たない(大きさ0で申告された)名前付きの文字**。**iOS の XCUITest だけが申告する**(無ければ nil)。
    /// 枠が無いので要素の一覧には入れない(見えているかを確かめようがない = 入れると exist / tap が見えない文字に当たる)。
    /// 読み手は MCP の注記だけ(位置の分からない文字として名指す)。実測(Apple マップの経路カード): 運賃「¥715」の UILabel が
    /// 0,0 0x0 で来て、大きさの門で木から消えていた(画面には描かれている)
    public var framelessTexts: [FramelessText]?

    /// **WebView の中で、上に塗る物(暗幕・固定の帯)か手前の窓が乗っているので `elements` に載せなかった文字**。**in-app だけが申告する**(無ければ nil)。
    /// 読み手は XCUITest の木の一致を採らない判定(`WebPageCover`)だけ。**要素解決には使わない**。ref は全て 0
    public var coveredWebTexts: [ElementInfo]?

    /// **中身のある DOM を読めたうえで、その全要素を手前の窓に覆われて落とした WebView** の ref。in-app だけが申告する(無ければ nil)。
    /// `coveredByFrontWindow` はネイティブの要素も数えるので代わりにならない。読み手は `WebViewDelegatingDriver`(読めなかったのではないので委譲しない)と
    /// `LocatorResolver.scopeContainerIsChildless`(空の容器に数えない)
    public var coveredWebViews: [Int]?

    /// `truncatedTiers` を出すときの並びと表示名。**ホストの表示順を固定する**ため、
    /// 辞書の列挙順に頼らない
    public static let truncatedTierOrder: [(key: String, label: String)] = [
        ("operable", "operable"),
        ("labelled", "labelled"),
        ("decoration", "unlabelled decorations"),
        ("bulk", "repeated same-id elements"),
    ]

    public init(sessionBundleID: String?, screen: FTRect, elements: [ElementInfo],
                truncatedCount: Int, note: String? = nil, webViewPath: String? = nil,
                offscreen: [ElementInfo]? = nil, keyboardShown: Bool? = nil,
                keyboardFrame: FTRect? = nil, overlayWindowFrames: [FTRect]? = nil,
                truncatedTiers: [String: Int]? = nil,
                bulkExemptCount: Int? = nil,
                safeAreaTop: SafeAreaTop = .unknown,
                coveredByFrontWindow: FrontWindowCover? = nil,
                modalScope: ModalScopeCover? = nil,
                activeWindowFrame: FTRect? = nil,
                framelessTexts: [FramelessText]? = nil, systemWindows: SystemWindowReport? = nil,
                coveredWebTexts: [ElementInfo]? = nil, coveredWebViews: [Int]? = nil) {
        self.coveredWebViews = coveredWebViews
        self.coveredWebTexts = coveredWebTexts
        self.systemWindows = systemWindows
        self.framelessTexts = framelessTexts
        self.activeWindowFrame = activeWindowFrame
        self.safeAreaTop = safeAreaTop
        self.modalScope = modalScope
        self.coveredByFrontWindow = coveredByFrontWindow
        self.sessionBundleID = sessionBundleID
        self.screen = screen
        self.elements = elements
        self.truncatedCount = truncatedCount
        self.note = note
        self.webViewPath = webViewPath
        self.offscreen = offscreen
        self.keyboardShown = keyboardShown
        self.keyboardFrame = keyboardFrame
        self.overlayWindowFrames = overlayWindowFrames
        self.truncatedTiers = truncatedTiers
        self.bulkExemptCount = bulkExemptCount
    }
}

/// `SnapshotResponse.framelessTexts` の1件。`containerRef` = 木に出した最も近い祖先の ref(無ければ nil)。
/// **ref なので、ref を振り直す読み手(MCP の世代)は一緒に付け替える**(`MCPServer.remapped`)
public struct FramelessText: Codable, Sendable, Equatable {
    public let label: String
    public var containerRef: Int?
    public init(label: String, containerRef: Int?) {
        self.label = label
        self.containerRef = containerRef
    }
}

/// `SnapshotResponse.systemWindows` の中身。`windows` = 窓ごとの触れる範囲(a11y の region を矩形に分けたもの・画面座標)、
/// `barInsets` = システムバー + 表示切り欠きの帯の太さ(読めなければ省略)。送る側は `SnapshotBuilder.systemWindowsJSON`
public struct SystemWindowReport: Codable, Sendable, Equatable {
    public struct BarInsets: Codable, Sendable, Equatable {
        public let left: Double, top: Double, right: Double, bottom: Double
        public init(left: Double, top: Double, right: Double, bottom: Double) {
            self.left = left
            self.top = top
            self.right = right
            self.bottom = bottom
        }
    }
    public let barInsets: BarInsets?
    public let windows: [[FTRect]]
    public init(barInsets: BarInsets?, windows: [[FTRect]]) {
        self.barInsets = barInsets
        self.windows = windows
    }
}

/// `SnapshotResponse.coveredByFrontWindow` の中身。`droppedCount` = 手前の窓に覆われて落とした要素の数(0 より大きい)、
/// `frames` = 実際に要素を覆った手前の窓の枠(画面座標・奥から手前の順)、`elements` = 落としたネイティブの要素
/// (WebView の中の要素は `coveredWebTexts` に載る = ここには載せない。`droppedCount` は両方の数)
public struct FrontWindowCover: Codable, Sendable, Equatable {
    public struct Element: Codable, Sendable, Equatable {
        public let type: String
        public let identifier: String?
        public let label: String?
        public let frame: FTRect
        public init(type: String, identifier: String?, label: String?, frame: FTRect) {
            self.type = type
            self.identifier = identifier
            self.label = label
            self.frame = frame
        }
    }
    public let droppedCount: Int
    public let frames: [FTRect]
    public let elements: [Element]
    public init(droppedCount: Int, frames: [FTRect], elements: [Element] = []) {
        self.droppedCount = droppedCount
        self.frames = frames
        self.elements = elements
    }
}

/// `SnapshotResponse.modalScope` の中身。`droppedCount` = モーダルの view の外にあるとして木から外した、見えている兄弟の部分木の数
/// (0 より大きい。要素数ではなく兄弟の数 = 外した先を降りて数えない)、`frames` = モーダルの view の枠(画面座標)。
/// もう1つの出どころ: Compose の popup/dialog の層(`UIKitComposeSceneLayerView`)が開いていて本体の a11y の木が空のとき(droppedCount 1・frames = 層の中身の外接矩形)
public struct ModalScopeCover: Codable, Sendable, Equatable {
    public let droppedCount: Int
    public let frames: [FTRect]
    public let droppedSamples: [String]  // 外した兄弟の見本(`<型> (x,y WxH) "<読み上げの文字>"…`・数件)。失敗文と測定で名指す
    public init(droppedCount: Int, frames: [FTRect], droppedSamples: [String] = []) {
        self.droppedCount = droppedCount; self.frames = frames; self.droppedSamples = droppedSamples
    }
}

/// 画面上端の安全領域の申告(`SnapshotResponse.safeAreaTop`)。ワイヤ形式は
/// `{"measured":true,"top":59.0}` または `{"measured":false}`。`measured == true` なら `top` は必須。
public enum SafeAreaTop: Codable, Equatable, Sendable {
    case measured(Double)
    case unknown

    private enum CodingKeys: String, CodingKey { case measured, top }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if try c.decode(Bool.self, forKey: .measured) {
            self = .measured(try c.decode(Double.self, forKey: .top))
        } else {
            self = .unknown
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .measured(let top):
            try c.encode(true, forKey: .measured)
            try c.encode(top, forKey: .top)
        case .unknown:
            try c.encode(false, forKey: .measured)
        }
    }
}

/// `GET /systemalert`(XCUITest ランナーのみ)。**SpringBoard のアラートが載っているか**と、
/// 載っているならその題名とボタン。
///
/// なぜ専用の口があるか: in-app の木は自プロセスしか見えず、SpringBoard の木を丸ごと撮ると
/// 約 185ms かかる(実測)。この口は `alerts.firstMatch.exists` の1問だけなので
/// **アラート無しで約 73ms・表示中で約 146ms**(題名とボタンの読み出し込み)。
/// **セッションを変えない**ので、操作の途中で呼んでも直前の snapshot の ref が生き残る。
public struct SystemAlertProbeResponse: Codable, Sendable {
    public var present: Bool
    public var title: String?
    public var buttons: [String]
    public init(present: Bool, title: String? = nil, buttons: [String] = []) {
        self.present = present
        self.title = title
        self.buttons = buttons
    }
}

/// `GET /systemui/covering`(XCUITest ランナーのみ)。**SpringBoard の面がアプリを覆っているか**。
///
/// なぜ専用の口が要るか(実機 iPhone SE3 で実測): コントロールセンター /
/// 通知センターがアプリを全画面で覆っても、**アプリ側からは何も分からない** ——
/// `/snapshot` は覆う前と1バイト同じ木を返し、`XCUIApplication.state` は `foreground: true`、
/// `/hittable` も `hittable: true` のまま。覆っているのは別プロセス(SpringBoard)の窓なので、
/// アプリのクエリには原理的に現れない。**SpringBoard に聞く以外に知る手段が無い**。
public struct SystemUICoveringResponse: Codable, Sendable {
    public var covering: Bool
    /// 当たった目印(`BridgeAPI.systemUICoveringMarkers`)。呼び手が面を名指しするために使う
    public var marker: String?
    public init(covering: Bool, marker: String? = nil) {
        self.covering = covering
        self.marker = marker
    }
}

/// XCUITest のスクリーンショットは横向きでも画素(CGImage)が縦のままで、向きは UIImage の申告だけが持つ。
/// 木の座標(表示の向き)で切り出す側は、この型で画素の座標と往復してから切る。単位は px。
/// 同期相手: Runner の BridgeRouter.settleFrame
public struct ScreenshotRotation: Equatable, Sendable {
    /// 保存の画素を表示の向きにするための回し方(UIImage.Orientation と同じ意味。right = 時計回りに 90°)
    public enum Declared: Sendable { case up, down, left, right }

    public let declared: Declared
    public let storedWidth: Int
    public let storedHeight: Int

    /// nil = 回せるか言えない(呼び手は範囲を切り出さない): 向きの申告が無い(鏡像を含む)・申告どおりに回した画素数が
    /// 表示の寸法と合わない・アプリの窓が横長なのに表示の寸法が縦長(申告が落ちていると別の場所を切る)。
    /// `windowIsLandscape` はアプリの窓の向き(端末の向きではない = 縦専用の画面は端末が横でも絵が縦長で正しい)。nil = 読めない = 見ない
    public init?(declared: Declared?, storedWidth: Int, storedHeight: Int,
                 displayWidth: Double, displayHeight: Double, windowIsLandscape: Bool?) {
        guard let declared else { return nil }
        let turned = declared == .left || declared == .right
        // 1px は pt×倍率の丸めの差
        guard abs(Double(turned ? storedHeight : storedWidth) - displayWidth) <= 1,
              abs(Double(turned ? storedWidth : storedHeight) - displayHeight) <= 1,
              !(windowIsLandscape == true && displayHeight > displayWidth) else { return nil }
        self.declared = declared
        self.storedWidth = storedWidth
        self.storedHeight = storedHeight
    }

    /// 表示の向きの矩形 → 保存の画素の矩形
    public func storedRect(fromDisplay r: FTRect) -> FTRect {
        let (w, h) = (Double(storedWidth), Double(storedHeight))
        switch declared {
        case .up: return r
        case .down: return FTRect(x: w - r.x - r.width, y: h - r.y - r.height, width: r.width, height: r.height)
        case .right: return FTRect(x: r.y, y: h - r.x - r.width, width: r.height, height: r.width)
        case .left: return FTRect(x: w - r.y - r.height, y: r.x, width: r.height, height: r.width)
        }
    }

    /// 保存の画素の矩形 → 表示の向きの矩形
    public func displayRect(fromStored r: FTRect) -> FTRect {
        let (w, h) = (Double(storedWidth), Double(storedHeight))
        switch declared {
        case .up: return r
        case .down: return FTRect(x: w - r.x - r.width, y: h - r.y - r.height, width: r.width, height: r.height)
        case .right: return FTRect(x: h - r.y - r.height, y: r.x, width: r.height, height: r.width)
        case .left: return FTRect(x: r.y, y: w - r.x - r.width, width: r.height, height: r.width)
        }
    }
}
