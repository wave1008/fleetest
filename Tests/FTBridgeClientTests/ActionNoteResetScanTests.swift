// 画面を触る操作は、撃つ前に前の操作の注記(と iOS は当たり判定の外れ・届け方)を消す。消さないと、読み手が読まなかった・
// 別の操作が書かなかった注記が次の操作のステップに付く(座標の tap・ft_tap の座標に前の ref の tap の事実が付いた)。
// 消す口は各ドライバの `beginAction` の1つで、ここでは操作の本体が最初の `try await` より前にそれを呼ぶことを走査する。
// HybridFallbackDriver は public の関数を全部見て、読むだけの関数(表)以外は `beginAction` か `withFallback` を通すことを見る
import XCTest

final class ActionNoteResetScanTests: XCTestCase {

    private func source(_ relative: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(relative)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// `signature` で始まる関数の本体(波括弧の対応で切る)。見つからなければ nil
    static func body(of signature: String, in source: String) -> String? {
        guard let start = source.range(of: signature), let open = source[start.lowerBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var index = open
        while index < source.endIndex {
            if source[index] == "{" { depth += 1 }
            if source[index] == "}" { depth -= 1; if depth == 0 { return String(source[open...index]) } }
            index = source.index(after: index)
        }
        return nil
    }

    /// `file` の throw する public 関数を全部見て、`readOnly`(関数名)以外は本体が最初の `try await` より前に `beginAction()` を呼ぶこと。
    /// 操作を足したら素通しにならない(表に無い = 操作として検査される)。走査の外れは `minimum` で落とす
    private func assertEveryOperationResetsBeforeFiring(_ file: String, readOnly: Set<String>, minimum: Int,
                                                        line: UInt = #line) throws {
        var text = try source(file)
        if file == "Sources/FTBridgeClient/BridgeClient.swift" {
            for sibling in ["AppLifecycle", "Gestures"] { text += try source("Sources/FTBridgeClient/BridgeClient+\(sibling).swift") }
        }
        if file == "Sources/FTAndroid/AndroidDriver.swift" {
            for sibling in ["Lifecycle", "TextInput", "Rotation"] { text += try source("Sources/FTAndroid/AndroidDriver+\(sibling).swift") }
        }
        var searchFrom = text.startIndex
        var operations = 0
        while let found = text.range(of: "public func ", range: searchFrom..<text.endIndex) {
            searchFrom = found.upperBound
            let header = String(text[found.lowerBound...].prefix { $0 != "{" })
            let name = String(text[found.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
            guard header.contains("throws"), !readOnly.contains(name) else { continue }
            operations += 1
            guard let body = Self.body(of: String(header.prefix { $0 != "\n" }), in: text) else {
                XCTFail("\(file): \(name) の本体が読めない", line: line); continue
            }
            guard let reset = body.range(of: "beginAction()") else {
                XCTFail("\(file): \(name) が beginAction() を呼んでいない(読むだけなら表へ足す)", line: line); continue
            }
            if let fire = body.range(of: "try await") {
                XCTAssertLessThan(reset.lowerBound, fire.lowerBound, "\(file): \(name) が撃った後に消している", line: line)
            }
        }
        XCTAssertGreaterThanOrEqual(operations, minimum, "\(file): 走査が外れた", line: line)
    }

    /// BridgeClient の読むだけ・ホスト側だけ(画面を触らない)の throw する public 関数
    private static let bridgeClientReadOnly: Set<String> = [
        "status", "backGestureFacts", "clearAppData", "resetPrivacyOnSimulator", "simulatorTarget", "clearAppDataOnSimulator", "install", "uninstall",
        "openURL", "deliverURL", "addMedia", "isAppForeground", "fetchSystemAlert", "systemUISnapshot",
        "attach", "launchReportingStoppedForeground", "snapshot", "waitForSettle", "hitTest", "hitTestWithPoint", "scrollAction", "pickerStep", "pickerType",
        "sliderStep", "sliderSet", "setDeviceOrientation", "setHingeAngle", "restoreOrientationIfNeeded", "screenshot", "settle",
        "responsePrepare", "responseObservation", "responseObservationStop", "responseCollect", "prepareResponseMeasurement",
        "collectResponseMeasurement", "fetchResponseObservation", "stopResponseObservation", "terminate", "setDeviceLocale",
        // 操作の直後の落ち着きの確認で呼ぶ(直前の操作の注記を消さない)
        "waitForQuiet",
    ]

    func testBridgeClientActionsResetTheirFactsBeforeFiring() throws {
        try assertEveryOperationResetsBeforeFiring("Sources/FTBridgeClient/BridgeClient.swift",
                                                   readOnly: Self.bridgeClientReadOnly, minimum: 20)
    }

    /// AndroidDriver の読むだけ・ホスト側だけ(画面を触らない)の throw する public 関数
    private static let androidReadOnly: Set<String> = [
        "status", "clearAppData", "openURL", "addMedia", "install", "uninstall", "isAppForeground", "snapshot",
        "setDeviceLocale", "prepareResponseMeasurement", "fetchResponseObservation", "stopResponseObservation",
        "collectResponseMeasurement", "readRotationSettings", "writeRotationSettings", "setHingeAngle",
        "restoreOrientationIfNeeded", "restoreAutoRotateIfItWasOn", "screenshot", "terminate", "waitForSettle",
        "waitForQuiet",
    ]

    func testAndroidDriverActionsResetTheirNoteBeforeFiring() throws {
        try assertEveryOperationResetsBeforeFiring("Sources/FTAndroid/AndroidDriver.swift",
                                                   readOnly: Self.androidReadOnly, minimum: 20)
    }

    /// 読むだけ(操作ではない)の public 関数。ここに無い public 関数は操作として `beginAction` か `withFallback` を通す
    private static let hybridReadOnly: Set<String> = [
        "consumeRotationUnconfirmed", "foldObservation", "continueAfterFold", "snapshot", "hitTest", "elementRenderer",
        "hitTestWithPoint", "observationSnapshot", "raiseElementLimitOnNextSnapshot", "backGestureEdgeWidths", "status",
        "screenshot", "acknowledgeOpenURLConsentIfPresent", "isAppForeground", "foregroundAppID", "systemAlert",
        "systemUITree", "systemUICovering", "captureKeyboardStateOnNextSnapshot", "tapProbe", "touchLands", "pageFocus",
        "semanticsOrder", "inAppApplicationState", "inAppDisplayReport", "inAppBackGesture", "waitForSettle",
        "webPageEdge", "appProcessRunning", "settleAfterRotation",
    ]

    func testHybridOperationsSetWhoseNoteIsRead() throws {
        let text = try source("Sources/FTBridgeClient/HybridFallbackDriver.swift")
        var searchFrom = text.startIndex
        var operations = 0
        while let found = text.range(of: "public func ", range: searchFrom..<text.endIndex) {
            searchFrom = found.upperBound
            let name = String(text[found.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
            guard !Self.hybridReadOnly.contains(name) else { continue }
            operations += 1
            guard let body = Self.body(of: String(text[found.lowerBound...].prefix { $0 != "\n" }), in: text) else {
                XCTFail("\(name) の本体が読めない"); continue
            }
            XCTAssertTrue(["beginAction(", "withFallback", "delegateForeignApp("].contains { body.contains($0) },
                          "HybridFallbackDriver.\(name) が注記の読み先を立てていない(beginAction か withFallback を通す)")
        }
        XCTAssertGreaterThan(operations, 25, "走査が外れた")
    }
}
