// ft_tap alertButton: — 前面のシステムアラートのボタンを1回の呼び出しで押し、アプリへ向け直す。
// 以前は ft_launch(springboard)→ ft_tap(ref)→ ft_launch(resume)の3回が要った(Apple マップの位置情報の許可)

import XCTest
import FTCore
import FTBridgeClient
@testable import fleetest_mcp

final class SystemAlertButtonTapTests: XCTestCase {

    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        makeServer()
    }

    private func makeServer() {
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
    }

    private func element(_ ref: Int, _ type: String, _ label: String, depth: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 57, y: 458 + Double(ref) * 56, width: 288, height: 48),
                    depth: depth)
    }

    /// アラートの枠: 中のボタン(ref 3・4 = y 626〜730)を囲む。縦向きの SpringBoard の形(ボタンがアラートの枠に収まる)。
    /// ボタンと同じ 288x48 の枠にすると、枠の外のボタンを押さない確認(`SystemAlertDismissal.pressableFrame`)に断られる
    private func alertElement(_ ref: Int, _ title: String) -> ElementInfo {
        ElementInfo(ref: ref, type: "alert", identifier: nil, label: title, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 37, y: 540, width: 328, height: 220), depth: 1)
    }

    /// SpringBoard の木: ホーム画面に**同じ文字のアイコン**があり、アラートの中に本物のボタンがある
    /// 既定は「押せば閉じる」(成功の形)。押した後も同じ題名のアラートが残る経路は `testSaysTheAlertIsStillInFrontAndSendsNothingMore`
    private func arrangeLocationAlert() {
        driver.tapClosesSystemAlert = true
        driver.scriptedSystemAlert = SystemAlertProbeResponse(
            present: true, title: "“マップ”に位置情報の使用を許可しますか?",
            buttons: ["1度だけ許可", "アプリの使用中は許可", "許可しない"])
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.apple.springboard", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [
                element(1, "button", "許可しない", depth: 1),
                alertElement(2, "“マップ”に位置情報の使用を許可しますか?"),
                element(3, "button", "1度だけ許可", depth: 3),
                element(4, "button", "許可しない", depth: 3),
            ], truncatedCount: 0)
    }

    /// ft_batch の launch と一緒の alertButton は、**起動した後に**出るアラートを待って押す(起動前に調べて「無い」と断らない)
    func testBatchWithLaunchWaitsForTheAlertThatComesUpAfterTheLaunch() async throws {
        let app = SnapshotResponse(
            sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "button", "検索", depth: 2)], truncatedCount: 0)
        driver.snapshotResponse = app
        // 1回目の照会ではまだ出ていない
        var probes = 0
        driver.onSystemAlertProbe = { [self] in
            probes += 1
            if probes == 3 { arrangeLocationAlert() }
            else if probes > 3, driver.scriptedSystemAlert?.present != true { driver.snapshotResponse = app }
        }
        let result = try await server.call(tool: "ft_batch", args: ["launch": "com.apple.Maps", "alertButton": "許可しない", "steps": "tap '検索'"])
        let text = result.compactMap { $0["text"] as? String }.joined()
        let calls = driver.calls
        let launch = try XCTUnwrap(calls.firstIndex(of: "launch(com.apple.Maps)"), "\(calls)")
        let press = try XCTUnwrap(calls.firstIndex(of: "tap(ref:4)"), "\(calls)")
        XCTAssertLessThan(launch, press, "\(calls)")
        XCTAssertTrue(text.contains("Pressed \"許可しない\""), text)
        XCTAssertTrue(text.contains("1. tap"), text)
        XCTAssertEqual(calls.filter { $0 == "launch(com.apple.Maps)" }.count, 1, "\(calls)")
        // 続くアラートを後の応答でも聞く(DR-379)。アプリを止めたら聞かない
        XCTAssertGreaterThan(server.sessions.values.map(\.alertProbesLeft).max() ?? 0, 0)
        driver.statusResponse.sessionBundleID = "com.apple.Maps"
        _ = try await server.call(tool: "ft_terminate", args: ["bundleId": "com.apple.Maps"])
        XCTAssertEqual(server.sessions.values.map(\.alertProbesLeft).max() ?? 0, 0)
    }

    /// アラートの背面の一覧に出した ref で、閉じてそのまま押せる。**一覧に載せない同じ文字の要素が手前にあっても取り違えない**
    /// (ラベルで指すと、木の順で先の文字だけの要素に当たる)
    func testARefFromTheListBehindTheAlertPressesThatControlInOneCall() async throws {
        let app = SnapshotResponse(
            sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "staticText", "千代田区", depth: 2), element(5, "button", "千代田区", depth: 2)], truncatedCount: 0)
        driver.foregroundBundleID = "com.apple.Maps"
        driver.snapshotResponse = app
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可しない"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        let listed = try await server.call(tool: "ft_snapshot", args: [:]).compactMap { $0["text"] as? String }.joined()
        let line = try XCTUnwrap(listed.split(separator: "\n").first { $0.contains("button \"千代田区\"") }, listed)
        let ref = try XCTUnwrap(Int(line.drop { $0 != "[" }.dropFirst().prefix { $0 != "]" }))
        XCTAssertFalse(listed.contains("staticText"), listed)

        arrangeLocationAlert()
        driver.onSystemAlertProbe = { [self] in
            if driver.scriptedSystemAlert?.present != true { driver.snapshotResponse = app }
        }
        let text = try await server.call(tool: "ft_batch", args: ["alertButton": "許可しない", "steps": "tap ref: \(ref)"])
            .compactMap { $0["text"] as? String }.joined()
        let taps = driver.calls.filter { $0.hasPrefix("tap(") }
        XCTAssertTrue(text.contains("Pressed \"許可しない\"") && text.contains("1. tap"), text)
        XCTAssertEqual(taps, ["tap(ref:4)", "tap(ref:5)"], "アラートのボタン → 一覧で選んだボタン の順に押していない: \(driver.calls)\n\(text)")
    }

    /// 閉じた後の画面に一覧の要素がもう無ければ、その手は断る(似た別の要素を押さない。一覧の見出しの「refused」)
    func testARefFromTheListIsRefusedIfTheAppMovedOnAfterTheAlertClosed() async throws {
        func app(_ label: String) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                             elements: [element(5, "button", label, depth: 2)], truncatedCount: 0)
        }
        driver.foregroundBundleID = "com.apple.Maps"
        driver.snapshotResponse = app("続ける")
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "許可しますか?", buttons: ["許可しない"])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        let listed = try await server.call(tool: "ft_snapshot", args: [:]).compactMap { $0["text"] as? String }.joined()
        let line = try XCTUnwrap(listed.split(separator: "\n").first { $0.contains("button \"続ける\"") }, listed)
        let ref = try XCTUnwrap(Int(line.drop { $0 != "[" }.dropFirst().prefix { $0 != "]" }))

        arrangeLocationAlert()
        driver.onSystemAlertProbe = { [self] in
            if driver.scriptedSystemAlert?.present != true { driver.snapshotResponse = app("手で入力する") }
        }
        var message = ""
        do { _ = try await server.call(tool: "ft_batch", args: ["alertButton": "許可しない", "steps": "tap ref: \(ref)"]) }
        catch { message = error.localizedDescription }
        XCTAssertTrue(message.contains("no longer in the tree") && message.contains("This action was not sent"), message)
        XCTAssertTrue(message.contains("button \"手で入力する\""), "今の画面が無い = もう1回 ft_snapshot を撮らせる: \(message)")
        XCTAssertFalse(message.contains("Take a fresh ft_snapshot"), message)
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:4)"], "アラートのボタンの後に何かを押した: \(driver.calls)")
    }

    /// 出なければ、起動はしたことと、手順を送っていないことを言う
    func testBatchWithLaunchSaysSoWhenNoAlertComesUp() async throws {
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: false, title: nil, buttons: [])
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "button", "検索", depth: 2)], truncatedCount: 0)
        do {
            _ = try await server.call(tool: "ft_batch", args: ["launch": "com.apple.Maps", "alertButton": "許可しない", "steps": "tap '検索'"])
            XCTFail("アラートが無いのに進んだ")
        } catch {
            let text = error.localizedDescription
            XCTAssertTrue(text.contains("0. launch com.apple.Maps — ok"), text)
            XCTAssertTrue(text.contains("No step was run"), text)
            XCTAssertTrue(text.contains("without launch:"), text)
            XCTAssertTrue(text.contains("no alert is in front of the app"), text)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// Android には無い引数なので、起動する前に断る
    func testBatchWithLaunchRefusesAlertButtonOnAndroidBeforeLaunching() async throws {
        do {
            _ = try await server.call(tool: "ft_batch", args: ["platform": "android", "launch": "com.example", "alertButton": "許可", "steps": "tap 'a'"])
            XCTFail("断らなかった")
        } catch { XCTAssertTrue(error.localizedDescription.contains("the app was not launched"), error.localizedDescription) }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("launch(") }, "\(driver.calls)")
    }

    func testPressesTheNamedButtonInsideTheAlertAndReturnsToTheApp() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        arrangeLocationAlert()
        let result = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない"])
        let text = result.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.contains("Pressed \"許可しない\""), text)
        XCTAssertTrue(text.contains("back on com.apple.Maps"), text)
        let calls = driver.calls
        let toBoard = try XCTUnwrap(calls.lastIndex(of: "launch(com.apple.springboard)"), "\(calls)")
        let press = try XCTUnwrap(calls.firstIndex(of: "tap(ref:4)"), "アラートの中のボタンを押していない: \(calls)")
        let back = try XCTUnwrap(calls.firstIndex(of: "attach(com.apple.Maps)"), "\(calls)")
        XCTAssertLessThan(toBoard, press, "\(calls)")
        XCTAssertLessThan(press, back, "\(calls)")
        XCTAssertFalse(calls.contains("tap(ref:1)"), "アラートの外の同じ文字を押した: \(calls)")
        XCTAssertFalse(calls.contains("activate(com.apple.Maps)"), "向け直しに activate を使った: \(calls)")
    }

    /// **アラートはアプリの木に出ない**ので、閉じてもアプリの木は変わらないのが正常 —— snapshotAfter で
    /// 「効かなかったかも」と言わない。実測(Apple マップ): 同じ応答で「マップに戻った」と言いながら
    /// `the tree still looked unchanged … the action may not have changed the screen` を並べていた
    func testSnapshotAfterDoesNotSayThePressHadNoEffectBecauseTheAppTreeIsUnchanged() async throws {
        let app = SnapshotResponse(
            sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "searchField", "マップで検索", depth: 2)], truncatedCount: 0)
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.snapshotResponse = app
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        arrangeLocationAlert()
        let board = driver.snapshotResponse
        driver.scriptedSnapshots = [board, app, app]
        driver.tapClosesSystemAlert = true
        driver.snapshotResponse = app
        server.settleWaitSeconds = 0
        let result = try await server.call(tool: "ft_tap",
                                           args: ["alertButton": "許可しない", "snapshotAfter": true])
        let text = result.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.contains("back on com.apple.Maps"), text)
        XCTAssertTrue(text.contains("マップで検索"), "押した後のアプリの木を返していない: \(text)")
        XCTAssertFalse(text.contains("may not have changed the screen"), text)
        XCTAssertFalse(text.contains("looked unchanged"), text)
    }

    /// **home / appSwitcher も相手はアプリの木の外**(XCUITest は背面化してもアプリの木を返し続ける)。
    /// 同じ応答で「背面へ送った」と言いながら「効かなかったかも」を並べない。back は従来どおり比べる
    func testNavigateHomeDoesNotSayItHadNoEffectButBackStillCompares() async throws {
        let app = SnapshotResponse(
            sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [element(1, "searchField", "マップで検索", depth: 2)], truncatedCount: 0)
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.snapshotResponse = app
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        server.settleWaitSeconds = 0
        let home = try await server.call(tool: "ft_navigate", args: ["target": "home", "snapshotAfter": true])
        let homeText = home.compactMap { $0["text"] as? String }.joined()
        XCTAssertFalse(homeText.contains("may not have changed the screen"), homeText)
        let back = try await server.call(tool: "ft_navigate", args: ["target": "back", "snapshotAfter": true])
        let backText = back.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(backText.contains("may not have changed the screen"),
                      "back は snapshotAfter の木の比較を続けること: \(backText)")
    }

    /// 戻る先が分からない(起動もしておらず木も読んでいない)ときは、SpringBoard に向いたままだと言う
    func testSaysTheSessionStaysOnSpringBoardWhenThereIsNoAppToReturnTo() async throws {
        arrangeLocationAlert()
        let result = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない"])
        let text = result.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.contains("still pointed at SpringBoard"), text)
    }

    /// **無いボタンは押さない**(SpringBoard へも向けない)。ボタンの一覧を返す
    func testRefusesAButtonTheAlertDoesNotHave() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        arrangeLocationAlert()
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "許可"])
            XCTFail("無いボタンが通った")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("\"許可しない\""), error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains("launch(com.apple.springboard)"), "\(driver.calls)")
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// アラートが出ていなければ何も押さない
    func testRefusesWhenNoAlertIsInFront() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない"])
            XCTFail("アラートが無いのに通った")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("no alert is in front"), error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// アプリ内のアラート(木の中の alert)と裏の画面。`withAlert` = アラートを載せる
    private func appTree(withAlert: Bool) -> SnapshotResponse {
        var elements = [element(1, "button", "時間とオプション", depth: 2)]
        if withAlert {
            elements.append(ElementInfo(ref: 5, type: "alert", identifier: nil, label: "安全に目的地に到達するために", value: nil,
                                        placeholder: nil, enabled: true, frame: FTRect(x: 20, y: 300, width: 362, height: 300),
                                        depth: 1))
            elements.append(ElementInfo(ref: 6, type: "button", identifier: nil, label: "OK", value: nil, placeholder: nil,
                                        enabled: true, frame: FTRect(x: 40, y: 540, width: 322, height: 44), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: "com.apple.Maps", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: 0)
    }

    /// **システムのアラートが無ければ、アプリ内のアラートの名指したボタンを押してから対象を撃つ**(1回の呼び出し)。
    /// 実測(Apple マップ): アプリ内のお知らせで断られ → OK を押す → 撃ち直す の2往復を払っていた。SpringBoard へは向けない
    func testAlertButtonPressesTheAppsOwnAlertThenActs() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.scriptedSnapshots = [appTree(withAlert: true), appTree(withAlert: false)]
        driver.snapshotResponse = appTree(withAlert: false)
        let result = try await server.call(tool: "ft_tap", args: ["alertButton": "OK", "x": 100.0, "y": 200.0])
        let text = result.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.hasPrefix("Pressed \"OK\" on the app's alert \"安全に目的地に到達するために\"."), text)
        let calls = driver.calls
        let press = try XCTUnwrap(calls.firstIndex(of: "tap(ref:6)"), "アラートのボタンを押していない: \(calls)")
        let tap = try XCTUnwrap(calls.firstIndex(of: "tap(x:100.0,y:200.0)"), "対象を押していない: \(calls)")
        XCTAssertLessThan(press, tap, "\(calls)")
        XCTAssertFalse(calls.contains("launch(com.apple.springboard)"), "アプリ内のアラートで SpringBoard へ向けた: \(calls)")
    }

    /// 押してもアラートが残るなら、残りは撃たない(アラートの陰へ撃たない)・押したことは言う
    func testAlertThatStaysAfterThePressStopsTheRestOfTheCall() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.snapshotResponse = appTree(withAlert: true)
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "OK", "x": 100.0, "y": 200.0])
            XCTFail("アラートが残ったのに通った")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Pressed \"OK\""), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("is in front of the app") && error.localizedDescription.contains("rest of this call was not sent"), error.localizedDescription)
        }
        XCTAssertTrue(driver.calls.contains("tap(ref:6)"), "\(driver.calls)")
        XCTAssertFalse(driver.calls.contains("tap(x:100.0,y:200.0)"), "\(driver.calls)")
    }

    /// **システムのアラートが前面なら、そちらを押す**(システムのアラートはアプリ内のアラートより手前。同じ名前のボタンがあっても
    /// アプリ内のほうを先に押さない)
    func testSystemAlertWinsOverTheAppsOwnAlert() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.scriptedSystemAlert = SystemAlertProbeResponse(present: true, title: "通知", buttons: ["OK"])
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.apple.springboard", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [alertElement(2, "通知"), element(3, "button", "OK", depth: 3)], truncatedCount: 0)
        _ = try await server.call(tool: "ft_tap", args: ["alertButton": "OK"])
        let toBoard = try XCTUnwrap(driver.calls.firstIndex(of: "launch(com.apple.springboard)"), "\(driver.calls)")
        // SpringBoard へ向ける前に木を撮って押していない(= アプリ内のアラートの経路を先に通っていない)
        XCTAssertFalse(driver.calls[..<toBoard].contains { $0.hasPrefix("snapshot") || $0.hasPrefix("tap(") }, "\(driver.calls)")
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:3)"], "\(driver.calls)")
    }

    /// 押した後に**別の**アラートが開いたら(題名では見分けない)、続きは撃たずに名指す。ボタンだけの呼び出しは成功のまま名指す
    func testAnotherAlertOpenedByThePressStopsTheRestButNotAPressAlone() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        var next = appTree(withAlert: false)
        next.elements.append(ElementInfo(ref: 7, type: "alert", identifier: nil, label: nil, value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 20, y: 300, width: 362, height: 300), depth: 1))
        next.elements.append(ElementInfo(ref: 8, type: "button", identifier: nil, label: "閉じる", value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 40, y: 540, width: 322, height: 44), depth: 2))
        driver.scriptedSnapshots = [appTree(withAlert: true), next]
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "OK", "selector": "時間とオプション"])
            XCTFail("次のアラートの陰へ続きを撃った")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("\"閉じる\""), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("rest of this call was not sent"), error.localizedDescription)
        }
        XCTAssertEqual(driver.calls.filter { $0.hasPrefix("tap(") }, ["tap(ref:6)"], "\(driver.calls)")
        driver.scriptedSnapshots = [appTree(withAlert: true), next]
        let alone = try await server.call(tool: "ft_tap", args: ["alertButton": "OK"])
        let text = alone.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.contains("Pressed \"OK\"") && text.contains("\"閉じる\""), text)
    }

    /// セレクタの対象と一緒でも、押した後の木で対象を引いて撃つ(押す前の木の ref を使わない)
    func testAlertButtonWithASelectorTapsTheTargetBehindTheClosedAlert() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.scriptedSnapshots = [appTree(withAlert: true), appTree(withAlert: false)]
        driver.snapshotResponse = appTree(withAlert: false)
        _ = try await server.call(tool: "ft_tap", args: ["alertButton": "OK", "selector": "時間とオプション"])
        let taps = driver.calls.filter { $0.hasPrefix("tap(") }
        XCTAssertEqual(taps.first, "tap(ref:6)", "\(driver.calls)")
        XCTAssertEqual(taps.count, 2, "対象を押していない: \(driver.calls)")
    }

    /// アプリ内のアラートに無いボタンは押さない(裏の同じ文字も押さない)。ボタンを ref つきで並べる
    func testAppAlertWithoutTheNamedButtonPressesNothing() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        driver.snapshotResponse = appTree(withAlert: true)
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "時間とオプション"])
            XCTFail("アラートに無いボタンが通った")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("has no button \"時間とオプション\""), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("\"OK\""), error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// 照会の口が無い構成(Android)では「アラートは無い」と言わず、ref で押すよう案内して何も押さない
    func testSaysItCannotCheckInsteadOfNoAlertWhenTheDriverCannotAnswer() async throws {
        driver.answers = .android
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない"])
            XCTFail("確かめられないのに通った")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("cannot check for a system alert"), error.localizedDescription)
            XCTAssertFalse(error.localizedDescription.contains("no system alert"), error.localizedDescription)
        }
        XCTAssertFalse(driver.calls.contains { $0.hasPrefix("tap(") }, "\(driver.calls)")
    }

    /// udid だけの呼び出しは XCUITest のポートを先に採る(MCP の iOS は常に XCUITest)。走査の順に依らない
    func testUDIDOnlyCallsPreferTheXCUITestBridge() {
        let found = [
            BridgeDiscovery.Found(port: 8137, device: "iPhone", bridge: "xcuitest", udid: "U1"),
            BridgeDiscovery.Found(port: 8136, device: "iPhone", bridge: "inapp", udid: "U1"),
        ]
        XCTAssertEqual(MCPServer.explorationOrder(found), [8137, 8136])
        XCTAssertEqual(MCPServer.explorationOrder(Array(found.reversed())), [8137, 8136])
        XCTAssertEqual(MCPServer.explorationOrder([found[1]]), [8136],
                       "in-app しか無ければそれを採る(ExploreDriverResolver が XCUITest へ振り替える)")
    }

    /// **対象と一緒なら、アラートを押してから対象を押す(1回の呼び出し)**。実測(Apple マップの計測): 許可のアラートが
    /// 操作のたびに後から出て、断られる → 押す → 撃ち直す で1周あたり4〜6回の呼び出しを使っていた
    /// 押した後も同じ題名のアラートが前面なら「Pressed」と言い切らず、押し直さず、続きの操作も送らない(e32e18455 の確認)
    func testSaysTheAlertIsStillInFrontAndSendsNothingMore() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        arrangeLocationAlert()
        driver.tapClosesSystemAlert = false
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない", "x": 100.0, "y": 200.0])
            XCTFail("アラートが残っているのに続きを送った: \(driver.calls)")
        } catch {
            XCTAssertTrue("\(error)".contains("still in front"), "\(error)")
        }
        XCTAssertEqual(driver.calls.filter { $0 == "tap(ref:4)" }.count, 1, "押し直している: \(driver.calls)")
        XCTAssertFalse(driver.calls.contains("tap(x:100.0,y:200.0)"), "続きを送った: \(driver.calls)")
    }

    func testAlertButtonWithACoordinatePressesTheAlertThenTaps() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        arrangeLocationAlert()
        let result = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない", "x": 100.0, "y": 200.0])
        let text = result.compactMap { $0["text"] as? String }.joined()
        XCTAssertTrue(text.hasPrefix("Pressed \"許可しない\""), text)
        XCTAssertTrue(text.contains("Then: "), text)
        let calls = driver.calls
        let press = try XCTUnwrap(calls.firstIndex(of: "tap(ref:4)"), "アラートのボタンを押していない: \(calls)")
        let tap = try XCTUnwrap(calls.firstIndex(of: "tap(x:100.0,y:200.0)"), "対象を押していない: \(calls)")
        XCTAssertLessThan(press, tap, "\(calls)")
    }

    /// ボタンが無ければ、対象も押さずに断る(押せなかったアラートの陰へ撃たない)
    func testAlertButtonThatCannotBePressedSendsNothing() async {
        _ = try? await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
        arrangeLocationAlert()
        do {
            _ = try await server.call(tool: "ft_tap", args: ["alertButton": "存在しない", "x": 100.0, "y": 200.0])
            XCTFail("押せないのに通った")
        } catch {
            XCTAssertFalse(driver.calls.contains("tap(x:100.0,y:200.0)"), "\(driver.calls)")
        }
    }

    /// アラートの枠からはみ出したボタンは、縦向きなら見えている部分の中心を座標で押す(`/tap` の ref は枠全体の中心 = アラートの外を押す)。
    /// 横向きの木では押さない
    func testAButtonHangingOutOfItsAlertIsPressedOnItsVisiblePart() async throws {
        for (width, pressed) in [(402.0, true), (874.0, false)] {
            makeServer()
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.Maps"])
            arrangeLocationAlert()
            let hanging = ElementInfo(ref: 4, type: "button", identifier: nil, label: "許可しない", value: nil, placeholder: nil,
                                      enabled: true, frame: FTRect(x: 57, y: 738, width: 288, height: 48), depth: 3)
            driver.snapshotResponse = SnapshotResponse(
                sessionBundleID: "com.apple.springboard", screen: FTRect(x: 0, y: 0, width: width, height: 874),
                elements: [alertElement(2, "“マップ”に位置情報の使用を許可しますか?"), hanging], truncatedCount: 0)
            var message = ""
            do { _ = try await server.call(tool: "ft_tap", args: ["alertButton": "許可しない"]) } catch { message = error.localizedDescription }
            let taps = driver.calls.filter { $0.hasPrefix("tap(") }
            XCTAssertEqual(taps, pressed ? ["tap(x:201.0,y:749.0)"] : [], "\(driver.calls) \(message)")
            XCTAssertEqual(message.contains("landscape"), !pressed, message)
        }
    }
}
