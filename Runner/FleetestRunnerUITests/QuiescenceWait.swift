// QuiescenceWait.swift
// XCUITest が操作の前後に行う暗黙の quiescence 待ち(アプリからのアイドル・アニメーション完了の通知を待つ。XCTest の用語)の扱い。
// **fleetest の「整定」(ホストが木の比較で見る)とは別物** —— ここで待ちを飛ばしても整定はホストが行う。
// XCUIApplicationProcess の private メソッドを swizzle し、`skipping` が true の間は元実装を呼ばず即 return、
// それ以外は上限を縮めて元実装を呼ぶ(cappedWait)。
// - private API 依存: セレクタは Xcode バージョンで変わりうるため候補を全て試し、1つも
//   見つからなければ無効(available=false)として通常動作にフォールバックする。
// - skipping / capArmed はリクエスト処理(main queue 直列。BridgeHTTPServer 参照)からのみ触ること。
// - **type / clear / pressEnter は、知らせを返すアプリでは待ちを飛ばさず上限だけ縮める**(`QuiescenceWait.capping`。ヘッダで飛ばす口は無い)。
//   **/type だけは操作の後の待ちを飛ばす**(`skipPostEvent`。完了は読み返しが確かめる)。
//   **押す前に閾値までに知らせが来なければ、3つとも前後の待ちを飛ばす**(`BridgeRouter.inputQuiescence`。DR-344。
//   そのときキーボードの出現・焦点の移動・消去の反映は TextInput 側の焦点と値の確認が代わりに担う)
//   知らせを返すアプリではキーボード出現待ちを quiescence に依存しているので飛ばすと入力欠落の実害が出るが、縮めないと落ち着かないアプリで
//   打鍵1回ごとに XCTest の既定 60s を待つ(実測・Apple マップの経路画面: `Type` の後の "Wait for … to idle" が 60s ×2 で、
//   その間ランナーは他の要求に答えられず、読み手は再試行を繰り返した)。キーボードの出現は 1s 以内(上限 6s はその数倍)。
// - **タップ・ダブルタップ・長押し・打鍵の直前のタップは既定で待ちを飛ばす**(QuiescenceWait.around の skipByDefault)。
//   /drag・/pinch・/rotate・/systemui/*・アプリスイッチャー・ホームのジェスチャは /swipe と同じ扱い(gestureQuiescence)。
//   **アプリへの /swipe・/drag は、押す前に閾値までに知らせが来なかったときだけ XCTest の待ちを呼ばず木で見る**
//   (`BridgeRouter.appGestureQuiescence`。DR-343)
// - **操作の待ちを around / capping の外で呼ばない**(縮まらず XCTest 既定の 60s になる)。外してよいのは起動・前面化だけ
// - **飛ばさない回(スワイプ = スクロールを含む)も、操作(QuiescenceWait.around の中)の間だけ待ちの上限を
//   `quiescenceCapSeconds` に縮める**(cappedWait)。起動・前面化・入力の中の待ちは縮めない —— activate の中の待ちを
//   切ると前面化そのものが完了せずホストが 45s で時間切れになった(実測)。XCTest の上限は
//   全体で共有の `_XCTApplicationStateTimeout()`(既定 60s。起動・前面化・終了・URL も同じ値を使う)なので、
//   待ちの直前だけ `_XCTSetApplicationStateTimeout` で差し替えて戻す(WDA と同じ形)

import Foundation
import ObjectiveC
import XCTest

enum QuiescenceWait {
    /// true の間、swizzle 済み quiescence 待ちが no-op になる(待ちを飛ばす)(リクエスト毎に立てて必ず戻す)
    static var skipping = false
    /// true の間、**操作の後の**待ち(isPreEvent == false)だけを飛ばす(/type。`capping(skipPostEvent:)` が立てて戻す)。
    /// 打鍵の後の完了は読み返し(TypeReadback)が値で確かめるので二重だった —— 知らせを返さないアプリでは
    /// /type 1回が前後の待ちで 6s × 2 = 12.9s かかっていた(実測・Apple マップ)。前の待ちはキーボードの出現を兼ねるので残す
    private static var skippingPostEvent = false
    private static var postEventSkips = 0
    /// swizzle が1つ以上成功したか(/status の quiescenceControlAvailable として申告)
    private(set) static var available = false

    /// 計測用: resetTiming() 以降に **元の quiescence 待ちの中で消えた時間**(ms)。
    /// swizzle が入っている経路しか数えられないので、**available == false のときは常に 0**
    /// (「整定待ちが無かった」ではなく「測れていない」。読み手はここを取り違えないこと)。
    private(set) static var quiescenceMs: Double = 0
    static func resetTiming() { quiescenceMs = 0 }

    private static func addQuiescence(since start: DispatchTime) {
        quiescenceMs += Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
    }

    /// XCTest の「アプリが落ち着くまで待つ」の上限[秒](ユーザー決定)。実測(Simulator・ランナー5台のログ・約 1,400 回):
    /// 正常な待ちは中央値 0.01〜0.1s・95% 点 1〜1.6s・最大 5.1s。知らせが来ないアプリ(Apple マップで観測)は
    /// 既定の 60s まで止まり、その間ランナーは /status も返せない。尽きたら XCTest は知らせ無しで続行し
    /// ("App animations complete notification not received")、整定は木の観察(captureSettled 等)が担う。
    /// 尽きた回は応答の注記に出す(`takeCapNote`)。**正常な待ちの最大より短くしない** —— 上限は「イベントループが空いた」
    /// 知らせの待ちにも効き、アプリが実際に忙しいときにそれを打ち切ると、続く処理が別の待ちで長く止まる(上限 0.3s の
    /// 陽性対照で、打ち切りの後に元の待ちが戻るまで約 50s。アニメーション完了の知らせの打ち切りは問題なく続行した)。
    /// **例外はタップ系の押す前の待ち**(`waitPreEventReportingIdle`。上限 = 閾値 0.65〜2s。来なければ木で見る。DR-340):
    /// 閾値 0.01s の陽性対照・iOS 3 スイートで打ち切りの後の止まりは出なかった
    static let quiescenceCapSeconds: TimeInterval = 6

    private typealias TimeoutGetter = @convention(c) () -> Double
    private typealias TimeoutSetter = @convention(c) (Double) -> Void
    /// XCUIAutomation の非公開 C 関数(nm で `__XCTApplicationStateTimeout`)。無い Xcode では nil = 縮めない
    private static let timeoutGetter: TimeoutGetter? = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                                              "_XCTApplicationStateTimeout")
        .map { unsafeBitCast($0, to: TimeoutGetter.self) }
    private static let timeoutSetter: TimeoutSetter? = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                                              "_XCTSetApplicationStateTimeout")
        .map { unsafeBitCast($0, to: TimeoutSetter.self) }
    /// 入れ子の待ち(XCUIApplication → XCUIApplicationProcess)で、差し替えと戻しをいちばん外側だけで行う
    private static var capDepth = 0
    /// 押す前の待ちだけの上限(`waitPreEventReportingIdle` が立てて戻す)。nil = `quiescenceCapSeconds`
    private static var capOverrideSeconds: TimeInterval?
    /// 上限を差し替えている間の元の値(戻す前に例外で抜けた回の後始末に使う)
    private static var cappedFrom: Double?
    /// 上限まで待った回数(リクエストごとに takeCapNote が読んで消す)
    private static var capHits = 0
    /// true の間だけ待ちの上限を縮める(QuiescenceWait.around が操作の間だけ立てる)
    private static var capArmed = false

    /// 元の待ちを、上限を縮めた状態で呼ぶ。上限の関数が無ければそのまま呼ぶ
    private static func cappedWait(_ wait: () -> Void) {
        guard capArmed, let get = timeoutGetter, let set = timeoutSetter else { return wait() }
        let outermost = capDepth == 0
        var previous = 0.0
        let cap = capOverrideSeconds ?? quiescenceCapSeconds
        if outermost {
            previous = get()
            cappedFrom = previous
            set(min(previous, cap))
        }
        capDepth += 1
        let start = DispatchTime.now()
        wait()
        capDepth -= 1
        if outermost {
            set(previous)
            cappedFrom = nil
            // 上限ちょうどで抜けた = 知らせが来なかった(XCTest の続行の処理ぶんの余裕を引いて判定する)。
            // 押す前の待ち(上限の差し替え中)は数えない: 来なければ呼び手が木で見るので、この注記は誤りになる
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
            if capOverrideSeconds == nil, elapsed >= quiescenceCapSeconds - 0.2 {
                capHits += 1
                NSLog("[fleetest] quiescence: no idle notification within %.0fs — continued", quiescenceCapSeconds)
            }
        }
    }

    /// NSException で `defer` を飛ばして抜けた要求の後始末(`BridgeRouter.handle` が次の要求の頭で呼ぶ)
    static func resetRequestState() {
        skipping = false
        capArmed = false
        skippingPostEvent = false
        capOverrideSeconds = nil
        capDepth = 0
        if let previous = cappedFrom { timeoutSetter?(previous) }
        cappedFrom = nil
    }

    /// 直前の操作で上限まで待ったなら注記を返して数え直す(応答の OKResponse.note へ載せる)
    static func takeCapNote() -> String? {
        defer { capHits = 0 }
        guard capHits > 0 else { return nil }
        return "XCTest did not report the app idle within \(Int(quiescenceCapSeconds))s (animations still running),"
            + " so the action went ahead without waiting further"
    }

    /// ランナー起動時に1回だけ呼ぶ。既知の quiescence 待ちセレクタ候補を全て swizzle する
    /// (呼び出し経路が複数あるため、見つかったものは全部差し替える)。
    static func installSwizzle() {
        guard let cls = NSClassFromString("XCUIApplicationProcess") else {
            NSLog("[fleetest] QuiescenceWait: XCUIApplicationProcess が見つかりません(無効)")
            return
        }
        // 候補は歴代 Xcode で観測されている signature(引数 Bool 0〜2個)
        let candidates: [(name: String, boolArgs: Int)] = [
            ("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:", 2),
            ("waitForQuiescenceIncludingAnimationsIdle:", 1),
            ("_waitForQuiescence", 0),
        ]
        for candidate in candidates {
            let sel = NSSelectorFromString(candidate.name)
            guard let method = class_getInstanceMethod(cls, sel) else { continue }
            let original = method_getImplementation(method)
            switch candidate.boolArgs {
            case 2:
                typealias Fn = @convention(c) (AnyObject, Selector, Bool, Bool) -> Void
                let orig = unsafeBitCast(original, to: Fn.self)
                let block: @convention(block) (AnyObject, Bool, Bool) -> Void = { obj, a, b in
                    if QuiescenceWait.skipping { return }
                    // b = isPreEvent(セレクタの2つ目の引数)
                    if QuiescenceWait.skippingPostEvent, !b { QuiescenceWait.postEventSkips += 1; return }
                    let start = DispatchTime.now()
                    QuiescenceWait.cappedWait { orig(obj, sel, a, b) }
                    QuiescenceWait.addQuiescence(since: start)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
            case 1:
                typealias Fn = @convention(c) (AnyObject, Selector, Bool) -> Void
                let orig = unsafeBitCast(original, to: Fn.self)
                let block: @convention(block) (AnyObject, Bool) -> Void = { obj, a in
                    if QuiescenceWait.skipping { return }
                    let start = DispatchTime.now()
                    QuiescenceWait.cappedWait { orig(obj, sel, a) }
                    QuiescenceWait.addQuiescence(since: start)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
            default:
                typealias Fn = @convention(c) (AnyObject, Selector) -> Void
                let orig = unsafeBitCast(original, to: Fn.self)
                let block: @convention(block) (AnyObject) -> Void = { obj in
                    if QuiescenceWait.skipping { return }
                    let start = DispatchTime.now()
                    QuiescenceWait.cappedWait { orig(obj, sel) }
                    QuiescenceWait.addQuiescence(since: start)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
            }
            available = true
            NSLog("[fleetest] QuiescenceWait: swizzled %@", candidate.name)
        }
        if !available {
            NSLog("[fleetest] QuiescenceWait: quiescence セレクタが1つも見つかりません(無効・通常動作)")
        }
        // 起動時に1行(上限の口が消えたことが run を待たずに分かる)
        NSLog("[fleetest] quiescence cap: %@", (available && timeoutGetter != nil && timeoutSetter != nil)
            ? "\(Int(quiescenceCapSeconds))s" : "unavailable (XCTest's own limit applies)")
    }

    /// リクエスト単位の一時有効化(available でなければ何もしない)。`skip` は `X-FT-Settle: 0`(DSL の `settle: false`)。
    /// `skipByDefault` はヘッダが無いときの既定:
    /// **タップ・ダブルタップ・長押しは true**(待ちを飛ばし、整定は木の観察 = captureSettled が担う)/
    /// **スワイプ(スクロールを含む)は false**(待ちを残す。慣性の終わりを木では見届けられず、RN の横スクロール E2E-RN S0090 が
    /// 6 回中 4 回落ちた —— 探索が対象を見つけて止まった後も慣性で流れて画面外へ出る。タップ系は 4 SUT で退行無し。
    /// 実測と経緯は PT-8)。`skip: true` はどちらも飛ばす
    /// **待ちは飛ばさず、上限だけ `quiescenceCapSeconds` に縮める**(type / clear / pressEnter 用。ヘッダ `X-FT-Settle` を見ない =
    /// 打鍵の前の待ちはキーボードの出現を兼ねるので、利用者の `settle: false` でも飛ばさない。知らせを返さないアプリで飛ばす経路
    /// `BridgeRouter.inputQuiescence`(DR-344)は、その役を叩いた欄の焦点の確認 `awaitFocusOnTappedField` が代わりに担う)
    /// `skipPostEvent`: 操作の後の待ちを飛ばす(/type だけ true。既定値を置かない = 呼び手に決めさせる)
    static func capping<T>(skipPostEvent: Bool, _ body: () throws -> T) rethrows -> T {
        guard available else { return try body() }
        capArmed = true
        skippingPostEvent = skipPostEvent
        postEventSkips = 0
        defer {
            capArmed = false
            skippingPostEvent = false
            // 陽性対照の手掛かり(飛ばした回数。0 なら isPreEvent の読みが合っていない)
            if skipPostEvent { NSLog("[fleetest] quiescence: skipped %d post-event wait(s)", postEventSkips) }
        }
        return try body()
    }

    /// XCTest の操作の前の待ちを1回だけ明示的に呼ぶ(上限は `quiescenceCapSeconds`)。**`capping` の内側では入れ子にしない** ——
    /// `capping` の defer は capArmed / skippingPostEvent を無条件に下ろすので、/type の中で入れ子にすると外側の上限が外れ、
    /// 続く打鍵の待ちが既定の 60s に戻る
    /// 戻り値 = XCTest の待ちを実際に呼んだか(private API が引けなければ false)
    @discardableResult
    static func waitPreEvent(_ app: XCUIApplication) -> Bool {
        guard available else { return false }
        let sel = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        let appObject = app as NSObject
        // value(forKey:) は無い鍵で例外を投げてランナーを落とすので、各段で responds を先に見る
        guard appObject.responds(to: NSSelectorFromString("applicationImpl")),
              let impl = appObject.value(forKey: "applicationImpl") as? NSObject,
              impl.responds(to: NSSelectorFromString("currentProcess")),
              let process = impl.value(forKey: "currentProcess") as? NSObject,
              process.responds(to: sel) else { return false }
        typealias Fn = @convention(c) (AnyObject, Selector, Bool, Bool) -> Void
        let wait = unsafeBitCast(process.method(for: sel), to: Fn.self)
        // swizzle 済みの実装を通る = 上限は capping の間だけ縮む
        if capArmed { wait(process, sel, true, true) } else { capping(skipPostEvent: false) { wait(process, sel, true, true) } }
        return true
    }

    /// タップ・ダブルタップ・長押しの前に XCTest の待ちを上限 `capSeconds` で1回呼び、上限より前に「落ち着いた」と
    /// 知らせが来たかを返す(DR-340。来なければ呼び手が木で止まりを見る)。**縮められないときは呼ばずに false** ——
    /// 上限の口(`_XCTSetApplicationStateTimeout`)が無いと待ちは XCTest 既定の 60s になる。`capping` の内側では呼ばない
    /// (`waitPreEvent` と同じ理由)。上限で抜けた判定は `idleMarginSeconds` を引いて行う(実測の超過は約 12ms)
    static func waitPreEventReportingIdle(_ app: XCUIApplication, capSeconds: TimeInterval) -> Bool {
        preEventIdle(app, capSeconds: capSeconds) == true
    }

    /// `waitPreEventReportingIdle` の3値版: nil = 聞けなかった(上限の口・private API の連鎖が無い・`capping` の内側)。
    /// 「来なかった」(false)と分けたい呼び手(アプリへのジェスチャー。DR-343)が使う
    static func preEventIdle(_ app: XCUIApplication, capSeconds: TimeInterval) -> Bool? {
        guard canReportIdle, !capArmed else { return nil }
        capOverrideSeconds = capSeconds
        defer { capOverrideSeconds = nil }
        let start = DispatchTime.now()
        guard waitPreEvent(app) else { return nil }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
        return elapsed < capSeconds - idleMarginSeconds
    }
    /// `waitPreEventReportingIdle` が答えられるか(false のとき、その false は「知らせが来なかった」ではなく「聞けなかった」)
    static var canReportIdle: Bool { available && timeoutGetter != nil && timeoutSetter != nil }
    /// 上限ちょうどで抜けた(知らせが来なかった)とみなす幅[秒]。上限 6s の実測で超過は約 12ms。上限の直前に来た知らせを
    /// 「来なかった」に数えても、木で見る側へ倒れるだけ(安全側)
    private static let idleMarginSeconds: TimeInterval = 0.05

    static func around<T>(skip: Bool, skipByDefault: Bool = false, _ body: () throws -> T) rethrows -> T {
        // 入れ子(入力の飛ばす経路の中の打鍵の前のタップ)では抜けるときに外側の値へ戻す —— 無条件に下ろすと、
        // 続く打鍵の待ちが上限なし(XCTest 既定の 60s)になる
        guard available, skip || skipByDefault else {
            let outer = capArmed
            capArmed = true
            defer { capArmed = outer }
            return try body()
        }
        // 検証用(ヘッダで待ちが飛んだことの確認)。タップ系は既定で毎回ここを通るので、ヘッダが待ちを外させた回だけ出す
        if skip && !skipByDefault { NSLog("[fleetest] QuiescenceWait: skipping (settle: false)") }
        let outer = skipping
        skipping = true
        defer { skipping = outer }
        return try body()
    }
}
