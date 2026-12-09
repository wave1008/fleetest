// OCR・特徴量の確かめはマシン全体で同時に1本だけ撃つ。ほかが持っている間は撃たず、外れたら撃てる。対象ごとに別のロック。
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

    /// doctor・ft_doctor は host-metrics の確かめが終わるのを待ってから撃つ。持ち主が外せば取れ、外さなければ期限で busy
    func testAWaiterGetsTheLockOnceTheHolderReleasesItAndGivesUpAtTheDeadline() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vision-probe-lock-\(UUID().uuidString)")
        setenv(VisionLiveness.directoryOverrideKey, dir.path, 1)
        defer {
            unsetenv(VisionLiveness.directoryOverrideKey)
            try? FileManager.default.removeItem(at: dir)
        }
        let holder = try XCTUnwrap(VisionLiveness.probeLock(.ocr))
        XCTAssertGreaterThanOrEqual(holder, 0)
        let gaveUp = await VisionLiveness.awaitProbeLock(.ocr, timeoutSeconds: 0.3, pollSeconds: 0.05)
        XCTAssertEqual(gaveUp, .busy, "ほかが確かめている間に重ねて撃った")
        let release = Task.detached {
            try? await Task.sleep(for: .milliseconds(300))
            close(holder)
        }
        let got = await VisionLiveness.awaitProbeLock(.ocr, timeoutSeconds: 10, pollSeconds: 0.05)
        _ = await release.value
        guard case .acquired(let fd, let waited) = got else { return XCTFail("外れた後に取れない: \(got)") }
        XCTAssertTrue(waited)
        XCTAssertGreaterThanOrEqual(fd, 0)
        XCTAssertNil(VisionLiveness.probeLock(.ocr), "待って取ったロックを host-metrics が素通りした")
        close(fd)
    }
}
