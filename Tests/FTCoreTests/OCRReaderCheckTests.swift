import XCTest
@testable import FTCore

/// doctor / ft_doctor の OCR 判定。サンドボックスの中で読めなかった回を ❌(故障)に数えない
final class OCRReaderCheckTests: XCTestCase {
    func testUnsupportedWinsOverEverything() {
        XCTAssertEqual(OCRReaderCheck.verdict(supported: false, alive: false, sandboxed: true, contended: false, failure: nil), .unsupported)
        XCTAssertEqual(OCRReaderCheck.verdict(supported: false, alive: true, sandboxed: false, contended: false, failure: nil), .unsupported)
    }

    func testReadingTheImageIsAliveEvenInsideASandbox() {
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: true, sandboxed: true, contended: false, failure: nil), .alive)
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: true, sandboxed: false, contended: false, failure: nil), .alive)
    }

    func testReadingNothingIsDeadOnlyOutsideASandbox() {
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: false, sandboxed: false, contended: false, failure: nil), .dead(reason: nil))
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: false, sandboxed: true, contended: false, failure: nil), .undeterminedInSandbox)
    }

    /// ほかのプロセスの確かめが期限まで終わらず重ねて撃った回の「読めない」は ❌ にしない。読めたなら生
    func testReadingNothingWhileAnotherCheckHeldTheLockIsUndetermined() {
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: false, sandboxed: false, contended: true, failure: nil),
                       .undeterminedContended)
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: true, sandboxed: false, contended: true, failure: nil), .alive)
        XCTAssertEqual(OCRReaderCheck.verdict(supported: true, alive: false, sandboxed: false, contended: false,
                                              failure: "Vision returned no text"),
                       .dead(reason: "Vision returned no text"))
    }

    /// テストのプロセスはサンドボックスの外で動く(中なら sandbox_check を引けていない側の誤りも疑う)
    func testThisTestProcessIsNotSandboxed() {
        XCTAssertFalse(ProcessSandbox.isSandboxed)
    }
}
