import Foundation

public enum FieldClearRefusal {
    /// XCUITest ランナーが type(replace:) / clearInput の消去の途中で欄が木から消えたときに返す 422 の本文の先頭
    /// (`Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift` の `requirePresent`。`DriverFailureTextTests` が両者の一致を固定する)。
    /// **整形だけに使う**: failureKind は決めない(DR-1。仕分けは `DriverError` の case)
    static let fieldWentAwayPrefix = "the field went away while it was being cleared"

    /// 消去の途中で欄が消えた断りか(MCP と共有)
    public static func isFieldWentAway(_ error: Error) -> Bool {
        guard case DriverError.badResponse(422, let body)? = error as? DriverError else { return false }
        return body.hasPrefix(fieldWentAwayPrefix)
    }
}
