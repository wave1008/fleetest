// ライブ操作の「アプリを再起動」(serve の cmd "restartApp")が起こし直すアプリを決める純粋関数。
// 対象は**今 前面にあるアプリ**(拡張はアプリを名指ししない)—— iOS は前面追従で向けたセッションの
// アプリ(`LiveSessionFollower.sessionTarget`)、Android は前面の窓のパッケージ(`AppDriver.foregroundAppID`)。
// 起こし直しは `AppDriver.launch`(iOS の XCUITest は XCUIApplication.launch、in-app は注入付きの起こし直し、
// Android は /session の am force-stop → 起動。どれも動いていれば止めてから起こす)。

import FTCore
import Foundation

enum ApiLiveRestartApp {
    enum Target: Equatable {
        case app(String)
        /// 何も送らずに断る(文言は利用者向けの英語)
        case refuse(String)
    }

    /// - sessionTarget: iOS の前面追従の向き先(nil・springboard = アプリが前面に無い)
    /// - foreground: Android の前面のパッケージ(撃つときは前面の窓の照会・観測では木の sessionBundleID)
    /// - homePackage: Android のランチャー(`AndroidDriver.homePackage`。読めなければ nil = ランチャーを見分けられない)
    static func target(platform: String, sessionTarget: String?, foreground: Probe<String>,
                       homePackage: String?) -> Target {
        let id: String
        if platform == "android" {
            switch foreground {
            case .value(let package): id = package
            case .notAnswerable: return .refuse(noAppInFront)
            case .failed(let detail):
                return .refuse("Could not read which app is in front (\(detail)), so nothing was restarted.")
            }
        } else {
            guard let session = sessionTarget, session != ForegroundState.springboard else { return .refuse(noAppInFront) }
            id = session
        }
        // **システムの面を起こし直さない**: Android の起こし直しは先に am force-stop を撃つので、systemui なら
        // 通知・アラームごと落とす(ブリッジの handleLaunch も systemui は殺さない)
        if id == homePackage { return .refuse(noAppInFront) }
        if ForegroundState.systemDialogPackages.contains(id) {
            return .refuse("\(id) is a system screen, not an app, so nothing was restarted. Close it first.")
        }
        if BridgeSelfApps.isBridgeItself(id) {
            return .refuse("\(id) is fleetest's own bridge, not an app under test — restarting it would stop the bridge."
                           + " Nothing was sent.")
        }
        return .app(id)
    }

    static func notConfirmedInFront(_ bundleID: String) -> String {
        "Could not confirm that \(bundleID) is the app in front, so nothing was restarted. Refresh and try again."
    }

    static let noAppInFront = "No app is in front (the home screen or a system screen is showing), so nothing was restarted."
        + " Open the app first."

    /// 観測イベントの `restartableApp`(拡張はこれが null の間ボタンを押せなくする)。判定は撃つときと同じ `target`
    static func restartableApp(platform: String, sessionTarget: String?, snapshotPackage: String?,
                               homePackage: String?) -> String? {
        let foreground: Probe<String> = snapshotPackage.map { .value($0) } ?? .notAnswerable
        guard case .app(let id) = target(platform: platform, sessionTarget: sessionTarget, foreground: foreground,
                                         homePackage: homePackage) else { return nil }
        return id
    }

    /// 操作記録の DSL の行。**撃った後に組む**(対象は撃つ直前の前面で決まり、拡張からは届かない)
    static func rendered(bundleID: String) -> LiveRenderedLine? {
        let step = FlowStep(action: "restartApp", text: bundleID)
        guard let line = ScenarioCodeGen.command(for: step) else { return nil }
        return LiveRenderedLine(line: line, selector: nil, step: step, code: line, notes: [])
    }
}
