// 欠陥③(2026-09-08): `Sources/fleetest/Fleetest.swift` は `runSummary.effectiveSettings!` で
// `RunOrchestrator.RunSummary.effectiveSettings`(Optional。ProfileRunner が「常に埋める」契約を型で
// 表せていなかった)を強制アンラップしていた。`ProfileRunner.run` の戻り値を
// `(summary: RunSummary, effectiveSettings: EffectiveSettingsRecord)` に変え、`!` を使わずに済む形にした。
// ここでは 0 件早期リターン(デバイスに一切触れない経路)でも effectiveSettings が非 Optional のまま
// 実際の実効値を運ぶことを固定する。

import XCTest
@testable import FTCore
@testable import fleetest

final class ProfileRunnerEffectiveSettingsTests: XCTestCase {
    var tempDir: URL!
    var project: TestProject!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FleetestTests-\(UUID().uuidString)")
        let root = tempDir.appendingPathComponent("TestProjects/SampleApp")
        project = TestProject(name: "SampleApp", rootURL: root)
        for dir in [project.appsDir, project.runsDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func write(_ json: String, to dir: URL, name: String) throws {
        try json.data(using: .utf8)!.write(to: dir.appendingPathComponent("\(name).json"))
    }

    /// `items` に載っている唯一のシナリオが android 宣言で、machine のデバイスが ios だけなら
    /// `PlatformApplicability.partition` が全件を対象外へ落とし、`items.isEmpty` の
    /// 0件早期リターンに入る(デバイスにもアプリのインストールにも触れない経路)
    func testEarlyReturnWhenNoScenarioIsApplicableStillReturnsConcreteEffectiveSettings() async throws {
        try write("""
        { "ios": { "app": "com.example.sampleapp" } }
        """, to: project.appsDir, name: "sampleapp")
        // "machine" を明示する(ambient な FT_MACHINE に左右されず決定的にするため。
        // determineMachine の優先順位: 実行プロファイルの明示 > FT_MACHINE > machines/ が1つ)
        try write("""
        { "app": "sampleapp", "machine": "M1", "devices": [ { "platform": "ios", "machine": "local", "name": "メイン機", "osVersion": "iOS 27.0" } ],
          "fmTextVisibilityCheck": false, "screenLooksLike": false, "ocrTextVisibilityCheck": false }
        """, to: project.runsDir, name: "iosOnly")

        let androidOnly = ScenarioRunItem(info: ScenarioInfo(id: "A.S0010", title: "S0010", platform: "android"), variant: nil)
        let runExit = RunExitGuard()
        let (summary, effectiveSettings) = try await ProfileRunner.run(
            project: project, profileName: "iosOnly", items: [androidOnly],
            reportDirOverride: nil, runHooksClass: nil, supplyProgress: RunSupplyProgress(),
            interruptState: RunInterruptState(recorder: nil), early: nil, injectedDeviceTraits: nil, runExit: runExit)
        await runExit.finish()

        XCTAssertEqual(summary.total, 0)
        XCTAssertEqual(summary.failed, 0)
        // 値が実際にプロファイルから読まれたことも確認する
        // (既定 true のまま素通りしていないか = ProfileResolver.resolve と同じ経路を通った証拠)
        XCTAssertFalse(effectiveSettings.fmTextVisibilityCheck)
        XCTAssertFalse(effectiveSettings.screenLooksLike)
        XCTAssertFalse(effectiveSettings.ocrTextVisibilityCheck)
    }

    /// プロファイル無しの実効設定は DeviceIndependentRunSettings の4欄をそのまま写す。
    /// 4欄とも既定と逆の値にして、どれか1つでも別の欄・既定を写せば落ちるようにする
    func testNoProfileRecordCopiesEachFieldFromTheSettings() {
        func settings(heal: Bool, fmVisibility: Bool, looksLike: Bool, ocr: Bool) -> DeviceIndependentRunSettings {
            DeviceIndependentRunSettings(
                fm: FMConfig(enabled: true, fmTextVisibilityCheck: fmVisibility, screenLooksLike: looksLike),
                heal: heal, ocrTextVisibilityCheck: ocr, preferCheckStateClassifier: true,
                iosPreActionPing: true, containerInference: true, fastSwipe: true, fastReplace: true, enableAnimations: false, responseMeasurement: false,
                responseRepeat: 5, playProtectBypass: true, homeOnStart: true, record: false, recordFailuresOnly: false,
                recordFullResolution: false, reportDir: nil, defaultTimeout: nil, scenarioTimeout: nil,
                recordBitrateKbps: nil)
        }
        for (heal, fmVisibility, looksLike, ocr) in [(true, false, false, false), (false, true, false, false),
                                                      (false, false, true, false), (false, false, false, true)] {
            let record = ProfileRunner.effectiveSettingsRecord(
                settings: settings(heal: heal, fmVisibility: fmVisibility, looksLike: looksLike, ocr: ocr))
            XCTAssertEqual([record.heal, record.fmTextVisibilityCheck, record.screenLooksLike, record.ocrTextVisibilityCheck],
                           [heal, fmVisibility, looksLike, ocr])
            let viaFallback = ProfileRunner.effectiveSettingsRecord(
                resolved: nil, otherwise: settings(heal: heal, fmVisibility: fmVisibility, looksLike: looksLike, ocr: ocr))
            XCTAssertEqual([viaFallback.heal, viaFallback.fmTextVisibilityCheck, viaFallback.screenLooksLike,
                            viaFallback.ocrTextVisibilityCheck], [heal, fmVisibility, looksLike, ocr])
        }
    }

}
