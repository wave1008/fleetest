/// ホスト側のキーボードの待ち(type の後)。
/// **ブリッジのソース集合(BridgeDTO.swift)へ置かない**: 変えるとブリッジの版上げが要る。
public enum KeyboardWait {
    /// type の後にソフトキーボードが木に出るまで待つ上限(秒)。
    /// 根拠: 実測(M2Ultra と M1Ultra・エミュレータ 8 台並列で E2EX-CMP android を各 10 周、
    /// ImeTracker の onRequestShow→onShown、計 140 件)で中央値 0.20 秒・最大 0.89 秒。
    /// iOS(XCUITest)は画面の外の申告から上がりきるまで実測 0.6〜0.9 秒(E2EY-Flutter の反転チャット)で、同じ上限に収まる。
    /// 尽きたら待ちをやめて従来どおり解決して撃つ(悪化はしない)・注記 keyboard-not-shown-after-type。
    /// `FocusWait.waitSeconds` と同じ値だが文脈が別なので流用しない(片方を変えても他方が黙って変わらない)
    public static let appearSeconds: Double = 1.5
    /// 撮り直しの間隔(秒)。根拠: 表示の中央値 0.2 秒の間に 1〜2 回見る
    public static let pollSeconds: Double = 0.15
    /// キーボードが木から消えるのを待つ読み直しの間隔(秒)。`pollSeconds`(出現の実測)・`FocusWait.pollSeconds` とは文脈が別で、
    /// 同じ値でも流用しない。根拠: 消えるまでの実測は Pixel 4a(Android 13)の 0.32 秒から Pixel 3a(Android 12)の約 5.4 秒
    /// (FD-3)で、短い側の間に2回は見る。尽きたら上限の待ちで打ち切って言う(呼び手)
    public static let goneRereadSeconds: Double = 0.15

    /// 隠れたキーボードは nil ではなく画面外(y が画面の下端以上)の矩形で申告されることがある
    public static func onScreen(_ frame: FTRect?, screen: FTRect) -> Bool {
        guard let frame, frame.height > 0 else { return false }
        return frame.y < screen.y + screen.height
    }

    /// そのスナップショットでキーボードが出ているか。**矩形の申告があればそれだけで決める**
    /// (`keyboardShown` は iOS の XCUITest が画面の外の `.keyboard` ノードでも true にする)。
    /// 矩形が無いときだけ `keyboardShown`(Android は dumpsys の算出で矩形を持たない回がある)。
    /// `keyboardFrame != nil || keyboardShown == true` と書かない —— 隠れた・最小化したキーボードを「出ている」と読む
    public static func isShown(_ snapshot: SnapshotResponse) -> Bool {
        shownState(snapshot) == true
    }

    /// 要素の中心が、出ているキーボードの申告の矩形の中(下端は問わない)にあるか。欄を押せるかを XCUITest に聞いた答えの false を
    /// 「キーボードに覆われた false」と読むかの判定(DSL の `clippedFieldRefusal` と MCP の `ft_type` / `ft_clear_input` が共有)
    public static func centreUnderKeyboard(_ element: ElementInfo, in snapshot: SnapshotResponse) -> Bool {
        guard isShown(snapshot), let keyboard = snapshot.keyboardFrame else { return false }
        return element.frame.centerY >= keyboard.y && element.frame.centerX >= keyboard.x
            && element.frame.centerX <= keyboard.x + keyboard.width
    }

    /// 枠が、出ているキーボードに少しでも重なるか(接するだけは重なりでない)。矩形の申告が無ければ false
    static func overlaps(_ frame: FTRect, in snapshot: SnapshotResponse) -> Bool {
        guard isShown(snapshot), let keyboard = snapshot.keyboardFrame else { return false }
        return frame.x < keyboard.x + keyboard.width && keyboard.x < frame.x + frame.width
            && frame.y < keyboard.y + keyboard.height && keyboard.y < frame.y + frame.height
    }

    /// **全画面のキーボード(横向きの抽出ビュー等)が木を隠している**ときのキーボードの枠。出ているキーボードが画面の高さの過半
    /// (「大半」の定義。定数ではない)を占め、木が**空**か、**残る要素が全部キーボードの上の帯にあって中身を持たない**とき
    /// (操作できず・スクロールせず・ラベルも値も無い = 窓の外枠・システムの帯。端末によって1要素残る)。その間アプリの窓は窓一覧に出ず、
    /// 読み直しても要素は戻らない(閉じるまで)。残る要素に中身があれば窓が縮んだだけとして扱う。
    /// MCP の `emptyTreeNote`(空の木だけ)と DSL の要素0個の読み直し・不在の文が共有する。矩形が無ければ nil
    public static func fullScreenKeyboardHidingTree(_ snapshot: SnapshotResponse) -> FTRect? {
        guard isShown(snapshot), let keyboard = snapshot.keyboardFrame,
              snapshot.screen.height > 0, keyboard.height * 2 > snapshot.screen.height else { return nil }
        let onlyInertFrameAbove = snapshot.elements.allSatisfy { element in
            element.frame.y + element.frame.height <= keyboard.y
                && !BridgeSnapshotThinning.operableTypes.contains(element.type)
                && element.scrollable != true
                && (element.label ?? "").isEmpty && (element.value ?? "").isEmpty
        }
        return onlyInertFrameAbove ? keyboard : nil
    }

    /// `isShown` の3値版。nil = 分からない(矩形も `keyboardShown` も無い)。**nil を非表示と読まない**
    /// 呼び手(`keyboardIsNotShown` の検証)が使う
    public static func shownState(_ snapshot: SnapshotResponse) -> Bool? {
        if let frame = snapshot.keyboardFrame { return onScreen(frame, screen: snapshot.screen) }
        return snapshot.keyboardShown
    }

    /// type の後にキーボードの出現を待つか(純粋関数)。
    /// **Android**: type が焦点を要求して書き込むとすぐ返り、IME の表示を待たないので、次の解決の木には
    /// まだ無く後から出てダイアログが動く。
    /// **iOS は「画面の外の矩形」で申告されたときだけ** —— XCUITest の /type はキーボードが出る前に返り、
    /// 0.6〜0.9 秒は画面の下(y=891・画面 874)に申告したまま、その後に上がって入力バーを動かす(実測 E2EY-Flutter の
    /// 反転チャット: 打った直後の木の下端の送信ボタンを押し、上がってきたキーボードに当たって送信が飲まれた)。
    /// 申告が無い(nil)iOS は、**この端末で打った後にキーボードが出なかったと既に観測していなければ**待つ(`keyboardKnownAbsent`)。
    /// XCUITest は上がる途中の最初の読みに `.keyboard` を載せず、欄も上がる前の位置のまま返す(SwiftUI で実測: 打った直後の
    /// 木で別の欄を解決し、上がってきたキーボードの上の「入力クリア」を押した)。ハードウェアキーボード等でそもそも出ない端末は
    /// 上限まで待った1回で `keyboardKnownAbsent` を立てて以後は待たない(毎回上限まで待たない)。
    /// **打つ前に出ていても iOS は画面の外の読みを待つ**: XCUITest は打った直後の木でキーボードの枠が画面の外(y=918・画面 874)になり、
    /// 欄も閉じた位置で返す(SwiftUI で実測 4/4・1 秒後に戻る。その木の ref で打って別の欄へ入った)。Android は打つ前に出ていれば待たない(隠れ待ちの領分)。
    /// 既に次の木に出ている・改行で終わる(Enter で閉じうる)ときは待たない
    public static func shouldAwaitAppearance(isAndroid: Bool, before: FTRect?, after: FTRect?,
                                      screen: FTRect, typedNewline: Bool,
                                      keyboardKnownAbsent: Bool) -> Bool {
        guard !typedNewline, !onScreen(after, screen: screen) else { return false }
        if onScreen(before, screen: screen) { return !isAndroid && !keyboardKnownAbsent }
        return isAndroid || after != nil || !keyboardKnownAbsent
    }

    /// `keyboardKnownAbsent` の次の値(純粋関数)。**待ちの枝の外でも更新する**: 待ちの枝に入らない回(すぐ出た)で戻さないと、
    /// 一度立てた不在が残り続け、上がる途中の読みを待たなくなる。
    /// **打つ前に出ていたキーボードは不在の証拠にならない**(アプリが入力の完了で閉じた = コード欄。この端末に出ないのではない)。
    /// `waitExhausted` = 上限まで待っても出なかった
    public static func knownAbsent(current: Bool, before: FTRect?, after: FTRect?, screen: FTRect,
                                   waitExhausted: Bool) -> Bool {
        if onScreen(before, screen: screen) || onScreen(after, screen: screen) { return false }
        return current || waitExhausted
    }
}

extension KeyboardWait {
    /// 打つ前に出ていたキーボードが、打った後の最初の木で画面外に居るか(純粋関数)。
    /// **secure 欄では iOS がキーボードを一度隠して出し直す**(実測: 打っている間と、type が
    /// 返ってから約 0.8 秒は画面外・その間 0.45 秒ほど木が静止する)ので、整定待ちだけだと隠れている間に
    /// 「静止した」と抜け、戻った直後に中身が 64pt 押し上げられて次の tap が古い座標を撃つ(M22)。
    /// 本文が改行で終わるときは Enter で正当に閉じうるので待たない
    static func keyboardHiddenAfterType(before: FTRect?, after: FTRect?, screen: FTRect,
                                        typedNewline: Bool) -> Bool {
        !typedNewline && KeyboardWait.onScreen(before, screen: screen) && !KeyboardWait.onScreen(after, screen: screen)
    }

    /// キーボードが「新しく出た」「矩形が動いた」「消えた」のいずれかで true(純粋関数)。
    /// 同一(nil→nil 含む)なら false。type の前後の `snapshot.keyboardFrame` を比べるためだけに使う
    static func keyboardShifted(before: FTRect?, after: FTRect?) -> Bool {
        before != after
    }
}
