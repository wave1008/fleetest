// BridgeRouter.java の NO_ACTIVE_WINDOW_ROOT 接頭辞が Sources/FTCore/AppDriver.swift の
// AndroidBridgeErrorPrefix.noActiveWindowRoot と一致するか(DriverError.isNoReadableWindow の
// 読み手はこの文字列でだけ判定する)。片方だけ変えると 500 の生 Java 例外へ静かに戻る。

import XCTest
import FTCore

final class AndroidNoReadableWindowSyncTests: XCTestCase {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // FTAndroidTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // リポジトリルート
    }

    private var routerSource: String {
        get throws {
            try String(contentsOf: repoRoot.appendingPathComponent(
                "AndroidRunner/src/com/example/ftbridge/BridgeRouter.java"), encoding: .utf8)
        }
    }

    /// ワイヤの値そのものを固定する。**2つの定義元の一致だけでは足りない** ——
    /// 両方を同時に書き換えると、古いブリッジ(版ガードを通した他機・手元の既設)と
    /// 食い違ったまま緑になる
    func testThePrefixIsTheWireValue() {
        XCTAssertEqual(AndroidBridgeErrorPrefix.noActiveWindowRoot, "no-active-window-root:")
    }

    func testJavaConstantMatchesHostPrefix() throws {
        let source = try routerSource
        let expectedLiteral = "\"\(AndroidBridgeErrorPrefix.noActiveWindowRoot)\""
        XCTAssertTrue(source.contains("static final String NO_ACTIVE_WINDOW_ROOT = \(expectedLiteral);"),
                      "BridgeRouter.NO_ACTIVE_WINDOW_ROOT は "
                      + "AndroidBridgeErrorPrefix.noActiveWindowRoot (\(expectedLiteral)) と同じ文字列にすること")
    }

    /// アプリ切り替え(Android 13 の Recents)の間、アクティブウィンドウの根は画面に出ていないアプリの窓を返し続ける。
    /// build が根の窓を窓一覧と突き合わせて断ること・handleSnapshot が WAKEUP の再試行を通さず 422 にすることを固定
    func testSnapshotRefusesARootThatIsNotAmongTheWindowsOnScreen() throws {
        let builder = try String(contentsOf: repoRoot.appendingPathComponent(
            "AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java"), encoding: .utf8)
        XCTAssertTrue(builder.contains("root = rootSettledAmongWindows(ua, root);"),
                      "build は根の窓が getWindows() に居ないまま続けば読まずに断ること")
        XCTAssertTrue(builder.contains("if (SystemClock.uptimeMillis() >= deadline) throw new RootNotOnScreen();"),
                      "1回の不一致では断らない(回転の途中は一覧が追いつかない)")
        XCTAssertTrue(builder.contains("window.getId() == rootWindowId"),
                      "突き合わせは窓の id で行うこと")
        let router = try routerSource
        guard let notOnScreen = router.range(of: "catch (SnapshotBuilder.RootNotOnScreen"),
              let retry = router.range(of: "catch (IllegalStateException first)") else {
            return XCTFail("handleSnapshot に RootNotOnScreen の catch が無い")
        }
        XCTAssertTrue(notOnScreen.lowerBound < retry.lowerBound,
                      "RootNotOnScreen は IllegalStateException(WAKEUP の再試行)より先に catch すること")
    }

    /// 読みの最中に根の窓が消えた(アプリが落ちた)回は、消えた窓のキャッシュの木を返さず読み直す。
    /// 返すと死んだアプリの木でセレクタが解決し、操作が前面の別アプリへ ok で届く(Emulator の負荷下で実測)。
    /// 読み終わりの確かめが返す直前にあること・/snapshot が読み直しの口を通ること・読み直しが WAKEUP を撃たないことを固定
    /// 照合は改行と字下げ込み(`// ` でコメントアウトした行に当たって緑のまま通らないように)
    func testSnapshotRereadsWhenTheRootWindowLeftDuringTheRead() throws {
        let builder = try String(contentsOf: repoRoot.appendingPathComponent(
            "AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java"), encoding: .utf8)
        guard let buildStart = builder.range(of: "static Result build("),
              let check = builder[buildStart.upperBound...].range(
                of: "\n        if (!isRootListedAmongWindows(ua, root)) throw new RootLeftDuringRead();"),
              let ret = builder[buildStart.upperBound...].range(of: "return new Result(") else {
            return XCTFail("build の読み終わりに根の窓の確かめ(RootLeftDuringRead)が無い")
        }
        XCTAssertTrue(check.lowerBound < ret.lowerBound, "読み終わりの確かめは結果を返す前に置くこと")
        XCTAssertNil(builder[check.upperBound..<ret.lowerBound].range(of: "collect("),
                     "確かめの後に木を読み足さないこと(読み足した分が確かめの外になる)")

        let router = try routerSource
        guard let start = router.range(of: "private BridgeHttpServer.Response handleSnapshot("),
              let end = router[start.upperBound...].range(of: "\n    private ") else {
            return XCTFail("handleSnapshot が見つからない(改名したら走査も直す)")
        }
        let snapshotBody = router[start.upperBound..<end.lowerBound]
        XCTAssertNil(snapshotBody.range(of: "SnapshotBuilder.build("),
                     "handleSnapshot は build を直に呼ばず buildRereadingIfRootLeft を通すこと")
        XCTAssertEqual(snapshotBody.components(separatedBy: "buildRereadingIfRootLeft(").count - 1, 2,
                       "初回と WAKEUP 後の再試行の両方で読み直しの口を通すこと")
        guard let helper = router.range(of: "private SnapshotBuilder.Result buildRereadingIfRootLeft("),
              let helperEnd = router[helper.upperBound...].range(of: "\n    }\n") else {
            return XCTFail("buildRereadingIfRootLeft が見つからない")
        }
        let helperBody = router[helper.upperBound..<helperEnd.lowerBound]
        XCTAssertTrue(helperBody.contains("\n        } catch (SnapshotBuilder.RootLeftDuringRead"), "窓が消えた回だけ読み直すこと")
        XCTAssertEqual(helperBody.components(separatedBy: "\n            return SnapshotBuilder.build(").count - 1, 2,
                       "読み直しは1回だけ(2回続けば 422)")
        XCTAssertNil(helperBody.range(of: "KEYCODE_WAKEUP"), "窓が消えた回の読み直しで WAKEUP を撃たないこと")
    }

    /// handleSnapshot の再試行も root=null なら 422 + NO_ACTIVE_WINDOW_ROOT を投げる
    /// (生の IllegalStateException を BridgeRouter.handle の総括 catch へ落とさない)
    func testSnapshotRetryFailureIsWrappedAs422() throws {
        let source = try routerSource
        guard let start = source.range(of: "private BridgeHttpServer.Response handleSnapshot("),
              let end = source[start.upperBound...].range(of: "\n    private ") else {
            return XCTFail("handleSnapshot が見つからない(改名したら走査も直す)")
        }
        let body = source[start.upperBound..<end.lowerBound]
        XCTAssertEqual(body.components(separatedBy: "catch (IllegalStateException").count - 1, 2,
                       "初回・再試行の両方を catch すること(片方だけだと再試行の失敗が生の Java 例外のまま 500 になる)")
        XCTAssertTrue(body.contains("throw new BridgeException(422, NO_ACTIVE_WINDOW_ROOT"),
                      "再試行の失敗は 422 + NO_ACTIVE_WINDOW_ROOT で申告すること")
    }
}
