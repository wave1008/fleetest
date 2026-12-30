// 座標のタップを in-app が「何も送らずに」501 で断ったとき、同じ点へ XCUITest のタッチで回すこと(StepExecutor.tapPoint)。
// 要素で引き直すと枠の中心 = 呼び手が避けた覆い・容器の外を押す

import XCTest
@testable import FTCore

final class CoordinateTapHandOffTests: XCTestCase {
    private let refusal = DriverError.badResponse(status: 501, body: "activate did not fire on the SwiftUI element")

    private func element(_ ref: Int, id: String, type: String, y: Double, height: Double, depth: Int,
                         scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 300, height: height), depth: depth, scrollable: scrollable)
    }

    private func drivers(_ elements: [ElementInfo]) -> (inApp: FakeAppDriver, xcuitest: FakeAppDriver) {
        (FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements]),
         FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [elements]))
    }

    private func executor(_ d: (inApp: FakeAppDriver, xcuitest: FakeAppDriver)) -> StepExecutor {
        StepExecutor(driver: d.inApp, typeDriver: d.xcuitest, isAndroid: false, tunables: RunTunables(), uiFramework: .swiftUI)
    }

    func testCoordinateTapIsHandedToXCUITest() async {
        let d = drivers([element(1, id: "row", type: "other", y: 100, height: 40, depth: 0)])
        d.inApp.coordinateTapErrors = [refusal]
        let outcome = await executor(d).execute(FlowStep(action: "tap", x: 50, y: 120))
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        XCTAssertEqual(d.xcuitest.coordinateTaps.map(\.y), [120])
        XCTAssertTrue(outcome.driverFallback?.contains("fell back to XCUITest") == true, outcome.driverFallback ?? "nil")
    }

    /// 一部だけ見えている対象: 見えている部分の点のまま回す(枠の中心 = 容器の外は押さない)
    func testVisiblePartTapKeepsItsPointWhenHandedToXCUITest() async throws {
        let d = drivers([element(1, id: "list", type: "scrollView", y: 100, height: 200, depth: 0, scrollable: true),
                         element(2, id: "row", type: "other", y: 270, height: 100, depth: 1)])
        d.inApp.coordinateTapErrors = [refusal]
        let outcome = await executor(d).execute(FlowStep(action: "tap", locator: FlowLocator(id: "row"), timeout: 0.2))
        XCTAssertEqual("\(outcome.status)", "\(StepResult.Status.passed)")
        let sent = try XCTUnwrap(d.xcuitest.coordinateTaps.first, "\(outcome)")
        XCTAssertEqual(sent.y, d.inApp.coordinateTaps.first?.y)
        XCTAssertLessThan(sent.y, 300)
        XCTAssertEqual(d.xcuitest.coordinateTaps.count, 1)
    }

    /// StepExecutor の座標のタップは、XCUITest へ直接送るもの(td / xcuitest)以外は `tapPoint` を通す(直に送ると 501 がそのまま赤になる)
    func testCoordinateTapsGoThroughTapPoint() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/FTCore")
        var direct: [String] = []
        for file in try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() where file.hasPrefix("StepExecutor") {
            for line in try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n") {
                guard let call = line.range(of: #"\w+\.tap\(x:"#, options: .regularExpression),
                      !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") else { continue }
                let receiver = String(line[call].prefix { $0 != "." })
                if !["td", "xcuitest"].contains(receiver) { direct.append("\(file): \(receiver)") }
            }
        }
        XCTAssertEqual(direct, [
            "StepExecutor+DirectActions.swift: driver",        // 座標のステップ。501 は executeCoordinateTouch が回す
            "StepExecutor+InterruptionPress.swift: driver",    // 断りは同じ関数が受けて XCUITest で押す
            "StepExecutor+KeypadPopover.swift: driver",        // typeDriver が無いとき(xcuitest モード)だけ
            "StepExecutor+RealTouchHandOff.swift: acting",     // tapPoint 自身
        ])
    }

    /// 501 以外(届いたか分からない)は回さない
    func testOtherErrorsAreNotRetried() async {
        let d = drivers([element(1, id: "row", type: "other", y: 100, height: 40, depth: 0)])
        d.inApp.coordinateTapErrors = [DriverError.badResponse(status: 504, body: "main thread did not run")]
        let exec = executor(d)
        do {
            _ = try await exec.tapPoint(x: 1, y: 2, via: d.inApp)
            XCTFail("504 は投げる")
        } catch {}
        XCTAssertTrue(d.xcuitest.coordinateTaps.isEmpty)
    }

    /// 断ったのが XCUITest 自身なら、同じ相手へ送り直さない
    func testTheTypeDriversOwnRefusalIsNotSentToItself() async {
        let d = drivers([])
        d.xcuitest.coordinateTapErrors = [refusal]
        let exec = executor(d)
        do {
            _ = try await exec.tapPoint(x: 1, y: 2, via: d.xcuitest)
            XCTFail("投げる")
        } catch {}
        XCTAssertEqual(d.xcuitest.coordinateTaps.count, 1)
    }
}
