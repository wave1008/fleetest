import Foundation
import FTCore

/// Simulator 上の Apple のアプリ(`com.apple.*`)のデータ消去。**MCP の ft_clear_app_data だけが呼ぶ**
/// (DSL の clearAppData は `BridgeClient.clearAppDataOnSimulator` のまま = 子プロセスが撃つ simctl は増えない。
/// ここが撃つ `get_app_container … groups` は SandboxBroker の許可形に無い = 子から呼ぶと断られる。
/// `AppleSimulatorWipeScopeTests` が呼び手を固定)。
/// データコンテナに加えて **App Group コンテナ**も空にする(Apple のアプリは設定・状態を group.com.apple.* に置く)
public enum AppleSimulatorWipe {
    public struct GroupContainer: Equatable, Sendable {
        public let id: String
        public let path: String
    }

    public struct Report: Equatable, Sendable {
        public var dataContainerPath: String
        public var dataItemsRemoved: Int
        public var groups: [(id: String, path: String, itemsRemoved: Int)] = []
        /// 事実だけ(撃てなかった・消せなかったもの)。空でなければ「全部消えた」と言わない
        public var problems: [String] = []
        /// 設定を消させた(空にできたかに関わらず手を付けた)group の容器の数。同じ group の他のプロセスの書き戻しの注意を出す条件
        public var groupsTouched = 0

        public static func == (lhs: Report, rhs: Report) -> Bool {
            lhs.dataContainerPath == rhs.dataContainerPath && lhs.dataItemsRemoved == rhs.dataItemsRemoved
                && lhs.problems == rhs.problems && lhs.groupsTouched == rhs.groupsTouched && lhs.groups.count == rhs.groups.count
                && zip(lhs.groups, rhs.groups).allSatisfy { $0.id == $1.id && $0.path == $1.path && $0.itemsRemoved == $1.itemsRemoved }
        }
    }

    /// containermanagerd が容器の識別に使う印。group の容器では消さない(消すと容器が孤児になりうる)
    static let containerMetadataName = ".com.apple.mobile_container_manager.metadata.plist"

    /// `simctl get_app_container <udid> <bundle> groups` の出力(1行 = `<id><空白><絶対パス>`)。
    /// 読めない行は捨てて数だけ返す(空行は数えない)。id は空白を含まない・パスは空白を含みうる
    static func parseGroupContainers(_ output: String) -> (groups: [GroupContainer], unparsableLines: Int) {
        var groups: [GroupContainer] = []
        var unparsable = 0
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let split = line.firstIndex(where: { $0 == "\t" || $0 == " " }) else { unparsable += 1; continue }
            let id = String(line[..<split])
            let path = line[split...].trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty, !id.contains("/"), path.hasPrefix("/") else { unparsable += 1; continue }
            groups.append(GroupContainer(id: id, path: path))
        }
        return (groups, unparsable)
    }

    /// ディレクトリの**中身**を消す(ディレクトリ自体は残す)。戻り = (消した数, 消せなかった名前)。
    /// 根が symlink なら辿らず nil(子が差し替えうる場所 = clearAppDataOnSimulator と同じ規律)
    static func emptyContents(of path: String, skipping: Set<String> = []) -> (removed: Int, failed: [String])? {
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: path)) != nil { return nil }
        // 一覧が読めないのを空と読まない(0件消して緑になる)。消せなかった項目として返し、呼び手の失敗・問題の扱いに乗せる
        // 無いディレクトリは事実として空(消すものが無い)。在るのに読めないときだけ失敗
        guard fm.fileExists(atPath: path) else { return (0, []) }
        let entries: [String]
        do { entries = try fm.contentsOfDirectory(atPath: path) } catch {
            return (0, ["(the directory could not be listed: \(error.localizedDescription))"])
        }
        var removed = 0
        var failed: [String] = []
        for entry in entries where !skipping.contains(entry) {
            do { try fm.removeItem(atPath: path + "/" + entry); removed += 1 } catch { failed.append(entry) }
        }
        return (removed, failed)
    }

    /// 応答の本文(事実だけ)
    public static func summary(bundleID: String, report: Report) -> String {
        var lines = ["Wiped \(report.dataItemsRemoved) item(s) from the data container of \(bundleID) (\(report.dataContainerPath))."]
        if report.groups.isEmpty {
            lines.append("App group containers: none wiped.")
        } else {
            lines.append("App group containers wiped: \(report.groups.count) — "
                + report.groups.map { "\($0.id) (\($0.itemsRemoved) item(s))" }.joined(separator: ", ") + ".")
        }
        for problem in report.problems { lines.append("NOT done: \(problem)") }
        // group の容器は同じ group の他のプロセス(ウィジェット・拡張)が動いていれば書き戻しうる(止めたのは対象のアプリだけ)
        if report.groupsTouched > 0 {
            lines.append("NOT stopped: other members of the app groups (widgets, extensions) — if one is running, it can write"
                + " the group preferences back")
        }
        // 消したのは容器2種だけ。連絡先は端末全体のストアに残る(Simulator の Library/AddressBook。他のアプリも読むので消さない)
        lines.append("NOT touched: device-wide stores outside these containers (for example the contacts in the simulator's"
            + " Library/AddressBook, which every app shares), so data the app keeps there remains.")
        return lines.joined(separator: "\n")
    }

    /// 止める → データコンテナ → 各 group コンテナを空にし、設定のキャッシュを落とし(`SimulatorPreferencesFlush`)、権限を戻す。
    /// データコンテナの失敗は投げる(消えたと言えない)。group の列挙・消去・権限の失敗は `problems` に事実で残す
    public static func wipe(bundleID: String, udid: String) throws -> Report {
        try BridgeClient.stopOnSimulator(
            bundleID: bundleID, target: udid,
            purpose: "before clearing its data (clearing under a running app lets it write its state back)")
        let data = try Shell.run(["xcrun", "simctl", "get_app_container", udid, bundleID, "data"],
                                 timeout: InstalledAppCheck.containerQueryTimeoutSeconds)
        guard let dataOutput = data.outputIfSucceeded else {
            throw DriverError.badResponse(status: Int(data.status),
                body: "simctl get_app_container failed (is \(bundleID) installed?): \(data.tail)")
        }
        let dataPath = dataOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard dataPath.hasPrefix("/") else {
            throw DriverError.badResponse(status: 500, body: "could not resolve the data container for \(bundleID)")
        }
        // 設定のキャッシュは空にする前に cfprefsd に消させる(group の分は下で同じく。理由と順序は SimulatorPreferencesFlush 冒頭)。
        // **消させられなかった容器は空にしない**(clearAppData と同じ。空にすると消すべきドメインの手がかりが消え、次回は黙った緑)。
        // 時間切れは容器をまたいで覚え、以後の容器は撃たずに残す。symlink の容器は辿らない(emptyContents が断る)
        var preferenceProblems: [String] = []
        var timedOut = false
        /// 戻り値 = その容器を空にしてよいか
        func flushPreferences(_ container: String, label: String, always: [String]) -> Bool {
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: container)) != nil { return true }
            if timedOut {
                preferenceProblems.append("did not clear the cached preferences in \(label) (not attempted after an earlier"
                    + " timeout), so it was left as it was")
                return false
            }
            let listing = SimulatorPreferencesFlush.domainPaths(container: container, always: always)
            let outcome = SimulatorPreferencesFlush.flush(udid: udid, domainPaths: listing.domains)
            timedOut = outcome.timedOut
            for failure in outcome.failures {
                preferenceProblems.append("could not clear the cached preferences \((failure.path as NSString).lastPathComponent)"
                    + " in \(label) (\(failure.detail))")
            }
            for why in listing.refusals {
                preferenceProblems.append("did not clear the preferences of \(label) behind \(why)")
            }
            return outcome.failures.isEmpty
        }
        guard flushPreferences(dataPath, label: "the data container", always: [bundleID]) else {
            throw DriverError.badResponse(status: 500,
                body: "could not clear the cached preferences of \(bundleID), so its data container was left as it was: "
                    + preferenceProblems.prefix(3).joined(separator: "; "))
        }
        guard let dataWipe = emptyContents(of: dataPath) else {
            throw DriverError.badResponse(status: 500,
                body: "the data container of \(bundleID) is a symbolic link (\(dataPath)) — refusing to delete what it points to")
        }
        guard dataWipe.failed.isEmpty else {
            throw DriverError.badResponse(status: 500,
                body: "could not delete \(dataWipe.failed.count) item(s) in the data container of \(bundleID):"
                    + " \(dataWipe.failed.prefix(5).joined(separator: ", "))")
        }
        var report = Report(dataContainerPath: dataPath, dataItemsRemoved: dataWipe.removed)

        let listing = try Shell.run(["xcrun", "simctl", "get_app_container", udid, bundleID, "groups"],
                                    timeout: InstalledAppCheck.containerQueryTimeoutSeconds)
        if let listed = listing.outputIfSucceeded {
            let parsed = parseGroupContainers(listed)
            if parsed.unparsableLines > 0 {
                report.problems.append("\(parsed.unparsableLines) line(s) of the group container listing could not be read, so any group container on them was not wiped")
            }
            for group in parsed.groups {
                let linked = (try? FileManager.default.destinationOfSymbolicLink(atPath: group.path)) != nil
                guard flushPreferences(group.path, label: "group container \(group.id)", always: [group.id]) else {
                    report.groupsTouched += 1
                    report.problems.append("group container \(group.id) was left as it was (its cached preferences were not cleared)")
                    continue
                }
                if !linked { report.groupsTouched += 1 }
                guard let result = emptyContents(of: group.path, skipping: [containerMetadataName]) else {
                    report.problems.append("group container \(group.id) (\(group.path)) is a symbolic link — not wiped")
                    continue
                }
                if result.failed.isEmpty {
                    report.groups.append((group.id, group.path, result.removed))
                } else {
                    report.problems.append("could not delete \(result.failed.count) item(s) in group container \(group.id):"
                        + " \(result.failed.prefix(5).joined(separator: ", "))")
                }
            }
        } else {
            report.problems.append("could not list the app group containers (simctl get_app_container … groups exited"
                + " \(listing.status): \(listing.tail)) — none were wiped")
        }

        report.problems += preferenceProblems
        let privacy = try Shell.run(["xcrun", "simctl", "privacy", udid, "reset", "all", bundleID])
        if privacy.status != 0 {
            report.problems.append("simctl privacy reset failed (exit \(privacy.status): \(privacy.tail)) — permission grants remain")
        }
        return report
    }
}
