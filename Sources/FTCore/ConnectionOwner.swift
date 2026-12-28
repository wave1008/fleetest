// ConnectionOwner.swift
// 127.0.0.1 へ来た接続を張ったプロセスを探し、どのデバイスのものかを言う(libproc)。
// - iOS Simulator のアプリも WKWebView の通信プロセスも、親をたどると `launchd_sim`(引数にデバイスのパス)に着く
// - Android Emulator は qemu 自身が接続を張る。**既定の起動では全台の Wi-Fi を1つの `netsimd` が受け持ち**、その親は最初に
//   起動した qemu なので、親をたどると別の台の通信まで最初の台のものに見える(実測)。netsimd はデバイスと言わない。
//   `DeviceBooter` は `-feature -WiFiPacketStream` で起動して各台の qemu から通信させる

import Darwin
import Foundation

enum ConnectionOwner: Equatable {
    case device(StubDevice, pid: pid_t)
    /// デバイスではないプロセス(curl・シナリオ自身・netsimd …)
    case other(process: String)
    /// 接続を持つプロセスが見つからない(もう閉じた・他のユーザーのプロセス)
    case notFound

    /// `clientPort` → `serverPort` の接続を張ったプロセス。所要はデバイスからの接続で 0.5〜2 ms、デバイス以外(全プロセスを見切る)で
    /// 約 16 ms(実測)。前に見つけたプロセスを先に見る控えは約 1 ms しか縮まず置かない
    static func find(clientPort: UInt16, serverPort: UInt16) -> ConnectionOwner {
        let me = getpid()
        var owner: ConnectionOwner = .notFound
        for pid in allPIDs() where pid != me && pid > 0 {
            guard tcpSockets(pid).contains(where: { $0.local == clientPort && $0.remote == serverPort }) else { continue }
            let found = classify(pid)
            if case .device = found { return found }  // fd を継いだ別のプロセスより、デバイスだと言えるものを採る
            owner = found
        }
        return owner
    }

    private static func classify(_ pid: pid_t) -> ConnectionOwner {
        let first = processName(pid)
        var current = pid
        // 親の連なりは数段(app → launchd_sim)。輪にはならないが、読めない値で回り続けないよう上限を置く
        for _ in 0..<32 {
            let name = processName(current)
            if name == "netsimd" { return .other(process: name) }
            if name == "launchd_sim" {
                guard let udid = simulatorUDID(inArguments: arguments(current)) else { break }
                return .device(.simulator(udid: udid), pid: current)
            }
            if name.hasPrefix("qemu-system") {
                guard let port = emulatorConsolePort(listening: tcpSockets(current).filter(\.isListening).map(\.local)) else { break }
                return .device(.emulator(serial: "emulator-\(port)"), pid: current)
            }
            current = parent(current)
            if current <= 1 { break }
        }
        return .other(process: first)
    }

    /// `launchd_sim /…/CoreSimulator/Devices/<UDID>/data/var/run/launchd_bootstrap.plist`
    static func simulatorUDID(inArguments text: String) -> String? {
        guard let range = text.range(of: "/Devices/[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}/", options: .regularExpression)
        else { return nil }
        return String(text[range].dropFirst("/Devices/".count).dropLast()).uppercased()
    }

    /// Emulator のシリアルの番号 = コンソールのポート(5554〜5682 の偶数。adb の割り当て規則)
    static func emulatorConsolePort(listening ports: [UInt16]) -> UInt16? {
        ports.filter { (5554...5682).contains($0) && $0 % 2 == 0 }.min()
    }

    // MARK: libproc

    private struct TCPSocket { let local: UInt16, remote: UInt16, isListening: Bool }

    private static func allPIDs() -> [pid_t] {
        let needed = proc_listallpids(nil, 0)
        guard needed > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(needed) + 64)  // 数えてから読むまでに増えるぶん
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(Int(max(0, filled))))
    }

    private static func tcpSockets(_ pid: pid_t) -> [TCPSocket] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * stride))
        guard filled > 0 else { return [] }
        var sockets: [TCPSocket] = []
        for fd in fds.prefix(Int(filled) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, Int32(MemoryLayout<socket_fdinfo>.size)) > 0,
                  info.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            sockets.append(TCPSocket(local: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport).byteSwapped,
                                     remote: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_fport).byteSwapped,
                                     isListening: tcp.tcpsi_state == TSI_S_LISTEN))
        }
        return sockets
    }

    private static func parent(_ pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return 0 }
        return pid_t(info.pbi_ppid)
    }

    private static func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return "pid \(pid)" }
        return String(cString: buffer)
    }

    private static func arguments(_ pid: pid_t) -> String {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return "" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return "" }
        return String(decoding: bytes[4..<size].map { $0 == 0 ? 0x20 : $0 }, as: UTF8.self)
    }
}
