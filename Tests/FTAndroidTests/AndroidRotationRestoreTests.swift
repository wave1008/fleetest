// MCP の `ft_rotate portrait` の後に端末の回転設定を戻すかの判定。
// 元から向きが固定されていた端末(前の MCP セッションが横のまま切れた後)で元の user_rotation を
// 書き戻すと、明示された portrait を横へ取り消しながら「Rotated to portrait」と答えていた(Pixel 3a)。
// 判定は `AndroidDriver.autoRotateRestorePlan` の1箇所(adb 無しで固める)

import XCTest
import FTCore
@testable import FTAndroid

final class AndroidRotationRestoreTests: XCTestCase {
    private static let phone = AndroidTouchRotation.Size(width: 1080, height: 2400)
    private static let tablet = AndroidTouchRotation.Size(width: 2560, height: 1600)
    /// 元が auto-rotate(accelerometer_rotation=1)なら端末の設定へ返す
    func testAutoRotateOriginalIsRestored() {
        XCTAssertEqual(AndroidDriver.autoRotateRestorePlan(original: (userRotation: 0, accelerometerRotation: 1), settled: .portrait, naturalSize: Self.phone),
                       .restored)
        XCTAssertEqual(AndroidDriver.autoRotateRestorePlan(original: (userRotation: 1, accelerometerRotation: 1), settled: .portrait, naturalSize: Self.phone),
                       .restored)
    }

    /// 元から固定(accelerometer_rotation=0)なら、要求された向きの固定をそのまま残す ——
    /// 元の user_rotation が横(1 / 3)でも縦(0 / 2)でも書き戻さない(縦固定の書き戻しは無害だが、
    /// 「固定されていた端末は要求された向きに固定したまま」の1規則にしておく)
    func testLockedOriginalKeepsTheExplicitPortrait() {
        for size in [Self.phone, Self.tablet] {
            for userRotation in 0...3 {
                XCTAssertEqual(AndroidDriver.autoRotateRestorePlan(
                    original: (userRotation: userRotation, accelerometerRotation: 0), settled: .portrait, naturalSize: size),
                    .keptExplicitLock, "user_rotation=\(userRotation) \(size)")
            }
        }
    }

    /// 本来の向きでないときは戻さない(戻すと OS がその場で本来の向きへ回す = Pixel Tablet の portrait が横へ戻った)
    func testAutoRotateIsRestoredOnlyInTheNaturalOrientation() {
        func plan(_ settled: FTOrientation, _ size: AndroidTouchRotation.Size?) -> AndroidDriver.AutoRotateRestore {
            AndroidDriver.autoRotateRestorePlan(original: (userRotation: 0, accelerometerRotation: 1),
                                                settled: settled, naturalSize: size)
        }
        XCTAssertEqual(plan(.portrait, Self.tablet), .keptAwayFromNatural)
        XCTAssertEqual(plan(.landscape, Self.tablet), .restored)
        XCTAssertEqual(plan(.landscape, Self.phone), .keptAwayFromNatural)
        XCTAssertEqual(plan(.portrait, nil), .restored)
        XCTAssertEqual(plan(.landscape, nil), .keptAwayFromNatural)
    }

    /// 配線: 本来が横の端末では portrait の後に設定を書かず控えを残し、landscape へ回したときに書き戻して控えを捨てる
    func testNaturalLandscapeDeviceKeepsTheLockUntilItIsBackInLandscape() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ft-rotrestore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let adb = dir.appendingPathComponent("adb"), log = dir.appendingPathComponent("log")
        try """
        #!/bin/sh
        echo "$*" >> '\(log.path)'
        case "$*" in
          *"dumpsys window displays"*) echo "  Display: mDisplayId=0"; echo "    init=2560x1600 320dpi cur=1600x2560 app=1600x2560" ;;
          *"settings get system user_rotation"*) echo 0 ;;
          *"settings get system accelerometer_rotation"*) echo 1 ;;
        esac
        """.write(to: adb, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: adb.path)
        func puts() throws -> [String] {
            try String(contentsOf: log, encoding: .utf8).components(separatedBy: "\n").filter { $0.contains("settings put") }
        }
        let driver = AndroidDriver(serial: "fake-\(UUID().uuidString.prefix(8))", adbPath: adb.path)
        driver.originalRotationSettings = (userRotation: 0, accelerometerRotation: 1)
        let away = try await driver.restoreAutoRotateIfItWasOn(settled: .portrait)
        XCTAssertEqual(away, .keptAwayFromNatural)
        XCTAssertEqual(try puts(), [])
        XCTAssertNotNil(driver.originalRotationSettings)
        let back = try await driver.restoreAutoRotateIfItWasOn(settled: .landscape)
        XCTAssertEqual(back, .restored)
        XCTAssertTrue(try puts().contains { $0.contains("accelerometer_rotation 1") })
        XCTAssertNil(driver.originalRotationSettings)
    }

    /// rotate(to:) を一度も呼んでいなければ何もしない
    func testNoRecordMeansNothingToRestore() {
        XCTAssertEqual(AndroidDriver.autoRotateRestorePlan(original: nil, settled: .portrait, naturalSize: Self.phone), .nothingToRestore)
    }

    /// 回転の待ちは判定の期限ではなく安全上限(宣言が回れないときは即座に断る)。値はリテラルで固定する
    func testRotationWaitConstantsArePinned() {
        XCTAssertEqual(AndroidDriver.rotationStallCapSeconds, 20)
        XCTAssertEqual(AndroidDriver.rotationRefusalConfirmations, 2)
    }

    /// 起動(monkey)が回転設定を変えたら起動前へ戻す。固定は両方の値を比べる・auto は accelerometer だけ戻す・同じなら何も書かない
    func testLaunchRestoresTheSettingsMonkeyChanged() {
        func writes(_ b: (Int, Int), _ a: (Int, Int)) -> [String] {
            AndroidDriver.rotationRestoreWrites(before: (userRotation: b.0, accelerometerRotation: b.1),
                                                after: (userRotation: a.0, accelerometerRotation: a.1))
                .map { "\($0.key)=\($0.value)" }
        }
        let lock = ["user_rotation=1", "accelerometer_rotation=0"]
        XCTAssertEqual(writes((1, 0), (1, 1)), lock)      // 固定が解けた
        XCTAssertEqual(writes((1, 0), (0, 0)), lock)      // 縦へ落ちた(accelerometer は 0 のまま)
        XCTAssertEqual(writes((1, 0), (0, 1)), lock)
        XCTAssertEqual(writes((1, 0), (1, 0)), [])
        XCTAssertEqual(writes((0, 1), (0, 0)), ["accelerometer_rotation=1"])  // auto を切られた
        XCTAssertEqual(writes((0, 1), (1, 1)), [])
        XCTAssertEqual(writes((0, 1), (0, 1)), [])
    }
}
