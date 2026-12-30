// プロセス内タッチ合成・テキスト入力の C 関数(Swift から bridging header 経由で呼ぶ)。
// UITouch/UITouchesEvent の合成に private セレクタを使う(Xcode 27 beta 3 で実在確認済み)。
// EarlGrey/KIF がシミュレータで長年使う経路。実機では別経路(XCUITest ランナー)を使う。

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// point(window 座標)に単発タップを合成する(down→up)。hitTest でヒットした view へ届く。
void FTSynthTap(UIWindow *window, CGPoint point);

/// from→to(window 座標)へスワイプを合成する(down→moved×steps→up)。steps<1 は既定 10。
void FTSynthSwipe(UIWindow *window, CGPoint from, CGPoint to, int steps);

/// 1本指のドラッグ。from で down → pressSeconds 待つ → stepDelay 秒刻みで実時間どおりに move(各刻みでランループを回し
/// アプリに処理させる)→ 終点の move の後にもう1刻み待ってから同じ点で up。**終点への移動を up と別のイベントで届ける**
/// (Compose の drag() は up に載った位置変化を捨てる)。待ちを1刻みにするのは離す瞬間の速度を残すため
/// (Compose・Flutter の速度計算は 40ms 超の空きを停止と読む)
void FTSynthDrag(UIWindow *window, const CGPoint *points, int count, double pressSeconds, double stepDelay);

/// point で down 後、duration 秒ランループを回して(長押しタイマ発火のため)up する。
void FTSynthPress(UIWindow *window, CGPoint point, double duration);

/// ダブルタップ。gapSeconds は**離してから次に押すまで**(0.04〜0.25 の範囲外は既定 0.08 に丸める)。
/// 短すぎると Compose(iOS)が2打目を捨て、長すぎると判定窓を外れる。
void FTSynthDoubleTap(UIWindow *window, CGPoint point, double gapSeconds);

/// 2本指の経路をそのまま再生する(pinch の実体。指の置き方はホストの `FTCore.PinchGesture` が
/// 決めて `a`/`b` に渡ってくる。ここでは組まない)。`a[0]`/`b[0]` で down、
/// `a[1..count-1]`/`b[1..count-1]` を `stepDelay` 秒間隔で move、最後の点で up する。
/// **受理されるかはフレームワーク依存**(合成タッチの move を無視する実装がある)。
void FTSynthTwoFingerSteps(UIWindow *window, const CGPoint *a, const CGPoint *b,
                           int count, double stepDelay);

/// 現在の first responder が UIKeyInput なら text を挿入する。挿入できたら YES。
BOOL FTInsertTextIntoFirstResponder(NSString *text);

/// FTInsertTextIntoFirstResponder / FTClearTextInFirstResponder と**同じ探索順**で選ぶ
/// 「今その文字が実際に書き込まれる先」そのもの(insertText: に応答し isFirstResponder な
/// view を優先、無ければ従来経路の first responder)。フォーカス無しは nil。
/// **object identity で ref の対象と比較してはいけない**(Compose はフォーカスアンカー
/// (AX ノード)と実際の入力受け口(IntermediateTextInputUIView)が別オブジェクト。
/// FTInsertTextIntoFirstResponder のコメント参照) —— 呼び出し側は frame の重なりで照合する
/// (タップした ref の場所にこの受け口が実在するか)。type/clear が「ref とは違う、以前から
/// 焦点のあった欄」へ書いてしまう事故を、書く前に止めるための取得口
id _Nullable FTCurrentTextReceiver(void);

/// pressEnter 用: insertText: に応答する first responder のうち、**UITextField/UITextView 系
/// ではないもの**(Compose Multiplatform の入力受け口等)にだけ "\n" を挿入する。Compose は
/// insertText 呼び出し1回の文字列が "\n" と完全一致するときだけ IME アクションに変換するが、
/// UITextField/UITextView への insertText("\n") は改行文字が入るだけで return イベントを
/// 発火しない。UIKit 系 first responder・フォーカス無しはどちらも NO(呼び出し側が
/// xcuitest の typeText("\n") へ回す判断をする)。
BOOL FTPressEnterOnComposeFirstResponder(void);

/// 焦点の UITextField / UITextView(Flutter の受け口は除く)のキーボードが Return のキーを持たない(数字・電話・小数のパッド)か。
/// **人が Enter を押せない欄**なので、呼び手(/pressEnter・/type の末尾改行)は Enter を合成せずに断る。読めない実体・焦点なしは NO
BOOL FTFocusedKeyboardHasNoReturnKey(void);

/// 焦点の欄のキーボードが数字パッド(NumberPad / ASCIICapableNumberPad)か。除外・読めない場合は `FTFocusedKeyboardHasNoReturnKey` と同じで NO。
/// 電話・小数のパッドは含めない。/type が「パッドに無い文字を打った」注記を付けるのに使う
BOOL FTFocusedKeyboardIsDigitPad(void);

/// 焦点の Flutter の受け口のリターンキーが既定(UIReturnKeyDefault = ↵)か。engine は Dart の TextInputAction の newline
/// (複数行の欄の既定)・unspecified・none をこれに写す = in-app から発火できる動作が無い(複数行の欄なら本物の Enter は改行を入れる)。
/// 受け口は複数行かを持たない(ivar にも無い)ので、1行に newline を明示した欄も YES。1行で動作の無い欄は done(Flutter の既定)なので当たらない。
/// Flutter 以外・読めない実体・焦点なしは NO
BOOL FTFocusedFlutterReturnKeyInsertsLine(void);

/// hideKeyboard 用: first responder が React Native の入力欄(RCTUITextField / RCTUITextView)なら resignFirstResponder で
/// 閉じて YES(Enter を送らないので submit は走らない。RN の onBlur / onEndEditing は人が背景を叩いたときと同じに発火する)。
/// それ以外の first responder・フォーカス無しは何もせず NO
BOOL FTResignSelfDrawnTextInput(void);

/// 現在の first responder(sendAction 捕捉 → ビュー木探索)。in-app の木が `inputAccessoryView` を拾うのに使う
id _Nullable FTCurrentFirstResponderObject(void);

/// 焦点の受け口のクラスと keyboardType を1行にしたもの(pressEnter の成功の応答の注記。判定には使わない)。受け口が無ければ nil
NSString *_Nullable FTFocusedKeyboardFact(void);

/// type 失敗(409)時の診断: first responder の実クラスと入力プロトコル対応状況
NSString *FTFirstResponderDiagnostics(void);

/// 焦点の欄(`FTClearTextInFirstResponder` が消す相手)の今の中身。伏せ字の欄・中身を読めない受け口(Flutter・Web 等)・焦点なしは nil
NSString *_Nullable FTFocusedInputText(void);

/// 現在の first responder のテキストを空にする。クリアできたら YES。first responder が
/// 無い/どの入力プロトコルにも該当しない場合は NO(呼び出し側は 409 で xcuitest フォールバックへ)。
BOOL FTClearTextInFirstResponder(void);
/// カーソルを文書の末尾へ置く。Compose Multiplatform の欄は焦点を取り戻すとカーソルが先頭へ戻り、insertText: が先頭に入る
/// (XCUITest 側の Cmd+↓ と対。TypeReadback.needsCursorAtEndAfterRefocus)。Flutter は状態が Dart 側なので触らない
void FTMoveCursorToEndInFirstResponder(void);

/// アクセシビリティを自動化用に活性化する(_AXSSetAutomationEnabled)。これをしないと
/// SwiftUI の AX ツリーが materialize されず、accessibilityFrame が zero・label が空になる
/// (XCUITest は起動時にこれを行っている)。起動時に1回呼ぶ。失敗は非致命。
void FTActivateAccessibility(void);

/// Flutter アプリで platform 側の a11y ブリッジ(SemanticsObject 群)を強制生成する。
/// _AXSSetAutomationEnabled は Flutter engine には効かず、これを呼ばないと
/// FlutterView.accessibilityElements が空のまま = snapshot が 0 要素になる。
/// FlutterEngine.ensureSemanticsEnabled(公開 API)を動的に呼ぶ。非 Flutter アプリでは no-op。
/// 冪等。メインスレッドから呼ぶこと。
void FTEnsureFlutterSemantics(void);

/// node の accessibilityIdentifier を返す(セレクタ応答時のみ)。SwiftUI の AccessibilityNode /
/// UIKitTextField は UIAccessibilityIdentification 準拠を宣言しないため Swift の as? では取れず、
/// セレクタ直接呼び出しが要る。空文字は nil を返す。
NSString * _Nullable FTAccessibilityIdentifier(id node);

NS_ASSUME_NONNULL_END
