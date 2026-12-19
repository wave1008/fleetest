// 物理 Android の画面が消灯したままだと、`ft_snapshot` は常時表示の木を返し `ft_tap` は `done` を
// 返す(消灯に一言も触れない)。そこで run 経路(`ProfileWorkerFactory.preparePhysicalAndroidDevices` → `AndroidPhysicalDevice.
// prepareForRun`)と同じ処理を、`driver(_:)` の唯一の呼び口(全ツール共通)から
// このセッションでその機へ初めて触れたときに呼び、2回目以降は消灯・ロック中のときだけ起こす
// (`prepareAndroidDeviceIfNeeded` → `AndroidPhysicalDevice.wakeIfAsleep`)。
//
// **`AndroidDriver` は FTAndroid 依存で FakeDriver からは模せない**ので(実体は adb を叩く)、
// 「本物の Android + 未起動」の分岐は実機無しでは動的に確かめられない。ここで確かめるのは
// (1) 差し替えドライバ(テスト・FakeDriver)では何もしない(実 adb を1本も呼ばない)
// (2) Android でないドライバでは何もしない
// の2つと、配線(ソース走査。MCPRotateSettleTests/MCPProfilePlatformTests と同じ規律)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPPhysicalAndroidWakeTests: XCTestCase {

    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake },
                           recordSnapshot: { _, _, _ in })
    }

    /// FakeDriver は AndroidDriver ではないので、物理判定に届く前に何もしない
    func testDoesNothingForANonAndroidDriver() async throws {
        server.connectedAndroidSerials["k"] = "192.168.1.5:5555"
        await server.prepareAndroidDeviceIfNeeded(driver, args: ["profile": "k"])
        XCTAssertTrue(server.preparedPhysicalAndroid.isEmpty,
                      "Android でないドライバなのに準備済みにしてしまった")
    }

    /// **差し替えドライバ(テスト)では実 adb を1本も呼ばない**: FakeDriver 経由の通常のツール
    /// 呼び出し列(ft_snapshot → ft_launch → ft_tap)がタイムアウトも実デバイス待ちも無く
    /// 完了することが、このゲートがテスト環境で正しく無効化されている証拠になる
    func testOrdinaryToolCallsWithAFakeDriverCompleteWithoutTouchingAndroidPreparation() async throws {
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
        XCTAssertTrue(server.preparedPhysicalAndroid.isEmpty,
                      "テスト用の差し替えドライバなのに物理 Android の準備を記録してしまった")
    }

    /// **配線の確認**(`AndroidDriver` を FakeDriver から模せないので、ソース走査で守る。
    /// MCPProfilePlatformTests / MCPRotateSettleTests と同じ規律): `driver(_:)` が
    /// `resolveDriver` の直後に `prepareAndroidDeviceIfNeeded` を呼び、後者が
    /// 差し替えドライバ(`makeDriver == nil`)・物理判定(`DevicePicker.
    /// AndroidPhysicalness.resolve`)・一度きり(`preparedPhysicalAndroid`)の3つを守っていること
    func testWakeGateIsWiredIntoTheSingleDriverEntryPoint() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest-mcp/MCPServer+Driver.swift")
        let code = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(code.contains("let resolved = try await resolveDriver(args)"), "唯一の呼び口")
        XCTAssertTrue(code.contains("await prepareAndroidDeviceIfNeeded(resolved, args: args)"),
                      "driver(_:) が起こす処理を呼んでいない")
        XCTAssertTrue(code.contains("guard resolved is AndroidDriver, makeDriver == nil else { return }"),
                      "Android 限定・テスト無効化の門")
        XCTAssertTrue(code.contains("guard !preparedPhysicalAndroid.contains(key), AndroidPhysicalness.resolve(serial: serial) != false else {"),
                      "物理端末だけに絞る判定")
        XCTAssertTrue(code.contains("preparedPhysicalAndroid.insert(key)"), "初回の記録")
        // Emulator(呼び出しごと)と実機の2回目以降は、上の1つのガードの else で同じ確認を撃つ。間に挟んでよいのは
        // 「同じ呼び出しの中で済ませた」門(`wakeCheckNeeded`)だけ
        guard let gate = code.range(of: "guard !preparedPhysicalAndroid.contains(key), AndroidPhysicalness.resolve(serial: serial) != false else {"),
              let wake = code.range(of: "await AndroidPhysicalDevice.wakeIfAsleep(serial: serial, log: log, retriesAfterGivingUp: false)",
                                    range: gate.upperBound..<code.endIndex)
        else { return XCTFail("エミュレータ(呼び出しごと)と実機の2回目以降の両方で確かめていない。2回目以降に消灯を確かめていない(セッションの途中で消えた画面を起こさない)") }
        let between = code[gate.upperBound..<wake.lowerBound].split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("//") }
        XCTAssertEqual(between, ["let callID = Self.currentCallID",
                                 "guard Self.wakeCheckNeeded(callID: callID, checkedCallID: sessions[key]?.wakeCheckedCallID) else { return }"],
                       "確認の前に呼び出しごとの門以外の分岐を挟んでいる(確かめずに抜ける経路になる)")
        XCTAssertTrue(code.contains("AndroidPhysicalDevice.prepareForRun(serial: serial, log: log)"),
                      "run 経路と同じ関数を呼んでいること")
    }
}
