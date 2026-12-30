// ブリッジ実装が変わったことを検出し、版数の引き上げを促す。検出は2段:
//   ルート表  … エンドポイントの増減(どのルートが変わったかまで言える)
//   ソース指紋 … 実装ファイルの内容変化(ルートが同じでハンドラだけ変えた場合を捕まえる)
//
// 事故の形(実害2回): 実装を変えたのに版数を上げず、稼働中の旧ブリッジが「版一致」として
// 再利用され、変更が反映されないまま緑になる。
// 版数は片側だけ上げても検出できるが(iOS = BridgeAPI.bridgeProtocolVersion は
// ホスト・in-app・XCUITest ランナーの共有定数 / Android = AndroidBridgeVersionSyncTests)、
// 「そもそも上げ忘れた」は人間の規律だけが頼りだった。
//
// **このテストの限界**: 版数を上げること自体は強制できない(ここの期待値だけ更新して版数を
// 据え置くことは手続き上できてしまう)。リポジトリ内の期待値は書き換え可能なので原理的に
// これ以上は詰められない。目的は「無音で緑になる」状態を「版数の判断を意識的に迫られる」
// 状態へ変えることまで。
//
// 指紋は生バイトで取るため、**コメント編集でも落ちる**(意図的な設計)。文字列リテラル中の
// `//` を素朴に削るコメント除去は変更を見逃す側に倒れるので、誤検出の側を選んでいる。
// 落ちたら「版を上げるべき変更か」を判断し、上げないなら期待値だけ貼り替える。
// 入力ファイルの一覧は Sources/FTCore/BridgeSourceSet.swift(定義はそこ1箇所)。

import XCTest
import FTCore

final class BridgeContractTests: XCTestCase {

    // 期待するルート表。**変更したら対応する版数を必ず上げること**:
    // (この3つは internal = docs/design/ のエンドポイント表と突き合わせる
    //  BridgeDocRouteSyncTests から参照する。**唯一の正はここ**で、あちらは写し)
    //   in-app / XCUITest ランナー → Sources/FTCore/BridgeDTO.swift の bridgeProtocolVersion
    //   Android                    → AndroidRunner/build.sh の VERSION_CODE と
    //                                Sources/FTAndroid/AndroidBridge.swift の expectedBridgeVersionCode
    // 3実装でルートが異なるのは仕様。共通コアは13本で、差分は:
    //   in-app     … 同一プロセスしか見えないので /appswitcher・/home を持たない(/drag はアプリ内の座標ドラッグとして持つ)
    //   /locale    … Android だけ
    //   /settle    … Android だけ(ホストが adb で撃った操作〈launch・戻るキー〉の整定を
    //                 ブリッジに待たせる口。ブリッジ経由の操作は応答内で待つので不要)
    //   /hidekeyboard … iOS の2実装だけ(中身は 501。Android はホスト側の戻るキーで実現するため
    //                   ルートを持たない)
    //   /appstate  … iOS の2実装だけ
    //   /pinch・/doubletap … 3実装とも持つ(in-app は 2026-08-04 に追加。合成タッチの間隔と
    //                 指の距離を自分で決められるぶん XCTest より正確な場面がある)
    //   /rotate    … iOS の2実装だけ(62)。Android は host-side adb(AndroidDriver)で行うため持たない
    //   /gesture   … XCUITest ランナーと Android だけ(iOS 126 / Android 72)。in-app は持たず、inapp-boost モードは
    //                 既定の 501 で XCUITest へ回す(指ごとの時刻つき経路を1回で再生する)
    //   /pickerValue … XCUITest ランナーだけ(pickerWheel を adjust で合わせる。frame で引く)・/pickerStep … Android だけ(NumberPicker を1段送る)。
    //                 in-app は持たず、inapp-boost モードは XCUITest へ回す
    //   /hold      … XCUITest ランナーと Android だけ。in-app は持たず、inapp-boost モードは XCUITest へ回す
    //                 (指を置いたら応答を返す = 置いている間に木を読める)
    //   /touchlands … in-app だけ(本物のタッチの当たり判定。XCUITest の isHittable の false を確かめる材料。
    //                 ランナーは 404 = 呼び手は「答えられない」と読んで断るまま)
    //   /pagefocus … in-app だけ(XCUITest で押す Web の欄へページの焦点が移ったか。ページに聞けるのはアプリのプロセスの中だけ)
    static let inAppRoutes: Set<String> = [
        "GET /backgesture", "GET /screenshot", "GET /snapshot", "GET /status",
        "POST /appstate", "POST /clear", "POST /doubletap", "POST /drag", "POST /hidekeyboard", "POST /tapprobe", "POST /touchlands", "POST /pagefocus", "POST /pinch",
        "POST /press", "POST /pressEnter", "POST /rotate", "POST /session", "POST /sliderStep", "POST /swipe",
        "POST /tap", "POST /terminate", "POST /type",
    ]

    static let xcuiTestRoutes: Set<String> = [
        // GET /hittable は「その ref を撃つと本当に当たるか」を XCUITest 自身に聞く照会
        // (2026-08-14 追加。BridgeRouter.handleHittable の doc に費用の実測がある)
        "GET /hittable",
        // GET /systemalert は「SpringBoard のアラートが載っているか」だけを聞く軽い口
        // (2026-08-21 追加。木を全部撮る /snapshot は約 185ms・こちらはアラート無しで約 73ms)
        "GET /systemalert",
        "GET /systemui/covering",
        // /systemui/* は SpringBoard を**セッションを触らずに**読む/叩く口
        // (2026-08-25 追加・版 79)。ref は専用の名前空間 = ランナーの systemRefFrames。
        // xcuitest モードは主ドライバと同じブリッジを共有するので、
        // 旧経路(POST /session springboard)だとアプリのセッションが巻き添えになる。
        // drag / swipe は座標を **SpringBoard 基準**で撃つ(版 80)—— tapAppIcon は
        // home() の直後に呼ぶので、セッションのアプリを原点にする /drag では
        // 背面アプリの座標解決でランナーごと落ちる(BridgeRouter.systemUIAnchor)
        "GET /systemui/snapshot", "POST /systemui/tap", "POST /device-orientation",
        "POST /systemui/drag", "POST /systemui/swipe",
        "GET /screenshot", "GET /snapshot", "GET /status",
        "POST /appstate", "POST /appswitcher", "POST /clear", "POST /doubletap", "POST /drag",
        "POST /gesture", "POST /hidekeyboard", "POST /hold", "POST /hinge", "POST /home", "POST /pickerValue", "POST /pinch", "POST /press", "POST /sliderPosition",
        "POST /pressEnter", "POST /rotate", "POST /session", "POST /swipe", "POST /tap", "POST /terminate",
        "POST /type",
        // 要素の描画の出どころ(v306)。UI フレームワークが不明のときの空打ちの判断が引く。in-app / Android は持たない(既定の nil)
        "POST /renderer",
        // waitForSettle(v174)。画面全体を撮るのでセッションを要さない。in-app は持たない(アプリ自身の描画しか撮れない)
        "POST /waitForSettle",
        // 応答時間計測(v192)。契約は FTCore/ResponseMeasurementWire.swift(Android と共有)
        "POST /responsePrepare", "POST /responseCollect", "POST /responseObservation", "POST /responseObservationStop",
    ]

    static let androidRoutes: Set<String> = [
        "GET /screenshot", "GET /snapshot", "GET /status",
        "POST /clear", "POST /doubletap", "POST /gesture", "POST /hold", "POST /locale", "POST /pickerStep", "POST /pickerType", "POST /pinch", "POST /press", "POST /sliderSet", "POST /sliderStep",
        "POST /pressEnter", "POST /scrollAction", "POST /session", "POST /settle", "POST /swipe",
        "POST /tap", "POST /terminate", "POST /type",
        "POST /waitForSettle",
        // a11y イベントの静穏待ち(Android v174〜。MCP の waitForChange の整定確認)
        "POST /quiet",
        // Flutter の VM サービスの塗り順(Android v154〜。DR-235)
        "POST /semanticsorder",
        // 応答時間計測(Android v102〜)。in-app は持たない
        "POST /responsePrepare", "POST /responseCollect", "POST /responseObservation", "POST /responseObservationStop",
    ]

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // FTCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // リポジトリルート
    }

    func testInAppBridgeRoutesUnchanged() throws {
        try assertRoutes(
            file: "InAppBridge/Sources/InAppBridge.swift",
            pattern: swiftRoutePattern,
            expected: Self.inAppRoutes,
            versionHint: "Sources/FTCore/BridgeDTO.swift の bridgeProtocolVersion"
                + "(現在 \(BridgeAPI.bridgeProtocolVersion))")
    }

    func testXCUITestRunnerRoutesUnchanged() throws {
        try assertRoutes(
            file: "Runner/FleetestRunnerUITests/BridgeRouter.swift",
            pattern: swiftRoutePattern,
            expected: Self.xcuiTestRoutes,
            versionHint: "Sources/FTCore/BridgeDTO.swift の bridgeProtocolVersion"
                + "(現在 \(BridgeAPI.bridgeProtocolVersion))")
    }

    func testAndroidBridgeRoutesUnchanged() throws {
        try assertRoutes(
            file: "AndroidRunner/src/com/example/ftbridge/BridgeRouter.java",
            pattern: javaRoutePattern,
            expected: Self.androidRoutes,
            versionHint: "AndroidRunner/build.sh の VERSION_CODE と "
                + "Sources/FTAndroid/AndroidBridge.swift の expectedBridgeVersionCode")
    }

    // MARK: - ソース指紋

    /// 相対パス → 内容の SHA256。**実装を変えたら対応する版数を上げてから**貼り替えること。
    /// 貼り付け用のリテラルは失敗メッセージがそのまま出力する(手でハッシュを写さない)。
    private static let expectedFingerprints: [BridgeSourceSet: [String: String]] = [
        .inApp: [
"InAppBridge/Sources/Bridging.h": "08799e6d190f958eed7c6bb4406f1cbbfea1bed1d252ce4572636273c65a5aad",
            "InAppBridge/Sources/DisplayHeartbeat.swift": "845b796af6d9a176780a96c852f9a2ccace5923d672ca947404adf2ba156b0de",
            "InAppBridge/Sources/InAppBridge.swift": "9d815ab6a184cf5c12c2959c620b14b371d7be76d0c29fb9ef4b042e1fce703f",
            "InAppBridge/Sources/InAppHTTPServer.swift": "d48cbe3699bc3fcf1de6558e033ea8812816207efc3aaf3f9210d4aee58e174c",
            "InAppBridge/Sources/InAppInput.h": "2a4f8089df401ab5f0e5621b13de5fc508feb4b6be85542905c23bcd4410ccd1",
            "InAppBridge/Sources/InAppInput.m": "10b9552f67c46c160c5b59910cd0314103158c38549ee7bc7d856935809016ef",
            "InAppBridge/Sources/InAppPageFocus.swift": "c32f66a25318fa2c8c525acf2a7fb3dd694e5f62770b781f60302b9f79dbe655",
            "InAppBridge/Sources/InAppSettle.swift": "983a1649cc1bcd2d328163f41fe8734c3c1b9cedc456fa9dba86873d2b2dc325",
            "InAppBridge/Sources/InAppSnapshot.swift": "aec504a6ae66e94bbbb0cd5a870d228323296904f99b770b1d1e9edb55da306a",
            "InAppBridge/Sources/InAppTapProbe.swift": "5ae388713ca9b9e25a8382b9b2cb8c27e2f2ac2bb7f7e7f671e8db8c9c1195a9",
            "InAppBridge/Sources/InAppTouchLands.swift": "80e1611a06352bb666173201c2b5dd58a31fee8957621122d8027b2d2ad4b374",
            "InAppBridge/Sources/InAppWebViewDOM.swift": "8d643d6716bffda759cc617334e9648900f6501c21acb0924c2520331f0fec82",
            "InAppBridge/Sources/boot.m": "b23fc93fbc99ce2579c9fd8ae75a6f9bbfd0ec6122bec60eb6cd00775dd635ef",
            "InAppBridge/build.sh": "155261418584699f8630108dbac5e72d0f4b3f0c2d64fafefb585386555af4ce",
            "Sources/FTCore/AXFrameRescale.swift": "eef63f86079f246da9f30f7543f4efb7e912eb70f6a01c721dde6789a1ebe7e7",
            "Sources/FTCore/BackGestureFacts.swift": "6b4445ac140055da69ab0139b470d8c5a211088574353ca1f7843139214b5c3f",
            "Sources/FTCore/BridgeDTO.swift": "927ccf35db5b9f07d736d4dd046ccebb67adcec58197c942ca2792535e6480ed",
            "Sources/FTCore/BridgeOperations.swift": "48ffdf46336c7c7e7c805661678d3940c64d3c4c7ecf0bb1acf402b9ee192b5f",
            "Sources/FTCore/BridgeSnapshotThinning.swift": "1386d8ac8448910a92141e192d27c1c757ea72466c6fe43c3bb6ff8625f9a572",
            "Sources/FTCore/TypeReadback.swift": "aafdb1d815b5fe67f3a6b2ffdfdc794b63f759352be3eed1d595e2810bac83be",
            "Sources/FTCore/UIFrameworkMarkers.swift": "ea4b16058cf85fc7c624a5979680c9d959f0321ad150bb7d06cce7aa11a2a85f",
            "Sources/FTCore/WebViewDOMSnapshot.swift": "7124465b67059c6b643e9cf5476fb378a460e1690473b4f16c4e77d529927825",
        ],
        .xcuitest: [
            "Runner/FleetestRunnerUITests/BridgeHTTPServer.swift": "c0d791e233b8e548fad39937bd52edffb7e08f4070b727d098a9d3e4163a94c5",
            "Runner/FleetestRunnerUITests/BridgeRouter+Renderer.swift": "d119e91eaf9f6cc989b1432f33c77e94eb58bc77d81cc0a9fd5c1c5962f11215",
            "Runner/FleetestRunnerUITests/BridgeRouter+Snapshot.swift": "a0fef244b427289df8d6a50cd00f054539f872f6efad59ad1bc689aa60879622",
            "Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift": "0dbd248d534db40a15c444e29481cfa2139942a8ba2d93fced7e23a220e7c66d",
            "Runner/FleetestRunnerUITests/BridgeRouter.swift": "9c6b00362030af9a7e7da26736d27b46d220b8ed78539429b8d4167ad4991948",
            "Runner/FleetestRunnerUITests/BridgingHeader.h": "61af8b60b5173c25c8203d6f44b2c44b191a374902ba96956c904f518e4b7413",
            "Runner/FleetestRunnerUITests/CoordinatePinch.swift": "2a9768225202ce908d8ae57cf3b1ce1f3633d7b0c888a3108039e0a89f97bde6",
            "Runner/FleetestRunnerUITests/DisplayHeartbeat.swift": "c62c30a45e842d5ec7aff60210284d679b76f6e44358a3f4c97429fe918e5ffa",
            "Runner/FleetestRunnerUITests/DisplayRouting.swift": "4c2a45c043a5915ffacfb174dc7af5c6561c0fa3223d08779a4956a825e1891c",
            "Runner/FleetestRunnerUITests/ElementClassQuery.h": "bde3ca75ec4fd8cf63d38177b038588876fa6e58cba1846019e8d10e01bd0490",
            "Runner/FleetestRunnerUITests/ElementClassQuery.m": "91c5b00e74da1dc28fb3aeb74f9338dc46a3886de04a3b4fa49bf79bdbb45ed6",
            "Runner/FleetestRunnerUITests/FleetestBridgeTests.swift": "584833ac403244a9fda6a652d7f03f754ed3a92bb3bf8a480cf035e2d62df12b",
            "Runner/FleetestRunnerUITests/InterruptionGuard.swift": "26746ed540f1c712089f19a6e65c7e402900c0aed2ee5a0e170d5698724a0547",
            "Runner/FleetestRunnerUITests/ObjCExceptionCatcher.h": "5a98cdbeefb031137a985b2f4430a5e12fec447a492599f8f4da1bd2c7101edc",
            "Runner/FleetestRunnerUITests/ObjCExceptionCatcher.m": "8b41a8a81bc8199bca13a364717614684f8003999c7675d9a63242c8e74c26be",
            "Runner/FleetestRunnerUITests/QuiescenceWait.swift": "565f7491ae3ecf418158431406bae83f019e05f4e03af067aea93adf4de87f9d",
            "Runner/FleetestRunnerUITests/ResponseMeasurement.swift": "7d75fc20943abf7aa265e95c02996184dbf402e242fc75c4c745458db724994b",
            "Runner/FleetestRunnerUITests/VirtualHID.swift": "8ee358d73f27c9aabefbd6f98e41091dfde837ee8f15e5066997df1d97df802e",
            "Sources/FTCore/AXFrameRescale.swift": "eef63f86079f246da9f30f7543f4efb7e912eb70f6a01c721dde6789a1ebe7e7",
            "Sources/FTCore/BridgeDTO.swift": "927ccf35db5b9f07d736d4dd046ccebb67adcec58197c942ca2792535e6480ed",
            "Sources/FTCore/BridgeOperations.swift": "48ffdf46336c7c7e7c805661678d3940c64d3c4c7ecf0bb1acf402b9ee192b5f",
            "Sources/FTCore/BridgeSnapshotThinning.swift": "1386d8ac8448910a92141e192d27c1c757ea72466c6fe43c3bb6ff8625f9a572",
            "Sources/FTCore/CursorKeyPolicy.swift": "ec4829c7ca39b6a9362b23b2df04e2f06c3fa486b648e709391ec438a3d915ca",
            "Sources/FTCore/IOSRendererMarkers.swift": "5eea4c1b28ba36e723cc5faa377636c1b3198ee8141f2f24230ee90d59fdefdc",
            "Sources/FTCore/ResponseMeasurementWire.swift": "19f9ba212d1ce05ad3431dd350895329f0fc62a8bdbf6210c362583d22175dcd",
            "Sources/FTCore/SnapshotDedupe.swift": "eaea9127549993e3effc891d6cb2d2c0b82c579e3079562515b08024cc342768",
            "Sources/FTCore/StableBeforeTouch.swift": "f6a9114bb76c40b2856c2ef33c0ea96ebc396b95c96c0af90174e48ceff74a02",
            "Sources/FTCore/TypeReadback.swift": "aafdb1d815b5fe67f3a6b2ffdfdc794b63f759352be3eed1d595e2810bac83be",
        ],
        .android: [
            "AndroidRunner/AndroidManifest.xml": "56f906acedbdba317779e8319c23ef74fcdf57fe0c426f3cea1d3a629a17ba63",
            "AndroidRunner/build.sh": "b136074f6bd0753af9c4186ec066407492125748aef24dd13e6556cfd3c3524a",
            "AndroidRunner/src/com/example/ftbridge/BridgeHttpServer.java": "042e90f918e2b15e03293e881bd082bce59077921731929631101b6ded1b0eb4",
            "AndroidRunner/src/com/example/ftbridge/BridgeInstrumentation.java": "78fe5cc272782a091bbbc512d1693bed0a192cf363548699a586cb0f3d614824",
            "AndroidRunner/src/com/example/ftbridge/BridgeRouter.java": "68f08ae95a1eb1bf662cbe7f4e77b2436de7f6c6febeb4ac1d8212b65cf560e5",
            "AndroidRunner/src/com/example/ftbridge/DisplayHeartbeat.java": "77528d6e36f12d477cc3dfe4d9920f5ce69ad7912bc2461b698ace89a0ba6808",
            "AndroidRunner/src/com/example/ftbridge/FirstFrameState.java": "378cd2f84f8fa12de57da78bc19354933bf10ef32691d0225c6950b52109770a",
            "AndroidRunner/src/com/example/ftbridge/FlutterSemanticsOrder.java": "c66f763f603f6d9e76c45e7812b1f6bb2167e9d8bf8a691657330465fd679866",
            "AndroidRunner/src/com/example/ftbridge/ImeOnboarding.java": "fe2d90d892046f64e4893c008148d47886e36bceb244dd9e68e560b368f0193b",
            "AndroidRunner/src/com/example/ftbridge/HiddenBeforeWriting.java": "26b15c1537e8c92a54ea3ce521fe3d1e22c92dace319bd53d69855b824d32294",
            "AndroidRunner/src/com/example/ftbridge/HiddenFieldReadback.java": "0c7f0008d0111da292aa81c3314ea479b9714b754414f09c205a0aa3396d8708",
            "AndroidRunner/src/com/example/ftbridge/InputInjector.java": "0ed773673e0bdcedb5d9f256eca415f02f38511c2efd1452f0ce7ff638aa980e",
            "AndroidRunner/src/com/example/ftbridge/KeyboardPrimerActivity.java": "f5a4751486cd8349a8f10b65332d6a3e1d77c3d82e0528e8518ec646aad152d9",
            "AndroidRunner/src/com/example/ftbridge/QuietWaiter.java": "f7716cd9c73f033b4c8d4c39d92c07937e38433cdad605e799ba4bc705f20ef5",
            "AndroidRunner/src/com/example/ftbridge/ResponseObserver.java": "f2f52a49eb907786fc7a60b89a1c89b87d417fd0e07de0c9b01054a820574f09",
            "AndroidRunner/src/com/example/ftbridge/ResponseProbe.java": "1c49c669fdc21ca27da02833f82e2f65f56dfd209b3264a8dbb2ab9f756801c1",
            "AndroidRunner/src/com/example/ftbridge/SnapshotBuilder.java": "40932f125efd74bcbab0be63c0e923582f36389c4fdcce420f54137790a34900",
            "AndroidRunner/src/com/example/ftbridge/TouchTargetCheck.java": "de54eb30ba23b93d66e441a5acbdc4957959aaf975881943b4f3da3c5bfa92fc",
            "AndroidRunner/src/com/example/ftbridge/WebNumberField.java": "139ca8660c600d153799b0894cbdbb500736677138c41c36006d99a4239beb5e",
            "AndroidRunner/src/com/example/ftbridge/UnofferedSetText.java": "369e20413852e73bcfab5e6ea768abbaccac3683767b84592b3bf3a02664da97",
        ],
    ]

    func testInAppBridgeSourcesUnchanged() throws {
        try assertFingerprints(.inApp)
    }

    func testXCUITestRunnerSourcesUnchanged() throws {
        try assertFingerprints(.xcuitest)
    }

    func testAndroidBridgeSourcesUnchanged() throws {
        try assertFingerprints(.android)
    }

    /// 期待値の宣言漏れ(集合を足したのに指紋を書いていない)を検出する
    func testEveryBridgeHasExpectedFingerprints() {
        for set in BridgeSourceSet.allCases {
            XCTAssertNotNil(Self.expectedFingerprints[set],
                            "\(set.rawValue) の期待指紋が未宣言です")
        }
    }

    /// **ファイルが読めない場合は skip せず失敗させる**: 消したから緑、を作らないため
    private func assertFingerprints(_ set: BridgeSourceSet) throws {
        let actual = try set.fingerprints(repoRoot: repoRoot)
        let expected = try XCTUnwrap(Self.expectedFingerprints[set])
        guard actual != expected else { return }

        let added = actual.keys.filter { expected[$0] == nil }.sorted()
        let removed = expected.keys.filter { actual[$0] == nil }.sorted()
        let modified = actual.keys
            .filter { expected[$0] != nil && expected[$0] != actual[$0] }.sorted()

        var message = "\(set.rawValue) ブリッジの実装が変わりました"
        if !modified.isEmpty { message += "(変更: \(modified.joined(separator: ", ")))" }
        if !added.isEmpty { message += "(追加: \(added.joined(separator: ", ")))" }
        if !removed.isEmpty { message += "(削除: \(removed.joined(separator: ", ")))" }
        message += "。**\(set.versionConstantHint) を上げてから**、下記を期待値へ貼り替えること"
        message += "(版を上げないと稼働中の旧ブリッジが再利用され、変更が反映されないまま緑になる。"
        message += "コメントだけの変更など版を上げるに値しないなら、貼り替えだけでよい)"
        if set != .android {
            message += "。現在の bridgeProtocolVersion: \(BridgeAPI.bridgeProtocolVersion)"
        }
        message += "\n" + pasteableLiteral(actual)
        XCTFail(message)
    }

    private func pasteableLiteral(_ fingerprints: [String: String]) -> String {
        fingerprints.keys.sorted()
            .map { "            \"\($0)\": \"\(fingerprints[$0]!)\"," }
            .joined(separator: "\n")
    }

    // MARK: - 抽出

    /// Swift 側: `case ("GET", "/status")` → `GET /status`
    private let swiftRoutePattern = #"case \("(GET|POST)", "(/[A-Za-z][A-Za-z0-9/_-]*)"\)"#
    /// Java 側: `case "GET /status":` → `GET /status`
    private let javaRoutePattern = #"case "(GET|POST) (/[A-Za-z][A-Za-z0-9/_-]*)":"#

    private func assertRoutes(file: String, pattern: String,
                              expected: Set<String>, versionHint: String) throws {
        let url = repoRoot.appendingPathComponent(file)
        guard let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("\(file) を読めません")
        }
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        var found: Set<String> = []
        for match in regex.matches(in: source, range: range) {
            guard let method = Range(match.range(at: 1), in: source),
                  let path = Range(match.range(at: 2), in: source) else { continue }
            found.insert("\(source[method]) \(source[path])")
        }

        XCTAssertFalse(found.isEmpty,
                       "\(file) からルートを1件も抽出できません"
                       + "(ルーティングの書き方を変えたなら、このテストの抽出パターンも直すこと)")
        XCTAssertEqual(found, expected,
                       "\(file) のルート表が変わりました"
                       + "(追加: \(found.subtracting(expected).sorted()) / "
                       + "削除: \(expected.subtracting(found).sorted()))。"
                       + "**\(versionHint) を上げてから**、このテストの期待値を更新すること。"
                       + "上げないと稼働中の旧ブリッジが再利用され、変更が反映されないまま緑になる")
    }
}
