import XCTest
@testable import FTDSL

/// 注記の連結の順: 複数一致の注記が先頭
final class StepShownNoteOrderTests: XCTestCase {
    func testAmbiguousMatchNoteComesFirst() {
        let note = stepShownNote(ambiguousMatch: "AMBIGUOUS", driverFallback: "FALLBACK", behindModal: "MODAL")
        XCTAssertEqual(note, "AMBIGUOUS; FALLBACK; MODAL")
    }

    func testAbsentPartsAreSkipped() {
        XCTAssertEqual(stepShownNote(ambiguousMatch: nil, driverFallback: "FALLBACK", behindModal: nil), "FALLBACK")
        XCTAssertNil(stepShownNote(ambiguousMatch: nil, driverFallback: nil, behindModal: nil))
    }
}
