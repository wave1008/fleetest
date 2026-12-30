// BridgeOperations.swift
// ホストと両 iOS ブリッジ(in-app / XCUITest ランナー)が共有する、操作の要求・応答の型と操作の純粋判定。
// このファイルも BridgeDTO.swift と同じく両ブリッジへ直接コンパイルされる(BridgeSourceSet・InAppBridge/build.sh・ランナーの xcproj)ので、
// Foundation 以外に依存してはならない。版は BridgeDTO.swift の bridgeProtocolVersion。ブリッジ側(Runner・InAppBridge・AndroidRunner)のコメントが
// 契約を「BridgeDTO」と呼ぶときは、このファイルの型も含む

import Foundation

/// POST /renderer(XCUITest ランナーだけ)。直近の /snapshot の `ref` の要素の描画の出どころを、本当のクラス名と祖先から答える。
/// `expect` が控えと食い違うとき・ref が控えに無いときは断らず `renderer: nil`(= 不明。呼び手は撃たない側へ倒す)。
/// ステータスは常に 200(409 は `requireApp()` 専用)
public struct RendererRequest: Codable, Sendable {
    public var ref: Int
    public var expect: RefExpectation?
    public init(ref: Int, expect: RefExpectation? = nil) {
        self.ref = ref
        self.expect = expect
    }
}

/// `renderer` = `IOSRendererMarkers.renderer` の値(flutter / compose / reactNative / swiftUI / uikit / keyboard / web /
/// uikitCustom)。nil(キーごと省かれる)= 不明・問い合わせの失敗
public struct RendererResponse: Codable, Sendable {
    public var renderer: String?
    public init(renderer: String?) { self.renderer = renderer }
}

public struct TapRequest: Codable {
    public var ref: Int?
    public var x: Double?
    public var y: Double?
    /// ホストが `ref` に期待する要素(`RefExpectation`)。ref と一緒に送り、食い違えば撃たずに断られる
    public var expect: RefExpectation?
    /// **測定用(既定 nil = 費用 0)**。true なら XCUITest ランナーが撃つ直前に木を1回撮り直し(30〜120ms)、ref の要素が
    /// 同じ枠に居なければ `hitAreaMiss = .movedBeforeFire` を返す。**断らずにそのまま撃つ**(挙動は変えない)。
    /// in-app と Android は見ない。送るのは BridgeClient の `staleTapProbeKey` が有効なときだけ
    public var probeStaleRef: Bool?
    /// in-app だけが見る。true なら `.receivedBy` のとき押さずに `realTouchElsewhereReason` で断る(`RealTouchHandOffScope`。省略 = 押して注記だけ)
    public var handOffWhenHitElsewhere: Bool?
    public init(ref: Int? = nil, x: Double? = nil, y: Double? = nil, expect: RefExpectation? = nil,
                probeStaleRef: Bool? = nil, handOffWhenHitElsewhere: Bool? = nil) {
        self.ref = ref
        self.x = x
        self.y = y
        self.expect = expect
        self.probeStaleRef = probeStaleRef
        self.handOffWhenHitElsewhere = handOffWhenHitElsewhere
    }
}

public struct DragRequest: Codable {
    public var fromX: Double
    public var fromY: Double
    public var toX: Double
    public var toY: Double
    /// 押下から移動開始までの静止時間(秒)。nil は最小値(0.05)扱い
    public var press: Double?
    /// 移動開始から離すまでの時間(秒)。nil は既定速度。
    /// **終端ドウェル(`thenHoldForDuration`)のフィールドは持たない** —— 実測して
    /// **iOS では慣性を止められない**ことが分かったため(v1500 + hold 0.2s で 2.85→2.82 倍。
    /// 所要だけ +200ms)。XCUITest の hold は指を保持するだけでイベントを出さず、
    /// `UIPanGestureRecognizer` の速度計算が更新されない。詳細は PT-6
    public var duration: Double?
    /// 慣性を残さずに終える移動の経路(`RestingDrag.points`。t は移動開始 = 押下の `press` 秒後からの秒・先頭は from)。
    /// ある = 両ブリッジはこの点と時刻のとおりに動かす(一定の速さの duration を使わない)。
    /// **from / to / duration は併せて必ず送る** —— XCUITest ランナーは座標合成の非公開 API が無いとき一定の速さへ縮退する
    public var path: [GesturePoint]?
    public init(fromX: Double, fromY: Double, toX: Double, toY: Double,
                press: Double? = nil, duration: Double? = nil, path: [GesturePoint]? = nil) {
        self.fromX = fromX
        self.fromY = fromY
        self.toX = toX
        self.toY = toY
        self.press = press
        self.duration = duration
        self.path = path
    }

    /// `path` の検査(両ブリッジが共有)。nil = 撃ってよい。点の数の上限は `/gesture` の1本の指と同じ
    public static func pathViolation(_ path: [GesturePoint], press: Double) -> String? {
        guard path.count >= 2, path.count <= BridgeAPI.gestureMaxPointsPerFinger else {
            return "drag path needs 2 to \(BridgeAPI.gestureMaxPointsPerFinger) points (got \(path.count))"
        }
        var previous = 0.0
        for (i, p) in path.enumerated() {
            guard p.x.isFinite, p.y.isFinite, p.t.isFinite, i > 0 || p.t == 0, p.t >= previous else {
                return "drag path points must be finite, start at t=0 and never go back in time"
            }
            previous = p.t
        }
        return BridgeAPI.gestureDurationViolation("drag", seconds: press + previous, cap: BridgeAPI.gestureSecondsCeiling)
    }

    /// 経路上の時刻 t の位置(点の間は直線で補間・範囲外は端に留める)。in-app ブリッジが一定の刻みへ切り直すのに使う
    public static func position(on path: [GesturePoint], at t: Double) -> (x: Double, y: Double) {
        guard let first = path.first, let last = path.last else { return (0, 0) }
        if t <= first.t { return (first.x, first.y) }
        for (a, b) in zip(path, path.dropFirst()) where t <= b.t {
            let span = b.t - a.t
            let f = span > 0 ? (t - a.t) / span : 1
            return (a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f)
        }
        return (last.x, last.y)
    }
}

public struct TypeRequest: Codable {
    public var ref: Int?
    public var text: String
    /// `TapRequest.expect` と同じ
    public var expect: RefExpectation?
    /// **Android のブリッジだけが読む**(ref なしの打鍵で「IME が出ていなければ焦点の欄を押す」のを撃つか。
    /// Flutter の入力接続が切れる対策)。nil = ホストがアプリの UI フレームワークを知らない = 今まで通り押す /
    /// true = Flutter / false = Flutter でないと分かっている = 押さない。ref ありの要求には載せない
    public var focusTapWhenImeHidden: Bool?
    /// **XCUITest ランナーだけが読む**(`AppDriver.clearsEmptyFieldWhileTyping`)。true = 欄の前の中身を残さない(replace)。焦点が
    /// すでに欄にあり空と読めれば、消さずに打ち、読み返しに前の中身(空白など)が見えたときだけ消して1回打ち直す。
    /// それ以外は何も送らずに断る(`BridgeAPI.clearFirstRefusedReason`)
    public var clearFirst: Bool?
    /// **Android のブリッジだけが読む**(ref なしのとき)。焦点の欄が一度も見つからないまま待つ上限 ms。nil = ブリッジの期限まで。
    /// 無視されても待ちが延びるだけ(`FocusedInputProbe`)
    public var focusWaitMs: Int?
    /// **Android のブリッジだけが読む**。true = 置き換えの入力なので、打つ瞬間に欄に中身があっても継ぎ足さず全体を書き換える
    /// (ほかのブリッジは欄の値を書かずキーを送る = 読まない)
    public var replaceLateContent: Bool?
    public init(ref: Int? = nil, text: String, expect: RefExpectation? = nil, focusTapWhenImeHidden: Bool? = nil,
                clearFirst: Bool? = nil, focusWaitMs: Int? = nil, replaceLateContent: Bool? = nil) {
        self.ref = ref
        self.text = text
        self.expect = expect
        self.focusTapWhenImeHidden = focusTapWhenImeHidden
        self.clearFirst = clearFirst
        self.focusWaitMs = focusWaitMs
        self.replaceLateContent = replaceLateContent
    }
}

/// POST /clear(入力欄のクリア。DSL の clearInput)。3ブリッジ共通。
/// ref あり = その要素へフォーカスを立ててからクリア(/type の ref 経路と同じ点解決)。
/// ref なし = フォーカス中の入力欄をクリア。対象が無ければ 409(/type の 409 と同じ扱い)。
/// **409 でフォールバックできるのは typeDriver を持つ iOS の inapp-boost モードだけ** ——
/// Android は ScenarioRunnerMain が typeDriver を渡さないので、409 はそのまま失敗になる
public struct ClearRequest: Codable {
    public var ref: Int?
    /// `TapRequest.expect` と同じ
    public var expect: RefExpectation?
    /// `TypeRequest.focusTapWhenImeHidden` と同じ
    public var focusTapWhenImeHidden: Bool?
    /// `TypeRequest.focusWaitMs` と同じ
    public var focusWaitMs: Int?
    public init(ref: Int? = nil, expect: RefExpectation? = nil, focusTapWhenImeHidden: Bool? = nil, focusWaitMs: Int? = nil) {
        self.ref = ref
        self.expect = expect
        self.focusTapWhenImeHidden = focusTapWhenImeHidden
        self.focusWaitMs = focusWaitMs
    }
}

/// swipe の**用途**。同じ「上へ払う」でも要求される性質が違うので、ホストが用途を伝えて
/// ブリッジ側がジェスチャを選ぶ。
/// - `gesture`: DSL の `swipe`。**ジェスチャ自体が目的**(向きの検出をアプリに見せたい)
/// - `search`: `scrollTo` / `scrollDown` 等。**飛距離がビューポート高を超えると要素を飛び越す**
///   ので、1回の移動量を欲張らない
/// - `edge`: `scrollToEdge`。行き過ぎても無害なので**最速で端まで**送ってよい
/// - `searchFling`: 探索の1本が**木を1文字も変えなかった直後だけ**撃つ1本。距離は `search` と同じで、
///   離す瞬間に速度を残す(Android の `fling`。iOS は既定の search と同じ)。速度 0 で離すと、段に吸着する容器(gorhom のシート等)は
///   伸ばした分を元の段へ戻し「何も動かない」に見える(E2EY-RN の A9: 半分のシートのキュー)。
///   常用しない = 探索の1本が慣性で伸びて対象を飛び越す
public enum FTSwipeIntent: String, Codable, CaseIterable {
    case gesture, search, edge, searchFling
}

/// **ジェスチャの向き**(指の動き)。ブリッジの /swipe はこれを受ける
public enum FTSwipeDirection: String, Codable, CaseIterable {
    case up, down, left, right

    /// 画面上の指の向きを、上下 / 左右が反転したスクロールビュー自身の座標での向きへ写す(in-app の
    /// contentOffset 経路が使う)。反転リスト(RN の `inverted` = scaleY(-1)・transform で上下反転した
    /// UITableView のチャット)では「指を下へ = 過去を出す」が contentOffset の**増える**側になる。
    /// 写さないと最新の位置(offset 0)で「もう端」と判定し、探索が1回も送らずに打ち切られる(E2EY の反転チャット)
    public func inContentSpace(flipX: Bool, flipY: Bool) -> FTSwipeDirection {
        switch self {
        case .up: return flipY ? .down : .up
        case .down: return flipY ? .up : .down
        case .left: return flipX ? .right : .left
        case .right: return flipX ? .left : .right
        }
    }

    /// in-app の払いで動かせる一覧が無かった応答の注記。`ended` = 逆の向きになら動く、指の下の一覧(= この向きの端に着いているだけ)。
    /// 端の回の書き出しはホストが足跡だけに残す(同期相手: `BridgeMeasurementNote.traceOnlyPrefixes`)。nil = どの一覧も動かせない
    public static func inAppSwipeWithoutRoomNote(ended: String?, candidates: String) -> String {
        if let ended { return "in-app swipe at the end: \(ended) has no room left in this direction" }
        return "in-app swipe: no scroll view takes this path; candidates: \(candidates)"
    }
}

/// Device orientation for the `rotateTo` DSL command / `ft_rotate` MCP tool / POST /rotate.
/// The contract is **the orientation the app's UI ends up in** — not how the device is tilted.
/// Everything a test can observe (frames, screen size) is already in the app's coordinate space,
/// so that is the only definition that means the same thing on iOS and Android and across
/// Compose / SwiftUI / View-XML / Flutter / React Native (all verified to relayout identically).
///
/// **Two values on purpose** (decision). landscapeLeft/Right were dropped:
/// the physical direction they name is *not observable from a test* (both platforms report the
/// tree in the app's frame either way), so no definition of them could be verified — and the
/// Android side was in fact accepting either landscape as success while iOS enforced the exact
/// one. A distinction that cannot be checked does not belong in the vocabulary.
public enum FTOrientation: String, Codable, CaseIterable, Sendable {
    case portrait, landscape

    /// Parses a user-facing orientation string (MCP tool args / ft_batch).
    /// Swift DSL callers pass `FTOrientation` directly and never come through here
    public static func parse(_ raw: String) -> FTOrientation? {
        FTOrientation(rawValue: raw)
    }
}

public struct RotateRequest: Codable {
    public var orientation: FTOrientation
    /// true = 回さず、その向きの確認と回転後の整定だけをする(in-app ブリッジだけが読む。省略 = 回す)
    public var settleOnly: Bool?
    public init(orientation: FTOrientation, settleOnly: Bool? = nil) {
        self.orientation = orientation
        self.settleOnly = settleOnly
    }
}

/// POST /hinge(XCUITest ランナー・**Simulator だけ**。実機は 422)。折りたたみの iPhone(Duo)のヒンジ角を送る。
/// 応答は OKResponse = **送れたことだけ**(画面が切り替わったかはホストが `FoldControl` で確かめる)。
/// 値域は `degreesRange`(0 = 閉 / 180 = 開。DeviceHub の Closed / Open。ランナーと FoldControl が共有する)
public struct HingeRequest: Codable {
    public static let degreesRange: ClosedRange<Double> = 0...180
    public var degrees: Double
    public init(degrees: Double) { self.degrees = degrees }
}

/// Response to POST /rotate. Only sent on success (settled within budget) — `orientation` always
/// equals the requested one. Timeout is a 422 ErrorResponse instead (never a silent partial success).
/// `unconfirmed`: 向きは変えたがアプリの窓で確かめていない理由(英文。ランナーがアプリの前面外で回したときだけ)。**欄が無い = 窓で確かめた**(DR-75)
public struct RotateResponse: Codable {
    public var orientation: FTOrientation
    public var unconfirmed: String?
    public init(orientation: FTOrientation, unconfirmed: String? = nil) { self.orientation = orientation; self.unconfirmed = unconfirmed }
    /// ランナーが載せる理由と注記の文(DSL・MCP が同じ事実を言う)の定義元
    public static let appNotInForegroundReason = "the app under test was not in the foreground, so whether its UI followed the rotation was not checked"
    public static func unconfirmedNote(_ reason: String) -> String {
        "the device was rotated, but \(reason)"
    }
}

/// Settle-poll budget shared by the in-app and XCUITest bridges' POST /rotate (Android is
/// host-side adb, see AndroidDriver — no bridge route, so no shared constant needed there).
public enum RotationSettle {
    public static let deadlineSeconds: Double = 3.0
    public static let pollIntervalSeconds: Double = 0.1
}

/// 焦点待ちの上限と刻み。**唯一の定義元**: MCP の awaitFocus・DSL の pressEnter
/// (StepExecutor+Actions)・in-app ブリッジの ref 指定 type/clear(タップ後に受け口が動くのを待つ)。
/// ブリッジのソース集合に入るのでここに置く。
/// **上限が短い**のは、焦点を報告しないフレームワークで毎回これを丸ごと待つため
public enum FocusWait {
    public static let waitSeconds: Double = 1.5
    public static let pollSeconds: Double = 0.15
}

/// **スクロールの向き**(コンテンツ基準。標準用語どおり `.down` = 下に読み進める)。
/// Shirates の `ScrollDirection` と同じ構成(`None` は fleetest では Optional が担うため持たない)。
/// **指の動きとは逆**なので、ジェスチャへの写像はここに1箇所だけ置く
public enum FTScrollDirection: String, Codable, CaseIterable, Sendable {
    case down, up, right, left

    /// このスクロールを起こすための指の動き(`.down` に読み進めるには指を上へ動かす)
    public var swipe: FTSwipeDirection {
        switch self {
        case .down: return .up
        case .up: return .down
        case .right: return .left
        case .left: return .right
        }
    }
}

/// スワイプの実座標(snapshot の screen と同じ座標系。iOS = pt / Android = px)。
/// 作るのはホストの `ScrollGeometry`(FTCore)だが、**型はここに置く** ——
/// このファイルはランナーのターゲットにも直接コンパイルされるため
public struct FTSwipePath: Codable, Equatable, Sendable {
    public var fromX: Double
    public var fromY: Double
    public var toX: Double
    public var toY: Double
    /// scrollFrame で指定した要素の矩形(`ScrollGeometry.path` の container)。**in-app の自前描画
    /// (Compose / Flutter)だけが読む**: 2 点からは「どの容器か」が絞れない(hitTest も AX の走査も
    /// 画面のどこかまでしか絞れず、固定ヘッダを指定してもリストが動いた)ので、枠がこれと一致する
    /// スクロール可能な AX 要素だけを動かす。nil = 領域の指定なし(in-app の自前描画は 501 で XCUITest へ)
    public var region: FTRect?
    /// 枠の指定の無い払いを、キーボードを避けて置き直しただけの軌跡(`keyboardSafePath`)。名指しの枠ではないので、Chrome の端送りは
    /// 軌跡の無い払いと同じ手(`AndroidWebViewDOM.edgeJumpRoute`)を使ってよい。ホストの中だけの印でワイヤに載せない
    public var onlyAvoidsKeyboard = false

    private enum CodingKeys: String, CodingKey { case fromX, fromY, toX, toY, region }

    public init(fromX: Double, fromY: Double, toX: Double, toY: Double, region: FTRect? = nil) {
        self.fromX = fromX
        self.fromY = fromY
        self.toX = toX
        self.toY = toY
        self.region = region
    }

    /// 始点から終点までの距離(velocity の算出に使う。縦横どちらかしか動かさないので単純和でよい)
    public var distance: Double { (toX - fromX).magnitude + (toY - fromY).magnitude }
}

/// `FTSwipePath.region` と枠が一致するスクロール可能な要素を選ぶ(in-app の自前描画が使う純粋な判定)。
public enum ScrollRegionMatch {
    /// 一致とみなす重なり(IoU)の下限。region はホストが**同じスナップショットの要素の枠**から作るので、
    /// レイアウトが動いていなければ完全一致(1.0)になる。0.9 は送るまでの間の小さなずれだけを許す値で、
    /// 固定ヘッダの帯(リストの 1 割未満の高さ)がリストの枠と一致することは無い
    public static let minimumOverlap = 0.9

    /// 一致する要素の ref を**内側から**(木の後ろから)返す。同じ枠で入れ子になった容器は内側が実体
    public static func candidates(in elements: [ElementInfo], region: FTRect) -> [Int] {
        elements.filter { $0.scrollable == true && overlap($0.frame, region) >= minimumOverlap }
            .map(\.ref).reversed()
    }


    /// 重なり(交差の面積 ÷ 和集合の面積)。どちらかの面積が 0 なら 0
    public static func overlap(_ a: FTRect, _ b: FTRect) -> Double {
        let w = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
        let h = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        guard w > 0, h > 0 else { return 0 }
        let inter = w * h
        let union = a.width * a.height + b.width * b.height - inter
        return union > 0 ? inter / union : 0
    }
}

/// XCUITest ランナーが焦点の要素(`hasKeyboardFocus` のライブクエリ)を木の要素へ突き合わせる規則
/// (`ElementInfo.focused` の申告)。**frame の完全一致だけにしない** —— secure 欄・横向きで一致せず印が付かず、
/// ホストの `InputFocusRescue.focusIsElsewhere` が真になって誤った警告と不要な焦点救済が走っていた。
/// identifier が木で一意ならそれを採り(frame の座標系に依らない)、無ければ frame を許容誤差で比べて一意なものだけ採る
public enum FocusedElementMatch {
    /// pt。XCUI の frame は小数の丸めで 1pt 未満ずれる(ScrollPointReach.mayAccept と同じ幅)
    public static let frameTolerance = 1.0

    public static func index(identifier: String?, frame: FTRect, in elements: [ElementInfo]) -> Int? {
        if let identifier, !identifier.isEmpty {
            let byID = elements.indices.filter { elements[$0].identifier == identifier }
            if byID.count == 1 { return byID[0] }
        }
        let byFrame = elements.indices.filter { close(elements[$0].frame, frame) }
        if byFrame.count == 1 { return byFrame[0] }
        // Flutter は id を外側の other に載せ、同じ枠の textField に焦点を持たせる。ここで諦めると読み返しが丸ごと外れる
        let inputs = byFrame.filter { TypeReadback.isTextInput(elements[$0]) }
        return inputs.count == 1 ? inputs[0] : nil
    }

    private static func close(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= frameTolerance && abs(a.y - b.y) <= frameTolerance
            && abs(a.width - b.width) <= frameTolerance && abs(a.height - b.height) <= frameTolerance
    }
}

/// in-app のキーボードの枠(通知の枠)から、載っている inputAccessoryView を除いたキーの部分。座標は画面座標
public enum KeyboardAccessoryFrame {
    /// nil = **キーは無い**(付属のバーだけの通知)。そう言うのは、バーが通知の枠を上端から下端まで・横幅いっぱいに埋め、
    /// 枠が画面の下端に着いているときだけ(ホームボタンの機種は下の安全領域が無く、バーの下端 = 画面の下端)。
    /// 浮いた・分割したキーボード、枠より下へはみ出すバー等の測っていない形は通知の枠のまま返す。
    /// `accessories` に WebKit の入力補助バーを渡さない(押せるバーではないので覆いに残す)
    public static func keys(observed: FTRect, accessories: [FTRect], screenBottom: Double) -> FTRect? {
        let bottom = observed.y + observed.height
        var top = observed.y
        for bar in accessories {
            let barBottom = bar.y + bar.height
            guard abs(bar.y - top) <= 1, barBottom > top else { continue }
            if abs(barBottom - bottom) <= 1, bottom >= screenBottom - 1,
               bar.x <= observed.x + 1, bar.x + bar.width >= observed.x + observed.width - 1 {
                return nil
            }
            if barBottom < bottom { top = barBottom }
        }
        return FTRect(x: observed.x, y: top, width: observed.width, height: bottom - top)
    }

    /// OS の入力補助バーの位置から言えるキーボードの枠(バーの上端から画面の下端まで)。バーだけの表示(ハードウェアキーボード)は
    /// 下の安全領域のすぐ上に着くので、すき間がバー1本ぶんより大きいときだけ「下にキーがある」と言う
    public static func keysUnderBar(_ bar: FTRect, screenBottom: Double, safeAreaBottom: Double) -> FTRect? {
        guard bar.width > 0, bar.height > 0, bar.y >= 0,
              screenBottom - safeAreaBottom - (bar.y + bar.height) > bar.height else { return nil }
        return FTRect(x: bar.x, y: bar.y, width: bar.width, height: screenBottom - bar.y)
    }
}

/// scrollFrame 無しのスクロールで、指を置く点(画面中央)に触れうる要素だけを対象にする判定
/// (in-app の自前描画の AX 走査が使う)。XCUITest / Android は画面中央を実際に払うので、in-app も
/// 同じ容器だけを動かす —— 「余地のある最大の容器」や「木の順で最初に受理した要素」を動かすと、
/// 同じシナリオが iOS の既定ブリッジでだけ別の容器(画面下のカルーセル等)を動かした。
public enum ScrollPointReach {
    /// 枠が点を含むか。**枠の大きさが 0 の要素は通す**(枠を申告しない入れ物。ここで刈ると
    /// その下の容器まで届かず、ふだんの縦スクロールまで XCUITest へ落ちる)
    public static func mayReach(frame: FTRect, x: Double, y: Double) -> Bool {
        guard frame.width > 0, frame.height > 0 else { return true }
        return x >= frame.x && x <= frame.x + frame.width && y >= frame.y && y <= frame.y + frame.height
    }

    /// 指を置く点で走査するとき、この枠の要素に scroll を受理させてよいか。**画面の根の全体を覆う要素は
    /// 「指の下の容器」と言えない**ので受理させない(中へは降りる)。Flutter の意味木の根の入れ物は、画面中央に
    /// 縦リストしか無いのに横の scroll を受理し、画面下のカルーセルを動かしていた(E2E-Flutter S0091 scene 5)。
    /// 画面いっぱいのリストがこれで外れても、in-app は 501 を返して XCUITest の実スワイプへ回るだけ(誤って動かさない)。
    /// 1pt は枠の丸めの許容
    public static func mayAccept(frame: FTRect, rootWidth: Double, rootHeight: Double) -> Bool {
        guard rootWidth > 0, rootHeight > 0 else { return true }
        let coversRoot = frame.x <= 1 && frame.y <= 1
            && frame.x + frame.width >= rootWidth - 1 && frame.y + frame.height >= rootHeight - 1
        return !coversRoot
    }
}

/// `POST /waitForSettle`(DSL の waitForSettle。XCUITest ランナー v174〜・Android v100〜。**in-app は持たない** = 501。
/// inapp-boost モードは最初から XCUITest 側へ送る)。ブリッジの中でスクリーンショットを撮り続け、比べる範囲の画素が `quietMs` の間
/// 1 度も変わらなくなったら返す。**画像はホストへ出さない**(判定はブリッジの中で完結)。上限は最初の撮影から数える
public struct WaitForSettleRequest: Codable, Sendable, Equatable {
    /// 比べる範囲(snapshot と同じ座標系 = iOS pt / Android px)。nil = 画面全体。
    /// どちらも `BridgeAPI.waitForSettleCompareRect` で各辺を削った内側を比べる
    public var region: FTRect?
    /// 静止の窓(ms。`BridgeAPI.waitForSettleQuietRangeMs`)
    public var quietMs: Int
    /// 待ちの上限(ms。`BridgeAPI.waitForSettleTimeoutRangeMs`)
    public var timeoutMs: Int
    public init(region: FTRect?, quietMs: Int, timeoutMs: Int) {
        self.region = region
        self.quietMs = quietMs
        self.timeoutMs = timeoutMs
    }
}

public struct WaitForSettleResponse: Codable, Sendable, Equatable {
    /// true = 窓の間、画素が変わらなかった / false = 上限まで変わり続けた
    public var settled: Bool
    /// 最初の撮影から返すまで(ms)
    public var elapsedMs: Int
    /// 撮影した枚数
    public var frames: Int
    /// settled == false のときだけ: 最後に変わった2枚の差の外接矩形(比べた範囲の中・snapshot の座標系)。求められなければ nil
    public var lastChangeRegion: FTRect?
    /// false = 画素を比べられない端末(画面が2枚以上の iOS)なので `settled` は画素の答えではない。静止の窓はホストが木で数える。
    /// nil = 比べた
    public var comparedPixels: Bool?
    public init(settled: Bool, elapsedMs: Int, frames: Int, lastChangeRegion: FTRect? = nil, comparedPixels: Bool? = nil) {
        self.comparedPixels = comparedPixels
        self.settled = settled
        self.elapsedMs = elapsedMs
        self.frames = frames
        self.lastChangeRegion = lastChangeRegion
    }
}

/// `POST /quiet`(**Android ブリッジだけ**。iOS のブリッジは持たないので iOS の `bridgeProtocolVersion` は上げない)。
/// アプリの a11y イベントが静かになるまでブリッジの中で待つ(最長 `capMs`)。入力は注入しない読むだけの口
public struct QuietRequest: Codable, Sendable, Equatable {
    /// 待ちの上限(ms。ブリッジが 0...5000 へ丸める)
    public var capMs: Int
    public init(capMs: Int) {
        self.capMs = capMs
    }
}

public struct QuietResponse: Codable, Sendable, Equatable {
    public var ok: Bool
    /// true = 静穏で返った / false = 上限で返った
    public var quiet: Bool
    /// 待った時間(ms)
    public var waitedMs: Int
    public init(ok: Bool, quiet: Bool, waitedMs: Int) {
        self.ok = ok
        self.quiet = quiet
        self.waitedMs = waitedMs
    }
}

public struct SwipeRequest: Codable {
    public var direction: FTSwipeDirection
    /// **スクロールが目的**の swipe か(scrollTo / scrollToEdge / scrollDown が立てる)。
    /// DSL の `swipe` はジェスチャそのものが目的なので立てない。
    ///
    /// 読むのは2つ。①in-app の Compose/Flutter: スクロールは UIAccessibility の scroll
    /// アクションで代行できるが、**ジェスチャ目的の swipe を同じ経路へ流すと、画面内の
    /// スクロール可能な親が受理してしまい、ジェスチャ検出パッドに届かないまま 200 を返す**
    /// (実測: E2E-Flutter のジェスチャ画面が黙って空振りした)。②Android ブリッジ: 立っていない(gesture)
    /// ときは最後の MOVE の直後に離す(`InputInjector.swipe` の liftImmediately)。
    /// 旧ブリッジは無視して従来動作(挙動が変わるので handleSwipe 側の変更とセットで版を上げる)
    public var scroll: Bool?
    /// 指の移動距離(画面比)。**Android ブリッジだけが読む**。未指定はブリッジの軸別既定
    /// (縦 0.4・横 0.6 = 従来の固定座標と同一)。ホストは送らない(計測・将来の override 用の口。
    /// 広げると始点がスクロール領域の外に出る罠は BridgeClient.edgeSwipeDurationMs のコメント)
    public var distance: Double?
    /// ストローク時間(ms)。短いほど離す瞬間の速度が上がりフリングが伸びる
    public var durationMs: Int?
    /// ACTION_UP の eventTime を MOVE と同じ合成時刻にするか。**Android の View/Compose では
    /// これが false(= 実時計)だとフリングが出ない**(実測: 276px → 1,156px)。
    /// 既定 false(挙動は変えない)。Flutter は eventTime でなくアプリ側の壁時計で止まりを測る(最後の MOVE から
    /// UP まで 40ms 超で速度 0)ので、gesture とフリングはブリッジが最後の MOVE の直後に離す(InputInjector.swipe)
    public var fling: Bool?
    /// スワイプ速度(points/sec)。**XCUITest ランナーだけが読む**(`XCUIGestureVelocity`)。
    /// nil = `swipeUp()` 等の既定速度。Android は距離とストローク時間で速度を決めるので読まない
    public var velocity: Double?
    /// **スクロール領域を指定したときの実座標**(snapshot の screen と同じ座標系)。
    /// ホストが `ScrollGeometry` で計算して送る。**nil = 全画面固定**(ブリッジ側の
    /// 軸別既定で計算する)。両 OS のブリッジがこれを読む —— 経路を分けると
    /// 「どこをスクロールするか」の決定がブリッジごとに割れるため。
    /// **in-app ブリッジは座標を撃たずに「対象と移動量」として読む**: 始点は必ず対象領域の
    /// 内側にある(ホストがマージンを内側に取る)ので動かすスクロールビュー/AX 要素の特定に使い、
    /// 始点と終点の差を contentOffset の移動量に使う。これで in-app でもマージンが効く
    public var path: FTSwipePath?
    /// **端まで送るのが目的**の swipe か(scrollToEdge が立てる。`scroll` と必ず同時に立つ)。
    /// **contentOffset を直接動かすブリッジだけが読む** = in-app の UIKit/SwiftUI と WKScrollView。
    /// あの経路にジェスチャは無く慣性も無いので「1回 = ビューポートの 85%」を刻む理由が無く、
    /// 長文(利用規約等)では**ページ数ぶんの往復**をホストに払わせていた。立っていれば
    /// コンテンツの端まで1回で寄せる。
    ///
    /// 実ジェスチャを撃つブリッジ(XCUITest・Android)は**読まない** —— あちらは指を動かす以上の
    /// ことはできないので、端の判定はホストのループが持つ(`velocity`/`fling` が
    /// 速さのノブ)。旧ブリッジは無視して従来どおりページ送りする(正しいが遅いまま)
    public var edge: Bool?
    public init(direction: FTSwipeDirection, scroll: Bool? = nil,
                distance: Double? = nil, durationMs: Int? = nil, fling: Bool? = nil,
                velocity: Double? = nil, path: FTSwipePath? = nil, edge: Bool? = nil) {
        self.path = path
        self.direction = direction
        self.scroll = scroll
        self.distance = distance
        self.durationMs = durationMs
        self.fling = fling
        self.velocity = velocity
        self.edge = edge
    }
}

/// POST /pickerValue(**XCUITest ランナーだけ**。同期相手: Runner/.../BridgeRouter.swift handlePickerValue)。
/// pickerWheel を `adjust(toPickerWheelValue:)` で合わせる。**ref でなく frame で指す**: inapp-boost モードでは
/// ホストの木の ref が in-app の名前空間でここでは通じない(ランナーは frame が1pt 以内で一致する pickerWheel を引く)。
/// `candidates` は順に試す(行の文字と value の文字が違うピッカーがあるため。`PickerValueMatch.iosCandidates`)
public struct PickerValueRequest: Codable {
    public var frame: FTRect
    public var identifier: String?
    public var candidates: [String]
    public init(frame: FTRect, identifier: String? = nil, candidates: [String]) {
        self.frame = frame
        self.identifier = identifier
        self.candidates = candidates
    }
}

/// `matched` = 値が動いた/候補と一致した最初の候補(nil = どの候補でも変わらなかった)・`value` = 最後に読めた値
/// (nil = 読めなかった)・`tried` = 渡した候補・`note` = adjust が投げた例外の文言(あったときだけ。事実のまま)。
/// 照合の判定はホスト(`PickerValueMatch.matches`)
public struct PickerValueResponse: Codable {
    public var matched: String?
    public var value: String?
    public var tried: [String]
    public var note: String?
    public init(matched: String?, value: String?, tried: [String], note: String? = nil) {
        self.matched = matched
        self.value = value
        self.tried = tried
        self.note = note
    }
}

/// POST /pickerStep(**Android ブリッジだけ**。同期相手: AndroidRunner/.../BridgeRouter.java handlePickerStep)。
/// NumberPicker を a11y の ACTION_SCROLL_FORWARD/BACKWARD で1段送る。`direction` = "forward" / "backward"
public struct PickerStepRequest: Codable {
    public var ref: Int
    public var direction: String
    public init(ref: Int, direction: String) {
        self.ref = ref
        self.direction = direction
    }
}

/// `performed` = 送りの a11y 操作が受理されたか・`value` = 整定後に中の EditText から読み直した文字(nil = 読めなかった)
public struct PickerStepResponse: Codable {
    public var performed: Bool
    public var value: String?
    public init(performed: Bool, value: String?) {
        self.performed = performed
        self.value = value
    }
}

/// POST /pickerType(**Android ブリッジだけ**。同期相手: AndroidRunner/.../BridgeRouter.java handlePickerType)。
/// NumberPicker の入力欄へ value をキー入力で打って焦点を外す(途中の値を通らない)
public struct PickerTypeRequest: Codable {
    public var ref: Int
    public var value: String
    public init(ref: Int, value: String) {
        self.ref = ref
        self.value = value
    }
}

/// `typed` = キーを送ったか(false = 何も撃っていない: キーで書けない値・入力欄が無い・焦点を移せない)・
/// `value` = その後に読み直した値(nil = 読めなかった)・`keyboardClosed` = 焦点で OS が出したキーボードを閉じたか(typed のときだけ)
public struct PickerTypeResponse: Codable {
    public var typed: Bool
    public var value: String?
    public var keyboardClosed: Bool?
    public init(typed: Bool, value: String?, keyboardClosed: Bool? = nil) {
        self.typed = typed
        self.value = value
        self.keyboardClosed = keyboardClosed
    }
}

/// POST /sliderStep(**in-app ブリッジと Android ブリッジ**。同期相手: InAppBridge/Sources/InAppBridge.swift handleSliderStep・
/// AndroidRunner/.../BridgeRouter.java handleSliderStep)。スライダーを1段動かして値を読み直す。`direction` = "increment" / "decrement"
/// (in-app = accessibilityIncrement / Decrement・Android = ACTION_SCROLL_FORWARD / BACKWARD)。ref はそのブリッジの直近の木の番号。
/// 調整できる要素でなければ 422(何も撃たない)。XCUITest ランナーは持たない(404 = ホストが /sliderPosition へ回る)
/// `area`(Android だけが読む)= セレクタで決まった要素の枠。ref のノードがスライダーならそのノードを動かし、入れ物のときだけ
/// 毎回この中から探し直す(Flutter のつまみは値と一緒に動くので、撮った時点の中心には居ない)。in-app は ref の AX 要素を直接使う
public struct SliderStepRequest: Codable {
    public var ref: Int
    public var direction: String
    public var area: FTRect?
    public init(ref: Int, direction: String, area: FTRect? = nil) {
        self.ref = ref
        self.direction = direction
        self.area = area
    }
}

/// `performed` = 操作が受理されたか・`value` = 撃った後に読み直した値(nil = 読めなかった)・
/// `actions` = 撃てなかったとき(Android)にそのノードが持っていた a11y 操作の名前(失敗文に事実として出す。撃てた回は nil)
public struct SliderStepResponse: Codable {
    public var performed: Bool
    public var value: String?
    public var actions: [String]?
    public init(performed: Bool, value: String?, actions: [String]? = nil) {
        self.performed = performed
        self.value = value
        self.actions = actions
    }
}

/// POST /sliderSet(**Android ブリッジだけ**。同期相手: BridgeRouter.java handleSliderSet)。ACTION_SET_PROGRESS で値を直接置く。
/// `value` は RangeInfo の単位(木の value と同じ数)。`supported` = そのノードが SET_PROGRESS を持つか(false なら何も撃っていない
/// = ホストは /sliderStep で1段ずつ合わせる)
public struct SliderSetRequest: Codable {
    public var ref: Int
    public var value: Double
    /// SliderStepRequest.area と同じ
    public var area: FTRect?
    public init(ref: Int, value: Double, area: FTRect? = nil) {
        self.ref = ref
        self.value = value
        self.area = area
    }
}

/// `actions` = SliderStepResponse.actions と同じ(supported が false の回だけ)
public struct SliderSetResponse: Codable {
    public var supported: Bool
    public var performed: Bool
    public var value: String?
    public var actions: [String]?
    public init(supported: Bool, performed: Bool, value: String?, actions: [String]? = nil) {
        self.supported = supported
        self.performed = performed
        self.value = value
        self.actions = actions
    }
}

/// POST /sliderPosition(**XCUITest ランナーだけ**。同期相手: Runner/.../BridgeRouter.swift handleSliderPosition)。
/// frame が1pt 以内で一致する slider 型の要素を `adjust(toNormalizedSliderPosition:)` で動かす(`position` nil = 動かさず読むだけ)。
/// **ref でなく frame で指す**(PickerValueRequest と同じ理由)。slider 型でない(Compose・RN・Flutter の iOS は other)なら 422
public struct SliderPositionRequest: Codable {
    public var frame: FTRect
    public var identifier: String?
    public var position: Double?
    public init(frame: FTRect, identifier: String? = nil, position: Double?) {
        self.frame = frame
        self.identifier = identifier
        self.position = position
    }
}

/// `position` = 撃った後の normalizedSliderPosition・`value` = 撃った後に読んだ値(nil = 読めなかった)
public struct SliderPositionResponse: Codable {
    public var position: Double
    public var value: String?
    public init(position: Double, value: String?) {
        self.position = position
        self.value = value
    }
}

/// POST /pinch(2本指のズーム。DSL の pinchOut / pinchIn)。**指の置き方はホスト(`PinchGesture`)が
/// `fingers` に組んで送り、ブリッジは再生するだけ**。`identifier` は XCUITest ランナーが非公開の
/// ポインタイベント API を持たないときの縮退先(`XCUIElement.pinch` = 要素単位)のためだけに運ぶ
/// (同期相手: Runner / InAppBridge / AndroidRunner の handlePinch)
public struct PinchRequest: Codable {
    /// 拡大率。> 1 = 拡大(指を開く) / 0 < scale < 1 = 縮小(指を閉じる)。
    /// **XCUITest は scale と velocity の符号が食い違うと例外を投げる**ので、velocity は
    /// ランナー側が scale から導出する(ホストからは送らない)
    public var scale: Double
    /// ジェスチャの所要時間(秒)。Android のストローク時間・iOS の velocity 算出に使う
    public var durationSeconds: Double?
    /// 対象領域(snapshot の screen と同じ座標系)。nil = 画面全体。**ブリッジは読まない**
    /// (`fingers` を組んだ元。XCUITest の縮退時の注記の有無にだけ使う)
    public var frame: FTRect?
    /// 対象の accessibility identifier。nil / 解決不能 = アプリ全体。**XCUITest だけが読む**
    public var identifier: String?
    /// 指2本の経路(ホストの `PinchGesture` が OS ごとの規則で組む = 指の置き方の唯一の定義元)。
    /// **ブリッジは指を自分で置かず、これを再生する**(in-app・Android は必須)。XCUITest は非公開 API が
    /// 無いときだけ読まずに `identifier` の要素ピンチへ縮退する。nil は iOS の「対象なし = アプリ全体の
    /// 要素ピンチ」だけ
    public var fingers: [GestureFinger]?
    public init(scale: Double, durationSeconds: Double? = nil,
                frame: FTRect? = nil, identifier: String? = nil, fingers: [GestureFinger]? = nil) {
        self.fingers = fingers
        self.scale = scale
        self.durationSeconds = durationSeconds
        self.frame = frame
        self.identifier = identifier
    }
}

/// POST /gesture(指ごとの時刻つき経路を1回で再生する。DSL の gesture / MCP の ft_gesture)。
/// 座標は snapshot の screen と同じ座標系(iOS = pt / Android = px)・`t` はジェスチャ開始からの秒。
/// 各指の**最初の点で押し、最後の点で離す**(同じ座標の点が続く区間 = 静止)。
/// **ホストは `TouchGesture.validate` を通した形だけを送る**(本数・時刻の単調性・画面内・上限)が、
/// ブリッジも同じ上限で断る(古いホスト・直叩きから testmanagerd を守る。v125 の秒数の門と同じ理由)。
/// 点の間はブリッジが自分の刻みで補間する(同期相手: Runner の handleGesture /
/// AndroidRunner BridgeRouter.handleGesture / InputInjector.gesture)
public struct GestureRequest: Codable, Equatable, Sendable {
    public var fingers: [GestureFinger]
    public init(fingers: [GestureFinger]) { self.fingers = fingers }
    /// 最後の指が離れる時刻(秒)
    public var totalSeconds: Double {
        fingers.compactMap { $0.points.last?.t }.max() ?? 0
    }
}

public struct GestureFinger: Codable, Equatable, Sendable {
    public var points: [GesturePoint]
    public init(points: [GesturePoint]) { self.points = points }
}

public struct GesturePoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var t: Double
    public init(x: Double, y: Double, t: Double) {
        self.x = x
        self.y = y
        self.t = t
    }
}

public struct PressRequest: Codable {
    public var ref: Int?
    public var x: Double?
    public var y: Double?
    public var duration: Double
    /// `TapRequest.expect` と同じ
    public var expect: RefExpectation?
    public init(ref: Int? = nil, x: Double? = nil, y: Double? = nil, duration: Double,
                expect: RefExpectation? = nil) {
        self.ref = ref
        self.x = x
        self.y = y
        self.duration = duration
        self.expect = expect
    }
}

/// POST /hold(XCUITest ランナーと Android ブリッジ。in-app には無い = 404 でホストが XCUITest へ回す)。
/// **指を置いたら応答を返し、`duration` 秒後にブリッジが自分で離す**(応答は離すのを待たない)。
/// `/press` は離すまで応答せず、その間ブリッジは木もスクショも返せない(要求を1本ずつ処理する)ので、
/// 押している間だけ出る部品(ツールチップ)を検証できなかった。DSL の `hold { }` が使う。
/// 同期相手: Runner/.../BridgeRouter.swift handleHold・AndroidRunner/.../BridgeRouter.java handleHold
public struct HoldRequest: Codable {
    public var x: Double
    public var y: Double
    public var duration: Double
    public init(x: Double, y: Double, duration: Double) {
        self.x = x
        self.y = y
        self.duration = duration
    }
}

/// POST /scrollAction(**Android ブリッジだけ**。同期相手: AndroidRunner/.../BridgeRouter.java handleScrollAction)。
/// 端送りの1本を a11y のスクロール操作で送る。(x, y) は指を置く容器の内側の点(ホストの容器推定と同じ「最小」の規則で
/// ブリッジが容器を引き直す)。`finger` は指の動き(中身は逆へ動く)
public struct ScrollActionRequest: Codable {
    public var finger: FTSwipeDirection
    public var x: Double
    public var y: Double
    public init(finger: FTSwipeDirection, x: Double, y: Double) {
        self.finger = finger
        self.x = x
        self.y = y
    }
}

/// `performed` = 操作を撃って容器が受理した / `atEdge` = 軸の合う容器はあるが送る向きの操作を申告していない
/// (もう端。呼び手はドラッグを撃たない)。どちらも false/nil = 宛先が決まらない → 呼び手は従来のドラッグへ落ちる
public struct ScrollActionResponse: Codable {
    public var performed: Bool
    public var atEdge: Bool?
    /// 宛先を代えて送った事実(入れ子の容器へ送った等。BridgeRouter.handleScrollAction)。省略可 = 通常の経路
    public var note: String?
    public init(performed: Bool, atEdge: Bool? = nil, note: String? = nil) {
        self.performed = performed
        self.atEdge = atEdge
        self.note = note
    }
}

public struct OKResponse: Codable {
    public var ok: Bool
    /// 通常と違う経路を通ったときの短い説明(既定 nil)。失敗ではなく観測用(例: InAppBridge.handleTap の
    /// activate 不発→合成タッチ)。throw にしない代わりに StepExecutor.driverFallback へ載せて可視化する。
    public var note: String?
    /// **端送り(`SwipeRequest.edge`)で「もう端に着いていた」**(= 動かせなかった)なら true、
    /// **確かに動かした**なら false(v116〜。contentOffset を動かした経路だけ。AX の受理は端でも起きるので含めない)。位置を直接動かすブリッジだけが答えられる事実で、
    /// ホストは true で「署名が2回続けて不変」を待たずに切り上げ、false で「動いた」と数える
    /// (`AppDriver.reachedEdgeOnLastSwipe`)。答えられない経路は nil = 従来どおりの判定。
    /// 探索の枠つきの送りでは、in-app の自前描画の容器が送りを断った回だけ true(`StepExecutor.refusedSearchSend`)
    public var atEdge: Bool?
    /// in-app の ref タップ(`/tap` の ref 指定)が立てる(v159〜)。XCUITest ランナーは `TapRequest.probeStaleRef` の
    /// 測定のときだけ `.movedBeforeFire` を立てる(v211〜)。`TapHitAreaMiss` の doc
    public var hitAreaMiss: TapHitAreaMiss?
    /// in-app の ref タップ(`/tap` の ref 指定)がどう押したか(`TapDelivery`)。他の経路・他のブリッジは nil
    public var tapDelivery: TapDelivery?
    /// XCUITest ランナーが押す前に、画面(木)が止まるのを待った時間(ミリ秒・XCTest の知らせを待った分も含む)。
    /// 知らせがすぐ来て木を読まなかった回・待たない回・他のブリッジは nil。測る口で、ホストの挙動は変えない
    public var stableWaitMs: Int?
    /// XCUITest ランナーの `/type`(`TypeRequest.clearFirst`)が立てる: 前の中身が残ったが、欄が動いたか焦点が離れていて消せなかった
    /// (`note` にも同じ事実が載る)。本文の末尾の改行も送っていない。ホストは改行のある手・Enter が続く手を失敗にし、以後の Enter を送らない
    /// (`BridgeClient.type`・`TypeClearFirstScope.leftoverSeen`)
    public var leftoverNotCleared: Bool?
    /// in-app の `/clear` が消した欄(`ClearedFieldReport`)。他のブリッジ・中身を読めない欄は nil
    public var clearedField: ClearedFieldReport?
    /// in-app の座標タップ(`/tap` の x/y)がどこへ届いたか(`TapReceipt`)。測る口で、ホストは足跡に残すだけ(判定に使わない)
    public var tapReceipt: TapReceipt?
    public init(ok: Bool = true, note: String? = nil, atEdge: Bool? = nil, hitAreaMiss: TapHitAreaMiss? = nil,
                tapDelivery: TapDelivery? = nil, stableWaitMs: Int? = nil, leftoverNotCleared: Bool? = nil,
                clearedField: ClearedFieldReport? = nil, tapReceipt: TapReceipt? = nil) {
        self.ok = ok
        self.note = note
        self.atEdge = atEdge
        self.hitAreaMiss = hitAreaMiss
        self.tapDelivery = tapDelivery
        self.stableWaitMs = stableWaitMs
        self.leftoverNotCleared = leftoverNotCleared
        self.clearedField = clearedField
        self.tapReceipt = tapReceipt
    }
}

/// 消した欄の、消す直前の中身と受け口の枠(スクリーン座標 pt)。木に焦点を出さない構成(iOS の Compose)で、どの欄の何を消したかを
/// ホストが知る唯一の口。伏せ字の欄・中身を読めない受け口(Flutter・Web)では作らない
public struct ClearedFieldReport: Codable, Equatable, Sendable {
    public var text: String
    public var frame: FTRect
    public init(text: String, frame: FTRect) {
        self.text = text
        self.frame = frame
    }
}

/// in-app の座標タップの届き先(型名だけ。文字は載せない)
public struct TapReceipt: Codable, Equatable, Sendable {
    /// 撃った窓の型名
    public var window: String
    /// その点で当たり判定が答えた view の型名(どの窓も答えなければ nil)
    public var receiver: String?
    public var delivery: TapDelivery
    public init(window: String, receiver: String?, delivery: TapDelivery) {
        self.window = window
        self.receiver = receiver
        self.delivery = delivery
    }
}

/// in-app の ref タップの撃ち方。**`activate` は座標を撃たない**(要素の accessibilityActivate が受けた)ので、ホストが木の幾何から
/// 言う「中心の覆いに当たったかも」は起こりえない。`syntheticTouch` は中心(取り直した枠の中心)へ合成タッチを撃った
public enum TapDelivery: String, Codable, Sendable {
    case activate
    case syntheticTouch
}

/// **3つ目の種類 `.movedBeforeFire` は別系統**(XCUITest ランナーの測定用。種類の doc)。以下は in-app の2つ:
/// in-app が ref タップで要素を直接撃ったとき(accessibilityActivate、または activate 不発の合成タッチ ——
/// **合成タッチは要素が載っている窓へ直接送るので、手前の窓(inputAccessoryView 等)を素通りする**)、
/// **撃った点(activate なら枠の中心 = 座標タップ・XCUITest が押す点)で本物のタッチを受ける view が、
/// 要素ともその祖先・子孫とも無関係だった**という事実。判定はブリッジの1箇所(InAppBridge の
/// `hitAreaMiss(node:at:)`)で、撃つ点1つにつき UIView の hitTest を1回だけ行う。**判定できない(要素が
/// UIView に辿れない・点がどの窓にも入らない)ときと、届くときは nil**(判定不能を「外れ」に畳まない)。
/// 撃ち直し・赤にすることには使わない(撃った後は注記 `StepNote.inAppTapOutsideHitArea` と ft_tap の文言だけ)。**例外**: 要求の
/// `TapRequest.handOffWhenHitElsewhere` のときだけ `.receivedBy` を押す前に断る(`BridgeAPI.realTouchElsewhereReason`)
/// **もう1つの事実(v160〜)**: UIView でない AX 要素を activate で撃ったとき、**枠の中心が押せる範囲の外だと
/// 活性化の点から言い切れた**(`.activationPoint`。判定は `activationPointMiss` = 純粋関数)。SwiftUI の
/// `.contentShape` 抜け(文字の部分しか押せない)は hitTest にも AX の当たり判定にも出ず、割れたのはこの点だけ
/// だった(MN-77)。使ってよいフレームワークは `AppUIFramework.activationPointMarksHitArea`。
/// UIView の要素は hitTest が答えるので対象外(UIStepper・UITextView 等は活性化の点が中心に無いのが正常)
public struct TapHitAreaMiss: Codable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        /// 枠の中心で本物のタッチを受けたのは無関係な view(型名。例: `ChatInputBar`)
        case receivedBy(String)
        /// activate が使う活性化の点(スクリーン座標 pt)。枠の中心からずれていた
        case activationPoint(x: Double, y: Double)
        /// XCUITest ランナーの座標タップ(`TapRequest.probeStaleRef` のときだけ・v211〜): 撃つ直前に撮り直した木で、
        /// ref の要素がもう控えた枠に居なかった(`StaleRefGuard.isStillPresent`)。x/y は控えた枠の中心 = 撃った点
        case movedBeforeFire
    }
    /// 枠の中心(スクリーン座標 pt。座標タップ・XCUITest が押す点)。`.activationPoint` は撃つ瞬間の
    /// `accessibilityFrame` の中心(活性化の点と同じ時刻の枠で比べる。保持している枠は動く要素で古い)
    public var x: Double
    public var y: Double
    public var kind: Kind
    public init(x: Double, y: Double, kind: Kind) {
        self.x = x
        self.y = y
        self.kind = kind
    }
    public init(x: Double, y: Double, receiver: String) {
        self.init(x: x, y: y, kind: .receivedBy(receiver))
    }

    /// 活性化の点(押せる範囲の中心)から、**枠の中心がその範囲の外だと言い切れる**ときだけ事実を返す。
    /// 押せる範囲は活性化の点を中心とし枠に収まる、という前提だけを使う: その点を中心に枠へ収まる最大の
    /// 範囲(各軸で近い辺までの距離が半径)が枠の中心に届かなければ、本当の範囲も届かない
    /// (= 活性化の点が枠の外側 4 分の 1 の帯にある)。**閾値の定数を持たない** —— 1 画素の許容では SwiftUI の
    /// Toggle(1.0pt ずれ)で発火した。有限でない点(`(inf, inf)`)・枠の外の点・面積 0 の枠は判定不能 = nil
    public static func activationPointMiss(activationX ax: Double, activationY ay: Double,
                                           frameX x: Double, frameY y: Double,
                                           width w: Double, height h: Double) -> TapHitAreaMiss? {
        guard ax.isFinite, ay.isFinite, w > 0, h > 0 else { return nil }
        let reachX = min(ax - x, x + w - ax)
        let reachY = min(ay - y, y + h - ay)
        guard reachX >= 0, reachY >= 0 else { return nil }
        let cx = x + w / 2
        let cy = y + h / 2
        guard abs(cx - ax) > reachX || abs(cy - ay) > reachY else { return nil }
        return TapHitAreaMiss(x: cx, y: cy, kind: .activationPoint(x: ax, y: ay))
    }
}

/// POST /appstate(DSL の appIs)。読み取り専用でセッション不要
/// (両ブリッジとも requireApp() を経由しない。同期相手: Runner/FleetestRunnerUITests/BridgeRouter.swift handleAppState /
/// InAppBridge/Sources/InAppBridge.swift handleAppState)。
public struct AppStateRequest: Codable {
    public var bundleID: String
    public init(bundleID: String) { self.bundleID = bundleID }
}

public struct AppStateResponse: Codable {
    public var foreground: Bool
    public init(foreground: Bool) { self.foreground = foreground }
}

public struct ErrorResponse: Codable {
    public var error: String
    /// 機械可読な断りの理由(文言ではなくこれで分岐する)。`BridgeAPI.staleRefReason` / `BridgeAPI.systemAlertBlockedReason` / `BridgeAPI.realTouchElsewhereReason`。
    /// 無いエラーは省略(nil)= 従来どおり status と本文だけ
    public var reason: String?
    public init(error: String, reason: String? = nil) {
        self.error = error
        self.reason = reason
    }
}

/// ホストが ref に対して期待する要素の目印。**位置・ラベルは入れない**(値の表示やスクロールで変わる =
/// 誤って断る)。identifier が両方にあって違う、または型が違うときだけ矛盾とみなす(`StaleRefGuard`)
public struct RefExpectation: Codable, Sendable, Equatable {
    public var identifier: String?
    /// 正規化後の型名(`ElementInfo.type`)
    public var type: String
    public init(identifier: String?, type: String) {
        self.identifier = identifier
        self.type = type
    }
    public init(_ element: ElementInfo) {
        self.init(identifier: element.identifier, type: element.type)
    }
}

/// ref を撃つ前の「その要素はまだそこにあるか」の判定(純粋関数。XCUITest ランナーがコンパイルして使い、
/// ホストのテストも同じ実装を通す)。ブリッジの ref の表は直近の /snapshot のもの —— 画面が切り替わった後に
/// 古い ref を撃つと、同じ座標にある別の物(送信・購入ボタン等)を押す
public enum StaleRefGuard {
    /// frame の一致の許容[pt]。`/hittable` の一致判定(1pt の丸め)と同じ
    public static let frameTolerance: Double = 1

    /// B: ホストの期待と、ブリッジが ref に控えている要素が矛盾するか。期待が無ければ矛盾しない
    public static func contradicts(_ expect: RefExpectation?, stored: ElementInfo) -> Bool {
        guard let expect else { return false }
        if ElementInfo.normalizedType(expect.type) != ElementInfo.normalizedType(stored.type) { return true }
        if let a = expect.identifier, !a.isEmpty, let b = stored.identifier, !b.isEmpty, a != b { return true }
        return false
    }

    /// A: 控えた要素が、撮り直した木の中にまだ同じ枠で居るか。identifier があればそれ、無ければ型+ラベルで同じ要素と
    /// みなし、枠は `frameTolerance` 以内で一致を要する。`snapshot` = `stored` を控えた木の全要素。
    /// **同じ見た目の要素がほかにもあるとき**(行ごとの「削除」)は、枠と見た目の一致では隣の行と区別できないので、
    /// 同じ行の顔ぶれが入れ替わっていないかも見る(`rowCompanionMoved`)。見た目が唯一なら枠と見た目だけ
    public static func isStillPresent(_ stored: ElementInfo, snapshot: [ElementInfo], in fresh: [ElementInfo]) -> Bool {
        let storedHasID = !(stored.identifier ?? "").isEmpty
        let sameSlot = fresh.contains { candidate in
            guard sameFrame(candidate.frame, stored.frame) else { return false }
            if storedHasID { return candidate.identifier == stored.identifier }
            return candidate.type == stored.type && (candidate.label ?? "") == (stored.label ?? "")
        }
        guard sameSlot else { return false }
        func isTwin(_ e: ElementInfo) -> Bool {
            guard e.type == stored.type, (e.identifier ?? "") == (stored.identifier ?? "") else { return false }
            return storedHasID || (e.label ?? "") == (stored.label ?? "")
        }
        guard snapshot.filter(isTwin).count > 1 || fresh.filter(isTwin).count > 1 else { return true }
        return !rowCompanionMoved(row: stored.frame, snapshot.filter { !isTwin($0) }, fresh.filter { !isTwin($0) })
    }

    private struct CompanionKey: Hashable {
        let type: String
        let identifier: String
        let label: String
    }

    /// 文字か id を持ち、両方の木に1つずつある要素が、対象の行(縦の帯)へ入ったか出たか = 行がずれた証拠。
    /// **「顔ぶれが違う」だけでは数えない** —— 隣の時計・カウンタは文字が変わり続けるので、断り続けて赤になる
    /// (変わった文字は他方の木に居ない = 証拠にならない)。`value` は見ない(刻々と変わる)。
    /// 横に並ぶカルーセルが1枚ぶん送られた形(帯の中で横に動く)は見分けない
    private static func rowCompanionMoved(row: FTRect, _ before: [ElementInfo], _ after: [ElementInfo]) -> Bool {
        func uniqueFrames(_ tree: [ElementInfo]) -> [CompanionKey: FTRect] {
            var found: [CompanionKey: [FTRect]] = [:]
            for e in tree {
                let identifier = e.identifier ?? "", label = e.label ?? ""
                if identifier.isEmpty && label.isEmpty { continue }
                found[CompanionKey(type: e.type, identifier: identifier, label: label), default: []].append(e.frame)
            }
            return found.compactMapValues { $0.count == 1 ? $0[0] : nil }
        }
        func sharesRow(_ f: FTRect) -> Bool {
            (f.centerY > row.y && f.centerY < row.y + row.height) || (row.centerY > f.y && row.centerY < f.y + f.height)
        }
        let now = uniqueFrames(after)
        return uniqueFrames(before).contains { key, was in
            guard let frame = now[key] else { return false }
            return sharesRow(was) != sharesRow(frame)
        }
    }

    /// タップ・ダブルタップ・長押しを撃つ直前に読んだ木(待ちが木を読んで整定した回はその木)で、控えた要素がもう控えた枠に
    /// 居ないか。true なら撃たずに `stale-ref` で断る(押す点は控えた枠から決める = ホストが動きの途中の画面を読んでいると、
    /// 待ちの後に古い点を押して下から上がってきた別の行に当たり ok になった。Apple マップの経路のシート)。
    /// 木が読めない・控えが無いときは false = 従来どおり撃つ(確かめられないことを理由に撃てていた操作を失敗させない)
    public static func movedSinceSnapshot(_ stored: ElementInfo?, snapshot: [ElementInfo], in freshTree: [ElementInfo]?) -> Bool {
        guard let stored, let freshTree else { return false }
        return !isStillPresent(stored, snapshot: snapshot, in: freshTree)
    }

    /// 断りの理由の書き出し(枠は同じで文字だけが変わった)。DSL の失敗文が対処を足す目印(`StepExecutor+DriverFailureText`。
    /// 表示の整形だけ = この一致で failureKind・撃ち直しを決めない)
    public static let textChangedMarker = "the frame is unchanged but the text there changed"

    /// 断る理由の文。**断るかどうかは変えない**(判定は `isStillPresent`)。id の無い要素で、控えた文字がどこにも無く、
    /// 同じ枠・同じ型に別の文字があるときだけ「文字が変わった」と言う(控えた文字が他所に在れば動いた側 = `otherwise`)
    public static func refusalWhy(_ stored: ElementInfo, in fresh: [ElementInfo]?, otherwise: String) -> String {
        guard let fresh, (stored.identifier ?? "").isEmpty else { return otherwise }
        let old = stored.label ?? ""
        func sameKind(_ e: ElementInfo) -> Bool { e.type == stored.type && (e.identifier ?? "").isEmpty }
        guard !fresh.contains(where: { sameKind($0) && ($0.label ?? "") == old }),
              let now = fresh.first(where: { sameKind($0) && sameFrame($0.frame, stored.frame) }) else { return otherwise }
        return "\(textChangedMarker) from \"\(old)\" to \"\(now.label ?? "")\""
    }

    private static func sameFrame(_ a: FTRect, _ b: FTRect) -> Bool {
        abs(a.x - b.x) <= frameTolerance && abs(a.y - b.y) <= frameTolerance
            && abs(a.width - b.width) <= frameTolerance && abs(a.height - b.height) <= frameTolerance
    }
}

/// **ラベルだけを持つライブリージョン**を文字として扱うかの判定(in-app と XCUITest ランナーが共有)。
/// Flutter の iOS は SnackBar の文言を「頻繁に更新される」特性(1<<9)だけのノードで申告する
/// (実測: FlutterSemanticsObject・traits=0x200・isAccessibilityElement=true)。staticText の特性が無いので
/// 型は Other になり、id も無いので木から落ちていた(中のボタンだけが出る)。
/// **他の特性を1つでも持つノードには使わない**(型はその特性が決める。呼び手は型が Other に決まった後で呼ぶ)
public enum LiveRegionText {
    /// UIAccessibilityTraitUpdatesFrequently
    public static let updatesFrequently: UInt64 = 1 << 9

    public static func isLabelOnlyLiveRegion(traits: UInt64, label: String?) -> Bool {
        traits & updatesFrequently != 0 && !(label ?? "").isEmpty
    }
}

/// POST /tapprobe(in-app だけ)。iOS の hideKeyboard が叩く点が**木に載らないもの**(キーボード・ステータスバー・
/// キーウィンドウ以外のウィンドウ = トースト等)の上でないかを答える(InAppBridge/Sources/InAppTapProbe.swift)。
/// 押せる部品が無いかはホストがアクセシビリティの木で決める。XCUITest ランナーはこの経路を持たない(404 = 答えられない)
public struct TapProbeRequest: Codable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct TapProbeResponse: Codable, Sendable, Equatable {
    /// true = 木に載らないもの(キーボード・ステータスバー・別のウィンドウ)の上ではない。false = その上
    public let background: Bool
    /// 根拠になった view のクラス名(背景なら実際にタッチを受ける view)
    public let receiver: String?
    /// false の理由("the point is on the status bar" 等)。true なら nil
    public let reason: String?
    public init(background: Bool, receiver: String?, reason: String?) {
        self.background = background
        self.receiver = receiver
        self.reason = reason
    }
}

/// POST /pagefocus(in-app ブリッジだけ): Web の欄を**別の経路(XCUITest の座標タップ)で押す**前後に、ページの焦点を聞く。
/// 点(画面座標)つき = 押す前に、その点の欄と今の焦点をページに覚えさせる / 点なし = 覚えた欄へ焦点が移るのを `FocusWait.waitSeconds` まで待って答える
/// (移っていれば待たない)。in-app が自分で押す欄は `/type`・`/clear` の中で同じことを確かめている。
/// `cursorToEnd` = 点なしの要求で、移ったと答える前にその欄のカーソルを末尾へ寄せる(続けて XCUITest が打つ。押した点 = 値の途中に立つ)
public struct PageFocusRequest: Codable, Sendable, Equatable {
    public let x: Double?
    public let y: Double?
    public let cursorToEnd: Bool?
    public init(x: Double? = nil, y: Double? = nil, cursorToEnd: Bool? = nil) {
        self.x = x
        self.y = y
        self.cursorToEnd = cursorToEnd
    }
}

public enum PageFocusAnswer: String, Codable, Sendable {
    /// 点つきの答え: 覚えた / 押す点に要素が無い(焦点は確かめられない) / 点に WebView が無い / ページが答えない
    case marked, noTarget, noPage, noAnswer
    /// 点なしの答え: 移った / 上限まで待っても移ったと答えなかった(覚えた相手が無い・ページが変わった回を含む)
    case moved, notMoved
}

public struct PageFocusResponse: Codable, Sendable {
    public let answer: PageFocusAnswer
    public init(answer: PageFocusAnswer) { self.answer = answer }
}

/// POST /touchlands(in-app ブリッジだけ): 点 (x, y) で実際にタッチを受ける view(UIKit の当たり判定)が、各 ref の要素の
/// view(最寄りの UIView)か、その子孫か。XCUITest の `isHittable` の false を、対象と覆いの候補ごとに確かめる材料
/// (`StepExecutor.coveredTouchPlan`)。ref は直近の /snapshot の番号
public struct TouchLandsRequest: Codable, Sendable {
    public let x: Double
    public let y: Double
    public let refs: [Int]
    public init(x: Double, y: Double, refs: [Int]) { self.x = x; self.y = y; self.refs = refs }
}

public struct TouchLandsResponse: Codable, Sendable, Equatable {
    /// 実際にタッチを受ける view のクラス名(何も受けなければ nil)
    public let receiver: String?
    /// タッチがその要素の view(かその子孫)に届く ref
    public let lands: [Int]
    /// view を引けなかった ref(表に無い・UIView へ辿れない)。1つでもあれば呼び手は「分からない」と読む
    public let unresolved: [Int]
    /// 点で非公開の AX 当たり判定(`_accessibilityHitTest:withEvent:`)が答えた要素の ref(直近の /snapshot の木の要素のとき)。
    /// 答えが無い・木の要素でない・セレクタが無いときは nil = 測っていない(DR-75)。**警告の材料だけ**: Compose の最小タッチ領域で
    /// 枠の少し外の要素を返すことがあるので、呼び手は拒否にも操作の変更にも使わない
    public let axHit: Int?
    /// 点のタッチを、その要素の窓より**手前の別ウィンドウ**が受ける ref(要素の窓が分かる ref だけ)。無ければ nil。
    /// `lands` に無いだけでは断れない所(RN の文字は親が受ける)で「手前のウィンドウに当たる」と言い切る材料
    public let behindWindow: [Int]?
    public init(receiver: String?, lands: [Int], unresolved: [Int], axHit: Int? = nil, behindWindow: [Int]? = nil) {
        self.receiver = receiver
        self.lands = lands
        self.unresolved = unresolved
        self.axHit = axHit
        self.behindWindow = behindWindow
    }

    private enum CodingKeys: String, CodingKey { case receiver, lands, unresolved, axHit, behindWindow }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        receiver = try c.decodeIfPresent(String.self, forKey: .receiver)
        lands = try c.decode([Int].self, forKey: .lands)
        unresolved = try c.decode([Int].self, forKey: .unresolved)
        axHit = try c.decodeIfPresent(Int.self, forKey: .axHit)
        behindWindow = try c.decodeIfPresent([Int].self, forKey: .behindWindow)
    }
}
