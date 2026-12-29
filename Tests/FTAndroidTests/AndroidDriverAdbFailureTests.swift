// adb が失敗した回(デバイスが居ない等)を成功に畳まない: hideKeyboard は dumpsys が読めないと
// 「キーボードは出ていない」と読み、terminate は force-stop の失敗を捨てて、どちらも成功を返していた
// (負荷テスト: 居ない emulator-5560 へのライブ操作 terminate / hideKeyboard が ok:true)

import XCTest
@testable import FTAndroid

final class AndroidDriverAdbFailureTests: XCTestCase {
    private var dir: URL!
    private var serial: String!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ft-adbfail-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        serial = "fake-\(UUID().uuidString.prefix(8))"
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-android-\(serial!).json"))
    }

    private func fakeADB(_ body: String) throws -> String {
        let url = dir.appendingPathComponent("adb")
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    func testHideKeyboardThrowsWhenDumpsysCannotBeRead() async throws {
        let driver = AndroidDriver(serial: serial, adbPath: try fakeADB(
            "echo \"adb: device '$2' not found\" >&2; exit 1"))
        do {
            try await driver.hideKeyboard()
            XCTFail("adb の失敗を「キーボードは出ていない」と読んで成功を返した")
        } catch {
            XCTAssertTrue("\(error)".contains("not found"), "\(error)")
        }
    }

    /// `fleetest terminate` は、止める相手の記録が無ければ「止めた」と言わずに失敗する(何も送らない `terminate()` との対)
    func testRecordedPackageIsNilUntilAnAppIsLaunched() async throws {
        let driver = AndroidDriver(serial: "no-record-\(UUID().uuidString)", adbPath: try fakeADB("exit 0"))
        XCTAssertNil(driver.recordedPackage)
        try await driver.terminate()
        driver.currentPackage = "com.example.app"
        XCTAssertEqual(driver.recordedPackage, "com.example.app")
        let command = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest/ManualDriveCommands.swift")
        XCTAssertTrue(try String(contentsOf: command, encoding: .utf8).contains("android.recordedPackage == nil"))
    }

    /// force-stop が非 0 の回を「ブリッジを止めた」と言わない。forward は片付けてから投げる
    func testStopBridgeThrowsWhenForceStopFails() throws {
        let driver = AndroidDriver(serial: serial, adbPath: try fakeADB(
            "case \"$*\" in *force-stop*) echo 'Error: nope' >&2; exit 1;; esac; exit 0"))
        XCTAssertThrowsError(try driver.stopBridge()) { error in
            XCTAssertTrue("\(error)".contains("failed to stop the Android bridge"), "\(error)")
        }
        let ok = AndroidDriver(serial: serial, adbPath: try fakeADB("exit 0"))
        XCTAssertNoThrow(try ok.stopBridge())
    }

    func testHideKeyboardIsANoOpWhenTheKeyboardIsReadAsHidden() async throws {
        let driver = AndroidDriver(serial: serial, adbPath: try fakeADB("echo 'mInputMethodWindow=null'; exit 0"))
        try await driver.hideKeyboard()
    }

    /// `ft_list_apps` に存在しない serial を渡すと、`pm list packages` の失敗出力(空・エラー文)が
    /// 「0 app(s) installed」という成功扱いに畳まれていた(負荷テスト実測。MN-56.10 と同じ型)
    func testListInstalledPackagesThrowsWhenAdbFails() throws {
        let driver = AndroidDriver(serial: serial, adbPath: try fakeADB(
            "echo \"adb: device '$2' not found\" >&2; exit 1"))
        do {
            _ = try driver.listInstalledPackages()
            XCTFail("adb の失敗を「インストール済みアプリ 0 個」に畳んで成功を返した")
        } catch {
            XCTAssertTrue("\(error)".contains("not found"), "\(error)")
        }
    }

    func testListPackagesThrowsWhenAdbFails() throws {
        let driver = AndroidDriver(serial: serial, adbPath: try fakeADB(
            "echo \"adb: device '$2' not found\" >&2; exit 1"))
        do {
            _ = try driver.listPackages(includeSystem: true)
            XCTFail("adb の失敗を「インストール済みアプリ 0 個」に畳んで成功を返した")
        } catch {
            XCTAssertTrue("\(error)".contains("not found"), "\(error)")
        }
    }

    func testTerminateThrowsWhenForceStopFails() async throws {
        let state = #"{"centers":{},"screen":{"x":0,"y":0,"width":0,"height":0},"domBridgeRefs":{},"package":"com.example.app"}"#
        try state.write(to: FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-android-\(serial!).json"), atomically: true, encoding: .utf8)
        let driver = AndroidDriver(serial: serial, adbPath: try fakeADB(
            "echo \"adb: device '$2' not found\" >&2; exit 1"))
        do {
            try await driver.terminate()
            XCTFail("force-stop の失敗を捨てて成功を返した")
        } catch {
            XCTAssertTrue("\(error)".contains("com.example.app"), "\(error)")
        }
    }
}
