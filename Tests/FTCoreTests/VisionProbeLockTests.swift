// OCR・特徴量の確かめはマシン全体で同時に1本だけ撃つ(OI-463)。ほかが持っている間は撃たず、外れたら撃てる。対象ごとに別のロック。
// 破ると: 台帳を共有する2本の host-metrics がそろって撃ち、片方が空を読んで生と死が数分おきに入れ替わる(モニターの警告が点滅する)

import XCTest
@testable import FTCore

final class VisionProbeLockTests: XCTestCase {
    func testASecondProbeIsRefusedWhileTheFirstHoldsTheLockAndAllowedAfter() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vision-probe-lock-\(UUID().uuidString)")
        setenv(VisionLiveness.directoryOverrideKey, dir.path, 1)
        defer {
            unsetenv(VisionLiveness.directoryOverrideKey)
            try? FileManager.default.removeItem(at: dir)
        }
        let first = try XCTUnwrap(VisionLiveness.probeLock(.ocr))
        XCTAssertGreaterThanOrEqual(first, 0, "書ける場所があるのにロックを取らずに撃った")
        XCTAssertNil(VisionLiveness.probeLock(.ocr), "ほかが撃っている間に2本目を撃った")
        let other = try XCTUnwrap(VisionLiveness.probeLock(.featurePrint), "対象の違う確かめまで止めた")
        close(other)
        close(first)
        let again = try XCTUnwrap(VisionLiveness.probeLock(.ocr), "外れた後に撃てない")
        close(again)
    }
}
