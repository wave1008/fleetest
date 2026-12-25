// 実行開始時(ProfileWorkerFactory 経由)に Android AVD の肥大化を検査し、しきい値超過なら
// Wipe Data する。wipe 対象ファイル集合は Android Studio の Wipe Data と同一
// (userdata-qemu.img[.qcow2] / cache.img[.qcow2] / snapshots/。sdcard.img は消さない)。
// 稼働中エミュレータの下では削除しない: kill→serial 消失確認が取れた場合のみ削除する。

import FTEmulatorGrpc
import Foundation
import FTCore

public enum AndroidDataWiperError: Error, LocalizedError, Equatable {
    case avdDirectoryNotFound(avd: String, path: String)
    /// 停止を確認できないまま締切に達した(**1バイトも消していない**)。稼働中のエミュレータの
    /// 下からイメージを抜くと qemu がクラッシュして AVD が壊れるので、確認が取れないなら中止する
    case stopNotConfirmed(device: String, serial: String, seconds: Int)
    /// 走っているかどうかを決められない(**1バイトも消していない**)。qemu のプロセスは居るのに
    /// adb が serial を出さない・ps が読めず offline のデバイスがある等、止める宛先を引けない形
    case runningStateUnknown(device: String, avd: String, reason: String)
    /// 停止後の削除で1件以上失敗した(**消えていないものが残っている**。成功・done を出さない)。failures = 「対象: 理由」
    case removalFailed(device: String, failures: [String])

    public var errorDescription: String? {
        switch self {
        case .avdDirectoryNotFound(let avd, let path):
            return "AVD directory not found for \(avd) (\(path))"
        case .stopNotConfirmed(let device, let serial, let seconds):
            return "\(device): could not confirm the emulator stopped within \(seconds)s (\(serial))"
                + " — nothing was wiped. Stop it and try again"
        case .runningStateUnknown(let device, let avd, let reason):
            return "\(device): cannot tell whether \(avd) is running (\(reason)); not deleting"
                + " — nothing was wiped. Stop it and try again"
        case .removalFailed(let device, let failures):
            return "\(device): could not delete \(failures.count) wipe target(s): "
                + failures.joined(separator: "; ")
                + " — the emulator was stopped but the data was not fully wiped"
        }
    }
}

public enum AndroidDataWiper {

    private enum RunningState: Equatable {
        case wasRunning, wasNotRunning
    }

    private struct Candidate {
        let device: ResolvedDevice
        let avdID: String
        let targets: [URL]
        let sizeBytes: Int64
        var sizeGB: String { String(format: "%.1f", Double(sizeBytes) / 1_073_741_824) }
    }

    /// android デバイスのみ処理。wipe を実行したデバイス名の配列を返す(失敗はログして継続)。
    /// 1台ずつ直列処理(稼働中エミュレータの kill/再起動を並列化すると事故りやすいため)。
    /// 停止待ち〜再ブートは1台数分の無音区間になるため、各フェーズの開始を必ずログする
    /// (GUI は stderr を出力チャネルへ逐次表示する。runHandler.ts 参照)。
    /// status はデバイス単位のフェーズ通知(デバイス名, "stopping"|"rebooting"|"done"|"failed")。
    /// ApiRunCommand が NDJSON の wipeStatus イベントに変換する(同期相手:
    /// vscode-fleetest/src/model.ts の WipeStatusEvent)
    public static func wipeBloatedAVDs(
        devices: [ResolvedDevice], thresholdGB: Double, locale: String, leaseStateDir: URL?,
        status: (@Sendable (String, String) -> Void)? = nil,
        log: @escaping @Sendable (String) -> Void
    ) async -> [String] {
        let thresholdBytes = Int64((thresholdGB * 1_073_741_824).rounded())

        var candidates: [Candidate] = []
        for device in devices where device.platform == "android" {
            // 実機に AVD ディレクトリは無い(警告も出さない。毎 run のノイズにしかならない)
            if device.spec.isPhysical { continue }
            guard let avd = device.spec.avd else {
                log("⚠️ \(device.name): no avd set — skipping the Wipe Data check")
                continue
            }
            let avdID = AndroidDeviceCatalog.canonicalAVDID(avd)
            // <id>.avd 直組みは不可(ini の path が別名ディレクトリを指すことがある。カタログ側コメント参照)
            let avdDir = AndroidDeviceCatalog.avdContentDirectory(id: avdID)
            guard FileManager.default.fileExists(atPath: avdDir.path) else {
                log("⚠️ \(device.name): AVD directory not found — "
                    + "skipping the Wipe Data check (\(avdDir.path))")
                continue
            }
            let targets = wipeTargets(avdDir: avdDir)
            let size = totalSize(paths: targets)
            if size > thresholdBytes {
                candidates.append(Candidate(device: device, avdID: avdID,
                                            targets: targets, sizeBytes: size))
            }
        }
        guard !candidates.isEmpty else { return [] }

        let list = candidates.map { "\($0.device.name)(\($0.sizeGB)GB)" }.joined(separator: ", ")
        log("🧹 Wipe Data targets: \(candidates.count) device(s) (over the "
            + String(format: "%.1f", thresholdGB) + "GB threshold): \(list)")
        log("   Guests will be reset (stop → wipe → reboot, one at a time; rebuilding takes minutes per device. "
            + "Locale \(locale) is re-applied automatically after the reboot)")

        var wiped: [String] = []
        for (index, candidate) in candidates.enumerated() {
            let name = candidate.device.name
            let progress = "\(index + 1)/\(candidates.count)"
            // 消す直前に見る(前の台の Wipe に数分かかる間に、他のセッションが使い始める)
            if let refusal = inUseRefusal(
                deviceName: name, verdict: currentRunningVerdict(avdID: candidate.avdID),
                leaseStateDir: leaseStateDir) {
                log("⚠️ \(name): not wiped — \(refusal)")
                continue
            }
            do {
                try await performWipe(
                    name: name, avdID: candidate.avdID, targets: candidate.targets,
                    sizeGB: candidate.sizeGB, progress: progress, locale: locale,
                    status: { phase in status?(name, phase) }, log: log)
                wiped.append(name)
            } catch {
                log("❌ \(name): Wipe Data failed — \(error.localizedDescription)")
                status?(name, "failed")
            }
        }
        return wiped
    }

    /// 他の run / MCP が使っている台は消さない。止まっている台は使いようが無く、止める宛先の無い台(unknown)は
    /// `stopIfRunning` が消さずに投げる
    static func inUseRefusal(deviceName: String, verdict: RunningVerdict, leaseStateDir: URL?) -> String? {
        guard case .running(let serial) = verdict else { return nil }
        return DeviceBooter.deviceInUseRefusal(
            deviceName: deviceName, keys: [serial], force: false, offersForce: false,
            leaseStateDir: leaseStateDir)
    }

    /// 1台ぶんの Wipe Data(しきい値を見ない。手元/リモートの手動実行 =
    /// `fleetest api wipe-device` から DeviceWiper 経由で呼ぶ)。**肥大化チェックの経路と
    /// 同じ本体**(performWipe)を通す —— 停止できたときだけ消す・稼働中だったデバイスだけ起こし直す、
    /// という規律を2箇所に持たない。AVD ディレクトリが見つからないのは失敗
    /// (自動チェックは毎 run のノイズになるので警告して飛ばすが、人が選んで撃った1台は黙って
    /// 成功にしてはいけない)。
    /// status のフェーズ("stopping"/"rebooting"/"done"/"failed")は wipeBloatedAVDs と同じ集合。
    public static func wipeOne(
        deviceName: String, avd: String, locale: String,
        status: (@Sendable (String) -> Void)? = nil,
        log: @escaping @Sendable (String) -> Void
    ) async throws {
        let avdID = AndroidDeviceCatalog.canonicalAVDID(avd)
        let avdDir = AndroidDeviceCatalog.avdContentDirectory(id: avdID)
        guard FileManager.default.fileExists(atPath: avdDir.path) else {
            throw AndroidDataWiperError.avdDirectoryNotFound(avd: avdID, path: avdDir.path)
        }
        let targets = wipeTargets(avdDir: avdDir)
        let sizeGB = String(format: "%.1f", Double(totalSize(paths: targets)) / 1_073_741_824)
        do {
            try await performWipe(
                name: deviceName, avdID: avdID, targets: targets, sizeGB: sizeGB,
                progress: "1/1", locale: locale, status: status, log: log)
        } catch {
            status?("failed")
            throw error
        }
    }

    /// 1台ぶんの本体: 停止 → 削除 → (稼働中だったデバイスだけ)再起動+ロケール適用。
    /// **停止を確認できなければ1バイトも消さない**(稼働中エミュレータの下からイメージを
    /// 抜くと qemu がクラッシュし、AVD が壊れて作り直しになる)。戻り値は消したかどうか。
    private static func performWipe(
        name: String, avdID: String, targets: [URL], sizeGB: String, progress: String,
        locale: String, status: (@Sendable (String) -> Void)?,
        log: @escaping @Sendable (String) -> Void
    ) async throws {
        log("🧹 \(name): wiping data (\(progress)) — stopping the emulator...")
        status?("stopping")
        // 停止を確認できなければ **throw**(呼び手が失敗として扱う)。**false を返して成功扱いに
        // しない** —— 「消えていないのに成功」は、この案件で最も避けたい誤った緑そのもの
        // (実際に起きた: デバイスが止まっただけで中身は残り、利用者には ok:true が返った)
        let running = try await stopIfRunning(avdID: avdID, deviceName: name, log: log)

        // 削除の失敗は握りつぶさない(残ったまま「data wiped」と done を出すのが最も避けたい誤った緑)
        try removeTargets(targets, deviceName: name)

        if running == .wasRunning {
            log("🧹 \(name): data wiped (freed \(sizeGB)GB). "
                + "Rebooting (the first boot rebuilds and takes minutes)...")
            status?("rebooting")
            let serial = try await DeviceBooter.startEmulator(avd: avdID)
            try await DeviceBooter.waitForAndroidBoot(serial: serial)
            await DeviceBooter.applyLocale(serial: serial, locale: locale,
                                           deviceName: name, log: log)
            log("✅ \(name): Wipe Data finished (\(progress))")
        } else {
            log("✅ \(name): Wipe Data finished (\(progress), freed \(sizeGB)GB; "
                + "not running, so no reboot)")
        }
        status?("done")
    }

    /// 削除を全件試し、1件でも失敗したら全失敗を載せて throw する。remove は単体テスト用の差し替え口
    static func removeTargets(
        _ targets: [URL], deviceName: String,
        remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) throws {
        var failures: [String] = []
        for target in targets {
            do { try remove(target) } catch {
                failures.append("\(target.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            throw AndroidDataWiperError.removalFailed(device: deviceName, failures: failures)
        }
    }

    /// 停止確認の締切(秒)。**この時間内に消えなければ削除へ進まない**(消したい相手より
    /// 「稼働中のイメージを抜かない」ほうが重い)。フリート実行中の kill は adb の応答が詰まって
    /// 数十秒かかることがあるため 60 秒(30 秒では取り切れず中止した実例あり)
    static let stopConfirmSeconds = 60

    /// 起動中なら emu kill → **停止したことの確認**を待つ。確認は2つのどちらかで取れればよい:
    ///   ① adb の serial が消えた ② **その AVD の qemu プロセスが消えた**
    /// ②を併せて見るのは、adb 側が詰まっている(まさに kill が遅い状況)ときに①だけだと
    /// 「本当は止まっているのに確認が取れない」で中止してしまうため。**どちらも取れなければ throw**
    /// (削除には進まない。呼び手は失敗として扱う)
    private static func stopIfRunning(
        avdID: String, deviceName: String, log: @escaping (String) -> Void
    ) async throws -> RunningState {
        // adb が失敗したら「空」として扱い、判定は発見ファイル・ps に委ねる(adb 死 = 走っていない、
        // ではない)。発見ファイルは pid 生存確認済み(EmulatorEndpoints.all)= adb を通さない
        // serial→AVD の写像で、offline のデバイスや adb が見失ったデバイスもここで引ける
        let serial: String
        switch currentRunningVerdict(avdID: avdID) {
        case .notRunning:
            return .wasNotRunning
        case .running(let found):
            serial = found
        case .unknown(let reason):
            throw AndroidDataWiperError.runningStateUnknown(
                device: deviceName, avd: avdID, reason: reason)
        }
        // gRPC SHUTDOWN 優先(adb 経路死亡でも届く)・不可なら従来の emu kill
        if await !EmulatorControl.shutdown(serial: serial) {
            let adb = try AndroidDriver.findADB()
            // 期限: gRPC が届かない = adb が詰まりやすい状況で入る経路。無期限だと wipe 全体が固まるので、
            // 端末の応答待ちの共通の上限(秒)で切る。尽きても停止確認のループが serial / qemu の消失を見て中止か続行を決める
            _ = try? Shell.run([adb, "-s", serial, "emu", "kill"], timeout: AndroidDriver.deviceAnswerTimeoutSeconds)
        }

        // adb が最初から載せていない serial(発見ファイルだけで引けた = adb が見失った個体)は、一覧に無いことが止まった証拠に
        // ならない(1周目で「消えた」と読み、生きた qemu の下でイメージを消す)。その個体は qemu の消失だけで確かめる
        let adbListedAtStart = (try? AndroidDeviceCatalog.allEmulatorSerials())?.contains(serial) ?? false  // 読めないなら載っていない側(qemu の消失で確かめる)
        let deadline = Date().addingTimeInterval(TimeInterval(stopConfirmSeconds))
        while Date() < deadline {
            // ①は **offline を含む一覧**で見る(state=device だけだと、offline のデバイスは最初から
            // 「消えている」= 生きた qemu の下で削除へ進む。停止中のデバイスも device→offline→消失と
            // 遷移するので、offline の段で消えたと見ない)。adb が読めなければ「まだ居る」に倒す
            let present = (try? AndroidDeviceCatalog.allEmulatorSerials()) ?? [serial]
            if adbListedAtStart, !present.contains(serial) { return .wasRunning }
            if !emulatorProcessRunning(avdID: avdID) {
                log("→ \(deviceName): the emulator process is gone (adb still lists \(serial))")
                return .wasRunning
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        throw AndroidDataWiperError.stopNotConfirmed(
            device: deviceName, serial: serial, seconds: stopConfirmSeconds)
    }

    /// 今その AVD が走っているか(adb・発見ファイル・ps を1回ずつ読んで `runningVerdict` へ)。**offline の Emulator も走っている**。
    /// 消去・停止(`DeviceBooter.shutdownOne`)・lease の鍵・AVD の削除が共有する(state=device だけの `runningAVDs` で
    /// 「止まっている」と読むと、生きた qemu を止めたことにする・消す)
    public static func currentRunningVerdict(avdID: String) -> RunningVerdict {
        let running = (try? AndroidDeviceCatalog.runningAVDs()) ?? [:]
        let listed = try? AndroidDeviceCatalog.allEmulatorSerials()
        var discovered: [String: String] = [:]
        for endpoint in EmulatorEndpoints.all() { discovered[endpoint.serial] = endpoint.avdID }
        let ps = try? Shell.run(["/bin/ps", "-eo", "command"], timeout: 10).outputIfSucceeded
        let verdict = runningVerdict(avdID: avdID, runningAVDs: running, allEmulatorSerials: listed ?? [],
                                     discoveredAVDs: discovered, psOutput: ps)
        // adb も ps も読めないと「offline は無い・qemu も見ていない」= notRunning に畳まれる。確かめていないので unknown。
        // ps だけ読めない回は従来どおり(走る Emulator は発見ファイルを残す = adb が読めて一覧にも発見ファイルにも無ければ走っていない。
        // runningVerdict のテスト testNothingAnywhereMeansNotRunning が固定)
        if verdict == .notRunning, listed == nil, ps == nil {
            return .unknown(reason: "neither adb nor ps could be read")
        }
        return verdict
    }

    public enum RunningVerdict: Equatable, Sendable {
        case notRunning
        /// この serial へ停止を撃つ(state=device でも offline でもよい)
        case running(serial: String)
        /// 走っているかもしれないが止める宛先が引けない。**消してはいけない**
        case unknown(reason: String)
    }

    /// 「その AVD は今走っているか」。I/O を持たない pure 関数(テスト用に internal)。
    /// **offline も走っている** —— ブート中・adbd が詰まったゲストは `adb devices` に offline で
    /// 載る(runningAVDs は state=device だけなので、それだけ見ると生きた qemu の下から
    /// イメージを抜く)。優先順: state=device の照合 → 発見ファイル(serial→AVD。offline や
    /// adb が見失ったデバイスもここで引ける)→ qemu プロセスの有無(居るのに serial が無い = unknown)
    /// → ps が読めず未解決の offline がある = unknown → notRunning
    static func runningVerdict(
        avdID: String, runningAVDs: [String: String], allEmulatorSerials: [String],
        discoveredAVDs: [String: String], psOutput: String?
    ) -> RunningVerdict {
        if let serial = runningAVDs.first(where: { $0.value == avdID })?.key {
            return .running(serial: serial)
        }
        if let serial = discoveredAVDs.first(where: { $0.value == avdID })?.key {
            return .running(serial: serial)
        }
        let unresolvedOffline = allEmulatorSerials
            .filter { runningAVDs[$0] == nil && discoveredAVDs[$0] == nil }
        guard let psOutput else {
            return unresolvedOffline.isEmpty
                ? .notRunning
                : .unknown(reason: "ps is unreadable and adb lists offline emulators it cannot name: "
                           + unresolvedOffline.joined(separator: ", "))
        }
        if avdProcessPresent(psOutput: psOutput, avdID: avdID) {
            return .unknown(reason: "its emulator process is running but neither adb nor the"
                            + " emulator discovery file gives a serial for it")
        }
        return .notRunning
    }

    /// その AVD の qemu プロセスが生きているか(`ps` の1回分を走査)。読み取りだけ
    static func emulatorProcessRunning(avdID: String) -> Bool {
        guard let output = try? Shell.run(["/bin/ps", "-eo", "command"], timeout: 10).outputIfSucceeded else {
            return true  // 見られないなら「居るかもしれない」に倒す(消す側へ倒さない)。非ゼロも同じ
        }
        return avdProcessPresent(psOutput: output, avdID: avdID)
    }

    /// `ps` の出力に `-avd <id>` または `@<id>`(emulator の短縮形)が**そのままの語**で現れるか。
    /// I/O を持たない pure 関数(テスト用に internal)。**前方一致では判定しない** ——
    /// `Pixel_9_-01` と `Pixel_9_-010` のように、片方がもう片方の接頭辞になる AVD 名は普通にある
    static func avdProcessPresent(psOutput: String, avdID: String) -> Bool {
        let shortForm = Substring("@" + avdID)
        for line in psOutput.split(separator: "\n") {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            for (index, token) in tokens.enumerated() {
                if token == shortForm { return true }
                if token == "-avd", index + 1 < tokens.count, tokens[index + 1] == Substring(avdID) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - 純粋ロジック(テスト用に internal で公開)

    static let wipeFileNames = [
        "userdata-qemu.img", "userdata-qemu.img.qcow2", "cache.img", "cache.img.qcow2",
    ]

    /// avdDir 直下に実在する wipe 対象(ファイル+snapshots ディレクトリ)を列挙
    static func wipeTargets(avdDir: URL) -> [URL] {
        let fm = FileManager.default
        var targets = wipeFileNames
            .map { avdDir.appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0.path) }

        let snapshots = avdDir.appendingPathComponent("snapshots")
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: snapshots.path, isDirectory: &isDir), isDir.boolValue {
            targets.append(snapshots)
        }
        return targets
    }

    /// 対象の合計バイト数(ディレクトリは再帰合計)
    static func totalSize(paths: [URL]) -> Int64 {
        paths.reduce(Int64(0)) { $0 + sizeOf($1) }
    }

    private static func sizeOf(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        guard isDir.boolValue else {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            return Int64(values?.fileSize ?? 0)
        }
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }
}
