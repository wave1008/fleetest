import Foundation

/// **撃つ前の守りの判定を1箇所に置く**(DSL = `StepExecutor.reachBeforeTouch` と MCP の全道具・ft_batch が呼んで写す)。
/// 守りが tap と ft_type にしか無く、doubleTap・長押し・ドラッグ・ft_batch の ref なし入力が素通りしていた。
/// 文言は呼び手ごとに持つ(MCP は ref を言い、DSL はセレクタを言う)。
public enum PreFireGuard {
    /// frame の中心を撃つ操作か(`StepExecutor.offscreenCentreRefusal` が断る範囲)。探索が横にだけ見切れた対象を寄せずに見つかったにするか
    /// (`StepExecutor.searchLeavesAcrossClip`)も同じ範囲で決める = 見つけた後に中心が画面の外だと断る操作には例外を効かせない
    static func touchesFrameCentre(action: String, step: FlowStep, isAndroid: Bool) -> Bool {
        switch action {
        case "doubleTap", "swipeElementToElement": return true
        case "tap": return (step.duration ?? FlowStep.defaultTapHoldSeconds) > 0
        case "pinchOut", "pinchIn": return isAndroid
        default: return false
        }
    }


    /// キーボードで押し出された・覆われた対象が、キーを押さずに撃てない形
    public enum KeyboardCover {
        /// キーボードの上へせり上がったバー(タブ列・固定バー)が中心を覆っている
        case raisedBar(ElementInfo)
        /// キーボードで枠が細い帯に潰れた(中心を撃っても要素に当たらない)
        case collapsed
    }

    /// キーボードが出ている間だけ。**キーボードの下そのもの**(`KeyboardOcclusion`)は別の判定で、ここは含めない
    public static func keyboardCover(of element: ElementInfo, in snapshot: SnapshotResponse,
                                     keyboard: KeyboardOcclusion) -> KeyboardCover? {
        guard KeyboardWait.isShown(snapshot) else { return nil }
        if let bar = TapTargetGeometry.coveredByBarRaisedAboveKeyboard(
            element, in: snapshot.elements, screen: snapshot.screen, keyboard: keyboard.frame) {
            return .raisedBar(bar)
        }
        return TapTargetGeometry.isCollapsedFrame(element) ? .collapsed : nil
    }

    /// キーボードで縮んだ容器(一覧・Web ページ)の下の外に居る対象の容器。上がったバーとキーボードのすき間に中心が来ると、覆うバーが無いので
    /// `keyboardCover` に当たらない(実機 iPhone 13・CMP の WebView: ページの枠の下端 400・タブ列 400-448・入力補助バー 458 から・
    /// ボタンの中心 455.5)。中心がキーボードの下なら `KeyboardOcclusion` の側。
    /// **これだけで閉じない・断らない**: 容器の外へ描く物(候補の吹き出し)も同じ申告になる。呼び手が当たり判定の false と合わせる
    public static func belowShrunkContainer(_ element: ElementInfo, in snapshot: SnapshotResponse, keyboard: FTRect?) -> ElementInfo? {
        guard KeyboardWait.isShown(snapshot), let keyboard, DeclaredVisibleFrame.isEmptyDeclared(element), element.frame.centerY < keyboard.y,
              let container = TapTargetGeometry.ancestors(of: element, in: snapshot.elements)
                .first(where: { $0.scrollable == true || $0.type == "webView" }),
              element.frame.y >= container.frame.y + container.frame.height else { return nil }
        return container
    }

    /// **キーボードが出ている間の最初のタップが、スクロールの中身では「キーボードを閉じるだけ」になる構成か**。
    /// React Native の既定(`keyboardShouldPersistTaps="never"`)は ScrollView / FlatList の中のタップをキーボードを閉じるのに使い、
    /// 中の部品へ届けない(人は2回押す)。ScrollView の外(入力バーの送信ボタン等)は影響しない。
    /// 真なら撃つ前に副作用の無い手段で閉じて引き直す。入力欄は焦点を取り直すので対象にしない。
    /// 構成は `AppUIFrameworkQuery` の答え(木の形から推定しない)で、不明は偽
    public static func tapOnlyDismissesKeyboard(_ element: ElementInfo, in snapshot: SnapshotResponse,
                                                framework: AppUIFramework?) -> Bool {
        guard framework == .reactNative, KeyboardWait.isShown(snapshot),
              !SnapshotRenderer.textInputTypes.contains(element.type) else { return false }
        return TapTargetGeometry.ancestors(of: element, in: snapshot.elements).contains { $0.scrollable == true }
    }

    /// 要素の位置を指で触る操作(撃つ前に `reachBeforeTouch` を通す = キーボードの下・覆いを外してから撃つ)。
    /// 導出元は `StepAction.touchClass`(手書きの集合を持たない)。tap は自前の経路で同じ部品を通る。長押しは tap の `holdSeconds > 0`
    public static let elementTouchActions: Set<String> = Set(
        StepAction.allCases.filter { $0.touchClass == .touchesElement }.map(\.rawValue))

    /// ロケータで対象を引く操作のうち、対象がキーボードの下で木から消えうるもの(= 要素へ撃つ全部)。
    /// 見つからないときにキーボードを閉じて探し直す・失敗文でキーボードの事実を言う対象(`resolveAfterClosingKeyboard`)
    public static let keyboardSensitiveActions: Set<String> = Set(
        StepAction.allCases.filter { $0.touchClass != .noElementTouch }.map(\.rawValue))

    /// ref なし(焦点の欄へ撃つ形)の入力。nil = ref なしの入力ではない
    public enum RefLessInput: String {
        case typing, clearing, pressingEnter
    }

    public static func refLessInput(_ step: FlowStep) -> RefLessInput? {
        guard step.locator == nil else { return nil }
        switch step.action ?? "" {
        case "type": return .typing
        case "clearInput": return .clearing
        case "pressEnter": return .pressingEnter
        default: return nil
        }
    }

    /// **ref なしの入力を断る前面の判定**(MCP・DSL が共有。判定の材料は `ForegroundState.judge`)。
    /// 別のアプリ(名前が分かるときだけ)・覆う面・ロック画面 = 焦点の欄は起こしたアプリのものではない。
    /// システムのダイアログ・判定できないは断らない(ダイアログの欄へ打つのは正規の操作・読めないことを「別のアプリ」と読まない)
    public static func refLessInputBlocked(by verdict: ForegroundVerdict) -> Bool {
        switch verdict {
        case .otherApp(let name): return name != nil
        case .covered, .locked: return true
        default: return false
        }
    }

    /// 別のアプリが前面のときの ref なし入力の断り文(`frontWarning` = 前面の事実を言う文。空なら断らない = nil)。
    /// 判定(前面が違うか)は呼び手が `ForegroundState.judge` で出す。文言はここ1箇所
    public static func refLessInputRefusal(what: String, frontWarning: String) -> String? {
        guard !frontWarning.isEmpty else { return nil }
        return "refusing \(what) without a ref: it would act on whatever field has focus right now, and nothing was sent."
            + frontWarning + " Bring the app back (ft_launch with resume: true) and pass the field's ref"
    }

    /// 操作の語(断り文の `what`)
    public static func refLessVerb(_ input: RefLessInput) -> String {
        switch input {
        case .typing: return "typing"
        case .clearing: return "clearing"
        case .pressingEnter: return "pressing Enter"
        }
    }
}
