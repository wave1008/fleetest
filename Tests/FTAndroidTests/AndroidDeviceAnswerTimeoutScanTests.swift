// 凍結した端末(adb devices には device のまま載り、`adb shell` が返らない)に、期限なしの
// `adb shell` を撃つ経路を増やさないための走査。期限が無いと1台の凍結が呼び手全体を握る ——
// MCP は呼び出しを順に処理するので、**他の健全な端末への呼び出しまで**返らなくなる(実地で確認)。
//
// 短く返るはずの命令は `adbAnswering`(期限つき)を、長さが読めない命令は入口で
// `requireDeviceAnswers()` を通す。ブリッジのコールド起動は最初の問い合わせが期限つきの門。

import XCTest
@testable import FTAndroid

final class AndroidDeviceAnswerTimeoutScanTests: XCTestCase {

    private static func source(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTAndroid/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
            .components(separatedBy: "\n").map { $0.components(separatedBy: "//")[0] }.joined(separator: "\n")
    }

    /// AndroidDriver の本体と extension のファイル(AndroidDriver+*.swift)を全部つないだもの。本体だけ読むと、
    /// extension へ移した呼び出しが黙って走査の外に出る(各呼び出しの「手前の func」は同じファイルの中で見つかる)
    private static func driverSources() throws -> String {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTAndroid")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("AndroidDriver") && $0.hasSuffix(".swift") }.sorted()
        XCTAssertTrue(names.contains("AndroidDriver+InstalledPackages.swift"), "走査が extension のファイルに届いていない")
        return try names.map { try source($0) }.joined(separator: "\n")
    }

    /// 短い命令(keyevent・dumpsys window・settings・force-stop・pm list)を AndroidDriver が素の `adb(` で撃たない
    func testShortDeviceCommandsInTheDriverAreBounded() throws {
        let text = try Self.driverSources()
        let unbounded = [
            #"adb(["shell", "input", "keyevent""#,
            #"adb(["shell", "dumpsys", "window""#,
            #"adb(["shell", "settings""#,
            #"adb(["shell", "am", "force-stop""#,
            #"adb(["shell", "pm", "list""#,
        ].filter { text.contains($0) }
        XCTAssertEqual(unbounded, [], "期限なしで端末へ撃つ短い命令がある(adbAnswering / adbProbe を通す)")
        XCTAssertTrue(text.contains("adbAnswering(["), "走査の前提(期限つきの呼び出し)が見つからない")
    }

    /// 素の `adb([`(期限なし)の呼び出しを**全部拾い**、同じ関数の手前に `requireDeviceAnswers()` があるか、
    /// 理由つきの免除表に載っているかを見る。禁止形の列挙だけだと新しい形(monkey・wm density・uninstall)が
    /// すり抜けた(凍結しかけた Emulator への `ft_launch resume:true` が monkey で 240 秒返らなかった)
    func testEveryUnboundedAdbCallInTheDriverIsGatedOrExempted() throws {
        let text = try Self.driverSources()
        // 免除 = 端末の応答を確かめずに撃つと決めたもの(等号で固定する。足すなら理由を書く)
        // 座標ジェスチャの `input swipe` は入口の門を通す(凍結した端末で他の端末まで塞いだ)
        let exempted: [String: String] = [:]
        let regex = try NSRegularExpression(pattern: #"(?<![A-Za-z])(?<!func )adb\([^\]\n]*"#)
        let ns = text as NSString
        var ungated: [String] = []
        var exemptHits = Set<String>()
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let call = ns.substring(with: match.range)
            if let key = exempted.keys.first(where: { call.hasPrefix($0) }) {
                exemptHits.insert(key)
                continue
            }
            let before = ns.substring(to: match.range.location)
            guard let funcStart = before.range(of: "func ", options: .backwards) else {
                ungated.append(call); continue
            }
            let scope = before[funcStart.lowerBound...]
            if !scope.contains("requireDeviceAnswers()") && !scope.contains("requireDeviceAnswersOffPool()") {
                ungated.append(call)
            }
        }
        XCTAssertEqual(ungated, [], "期限なしの adb を門なしで撃つ経路がある(短い命令は adbAnswering、長い命令は入口で requireDeviceAnswers)")
        XCTAssertEqual(exemptHits, Set(exempted.keys), "免除表に、もう存在しない呼び出しが残っている")
        XCTAssertGreaterThan(regex.numberOfMatches(in: text, range: NSRange(location: 0, length: ns.length)), 5,
                             "走査の前提(素の adb の呼び出し)が見つからない")
    }

    /// ブリッジの供給が素の `adb(`(上限 10 分)で撃つのは、長さの読めない install / uninstall だけ
    func testBridgeSetupUsesTheLongCeilingOnlyForInstallAndUninstall() throws {
        let text = try Self.source("AndroidBridge.swift")
        let regex = try NSRegularExpression(pattern: #"(?<![A-Za-z])adb\([^\n]*"#)
        let ns = text as NSString
        let calls = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
        XCTAssertFalse(calls.isEmpty, "走査の前提(install の呼び出し)が見つからない")
        XCTAssertEqual(calls.filter { !$0.hasPrefix(#"adb(["install""#) && !$0.hasPrefix(#"adb(["uninstall""#) }, [],
                       "短い命令は adbAnswering を通す(最初の門の後に端末が凍ると、1回ごとに 10 分待つ)")
    }

    /// 答えない端末を「ブリッジが入っていない」と読むと、続けて install(上限 10 分)を撃つ
    func testTheInstalledVersionThrowsWhenTheDeviceDoesNotAnswer() throws {
        let text = try Self.source("AndroidBridge.swift")
        XCTAssertTrue(text.contains("func installedBridgeVersionCode() throws -> Int?"))
        XCTAssertTrue(text.contains("var installed = try installedBridgeVersionCode()"))
    }

    /// 期限で切れた force-stop は後から届いて、続けて起こした instrumentation を止めうる = 握りつぶさず、起こす前に断る
    func testAStopThatDidNotCompleteIsNotFollowedByAStart() throws {
        let text = try Self.source("AndroidBridge.swift")
        XCTAssertFalse(text.contains(#"try? adbAnswering(["shell", "am", "force-stop""#), "期限切れを握りつぶしている")
        let start = try XCTUnwrap(text.range(of: #"let stopped = try adbAnswering(["shell", "am", "force-stop", Self.bridgePackage])"#))
        let launch = try XCTUnwrap(text.range(of: "Self.instrumentCommand(ttl:", range: start.upperBound..<text.endIndex))
        let between = text[start.upperBound..<launch.lowerBound]
        XCTAssertTrue(between.contains("} catch let noAnswer as DriverError {"), "期限切れを投げていない")
        XCTAssertTrue(between.contains("throw noAnswer\n"), "期限切れを投げていない")
        XCTAssertTrue(between.contains("stopped.status == SandboxBroker.didNotCompleteStatus"),
                      "サンドボックスの中の期限切れ(代行の終了コード)を見ていない")
    }

    /// `AndroidBridge.swift` も `extension AndroidDriver` だが名前が `AndroidDriver` で始まらないので上の走査に載らない。
    /// 停止はコールド起動の門を通らない経路なので、ここで期限なしの adb を持たないことを見る
    func testStopBridgeUsesOnlyBoundedAdbCalls() throws {
        let text = try Self.source("AndroidBridge.swift")
        let start = try XCTUnwrap(text.range(of: "public func stopBridge() throws {"))
        let end = try XCTUnwrap(text.range(of: "private static func pidofResult(", range: start.upperBound..<text.endIndex))
        let body = String(text[start.upperBound..<end.lowerBound])
        XCTAssertNil(body.range(of: #"(?<![A-Za-z])adb\("#, options: .regularExpression), "期限なしの adb で撃っている")
        XCTAssertTrue(body.contains(#"adbAnswering(["shell", "am", "force-stop""#))
    }

    /// 正規表現が `adb([` だけだと `adb(try Self.amStartArgs(...))`・`adb(pressArgs)`・`adb($0)` の形が素通りした(openURL の門抜け)。
    /// 引数が配列リテラルでない形も拾うこと(拾えなくなったら、ここが落ちる)
    func testScanRegexAlsoCatchesNonLiteralArgumentForms() throws {
        let regex = try NSRegularExpression(pattern: #"(?<![A-Za-z])(?<!func )adb\([^\]\n]*"#)
        for sample in ["try adb(try Self.amStartArgs(url: u))", "driver.value.adb(pressArgs)", "{ try self.adb($0).output }", "adb(command)"] {
            XCTAssertEqual(regex.numberOfMatches(in: sample, range: NSRange(location: 0, length: (sample as NSString).length)), 1, sample)
        }
        for sample in ["func adb(_ args: [String])", "try adbAnswering([\"x\"])", "rawAdb(args)"] {
            XCTAssertEqual(regex.numberOfMatches(in: sample, range: NSRange(location: 0, length: (sample as NSString).length)), 0, sample)
        }
    }

    /// 長さの読めない adb と bundletool にも、詰まりを終わらせる上限がある(門は撃つ前の応答しか見ない)
    func testLongCommandsHaveAHangCeiling() throws {
        let driver = try Self.source("AndroidDriver.swift")
        let raw = try XCTUnwrap(driver.range(of: "func rawAdb("))
        XCTAssertTrue(driver[raw.upperBound...].prefix(220).contains("timeout: Self.adbHangCeilingSeconds"))
        let lifecycle = try Self.source("AndroidDriver+Lifecycle.swift")
        let bundle = try XCTUnwrap(lifecycle.range(of: "ApksBundle.installArgs("))
        XCTAssertTrue(lifecycle[bundle.upperBound...].prefix(160).contains("timeout: Self.adbHangCeilingSeconds"))
        XCTAssertEqual(AndroidDriver.adbHangCeilingSeconds, 600)
    }

    /// openURL は `am start -W`(遷移完了まで待つ = 長さが読めない)ので入口で門を通す
    func testOpenURLChecksTheDeviceAnswersFirst() throws {
        let text = try Self.source("AndroidDriver+Lifecycle.swift")
        let start = try XCTUnwrap(text.range(of: "public func openURL(_ url: String, bundleID: String?) async throws {"))
        // 門の後に受け口の照会(`targetCanReceive` = 期限つきの adbAnswering)が入るので、`am start` までは遠い
        let body = text[start.upperBound...].prefix(900)
        let gate = try XCTUnwrap(body.range(of: "try requireDeviceAnswers()"), "openURL に門が無い")
        let probe = try XCTUnwrap(body.range(of: "targetCanReceive("), "照会が門の前に出ていないか確かめる")
        let fire = try XCTUnwrap(body.range(of: "adb(startArgs)"))
        XCTAssertLessThan(gate.lowerBound, probe.lowerBound)
        XCTAssertLessThan(probe.lowerBound, fire.lowerBound)
    }

    /// WebView DOM / CDP の adb の閉包は期限つきの `adbForDOM` を通す(素の `self.adb($0)` は期限が無い)
    func testWebViewDOMClosuresAreBounded() throws {
        let text = try Self.driverSources()
        XCTAssertFalse(text.contains("self.adb($0)"), "DOM 用の閉包が期限なしの adb を撃っている(adbForDOM を通す)")
        XCTAssertTrue(text.contains("adb: { try self.adbForDOM($0) }"))
    }

    /// `pm clear` は所要が読めないので、入口で1回 端末が答えるかを確かめること
    func testClearAppDataChecksTheDeviceAnswersFirst() throws {
        let text = try Self.source("AndroidDriver+Lifecycle.swift")
        let start = try XCTUnwrap(text.range(of: "public func clearAppData(bundleID: String) async throws {"))
        let body = text[start.upperBound...].prefix(200)
        let gate = try XCTUnwrap(body.range(of: "try requireDeviceAnswers()"), "clearAppData に門が無い")
        let clear = try XCTUnwrap(body.range(of: #"adb(["shell", "pm", "clear""#))
        XCTAssertLessThan(gate.lowerBound, clear.lowerBound)
    }

    /// ブリッジのコールド起動の最初の問い合わせは期限つき(続く段 = 設定・install・起動はその後ろ)
    func testBridgeColdStartIsGatedByABoundedProbe() throws {
        let text = try Self.source("AndroidBridge.swift")
        let gate = try XCTUnwrap(text.range(of: #"probe = try adbProbe(["shell", "settings", "get", "global", "window_animation_scale"],"#),
                                 "コールド起動の門が期限つきの問い合わせになっていない")
        let firstStage = try XCTUnwrap(text.range(of: "noticePersistentSettingsOnPhysicalDevice()\n        disableAnimations()"))
        XCTAssertLessThan(gate.lowerBound, firstStage.lowerBound)
        XCTAssertTrue(text.contains("} catch ShellError.timedOut {"), "期限切れを「端末が答えない」として断っていない")
    }
}
