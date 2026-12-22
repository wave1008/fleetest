// MCPServer+Concurrency.swift
// 別のデバイスへのツール呼び出しを並行に進める(DR-362)。同じデバイスの呼び出し・宛先の決まらない呼び出しは到着順のまま。
//
// 守り方は2つ:
// ① どれを同時に走らせるかは `CallQueue`(到着順・デバイスごとに1本・宛先が決まらないものは単独)
// ② MCPServer の状態は鍵を持たない(Sendable でない)ので、**サーバのコードは1本の直列の列の上だけで動かす**(`SerialTaskExecutor`)。
//    同時に進むのは await(ブリッジの応答・待ち)の間だけ = 状態を同時に触らない。await をまたいで状態を持ち越すコードが
//    安全なのは、状態がデバイスの鍵ごとに分かれていて(`sessions`)、同じデバイスの呼び出しが重ならないため

import Foundation
import FTCore

/// 到着順に並べた呼び出しから、今始めてよいものを選ぶ(純粋な状態機械)
struct CallQueue<Item> {
    enum Lane: Hashable, Sendable {
        case device(String)
        /// 前の呼び出しが全部終わるまで始めず、終わるまで後ろも始めない
        case exclusive
    }

    private var pending: [(id: Int, item: Item)] = []
    private var running: [Int: Lane] = [:]
    private var nextID = 0

    var isIdle: Bool { pending.isEmpty && running.isEmpty }

    mutating func add(_ item: Item) {
        pending.append((nextID, item))
        nextID += 1
    }

    mutating func finish(_ id: Int) { running[id] = nil }

    /// **宛先は始める直前に決める**(`lane`)—— 前の呼び出しが接続を作る・捨てると、待っている呼び出しの宛先の分かり方が変わる
    mutating func takeStartable(lane: (Item) -> Lane) -> [(id: Int, item: Item)] {
        guard !running.values.contains(.exclusive) else { return [] }
        var busy = Set(running.values)
        var started: [(id: Int, item: Item)] = []
        var index = 0
        while index < pending.count {
            let candidate = pending[index]
            let wanted = lane(candidate.item)
            if wanted == .exclusive {
                if running.isEmpty, index == 0 {
                    pending.removeFirst()
                    running[candidate.id] = .exclusive
                    started.append(candidate)
                }
                break
            }
            // 同じデバイスの前の呼び出し(実行中・待ち中)を追い越さない
            if busy.insert(wanted).inserted {
                pending.remove(at: index)
                running[candidate.id] = wanted
                started.append(candidate)
            } else {
                index += 1
            }
        }
        return started
    }
}

/// サーバのコードを載せる直列の列。状態は不変の queue だけ
final class SerialTaskExecutor: TaskExecutor, Sendable {
    static let label = "fleetest.mcp.server"
    private let queue = DispatchQueue(label: SerialTaskExecutor.label, qos: .userInitiated)

    func enqueue(_ job: consuming ExecutorJob) {
        let unowned = UnownedJob(job)
        queue.async { unowned.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}

extension MCPServer {
    static let concurrentDevicesEnvironmentKey = "FT_MCP_CONCURRENT_DEVICES"

    /// 既定は有効。`0` のときだけ無効(全部を到着順に1つずつ)
    static func concurrentDevicesEnabled(fromEnvironment raw: String?) -> Bool {
        raw?.trimmingCharacters(in: .whitespaces) != "0"
    }

    /// 別のデバイスの呼び出しと同時に走らせてよいツール(1台の画面を読む・操作するだけのもの)。
    /// 載せないもの: プロジェクトの資産やビルドに触る(ft_run_scenario・ft_capture_element)・インストールとデータの消去(同期の子プロセスが続く)・
    /// 接続の手放し
    static let concurrentTools: Set<String> = [
        "ft_status", "ft_snapshot", "ft_screenshot", "ft_launch", "ft_terminate", "ft_open_url",
        "ft_tap", "ft_double_tap", "ft_long_press", "ft_type", "ft_clear_input", "ft_hide_keyboard",
        "ft_drag", "ft_gesture", "ft_pinch", "ft_swipe", "ft_scroll_to", "ft_batch",
        "ft_set_picker_value", "ft_set_slider_value", "ft_navigate", "ft_rotate", "ft_fold",
    ]

    /// この呼び出しの宛先のデバイス。**確かに言えるときだけ `.device`**: 宛先(udid / port / serial / profile)が引数にあり、
    /// そのセッションが既に接続済みで、どの機か(udid / serial)が分かっている。最初の接続・宛先の省略・判定できない形は単独で走らせる
    func callLane(tool: String, arguments: Any?) -> CallQueue<[String: Any]>.Lane {
        guard Self.concurrentTools.contains(tool), let raw = arguments as? [String: Any] else { return .exclusive }
        var args = Self.droppingNullArguments(raw)
        guard args["profile"] != nil || Self.argsGaveIOSTarget(args) || Self.argsGaveAndroidTarget(args) else { return .exclusive }
        // udid と port の両方がある回は port の側で引き、udid が食い違えば単独にする
        let udid = (args["udid"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let udid, args["port"] == nil {
            guard let port = rememberedPort(forUDID: udid) else { return .exclusive }
            args = Self.injectingPort(args, port: port)
        }
        guard let session = sessions[Self.sessionKey(args)], session.driver != nil else { return .exclusive }
        if let serial = session.connectedAndroidSerial {
            // `host:port` は USB の serial や `emulator-N` と同じ端末の別名でありうる(別の台として同時に操作しない)
            return serial.contains(":") ? .exclusive : .device("android:" + serial)
        }
        guard case .some(.some(let known)) = session.udid, udid == nil || udid == known else { return .exclusive }
        return .device("ios:" + known)
    }

    private enum StreamEvent: Sendable {
        case line(String)
        case finished(Int)
        case endOfInput
    }

    /// 要求を読み続け、`CallQueue` の許す分を並行に処理する。EOF の前に届いた要求は全部答えてから戻る
    /// `concurrent`: 別のデバイスの呼び出しを並行に進めるか(`concurrentDevicesEnabled`)
    func serve(_ requests: UnsafeMutablePointer<FILE>, concurrent: Bool) async {
        let (events, continuation) = AsyncStream.makeStream(of: StreamEvent.self)
        // 読むのは専用のスレッド(getline は次の行まで塞ぐ = サーバの列の上で読むと、走っている呼び出しも止まる)
        let input = UncheckedTransfer(requests)
        DedicatedThread.start(name: "fleetest.mcp.stdin") {
            while let line = Self.readRequestLine(input.value) { continuation.yield(.line(line)) }
            continuation.yield(.endOfInput)
        }
        let server = UncheckedTransfer(self)
        await withTaskExecutorPreference(SerialTaskExecutor()) {
            await withDiscardingTaskGroup { group in
                var queue = CallQueue<[String: Any]>()
                var inputEnded = false
                for await event in events {
                    switch event {
                    case .line(let line):
                        guard let message = server.value.receive(line) else { break }
                        // ツールの呼び出し以外(initialize・ping・tools/list・通知)はデバイスに触らないので待たせない
                        if message["method"] as? String == "tools/call" {
                            queue.add(message)
                        } else {
                            await server.value.handle(message)
                        }
                    case .finished(let id): queue.finish(id)
                    case .endOfInput: inputEnded = true
                    }
                    let startable = queue.takeStartable { message in
                        guard concurrent else { return .exclusive }
                        let params = message["params"] as? [String: Any]
                        return server.value.callLane(tool: params?["name"] as? String ?? "", arguments: params?["arguments"])
                    }
                    for (id, message) in startable {
                        let transfer = UncheckedTransfer(message)
                        group.addTask {
                            server.value.trace("start id=\(transfer.value["id"].map { "\($0)" } ?? "-")")
                            await server.value.handle(transfer.value)
                            continuation.yield(.finished(id))
                        }
                    }
                    if inputEnded, queue.isIdle { break }
                }
            }
        }
        continuation.finish()
    }

    /// 要求の受信・開始の記録。stdio のメインループの外(テスト)では本物の台帳へ書かない
    private func trace(_ line: String) {
        if rpcTraceEnabled { SlowCallWatchdog.traceRPC(line) }
    }

    /// 1行を受け取る(記録・読めない行への答え)。処理する要求なら返す
    private func receive(_ line: String) -> [String: Any]? {
        // **壊れた行でループを抜けない**: 1行の不正でサーバが死ぬとセッションごと落ちる
        guard let message = Self.parseMessage(line) else {
            trace("recv unparsable bytes=\(line.utf8.count)")
            // 読めない行にも答える(JSON-RPC 2.0 の Parse error / Invalid Request を id: null で)。
            // 黙って捨てると、その行が要求だった場合クライアントは応答を永久に待つ
            // (負荷テストで実測: NaN を含む ft_tap の行で 420 秒無応答)
            if let error = Self.unreadableLineError(line) { reply(id: nil, error: error) }
            return nil
        }
        let tool = (message["params"] as? [String: Any])?["name"] as? String
        trace("recv id=\(message["id"].map { "\($0)" } ?? "-") \(message["method"] as? String ?? "?")"
            + (tool.map { " " + $0 } ?? ""))
        return message
    }
}
