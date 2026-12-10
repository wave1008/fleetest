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

    /// シナリオ側の「OCR が働いているか」の確かめは、host-metrics 等が確かめている最中(ロックが塞がっている)は撃たずに `contended` を返し、
    /// 待たない(重なると誤って「働いていない」と言う・待つとステップの締切に数えない待ちになる)。空いていれば撃ってその答えを返し、ロックを外す
    func testExecutorReaderCheckSkipsWhileAnotherProcessProbes() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vision-probe-lock-\(UUID().uuidString)")
        setenv(VisionLiveness.directoryOverrideKey, dir.path, 1)
        defer {
            unsetenv(VisionLiveness.directoryOverrideKey)
            try? FileManager.default.removeItem(at: dir)
        }
        let holder = try XCTUnwrap(VisionLiveness.probeLock(.ocr))
        XCTAssertGreaterThanOrEqual(holder, 0)
        let calls = LockedValue(0)
        let start = ContinuousClock.now
        let busy = await RegionText.underProbeLock { calls.withLock { $0 += 1 }; return false }
        XCTAssertEqual(busy, .contended, "ほかが確かめている最中の答えを「働いている/いない」にした")
        XCTAssertEqual(calls.withLock { $0 }, 0, "ほかが確かめている最中に重ねて撃った")
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(1), "塞がったロックを待った")
        close(holder)
        let free = await RegionText.underProbeLock { calls.withLock { $0 += 1 }; return false }
        XCTAssertEqual(free, .dead, "空いているときの答えを返していない")
        XCTAssertEqual(calls.withLock { $0 }, 1)
        let after = try XCTUnwrap(VisionLiveness.probeLock(.ocr), "確かめの後でロックを外していない")
        close(after)
    }

    /// 取り合いの回の読み手の事実は「死」でも nil(働いている = 読めなかった絵を描かれていないと読み、type が撃ち直す)でもなく取り合いの事実
    func testContendedReaderCheckIsUnusableNotDeadNorAlive() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vision-probe-lock-\(UUID().uuidString)")
        setenv(VisionLiveness.directoryOverrideKey, dir.path, 1)
        defer {
            unsetenv(VisionLiveness.directoryOverrideKey)
            try? FileManager.default.removeItem(at: dir)
        }
        let holder = try XCTUnwrap(VisionLiveness.probeLock(.ocr))
        defer { close(holder) }
        let fact = await StepExecutor.ocrReaderUnusableFact()
        XCTAssertEqual(fact, StepExecutor.ocrContendedFact)
    }

    /// executor の3箇所は重なり避けの版を使う(素の `readerIsAlive` に戻すと host-metrics と重なって誤った理由を言う)
    func testExecutorCallersUseTheOverlapAvoidingReaderCheck() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for file in ["StepExecutor+LinkText", "StepExecutor+TypeClear", "StepExecutor+ClearResidual"] {
            let text = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/\(file).swift"), encoding: .utf8)
            XCTAssertFalse(text.contains("RegionText.readerIsAlive()"), "\(file) calls readerIsAlive() without the probe lock")
            XCTAssertTrue(text.contains("Self.ocrReaderUnusableFact()") || text.contains("RegionText.readerCheckWithoutOverlap()"),
                          "\(file) lost the overlap-avoiding reader check")
        }
    }
}
