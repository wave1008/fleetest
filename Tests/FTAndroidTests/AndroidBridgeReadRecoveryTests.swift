// withBridge の回復: 読み取り(readOnly)だけが bridgeUnreachable の後に1回張り直して読み直す。操作は撃ち直さない(DR-136)。

import FTCore
import XCTest
@testable import FTAndroid

final class AndroidBridgeReadRecoveryTests: XCTestCase {
    private let context = DriverErrorContext(bridge: .android, physicalDevice: false)

    private final class Counters: @unchecked Sendable {  // テストの単一タスクからだけ触る
        var acquired = 0, invalidated = 0, sent = 0
    }

    private func run(readOnly: Bool, failures: [DriverError], _ c: Counters) async throws -> String {
        var remaining = failures
        return try await AndroidDriver.runWithBridgeRecovery(
            readOnly: readOnly,
            acquire: { c.acquired += 1; return c.acquired },
            invalidate: { c.invalidated += 1 },
            rewrap: { self.context },
            operation: { (_: Int) async throws -> String in
                c.sent += 1
                if !remaining.isEmpty { throw remaining.removeFirst() }
                return "ok"
            })
    }

    private var lost: DriverError { .bridgeUnreachable(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "lost") }

    func testReadIsReopenedOnceAfterUnreachableAndSucceeds() async throws {
        let c = Counters()
        let result = try await run(readOnly: true, failures: [lost], c)
        XCTAssertEqual(result, "ok")
        XCTAssertEqual(c.acquired, 2)
        XCTAssertEqual(c.sent, 2)
        XCTAssertEqual(c.invalidated, 1)
    }

    func testReadGivesUpAfterOneReopenAndRewrapsToAndroid() async {
        let c = Counters()
        do {
            _ = try await run(readOnly: true, failures: [lost, lost], c)
            XCTFail("should throw")
        } catch DriverError.bridgeUnreachable(let ctx, _) {
            XCTAssertEqual(ctx.bridge, .android)
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(c.sent, 2)
        XCTAssertEqual(c.invalidated, 2)
    }

    func testOperationIsNotResentAfterUnreachable() async {
        let c = Counters()
        do {
            _ = try await run(readOnly: false, failures: [lost], c)
            XCTFail("should throw")
        } catch DriverError.bridgeUnreachable(let ctx, _) {
            XCTAssertEqual(ctx.bridge, .android)
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(c.sent, 1, "an operation that may have been delivered is never resent")
        XCTAssertEqual(c.acquired, 1)
        XCTAssertEqual(c.invalidated, 1)
    }

    func testConnectionRefusedStillReopensOperations() async throws {
        let c = Counters()
        let refused = DriverError.bridgeConnectionRefused(context: context, detail: "refused")
        let result = try await run(readOnly: false, failures: [refused], c)
        XCTAssertEqual(result, "ok")
        XCTAssertEqual(c.sent, 2)
    }

    private func source(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTAndroid/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// launch は直前の /status 読み(readOnly)の後に、readOnly でない1回だけの送信を撃つ。status() と操作は readOnly にしない
    func testLaunchPreflightsStatusReadAndSendsLaunchOnceNonReadOnly() throws {
        let c = try source("AndroidDriver+Lifecycle.swift")
        guard let pre = c.range(of: "withBridge(readOnly: true) { try await $0.status() }"),
              let send = c.range(of: "try await withBridge { try await $0.launchReportingStoppedForeground") else {
            return XCTFail("launch の事前の読み / 送信が見当たらない")
        }
        XCTAssertTrue(pre.lowerBound < send.lowerBound)
        XCTAssertEqual(c.components(separatedBy: "$0.launchReportingStoppedForeground").count - 1, 1)
        XCTAssertTrue(c.contains("try await withBridge { try await $0.status() }"), "status() 本体は readOnly にしない")
        let d = try source("AndroidDriver.swift")
        for op in ["$0.tap(", "$0.swipe(", "$0.gesture(", "$0.doubleTap("] {
            XCTAssertFalse(d.contains("withBridge(readOnly: true) { try await \(op)"), op)
        }
    }
}
