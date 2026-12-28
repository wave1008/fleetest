// 自作アプリの WebView の中を、MCP の XCUITest の経路でページ自身から読む(シミュレータだけ。DR-395)。
// 操作は XCUITest のまま = 読み取りだけを、既定の inapp-boost モードの実行(in-app の `InAppWebViewDOM`)と同じ JS に揃える。
// 接続は `WebInspectorSession`、木への差し込みは `FTCore.WebViewDOM`(3経路と共通)。

import Foundation
import Darwin
import FTCore

public enum AppWebViewInspector {

    /// ページから読めず、OS のアクセシビリティの木のままにした理由。文言は MCP の注記に載る
    public enum Unread: String, Error, Sendable, CaseIterable {
        case noInspector = "the simulator's web inspector did not answer"
        case notInspectable = "the simulator lists no inspectable web page for this app"
        case severalPages = "several web pages are showing at once"
        case notReadable = "the page did not answer in time, or was still loading"
        case unplaced = "the page's position on the screen could not be worked out"
    }

    struct Reading: Sendable {
        let payload: WebViewDOM.Payload
        let page: WebInspectorSession.Page
        let session: WebInspectorSession
    }

    /// 接続の最初の答えを待つ上限(秒)。普段は 0.2 秒(実測)。直前に別の接続が切れた後の約10秒は待っても来ないので、
    /// 1つの接続につき1回だけ待ち、来なければ a11y のまま進む(接続は残す = 来た後の読みから使える)
    static let firstAnswerSeconds = 2.0
    /// WebView が木に出てから、そのページが一覧に載るまでを待つ上限(秒)。アプリの起動直後だけ要る(実測 1 秒未満)。
    /// 許可していないアプリでは永遠に来ないので、アプリごとに1回だけ待つ
    static let pageListSeconds = 1.0
    /// 評価の1往復の上限(秒)。in-app(`InAppWebViewDOM.evaluationTimeout`)と同じ
    static let evaluationSeconds = 1.5
    /// 「見えているか」を1ページに聞く上限(秒)。普段は 1〜3ms(実測)。答えないページ(JS が止まった裏のページ)が、
    /// ほかのページを読む時間を使い切らないようにする
    static let visibilityAnswerSeconds = 0.3

    private struct Known {
        var session: WebInspectorSession
        var hasWaitedForAnswer = false
        /// 一覧に載るのを待ち終えたアプリ(`PID:<pid>`、一覧に居なければ bundle ID)。起動し直したアプリ(入れ替えた版)はまた待つ
        var waitedApps: Set<String> = []
    }
    private static let known = LockedValue<[String: Known]>([:])

    /// 殺しスイッチ(自作アプリの WebView。OS 共通)
    static var isEnabled: Bool {
        (ProcessInfo.processInfo.environment[ProcessEnvironmentKey.webViewDOM] ?? "").lowercased() != "off"
    }

    static func read(udid: String, bundleID: String) async -> Result<Reading, Unread> {
        await offPool { readBlocking(udid: udid, bundleID: bundleID) }
    }

    /// 待ちのある読みを協調スレッドプールの外で走らせる
    static func offPool<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: body()) }
        }
    }

    private static func readBlocking(udid: String, bundleID: String) -> Result<Reading, Unread> {
        guard let session = answeringSession(udid: udid) else { return .failure(.noInspector) }
        let isTheApp: (String) -> Bool = { Self.bundleID(ofApplication: $0) == bundleID }
        if session.pages(where: isTheApp).isEmpty {
            let process = session.applications(where: isTheApp).last ?? bundleID
            let isFirst = known.withLock { $0[udid]?.waitedApps.insert(process).inserted ?? false }
            if isFirst {
                session.wait(until: Date().addingTimeInterval(pageListSeconds)) { !session.pages(where: isTheApp).isEmpty }
            }
        }
        return readShownPage(over: session, of: isTheApp)
    }

    /// 一覧に載っているページのうち、見えている1つを読む
    static func readShownPage(over session: WebInspectorSession, of isTheApp: (String) -> Bool) -> Result<Reading, Unread> {
        guard !session.pages(where: isTheApp).isEmpty else { return .failure(session.isEnded ? .noInspector : .notInspectable) }
        var shown: [WebInspectorSession.Page] = []
        // 前面に来た直後は、見えているページも hidden と答える。答えなかったページが残る間は決めない
        // (手前のページが忙しいだけのとき、裏のページを今の画面として載せる)。最後まで答えなければ裏で止まったページと読む
        session.wait(until: Date().addingTimeInterval(evaluationSeconds)) {
            let answers = session.pages(where: isTheApp).map { page in
                (page: page, answer: session.evaluate(showsPageExpression, on: page,
                                                      by: Date().addingTimeInterval(visibilityAnswerSeconds)))
            }
            shown = answers.filter { $0.answer == "shown" }.map(\.page)
            return !shown.isEmpty && answers.allSatisfy { $0.answer != nil }
        }
        guard let page = shown.first else { return .failure(.notReadable) }
        guard shown.count == 1 else { return .failure(.severalPages) }
        let deadline = Date().addingTimeInterval(evaluationSeconds)
        var payload: WebViewDOM.Payload?
        session.wait(until: deadline) {
            payload = readPage(page, over: session, by: deadline)
            return payload != nil
        }
        guard let first = payload else { return .failure(.notReadable) }
        guard let delay = WebViewDOM.rereadDelay(first) else {
            return .success(Reading(payload: first, page: page, session: session))
        }
        Thread.sleep(forTimeInterval: delay)
        let settled = readPage(page, over: session, by: Date().addingTimeInterval(evaluationSeconds)) ?? first
        return .success(Reading(payload: settled, page: page, session: session))
    }

    /// 裏の画面のページは hidden か、大きさが 0(実測: Compose の殻が残す about:blank)
    static let showsPageExpression =
        "document.visibilityState === 'visible' && innerWidth > 0 && innerHeight > 0 ? 'shown' : 'hidden'"

    private static func readPage(_ page: WebInspectorSession.Page, over session: WebInspectorSession,
                                 by deadline: Date) -> WebViewDOM.Payload? {
        guard let json = session.evaluate(WebViewDOM.javaScript, on: page, by: deadline),
              let payload = try? WebViewDOM.decode(json), WebViewDOM.isUsable(payload) else { return nil }
        return payload
    }

    private static func answeringSession(udid: String) -> WebInspectorSession? {
        let current = known.withLock { sessions -> WebInspectorSession? in
            if let session = sessions[udid]?.session, !session.isEnded { return session }
            sessions[udid] = nil
            return nil
        }
        let session: WebInspectorSession
        if let current { session = current } else {
            guard let path = SafariWebInspector.resolveSocketPath(forUDID: udid),
                  let socket = SafariInspectorConnection.connectedSocket(path: path) else { return nil }
            let fresh = WebInspectorSession(connectedSocket: socket)
            // 並行した読みが先に作っていれば、そちらを使う
            session = known.withLock { sessions in
                if let other = sessions[udid]?.session, !other.isEnded { return other }
                sessions[udid] = Known(session: fresh)
                return fresh
            }
            if session !== fresh { fresh.end() }
        }
        if session.isAnswering { return session }
        let isFirst = known.withLock { sessions -> Bool in
            guard sessions[udid]?.hasWaitedForAnswer == false else { return false }
            sessions[udid]?.hasWaitedForAnswer = true
            return true
        }
        guard isFirst else { return nil }
        return session.wait(until: Date().addingTimeInterval(firstAnswerSeconds)) { session.isAnswering } ? session : nil
    }

    /// `PID:<pid>` のアプリの bundle ID。**申告の `WIRApplicationBundleIdentifierKey` は使わない** ——
    /// `process-Runner` のような名前に崩れる(実測)。シミュレータのアプリはホストのプロセスなので、実行ファイルの場所から読む
    static func bundleID(ofApplication application: String) -> String? {
        guard application.hasPrefix("PID:"), let pid = pid_t(application.dropFirst(4)) else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let bundle = URL(fileURLWithPath: String(cString: buffer)).deletingLastPathComponent()
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleIdentifier"] as? String
    }
}

// MARK: - 入力の前後で焦点を確かめる

/// 最後に読んだページと、その画面上の位置。a11y の欄へ写せない Web の欄を押すとき、焦点が押した欄へ移ったかをページに聞く
/// (聞かずに打つと、焦点が遅れて移るページで前の欄へ書く。in-app の `InAppBridge.markPageFocus` と同じ関数を使う)
struct AppWebPage: Sendable {
    let reading: AppWebViewInspector.Reading
    /// ページの左上(可視ビューポートの原点)の画面座標
    let origin: FTRect

    /// 押す点の欄をページに覚えさせる。nil = 答えない / false = 押す点に要素が無い
    func markFocusTarget(x: Double, y: Double) async -> Bool? {
        guard let viewport = reading.payload.viewport else { return nil }
        let script = WebViewDOM.markFocusTargetJavaScript(
            x: x - origin.x, y: y - origin.y, zoomScale: 1,
            contentOffsetX: viewport.pageLeft, contentOffsetY: viewport.pageTop)
        return await evaluate(script).map { $0 == "marked" }
    }

    /// 上限(`FocusWait.waitSeconds`)まで、押した欄へ焦点が移るのを待つ
    func focusMoved() async -> Bool {
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        while true {
            if await evaluate(WebViewDOM.focusMovedJavaScript) == "moved" { return true }
            guard Date() < deadline else { return false }
            try? await Task.sleep(for: .seconds(FocusWait.pollSeconds))
        }
    }

    private func evaluate(_ script: String) async -> String? {
        let reading = reading
        return await AppWebViewInspector.offPool {
            reading.session.evaluate(script, on: reading.page, by: Date().addingTimeInterval(AppWebViewInspector.evaluationSeconds))
        }
    }
}
