// シミュレータの webinspectord へ張ったままにする接続(自作アプリの WebView を MCP で読む経路。`AppWebViewInspector`)。
//
// **読むたびに繋がない**: webinspectord は最後の接続が切れると終了し、launchd は続けて起こさない。繋ぎ直した直後の接続は
// 受け付けられても、約10秒は何も答えない(実測)。張ったままなら1回の評価は 1〜3ms で、アプリの起動・終了と
// ページの増減は向こうから知らせてくる。
// メッセージの形(4byte 長 + plist・Target 包み)は `SafariWebInspector` の関数をそのまま使う。

import Foundation
import Darwin
import FTCore

/// @unchecked の根拠: 可変の状態は `condition` の下でだけ、fd への書き込みと close は `writeLock` の下でだけ触る。
/// **fd を閉じるのは読みのスレッドだけ**(MN-96。他は `shutdown` で起こす)
final class WebInspectorSession: @unchecked Sendable {

    struct Page: Hashable, Sendable {
        let app: String
        let id: Int
    }

    private struct Attachment {
        let sender: String
        /// いま評価を送る相手。別オリジンへ移ると WebKit が作り直す(`Target.didCommitProvisionalTarget`)
        var target: String?
    }

    private let condition = NSCondition()
    private let writeLock = NSLock()
    private let connectionID = UUID().uuidString.uppercased()
    private let fd: Int32
    private var fdIsOpen = true                    // writeLock
    private var ended = false                      // 以下 condition
    private var hasAnswered = false
    private var apps: Set<String> = []
    private var pages: [String: Set<Int>] = [:]
    private var attachments: [Page: Attachment] = [:]
    private var answers: [Int: String?] = [:]
    private var waiting: Set<Int> = []
    private var lastID = 0

    /// 書き込みの上限(秒)。デーモンが読まなくなったときに呼び手を止めない(1通は約 60KB で、普段は 1ms 未満)
    private static let sendTimeoutSeconds = 2

    init(connectedSocket fd: Int32) {
        self.fd = fd
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: Self.sendTimeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let reader = Thread { [self] in readUntilClosed() }
        reader.name = "fleetest.web-inspector"
        reader.start()
        send("_rpc_reportIdentifier:", [:])
        send("_rpc_getConnectedApplications:", [:])
    }

    /// 接続を終える(読みのスレッドが起きて閉じる)
    func end() {
        writeLock.lock()
        defer { writeLock.unlock() }
        if fdIsOpen { shutdown(fd, SHUT_RDWR) }
    }

    var isEnded: Bool { locked { ended } }
    /// デーモンが一度でも答えたか(答えるまでは、一覧が空でも「無い」とは言えない)
    var isAnswering: Bool { locked { hasAnswered && !ended } }

    /// 申告されたアプリ(`PID:<pid>`)のうち条件に合うもの
    func applications(where matches: (String) -> Bool) -> [String] {
        locked { apps }.filter(matches).sorted()
    }

    /// 申告されたアプリ(`PID:<pid>`)のうち条件に合うもののページ
    func pages(where matches: (String) -> Bool) -> [Page] {
        let listed = locked { pages.filter { apps.contains($0.key) } }
        return listed.filter { matches($0.key) }.flatMap { app, ids in ids.map { Page(app: app, id: $0) } }
            .sorted { ($0.app, $0.id) < ($1.app, $1.id) }
    }

    /// `ready` が真になるか期限まで待つ。知らせが来るたびに見直す(知らせの無い変化は 0.05 秒ごと)
    @discardableResult
    func wait(until deadline: Date, for ready: () -> Bool) -> Bool {
        while true {
            if ready() { return true }
            guard Date() < deadline, !isEnded else { return false }
            condition.lock()
            _ = condition.wait(until: min(deadline, Date().addingTimeInterval(0.05)))
            condition.unlock()
        }
    }

    /// ページで式を1つ評価して文字列を受け取る。答えが来ない・文字列でない・接続が切れたは nil
    func evaluate(_ expression: String, on page: Page, by deadline: Date) -> String? {
        guard let target = attachedTarget(of: page, by: deadline) else { return nil }
        let id = locked { () -> Int in
            lastID += 1
            waiting.insert(lastID)
            return lastID
        }
        defer {
            locked {
                waiting.remove(id)
                answers.removeValue(forKey: id)
            }
        }
        let inner: [String: Any] = ["id": id, "method": "Runtime.evaluate",
                                    "params": ["expression": expression, "returnByValue": true]]
        guard let envelope = try? SafariWebInspector.wrapInTarget(targetId: target.id, envelopeId: id, inner: inner),
              let data = try? JSONSerialization.data(withJSONObject: envelope),
              send("_rpc_forwardSocketData:", argument(page, sender: target.sender, adding: ["WIRSocketDataKey": data]))
        else { return nil }
        condition.lock()
        defer { condition.unlock() }
        while answers[id] == nil, !ended, condition.wait(until: deadline) {}
        return answers[id] ?? nil
    }

    private func attachedTarget(of page: Page, by deadline: Date) -> (sender: String, id: String)? {
        let (sender, isNew) = locked { () -> (String, Bool) in
            if let known = attachments[page] { return (known.sender, false) }
            let sender = UUID().uuidString.uppercased()
            attachments[page] = Attachment(sender: sender, target: nil)
            return (sender, true)
        }
        if isNew { send("_rpc_forwardSocketSetup:", argument(page, sender: sender)) }
        condition.lock()
        defer { condition.unlock() }
        while let attachment = attachments[page], attachment.target == nil, !ended, condition.wait(until: deadline) {}
        return attachments[page]?.target.map { (sender, $0) }
    }

    private func argument(_ page: Page, sender: String, adding extra: [String: Any] = [:]) -> [String: Any] {
        let argument: [String: Any] = ["WIRApplicationIdentifierKey": page.app, "WIRPageIdentifierKey": page.id,
                                       "WIRSenderKey": sender]
        return argument.merging(extra) { _, new in new }
    }

    @discardableResult
    private func send(_ selector: String, _ argument: [String: Any]) -> Bool {
        var argument = argument
        argument["WIRConnectionIdentifierKey"] = connectionID
        guard let body = try? SafariWebInspector.encodePlistMessage(selector: selector, argument: argument) else { return false }
        let frame = SafariWebInspector.encodeFrame(body)
        writeLock.lock()
        defer { writeLock.unlock() }
        guard fdIsOpen else { return false }
        let isWhole = frame.withUnsafeBytes { raw -> Bool in
            var sent = 0
            while sent < raw.count {
                let count = write(fd, raw.baseAddress!.advanced(by: sent), raw.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
        // 途中まで書いた接続は以後の区切りがずれるので使わない
        if !isWhole { shutdown(fd, SHUT_RDWR) }
        return isWhole
    }

    // MARK: - 受信

    private func readUntilClosed() {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            autoreleasepool {
                buffer.append(contentsOf: chunk[0..<count])
                while let (body, rest) = SafariWebInspector.extractFrame(from: buffer) {
                    buffer = rest
                    if let message = try? SafariWebInspector.decodePlistMessage(body) {
                        receive(message.selector, message.argument)
                    }
                }
            }
        }
        writeLock.lock()
        fdIsOpen = false
        close(fd)
        writeLock.unlock()
        condition.lock()
        ended = true
        condition.broadcast()
        condition.unlock()
    }

    private func receive(_ selector: String, _ argument: [String: Any]) {
        let app = argument["WIRApplicationIdentifierKey"] as? String
        var arrived: [String] = []
        condition.lock()
        hasAnswered = true
        switch selector {
        case "_rpc_reportConnectedApplicationList:":
            arrived = Array((argument["WIRApplicationDictionaryKey"] as? [String: Any] ?? [:]).keys)
        case "_rpc_applicationConnected:":
            arrived = app.map { [$0] } ?? []
        case "_rpc_applicationDisconnected:":
            if let app {
                apps.remove(app)
                pages[app] = nil
                attachments = attachments.filter { $0.key.app != app }
            }
        case "_rpc_applicationSentListing:":
            if let app {
                let listed = Self.webPages(in: argument["WIRListingKey"] as? [String: [String: Any]] ?? [:])
                pages[app] = listed
                attachments = attachments.filter { $0.key.app != app || listed.contains($0.key.id) }
            }
        case "_rpc_applicationSentData:":
            if let data = argument["WIRMessageDataKey"] as? Data, let sender = argument["WIRDestinationKey"] as? String,
               let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                receive(object, sender: sender)
            }
        default: break
        }
        apps.formUnion(arrived)
        condition.broadcast()
        condition.unlock()
        // ページの一覧は頼んだアプリの分だけ来る(以後の増減は向こうから来る)
        for app in arrived { send("_rpc_forwardGetListing:", ["WIRApplicationIdentifierKey": app]) }
    }

    /// `condition` の下で呼ぶ
    private func receive(_ object: [String: Any], sender: String) {
        guard let page = attachments.first(where: { $0.value.sender == sender })?.key else { return }
        let params = object["params"] as? [String: Any]
        switch object["method"] as? String {
        case "Target.targetCreated":
            let info = params?["targetInfo"] as? [String: Any]
            // 仮の相手(移動の途中)へは、確定の知らせまで送らない
            guard info?["type"] as? String == "page", info?["isProvisional"] as? Bool != true else { return }
            attachments[page]?.target = SafariWebInspector.targetCreatedId(object)
        case "Target.didCommitProvisionalTarget":
            attachments[page]?.target = params?["newTargetId"] as? String
        case "Target.targetDestroyed":
            if attachments[page]?.target == params?["targetId"] as? String { attachments[page]?.target = nil }
        case "Target.dispatchMessageFromTarget":
            guard let message = SafariWebInspector.unwrapTargetMessage(object), let id = message["id"] as? Int,
                  waiting.contains(id) else { return }
            answers[id] = .some(SafariWebInspector.extractEvaluateResult(message, expectingId: id))
        default:
            // 封筒(sendMessageToTarget)自身の答え。断られたら中身の答えは来ない
            if let id = object["id"] as? Int, waiting.contains(id), object["error"] != nil { answers[id] = .some(nil) }
        }
    }

    /// 一覧のうち Web ページ(JSContext・Service Worker 等は除く)
    static func webPages(in listing: [String: [String: Any]]) -> Set<Int> {
        Set(listing.compactMap { key, info in
            guard (info["WIRTypeKey"] as? String) == "WIRTypeWebPage" else { return nil }
            return (info["WIRPageIdentifierKey"] as? Int) ?? Int(key)
        })
    }

    private func locked<T>(_ body: () -> T) -> T {
        condition.lock()
        defer { condition.unlock() }
        return body()
    }
}
