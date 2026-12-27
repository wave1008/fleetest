import XCTest
@testable import FTDSL
import FTCore

/// `String?` 等の nil は **nil として**判定される(文字列 "nil" ではない)。
/// ジェネリック経由で `Optional<Any>.some(.none)` に包まれると `thisIsNotEmpty()` が緑になる
final class ValueAssertionOptionalTests: XCTestCase {

    private final class StubDriver: AppDriver {
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ body: @escaping () -> Void) -> [DSLStepRecord] {
        let core = FTDriveCore(driver: StubDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-value-optional-\(UUID().uuidString).json"),
                               emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        return core.finalRecord.scenes.flatMap(\.steps)
    }

    private func isFailed(_ step: DSLStepRecord) -> Bool {
        if case .failed = step.status { return true }
        return false
    }

    /// 素の値(FTValue)でも `strict:` が書けて効く(索引・docs が案内する形)。既定は正規化して比べ、
    /// strict: true はゼロ幅の文字も違いとして見る
    func testPlainStringThisIsHonoursStrict() {
        let value = "ab\u{200B}c"
        let normalized = run { value.thisIs("abc") }
        XCTAssertFalse(isFailed(normalized[0]), "既定は正規化して一致: \(normalized[0].status)")
        let strict = run { value.thisIs("abc", strict: true) }
        XCTAssertTrue(isFailed(strict[0]), "strict は正規化しない: \(strict[0].status)")
        let strictNot = run { value.thisIsNot("abc", strict: true) }
        XCTAssertFalse(isFailed(strictNot[0]), "strict の否定形も同じ規則: \(strictNot[0].status)")
    }

    /// 空の期待値は「含む」(`textContains("")` と同じ向き)= thisContainsNot("") は赤(43周目 im4 F1)
    /// 空(空文字・空白だけ・見えない文字だけ)の期待値は比べる前に断る = 肯定形も否定形も赤(ユーザー決定 11/9。45周目: 何にでも緑だった)
    func testEmptyExpectationIsRefusedInValueAssertions() {
        let value = "abc"
        for expected in ["", " ", "\u{200B}", "\u{FEFF}\u{FE0F}"] {
            for step in [run { value.thisContains(expected) }, run { value.thisContainsNot(expected) },
                         run { value.thisStartsWith(expected) }, run { value.thisEndsWithNot(expected) }] {
                guard case .failed(let reason) = step[0].status else { return XCTFail("空の期待値が通った: \(expected.debugDescription)") }
                XCTAssertTrue(reason.contains("the expected value is empty"), reason)
            }
        }
    }

    /// dry-run では空の期待値を断らず、注記 dry-run-empty-expected を付けて通す(DR-211。run メモ・画面から読んだ値は dry-run で空)
    func testEmptyExpectationPassesWithANoteInDryRun() {
        final class Events: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [ScenarioEvent] = []
            func append(_ e: ScenarioEvent) { lock.lock(); items.append(e); lock.unlock() }
            var all: [ScenarioEvent] { lock.lock(); defer { lock.unlock() }; return items }
        }
        for verb in ["thisContains", "thisStartsWithNot"] {
            let events = Events()
            let core = FTDriveCore(driver: StubDriver(), platform: "ios", app: "com.example.app",
                                   scenarioID: "T.S0010", scenarioTitle: "t",
                                   delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: true,
                                   fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                       .appendingPathComponent("ft-value-optional-\(UUID().uuidString).json"),
                                   emit: { events.append($0) })
            FTRuntime.bootstrap(core: core, dslThread: Thread.current)
            let empty = ""
            scenario { scene(1, "s") { action {
                if verb == "thisContains" { empty.thisContains(empty) } else { empty.thisStartsWithNot(empty) }
            } } }
            FTRuntime.tearDown()
            let step = core.finalRecord.scenes.flatMap(\.steps)[0]
            XCTAssertFalse(isFailed(step), "dry-run で空の期待値が赤(\(verb)): \(step.status)")
            let notes = events.all.filter { $0.kind == "step" }.flatMap { $0.notes ?? [] }
            XCTAssertTrue(notes.contains { $0.contains("dry-run-empty-expected") }, "注記が無い(\(verb)): \(notes)")
        }
    }

    /// dry-run で一致しなかった値の検証は ✅ のまま注記 dry-run-not-compared を付ける。一致したものには付けない
    func testMismatchInDryRunPassesWithANote() {
        func notes(_ body: @escaping () -> Void) -> (failed: Bool, notes: [String]) {
            let events = LockedValue<[ScenarioEvent]>([])
            let core = FTDriveCore(driver: StubDriver(), platform: "ios", app: "com.example.app",
                                   scenarioID: "T.S0010", scenarioTitle: "t",
                                   delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: true,
                                   fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                       .appendingPathComponent("ft-value-dryrun-\(UUID().uuidString).json"),
                                   emit: { event in events.withLock { $0.append(event) } })
            FTRuntime.bootstrap(core: core, dslThread: Thread.current)
            scenario { scene(1, "s") { action { body() } } }
            FTRuntime.tearDown()
            let step = core.finalRecord.scenes.flatMap(\.steps)[0]
            return (isFailed(step), events.value.filter { $0.kind == "step" }.flatMap { $0.notes ?? [] })
        }
        let memo = ""
        let mismatch = notes { memo.thisIs("AUTUMN") }
        XCTAssertFalse(mismatch.failed, "dry-run で赤にしない(DR-211)")
        XCTAssertTrue(mismatch.notes.contains { $0.contains("dry-run-not-compared") }, "\(mismatch.notes)")
        let guardLine = notes { memo.thisIsNotEmpty() }
        XCTAssertTrue(guardLine.notes.contains { $0.contains("dry-run-not-compared") }, "\(guardLine.notes)")
        let match = notes { "AUTUMN".thisIs("AUTUMN") }
        XCTAssertFalse(match.notes.contains { $0.contains("dry-run-not-compared") }, "\(match.notes)")
    }

    /// 正規表現のパターンからも見えない文字を除外する(値と同じ規則。45周目 duo・amax・alocal)
    func testPatternInvisibleCharactersAreExcludedLikeTheValue() {
        let value = "a\u{200B}b"
        XCTAssertFalse(isFailed(run { value.thisMatches("^a\u{200B}b$") }[0]))
        XCTAssertTrue(isFailed(run { value.thisMatchesNot("^a\u{200B}b$") }[0]))
    }

    /// 値の検証も画面の文字・期待値と同じ規則で比べる = 見えない文字(ZWSP・BOM)は除外し、見える空白は残す
    func testValueAssertionsIgnoreInvisibleCharacters() {
        let value = "ab\u{200B}c"
        XCTAssertFalse(isFailed(run { value.thisContains("bc") }[0]), "見えない文字を挟んだ値が bc を含まない")
        XCTAssertFalse(isFailed(run { "❤\u{FE0F}x".thisStartsWith("❤\u{FE0F}") }[0]), "見た目の文字に付いた異体字セレクタは残す")
        XCTAssertFalse(isFailed(run { value.thisStartsWith("abc") }[0]))
        XCTAssertFalse(isFailed(run { value.thisEndsWith("bc") }[0]))
        XCTAssertTrue(isFailed(run { value.thisContainsNot("bc") }[0]), "否定形も同じ規則")
        let invisibleOnly = "\u{200B}\u{FEFF}"
        XCTAssertFalse(isFailed(run { invisibleOnly.thisIsEmpty() }[0]), "見えない文字だけの値は空")
        XCTAssertFalse(isFailed(run { " \u{3000}\n\u{200B}".thisIsBlank() }[0]), "見える空白と見えない文字だけは blank")
        XCTAssertTrue(isFailed(run { "a b".thisContains("ab") }[0]), "見える空白は残す")
    }

    func testNilOptionalStringIsNotANonEmptyString() {
        let none: String? = nil
        let steps = run { none.thisIsNotEmpty() }
        XCTAssertEqual(steps.count, 1)
        XCTAssertTrue(isFailed(steps[0]), "\(steps[0].status)")
    }

    func testNilOptionalDoesNotContainTheLettersOfTheWordNil() {
        let none: String? = nil
        let steps = run { none.thisContains("ni") }
        XCTAssertTrue(isFailed(steps[0]), "\(steps[0].status)")
    }

    func testNilOptionalIsEmptyAndEqualsNil() {
        let none: String? = nil
        let count: Int? = nil
        let steps = run {
            none.thisIsEmpty()
            none.thisIs(nil)
            count.thisIs(nil)
        }
        XCTAssertEqual(steps.count, 3)
        XCTAssertFalse(steps.contains(where: isFailed), "\(steps.map(\.status))")
    }

    func testSomeOptionalIsJudgedByItsWrappedValue() {
        let some: String? = "abc"
        let number: Int? = 30
        let steps = run {
            some.thisIs("abc")
            some.thisIsNotEmpty()
            number.thisIs(30)
        }
        XCTAssertFalse(steps.contains(where: isFailed), "\(steps.map(\.status))")
    }

    /// 数値比較は境界で向きが割れる(> と >= / < と <=)。数値に読めない値は失敗(緑に倒さない)。
    /// **1件ずつ別の run で見る** —— 失敗はシナリオを打ち切るので、同じ run に並べると2件目以降が飛ばされて「通った」に見える
    func testNumericComparisonsAtTheBoundary() {
        let five: Int = 5
        let checks: [(String, () -> Void, Bool)] = [
            ("5 > 4", { five.thisIsGreaterThan(4) }, false),
            ("5 > 5", { five.thisIsGreaterThan(5) }, true),
            ("5 >= 5", { five.thisIsGreaterThanOrEqual(5) }, false),
            ("5 < 6", { five.thisIsLessThan(6) }, false),
            ("5 < 5", { five.thisIsLessThan(5) }, true),
            ("5 <= 5", { five.thisIsLessThanOrEqual(5) }, false),
            ("\"abc\" > 1", { "abc".thisIsGreaterThan(1) }, true),
        ]
        for (name, body, shouldFail) in checks {
            let steps = run(body)
            XCTAssertEqual(steps.count, 1, name)
            XCTAssertEqual(isFailed(steps[0]), shouldFail, "\(name): \(steps[0].status)")
        }
    }

    /// blank は空白・改行だけでも空とみなす(empty とは違う)。nil も blank
    func testBlankTreatsWhitespaceAsEmpty() {
        let spaces = " \n\t"
        let none: String? = nil
        let checks: [(String, () -> Void, Bool)] = [
            ("spaces blank", { spaces.thisIsBlank() }, false),
            ("spaces empty", { spaces.thisIsEmpty() }, true),
            ("nil blank", { none.thisIsBlank() }, false),
            ("a blank", { "a".thisIsBlank() }, true),
            ("a not blank", { "a".thisIsNotBlank() }, false),
            ("spaces not blank", { spaces.thisIsNotBlank() }, true),
        ]
        for (name, body, shouldFail) in checks {
            let steps = run(body)
            XCTAssertEqual(steps.count, 1, name)
            XCTAssertEqual(isFailed(steps[0]), shouldFail, "\(name): \(steps[0].status)")
        }
    }

    func testLineBreaksInTheValueStayOnOneLineOfTheDescription() {
        let steps = run { "a\nb".thisIs("a\r\nc") }
        guard case .failed(let reason)? = steps.first?.status else { return XCTFail("the values differ") }
        XCTAssertTrue(steps[0].description.contains(#""a\nb" == "a\nc""#), steps[0].description)
        XCTAssertFalse((steps[0].description + reason).contains { $0.isNewline }, reason)
    }
}
