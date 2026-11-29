import XCTest
import FTCore
@testable import FTAndroid

/// `dumpsys window windows` から「アプリより手前の別 window」を拾う規則。
/// 入力は実機(Pixel 9 / Android 15)の実出力を要点だけ残したもの。
final class ForegroundWindowsTests: XCTestCase {

    private let package = "com.ftester.e2e"

    /// name と可視性だけを持つ最小のブロックを組み立てる(実出力と同じ字面・字下げ)
    private func dump(_ windows: [(String, Bool)]) -> String {
        windows.enumerated().map { index, entry in
            """
              Window #\(index) Window{abc\(index) u0 \(entry.0)}:
                mViewVisibility=0x0 mHaveFrame=true mObscured=false
                isVisible=\(entry.1)
            """
        }.joined(separator: "\n")
    }

    func testShadeCoveringFollowsTheWindowVisibility() {
        XCTAssertTrue(AndroidForegroundWindows.shadeCovering(dumpsys: dump([("NotificationShade", true), ("StatusBar", true)])))
        XCTAssertFalse(AndroidForegroundWindows.shadeCovering(dumpsys: dump([("NotificationShade", false), ("StatusBar", true)])))
    }

    func testReportsNothingWhenOnlyChromeIsInFront() {
        let text = dump([
            ("ScreenDecorOverlay", false), ("Taskbar", true), ("NotificationShade", false),
            ("StatusBar", true), ("InputMethod", false),
            ("\(package)/\(package).MainActivity", true),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: text), [])
    }

    func testReportsVisibleForeignWindowAboveTheApp() {
        let text = dump([
            ("Taskbar", true), ("NotificationShade", true), ("StatusBar", true),
            ("\(package)/\(package).MainActivity", true),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: text),
                       ["NotificationShade"])
    }

    /// 実害の形: IME(Gboard)の案内シートがアプリの上に出る
    func testReportsImeDialogInZOrder() {
        let ime = "com.google.android.inputmethod.latin/…StylusOnboardingActivity"
        let text = dump([
            ("StatusBar", true), (ime, true), ("InputMethod", true),
            ("\(package)/\(package).MainActivity", true),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: text),
                       [ime])
    }

    /// キーボード自身の窓だけが手前にあるときは何も言わない(前後で他の窓が居れば、その窓だけを報告する)
    func testSoftKeyboardWindowIsNotCountedAsAnOverlay() {
        let onlyKeyboard = dump([("StatusBar", true), ("InputMethod", true),
                                 ("\(package)/\(package).MainActivity", true)])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: onlyKeyboard), [])
        let withShade = dump([("NotificationShade", true), ("InputMethod", true),
                              ("\(package)/\(package).MainActivity", true)])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: withShade), ["NotificationShade"])
    }

    func testIgnoresWindowsBehindTheAppAndOtherAppsThatAreHidden() {
        let text = dump([
            ("StatusBar", true),
            ("\(package)/\(package).MainActivity", true),
            ("com.other.app/com.other.app.MainActivity", true),   // 背面(z 順が下)
            ("com.hidden.app/com.hidden.app.MainActivity", false),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: text), [])
    }

    /// アプリの window が見つからない(別アプリが前面・取得失敗)ときは黙る
    func testReturnsEmptyWhenAppWindowIsAbsent() {
        let text = dump([("StatusBar", true), ("com.other.app/com.other.app.MainActivity", true)])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: text), [])
    }

    /// アプリ自身の別 window(ダイアログ等)は「別プロセス」ではないので報告しない
    func testIgnoresAppsOwnAdditionalWindow() {
        let text = dump([
            ("\(package)/\(package).DialogActivity", true),
            ("\(package)/\(package).MainActivity", true),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: text), [])
    }

    /// Android 15 の実出力形: mCurrentFocus 行は無く、可視のアプリ窓は前面の1つだけ
    /// (背面アプリ・ランチャーは isVisible=false)。E2E で appIs が必ずタイムアウトした退行の再発防止
    func testTopmostAppPackageFromZOrderWithoutCurrentFocusLine() {
        let text = dump([
            ("ScreenDecorOverlay", true), ("Taskbar", true), ("StatusBar", true),
            ("InputMethod", false),
            ("com.ftester.e2e.flutter/com.ftester.e2e.flutter.MainActivity", true),
            ("com.ftester.e2e/com.ftester.e2e.MainActivity", false),
            ("com.google.android.apps.nexuslauncher/….NexusLauncherActivity", false),
        ])
        XCTAssertEqual(AndroidForegroundWindows.topmostAppPackage(dumpsys: text),
                       "com.ftester.e2e.flutter")
    }

    /// mCurrentFocus 行がある(旧形式)ときはそちらを優先する
    func testTopmostAppPackagePrefersCurrentFocusLineWhenPresent() {
        let text = dump([
            ("com.zorder.top/com.zorder.top.MainActivity", true),
        ]) + "\n  mCurrentFocus=Window{1755f66 u0 com.focused.app/com.focused.app.MainActivity}"
        XCTAssertEqual(AndroidForegroundWindows.topmostAppPackage(dumpsys: text),
                       "com.focused.app")
    }

    /// 可視のアプリ窓が1つも無い(ホーム画面すら取れない・取得失敗)ときは nil で黙る
    func testTopmostAppPackageReturnsNilWhenNoVisibleAppWindow() {
        let text = dump([("StatusBar", true), ("InputMethod", true),
                         ("com.hidden.app/com.hidden.app.MainActivity", false)])
        XCTAssertNil(AndroidForegroundWindows.topmostAppPackage(dumpsys: text))
    }

    private func realDump(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/AndroidWindowDumps/\(name)"), encoding: .utf8)
    }

    /// 実出力(Pixel 9 / Android 15 の Emulator): 帯の中の押下でランチャーへ抜けた後。アプリの窓は isVisible=false
    func testFrontAppWhileHiddenNamesTheLauncherWhenTheAppWentToTheBackground() throws {
        let text = try realDump("launcher-in-front.txt")
        XCTAssertEqual(AndroidForegroundWindows.frontAppWhileHidden(package: "com.ftester.e2ey.flutter", dumpsys: text),
                       "com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity")
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: "com.ftester.e2ey.flutter", dumpsys: text), [])
    }

    func testFrontAppWhileHiddenIsNilWhileTheAppIsInFront() throws {
        let text = try realDump("app-in-front.txt")
        XCTAssertNil(AndroidForegroundWindows.frontAppWhileHidden(package: "com.ftester.e2ey.flutter", dumpsys: text))
        // 接頭辞が重なる別パッケージ(com.ftester.e2ey)を対象アプリと取り違えない
        XCTAssertEqual(AndroidForegroundWindows.frontAppWhileHidden(package: "com.ftester.e2ey", dumpsys: text),
                       "com.ftester.e2ey.flutter/com.ftester.e2ey.flutter.MainActivity")
    }

    /// アプリが見えている間は、背後に可視の別アプリの窓があっても名指ししない(前面の判定は overlaying の担当)
    func testFrontAppWhileHiddenIsNilWhenTheAppIsVisibleEvenWithAnotherVisibleAppBehind() {
        let text = dump([
            ("StatusBar", true),
            ("\(package)/\(package).MainActivity", true),
            ("com.other.app/com.other.app.MainActivity", true),
        ])
        XCTAssertNil(AndroidForegroundWindows.frontAppWhileHidden(package: package, dumpsys: text))
    }

    /// 可視のアプリ窓が1つも無い(取得失敗の形)ときは黙る
    func testFrontAppWhileHiddenIsNilWithoutAVisibleAppWindow() {
        let text = dump([("StatusBar", true), ("com.hidden.app/com.hidden.app.MainActivity", false)])
        XCTAssertNil(AndroidForegroundWindows.frontAppWhileHidden(package: package, dumpsys: text))
    }

    func testParsesWindowNameFromRealLine() {
        XCTAssertEqual(
            AndroidForegroundWindows.windowName("Window #7 Window{b9b01a8 u0 InputMethod}:"),
            "InputMethod")
        XCTAssertEqual(
            AndroidForegroundWindows.windowName(
                "Window #8 Window{f2f739c u0 com.ftester.e2e/com.ftester.e2e.MainActivity}:"),
            "com.ftester.e2e/com.ftester.e2e.MainActivity")
        XCTAssertNil(AndroidForegroundWindows.windowName("Window #9 なにか別の行"))
    }

    /// 最後に起こしたアプリが前面なら、実行プロファイルのアプリが背面でも覆いと言わない(撃つ前の門と同じ基準)
    func testLastLaunchedAppInFrontIsNotAnOverlay() {
        let other = "com.example.other"
        let text = dump([
            ("StatusBar", true),
            ("\(other)/\(other).Main", true),
            ("\(package)/\(package).MainActivity", false),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlayNotes(package: package, alsoAccepted: other, dumpsys: text), [])
        XCTAssertEqual(AndroidForegroundWindows.overlayNotes(package: package, alsoAccepted: nil, dumpsys: text),
                       ["\(other)/\(other).Main (the app's own window is not visible)"])
    }

    /// 最後に起こしたアプリが前面でなければ、従来どおり手前の別 window を言う
    func testForeignWindowIsStillReportedWhenLastLaunchedAppIsNotInFront() {
        let text = dump([
            ("Taskbar", true), ("NotificationShade", true),
            ("\(package)/\(package).MainActivity", true),
        ])
        XCTAssertEqual(AndroidForegroundWindows.overlayNotes(package: package, alsoAccepted: "com.example.other", dumpsys: text),
                       ["NotificationShade"])
    }

    /// 窓の型(`ty=`)付きの最小のブロック。`priority=` のような語尾の `ty=` が先に並ぶ実出力の形も混ぜる
    private func dumpTyped(_ windows: [(String, Bool, String?)]) -> String {
        windows.enumerated().map { index, entry in
            let attrs = entry.2.map { "mAttrs={(0,0)(fillxfill) priority=0 ty=\($0) fmt=TRANSLUCENT}" } ?? "mAttrs={(0,0)(fillxfill)}"
            return """
              Window #\(index) Window{abc\(index) u0 \(entry.0)}:
                \(attrs)
                isVisible=\(entry.1)
            """
        }.joined(separator: "\n")
    }

    /// **アプリ自身の PopupWindow(メニュー)は自分の窓**: 名前は `PopupWindow:<hash>` で package を持たず、持ち主は `package=` の欄
    /// (Android 17 の Emulator の E2EX-Android のメニューで実測した行の形)。別のプロセスの PopupWindow は今までどおり overlaying
    func testOwnPopupWindowIsTheAppsOwnWindowByItsOwnerField() {
        func block(_ index: Int, _ name: String, owner: String, type: String) -> String {
            """
              Window #\(index) Window{abc\(index) u0 \(name)}:
                mDisplayId=0 taskId=2157 mSession=Session{2d67e7 32291:u0a10237} mClient=android.os.BinderProxy@e333b49
                mOwnerUid=10237 showForAllUsers=false package=\(owner) appop=NONE
                mAttrs={(48,541)(588x480) gr=TOP START CENTER DISPLAY_CLIP_VERTICAL sim={state=unchanged adjust=resize} ty=\(type) fmt=TRANSLUCENT}
                isVisible=true
            """
        }
        let main = "\(package)/\(package).MainActivity"
        let own = [block(0, "PopupWindow:a7ce221", owner: package, type: "APPLICATION_SUB_PANEL"),
                   block(1, main, owner: package, type: "BASE_APPLICATION")].joined(separator: "\n")
        XCTAssertEqual(AndroidForegroundWindows.ownDialogs(package: package, dumpsys: own),
                       ["PopupWindow:a7ce221 (the app's own dialog window)"])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: own), [])
        let foreign = [block(0, "PopupWindow:b1", owner: "com.example.other", type: "APPLICATION_SUB_PANEL"),
                       block(1, main, owner: package, type: "BASE_APPLICATION")].joined(separator: "\n")
        XCTAssertEqual(AndroidForegroundWindows.ownDialogs(package: package, dumpsys: foreign), [])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: foreign), ["PopupWindow:b1"])
        let starting = [block(0, "Splash Screen \(package)", owner: package, type: "APPLICATION_STARTING"),
                        block(1, main, owner: package, type: "BASE_APPLICATION")].joined(separator: "\n")
        XCTAssertEqual(AndroidForegroundWindows.ownDialogs(package: package, dumpsys: starting), [], "起動中の窓はダイアログと言わない")
    }

    /// 窓の矩形(`Frames:` の `frame=`)と flags(`fl=`)を行に載せ、**点が矩形の外 かつ NOT_TOUCH_MODAL の窓だけ**「吸われたかも」の
    /// 候補から外す。touch modal の窓(AlertDialog 等)は枠の外の触れも受けるので残す。点が無い・矩形/flags が読めない窓も従来どおり言う
    func testSmallOwnWindowIsDroppedOnlyWhenOutsideAndNotTouchModal() {
        func block(_ index: Int, _ name: String, type: String, frames: String?, flags: String?) -> String {
            """
              Window #\(index) Window{abc\(index) u0 \(name)}:
                mOwnerUid=10237 showForAllUsers=false package=\(package) appop=NONE
                mAttrs={(119,1236)(62x75) gr=TOP START sim={state=unchanged adjust=resize} ty=\(type) fmt=TRANSLUCENT\(flags.map { " fl=" + $0 } ?? "") pfl=NOT_TOUCH_MODAL}
            \(frames.map { "    " + $0 + "\n" } ?? "")    isVisible=true
            """
        }
        let main = "\(package)/\(package).MainActivity"
        let frames = "Frames: parent=[0,0][1280,2856] display=[0,0][1280,2856] frame=[119,1236][181,1311] last=[119,1236][181,1311]"
        func lines(_ flags: String?, frames: String? = frames) -> [String] {
            let text = [block(0, "PopupWindow:h1", type: "APPLICATION_SUB_PANEL", frames: frames, flags: flags),
                        block(1, main, type: "BASE_APPLICATION", frames: nil, flags: nil)].joined(separator: "\n")
            return AndroidForegroundWindows.ownDialogs(package: package, dumpsys: text)
        }
        let notModal = lines("NOT_FOCUSABLE NOT_TOUCH_MODAL LAYOUT_NO_LIMITS")
        XCTAssertEqual(notModal, ["PopupWindow:h1 [frame 119,1236 62x75 not-touch-modal] (the app's own dialog window)"])
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(notModal, point: (x: 640, y: 1500)), [], "NOT_TOUCH_MODAL の窓は矩形の外の点では言わない")
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(notModal, point: (x: 150, y: 1270)), notModal, "矩形の中の点では言う")
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(notModal, point: nil), [], "点が無い失敗(type の断り)では NOT_TOUCH_MODAL の窓を言わない")
        let modal = lines("DIM_BEHIND LAYOUT_INSET_DECOR")
        XCTAssertEqual(modal, ["PopupWindow:h1 [frame 119,1236 62x75] (the app's own dialog window)"])
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(modal, point: (x: 640, y: 1500)), modal, "touch modal の窓は枠の外の触れも受けるので落とさない")
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(modal, point: nil), modal, "touch modal の窓は点が無くても言う")
        let unreadFlags = lines(nil)
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(unreadFlags, point: (x: 640, y: 1500)), unreadFlags, "flags が読めない窓は落とさない")
        let legacyHex = lines("0x20", frames: frames)
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(legacyHex, point: (x: 640, y: 1500)), [], "16進表記の NOT_TOUCH_MODAL(0x20)も読む")
        let unknown = lines("NOT_TOUCH_MODAL", frames: nil)
        XCTAssertEqual(unknown, ["PopupWindow:h1 (the app's own dialog window)"])
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(unknown, point: (x: 640, y: 1500)), unknown, "矩形が読めない窓は従来どおり言う")
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(["NotificationShade"], point: nil), ["NotificationShade"])
    }

    /// カーソルのつまみの実物(2026-11-29・Android 17 の Emulator・E2E-CMP のパスワード欄のカーソルのつまみ): `fl=` は `mAttrs=` の**次の行**で、
    /// NOT_TOUCH_MODAL を書かず NOT_FOCUSABLE だけを持つ(FLAG_NOT_FOCUSABLE は NOT_TOUCH_MODAL を暗に立てる)
    func testCursorHandleWindowFromARealDumpIsNotTouchModal() {
        let dump = """
          Window #7 Window{d4cc1e1 u0 ポップアップウィンドウ}:
            mDisplayId=0 taskId=5997 mSession=Session{607f0e2 22255:u0a10277} mClient=android.os.BinderProxy@b52af48
            mOwnerUid=10277 showForAllUsers=false package=\(package) appop=NONE
            mAttrs={(119,1236)(62x75) gr=TOP START CENTER sim={adjust=pan} ty=APPLICATION_SUB_PANEL fmt=TRANSLUCENT surfaceInsets=Rect(48, 48 - 48, 48)
              fl=NOT_FOCUSABLE LAYOUT_NO_LIMITS WATCH_OUTSIDE_TOUCH HARDWARE_ACCELERATED
              pfl=INSET_PARENT_FRAME_BY_IME
              bhv=DEFAULT
            Frames: parent=[0,0][1280,2856] display=[0,0][1280,2856] frame=[119,1236][181,1311] last=[119,1236][181,1311]
            isVisible=true
          Window #8 Window{de16fa9 u0 \(package)/\(package).MainActivity}:
            mOwnerUid=10277 showForAllUsers=false package=\(package) appop=NONE
            mAttrs={(0,0)(fillxfill) sim={adjust=resize forwardNavigation} layoutInDisplayCutoutMode=always ty=BASE_APPLICATION wanim=0x103030d
              fl=LAYOUT_IN_SCREEN LAYOUT_INSET_DECOR SPLIT_TOUCH HARDWARE_ACCELERATED DRAWS_SYSTEM_BAR_BACKGROUNDS
            isVisible=true
        """
        let lines = AndroidForegroundWindows.ownDialogs(package: package, dumpsys: dump)
        XCTAssertEqual(lines, ["ポップアップウィンドウ [frame 119,1236 62x75 not-touch-modal] (the app's own dialog window)"])
        XCTAssertEqual(StepExecutor.windowLinesLandedOn(lines, point: nil), [], "type の断り(点が無い)ではつまみを言わない")
        XCTAssertEqual(AndroidForegroundWindows.notTouchModal(" fl=NOT_FOCUSABLE"), true)
        XCTAssertEqual(AndroidForegroundWindows.notTouchModal(" fl=0x8"), true, "16進の NOT_FOCUSABLE(0x8)")
        XCTAssertEqual(AndroidForegroundWindows.notTouchModal(" fl=DIM_BEHIND LAYOUT_INSET_DECOR"), false)
    }

    /// 実害の形: アプリ自身のダイアログの窓は Activity と同じ名前(`ty=APPLICATION`)で、`overlaying` は名指せない
    func testOwnDialogWindowIsNamedAndTheActivityBodyIsNot() {
        let main = "\(package)/\(package).MainActivity"
        let withDialog = dumpTyped([("StatusBar", true, "STATUS_BAR"), (main, true, "APPLICATION"), (main, true, "BASE_APPLICATION")])
        XCTAssertEqual(AndroidForegroundWindows.overlaying(package: package, dumpsys: withDialog), [])
        XCTAssertEqual(AndroidForegroundWindows.ownDialogs(package: package, dumpsys: withDialog),
                       ["\(main) (the app's own dialog window)"])
        XCTAssertEqual(AndroidForegroundWindows.overlayNotes(package: package, alsoAccepted: nil, dumpsys: withDialog),
                       ["\(main) (the app's own dialog window)"])
        let withoutDialog = dumpTyped([("StatusBar", true, "STATUS_BAR"), (main, true, "BASE_APPLICATION")])
        XCTAssertEqual(AndroidForegroundWindows.ownDialogs(package: package, dumpsys: withoutDialog), [])
    }

    /// 閉じかけで残った不可視のダイアログ・型の読めない窓・他アプリの APPLICATION の窓は数えない
    func testOwnDialogIgnoresInvisibleUntypedAndForeignWindows() {
        let main = "\(package)/\(package).MainActivity"
        let other = "com.example.other/com.example.other.Main"
        let text = dumpTyped([(main, false, "APPLICATION"), (main, true, nil), (other, true, "APPLICATION"),
                              (main, true, "BASE_APPLICATION")])
        XCTAssertEqual(AndroidForegroundWindows.ownDialogs(package: package, dumpsys: text), [])
    }

    func testLayoutTypeSkipsSuffixMatches() {
        XCTAssertEqual(AndroidForegroundWindows.layoutType("mAttrs={priority=0 ty=APPLICATION fmt=OPAQUE}"), "APPLICATION")
        XCTAssertEqual(AndroidForegroundWindows.layoutType("mAttrs={ty=BASE_APPLICATION}"), "BASE_APPLICATION")
        XCTAssertNil(AndroidForegroundWindows.layoutType("mAttrs={priority=0}"))
    }
}
