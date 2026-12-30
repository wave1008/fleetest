// 消えるのを待って通った否定(waitForClose・notExist・countIs 0)の id は、待つ間に木で一致している = 「一度も解決しなかった」と提案しない。
// 一度も一致しなかった id(綴り違いの疑い)と、`||` の一致しなかった側には従来どおり提案する

import XCTest
@testable import FTDSL
import FTCore

final class AbsenceWaitResolvedIDTests: XCTestCase {
    private final class VanishingDriver: AppDriver, @unchecked Sendable {
        var readsWithTarget: Int
        init(readsWithTarget: Int) { self.readsWithTarget = readsWithTarget }
        private func element(_ ref: Int, _ id: String) -> ElementInfo {
            ElementInfo(ref: ref, type: "staticText", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: Double(ref) * 50, width: 100, height: 40), depth: 0)
        }
        func snapshot() async throws -> SnapshotResponse {
            var elements = [element(1, "title")]
            if readsWithTarget > 0 { readsWithTarget -= 1; elements.append(element(2, "snackbar_text")) }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: elements, truncatedCount: 0)
        }
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func suggestions(readsWithTarget: Int, _ body: @escaping () -> Void) -> [String] {
        let core = FTDriveCore(driver: VanishingDriver(readsWithTarget: readsWithTarget), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t", delegate: nil, healingEnabled: false,
                               tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-absence-wait-test.json"),
                               fallbackDriver: nil, emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        core.warnAboutNeverResolvedIDs()
        XCTAssertFalse(core.finalRecord.fixSuggestions.isEmpty && readsWithTarget == 0, "提案の経路を通っていない")
        return core.finalRecord.fixSuggestions.map(\.message)
    }

    private func isSuggested(_ id: String, in messages: [String]) -> Bool {
        messages.contains { $0.contains("`#\(id)` never resolved") }
    }

    func testAnIDSeenWhileWaitingForItToGoIsNotCalledUnresolved() {
        let forms: [(String, () -> Void)] = [
            ("waitForClose", { waitForClose("#snackbar_text", waitSeconds: 5) }),
            ("notExist", { notExist("#snackbar_text", waitSeconds: 5) }),
            ("countIs", { countIs("#snackbar_text", 0, waitSeconds: 5) }),
        ]
        for (name, body) in forms {
            let seen = suggestions(readsWithTarget: 2, body)
            XCTAssertFalse(isSuggested("snackbar_text", in: seen), "\(name): \(seen)")
            let never = suggestions(readsWithTarget: 0, body)
            XCTAssertTrue(isSuggested("snackbar_text", in: never), "\(name): \(never)")
        }
    }

    func testOnlyTheAlternativeThatMatchedWhileWaitingIsResolved() {
        let messages = suggestions(readsWithTarget: 2) { notExist("#snackbar_txt||#snackbar_text", waitSeconds: 5) }
        XCTAssertTrue(isSuggested("snackbar_txt", in: messages), "\(messages)")
        XCTAssertFalse(isSuggested("snackbar_text", in: messages), "\(messages)")
    }
}
