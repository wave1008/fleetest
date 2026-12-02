// SimulatorCrashReport の要約(summarize)とディレクトリ走査(findRecent)を検証する。
// findRecent は実ファイルを一時ディレクトリに書き、dir/now を注入して時刻・順序を制御する。

import XCTest
@testable import FTBridgeClient

final class SimulatorCrashReportTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ftbridge-crash-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - summarize

    func testSummarizeExtractsBundleIDAndExceptionReason() {
        let header = #"{"bundleID":"com.sutec.mobile","app_name":"SampleApp","timestamp":"2026-07-20 10:00:00"}"#
        let payload = #"{"exception":{"type":"EXC_CRASH","signal":"SIGABRT"},"termination":{"indicator":"Namespace SIGNAL, Code 6"}}"#

        let result = SimulatorCrashReport.summarize(headerLine: header, payload: payload)

        XCTAssertEqual(result?.bundleID, "com.sutec.mobile")
        XCTAssertEqual(result?.reason, "EXC_CRASH SIGABRT")
        XCTAssertFalse(result?.reason?.contains("\n") ?? true)
    }

    func testSummarizeFallsBackToTerminationWhenNoException() {
        let header = #"{"bundleID":"com.sutec.mobile"}"#
        let payload = #"{"termination":{"indicator":"Namespace SIGNAL","name":"SIGKILL"}}"#

        let result = SimulatorCrashReport.summarize(headerLine: header, payload: payload)

        XCTAssertEqual(result?.bundleID, "com.sutec.mobile")
        XCTAssertEqual(result?.reason, "Namespace SIGNAL SIGKILL")
    }

    // dyld 即死(例: ランタイム共有キャッシュ破損)は exception が EXC_CRASH SIGABRT にしか
    // ならず、読めなかった dylib と理由は termination(namespace=DYLD)の reasons にだけ出る。
    // 受け手報告 2026-08-24: この欄を落とすと「did not respond in time」の一次原因が消える
    func testSummarizeAppendsDyldTerminationDetail() {
        let header = #"{"bundleID":"com.sutec.mobile"}"#
        let payload = #"{"exception":{"type":"EXC_CRASH","signal":"SIGABRT"},"termination":{"namespace":"DYLD","indicator":"Library missing","reasons":["Library not loaded: /usr/lib/libSystem.B.dylib","Reason: no dyld cache"]}}"#

        let result = SimulatorCrashReport.summarize(headerLine: header, payload: payload)

        XCTAssertEqual(result?.reason,
            "EXC_CRASH SIGABRT / DYLD Library missing:"
            + " Library not loaded: /usr/lib/libSystem.B.dylib; Reason: no dyld cache")
    }

    // 通常のクラッシュ(namespace が DYLD でなく reasons も無い)では従来の文言を変えない
    func testSummarizeKeepsPlainExceptionReasonWithoutDyld() {
        let header = #"{"bundleID":"com.sutec.mobile"}"#
        let payload = #"{"exception":{"type":"EXC_CRASH","signal":"SIGABRT"},"termination":{"namespace":"SIGNAL","indicator":"Namespace SIGNAL, Code 6"}}"#

        let result = SimulatorCrashReport.summarize(headerLine: header, payload: payload)

        XCTAssertEqual(result?.reason, "EXC_CRASH SIGABRT")
    }

    func testSummarizeReturnsNilForMalformedHeader() {
        let result = SimulatorCrashReport.summarize(headerLine: "not json", payload: #"{"exception":{"type":"EXC_CRASH"}}"#)
        XCTAssertNil(result)
    }

    func testSummarizeReturnsNilForMalformedPayload() {
        let result = SimulatorCrashReport.summarize(headerLine: #"{"bundleID":"com.sutec.mobile"}"#, payload: "not json")
        XCTAssertNil(result)
    }

    // MARK: - summarizeTextFormat(旧テキスト形式 .ips フォールバック)

    func testSummarizeTextFormatExtractsBundleIDAndReason() {
        let text = """
        Incident Identifier: 12345
        Identifier:            com.sutec.mobile
        Version:               1.0
        Exception Type:  EXC_BAD_ACCESS (SIGSEGV)
        Exception Codes: KERN_INVALID_ADDRESS at 0x0
        Termination Reason: Namespace SIGNAL, Code 11 Segmentation fault
        """

        let result = SimulatorCrashReport.summarizeTextFormat(text)

        XCTAssertEqual(result?.bundleID, "com.sutec.mobile")
        XCTAssertEqual(result?.reason, "EXC_BAD_ACCESS (SIGSEGV) / Namespace SIGNAL, Code 11 Segmentation fault")
    }

    func testSummarizeTextFormatWithoutTerminationReasonStillExtractsException() {
        let text = """
        Identifier:            com.sutec.mobile
        Exception Type:  EXC_CRASH (SIGABRT)
        """

        let result = SimulatorCrashReport.summarizeTextFormat(text)

        XCTAssertEqual(result?.bundleID, "com.sutec.mobile")
        XCTAssertEqual(result?.reason, "EXC_CRASH (SIGABRT)")
    }

    func testSummarizeTextFormatReturnsNilWhenNeitherLabelPresent() {
        let text = """
        Hardware Model:      iPhone14,2
        OS Version:          iPhone OS 17.0
        """

        let result = SimulatorCrashReport.summarizeTextFormat(text)

        XCTAssertNil(result)
    }

    // MARK: - findRecent

    // temporaryDirectory は /var/folders/…、contentsOfDirectory が返す URL は /private/var/… に
    // 解決される(/var→/private/var の symlink)。両辺を解決して比較する。
    private func resolved(_ path: String?) -> String? {
        path.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
    }

    /// `device`: 実物の .ips(macOS 27・シミュレータのアプリを SIGSEGV で落として採取)と同じ形で
    /// coalitionName / procPath を書く。`procPathOnly` は coalitionName を欠いた形
    private func writeIPS(name: String, bundleID: String, mtime: Date,
                          device: String? = nil, procPathOnly: Bool = false,
                          captureTime: String? = nil) throws -> URL {
        let header = #"{"bundleID":"\#(bundleID)","app_name":"SampleApp"}"#
        var fields = [#""exception" : {"type":"EXC_CRASH","signal":"SIGABRT"}"#]
        if let captureTime { fields.append(#""captureTime" : "\#(captureTime)""#) }
        if let device {
            fields.append(#""procPath" : "\/Users\/USER\/Library\/Developer\/CoreSimulator\/Devices\/\#(device)\/data\/Containers\/Bundle\/Application\/89E82350-5D56-4D3F-B9B3-2D33677A45F0\/SampleApp.app\/SampleApp""#)
            if !procPathOnly {
                fields.append(#""coalitionName" : "com.apple.CoreSimulator.SimDevice.\#(device)""#)
            }
        }
        let payload = "{\n  " + fields.joined(separator: ",\n  ") + "\n}"
        let url = dir.appendingPathComponent(name)
        try "\(header)\n\(payload)".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: url.path)
        return url
    }

    func testFindRecentMatchesByBundleID() throws {
        let now = Date()
        let target = try writeIPS(name: "a.ips", bundleID: "com.sutec.mobile", mtime: now)
        _ = try writeIPS(name: "b.ips", bundleID: "com.other.app", mtime: now)

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, dir: dir, now: now)

        XCTAssertEqual(resolved(hit?.path), resolved(target.path))
        XCTAssertEqual(hit?.reason, "EXC_CRASH SIGABRT")
    }

    func testFindRecentExcludesFilesOutsideWindow() throws {
        let now = Date()
        _ = try writeIPS(name: "old.ips", bundleID: "com.sutec.mobile", mtime: now.addingTimeInterval(-300))

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, within: 120, dir: dir, now: now)

        XCTAssertNil(hit)
    }

    func testFindRecentReturnsNewestWhenMultipleMatch() throws {
        let now = Date()
        _ = try writeIPS(name: "older.ips", bundleID: "com.sutec.mobile", mtime: now.addingTimeInterval(-60))
        let newest = try writeIPS(name: "newer.ips", bundleID: "com.sutec.mobile", mtime: now.addingTimeInterval(-1))

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, dir: dir, now: now)

        XCTAssertEqual(resolved(hit?.path), resolved(newest.path))
    }

    /// 保持上限に達した macOS は最古の .ips の mtime だけを進める。中身の時刻が窓の外なら指さない
    func testFindRecentIgnoresReportWhoseCaptureTimeIsOutsideWindowEvenIfMtimeIsFresh() throws {
        let now = Date()
        _ = try writeIPS(name: "old.ips", bundleID: "com.sutec.mobile", mtime: now,
                         captureTime: "2026-11-01 13:10:17.4421 +0900")
        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, within: 120,
                                                  dir: dir, now: now)
        XCTAssertNil(hit)
    }

    func testFindRecentAcceptsReportWhoseCaptureTimeIsInsideWindow() throws {
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSS Z"
        let target = try writeIPS(name: "new.ips", bundleID: "com.sutec.mobile", mtime: now,
                                  captureTime: formatter.string(from: now.addingTimeInterval(-3)))
        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, within: 120,
                                                  dir: dir, now: now)
        XCTAssertEqual(resolved(hit?.path), resolved(target.path))
    }

    /// 上限の上書き(mtime だけ新しい・中身は古い)は findRecent が捨て、findRewrittenInPlace だけが指す
    func testFindRewrittenInPlaceReturnsTheStaleContentReportWithFreshMtime() throws {
        let now = Date()
        let old = try writeIPS(name: "old.ips", bundleID: "com.sutec.mobile", mtime: now,
                               captureTime: "2026-11-01 13:10:17.4421 +0900")
        XCTAssertNil(SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, within: 120,
                                                     dir: dir, now: now))
        let path = SimulatorCrashReport.findRewrittenInPlace(bundleID: "com.sutec.mobile", within: 120,
                                                             dir: dir, now: now)
        XCTAssertEqual(resolved(path), resolved(old.path))
    }

    func testFindRewrittenInPlaceIgnoresGenuinelyNewOtherAppAndUnreadableTimeReports() throws {
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSS Z"
        _ = try writeIPS(name: "new.ips", bundleID: "com.sutec.mobile", mtime: now,
                         captureTime: formatter.string(from: now.addingTimeInterval(-3)))
        _ = try writeIPS(name: "other.ips", bundleID: "com.other.app", mtime: now,
                         captureTime: "2026-11-01 13:10:17.4421 +0900")
        _ = try writeIPS(name: "notime.ips", bundleID: "com.sutec.mobile", mtime: now)
        XCTAssertNil(SimulatorCrashReport.findRewrittenInPlace(bundleID: "com.sutec.mobile", within: 120,
                                                               dir: dir, now: now))
    }

    func testFindRecentReturnsNilForNonMatchingBundleID() throws {
        let now = Date()
        _ = try writeIPS(name: "a.ips", bundleID: "com.other.app", mtime: now)

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, dir: dir, now: now)

        XCTAssertNil(hit)
    }

    // MARK: - デバイスで絞る(同じアプリを並行で回すと別デバイスの .ips が同じ窓に入る)

    private let deviceA = "0B7E3ADA-B0E7-4A5B-99A7-B29091AE547A"
    private let deviceB = "257324AF-D10D-42DE-AD7D-ADB682E8365F"

    func testFindRecentWithUDIDSkipsNewerReportFromAnotherDevice() throws {
        let now = Date()
        let own = try writeIPS(name: "own.ips", bundleID: "com.sutec.mobile",
                               mtime: now.addingTimeInterval(-5), device: deviceA)
        _ = try writeIPS(name: "other.ips", bundleID: "com.sutec.mobile",
                         mtime: now.addingTimeInterval(-1), device: deviceB)

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: deviceA,
                                                  dir: dir, now: now)

        XCTAssertEqual(resolved(hit?.path), resolved(own.path))
    }

    func testFindRecentWithUDIDReturnsNilWhenOnlyAnotherDeviceCrashed() throws {
        let now = Date()
        _ = try writeIPS(name: "other.ips", bundleID: "com.sutec.mobile", mtime: now, device: deviceB)

        XCTAssertNil(SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: deviceA,
                                                     dir: dir, now: now))
    }

    func testFindRecentWithUDIDDoesNotAttributeReportWithoutDevice() throws {
        let now = Date()
        _ = try writeIPS(name: "unknown.ips", bundleID: "com.sutec.mobile", mtime: now)

        XCTAssertNil(SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: deviceA,
                                                     dir: dir, now: now))
    }

    func testFindRecentWithoutUDIDAcceptsAnyDevice() throws {
        let now = Date()
        let other = try writeIPS(name: "other.ips", bundleID: "com.sutec.mobile", mtime: now, device: deviceB)

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: nil, dir: dir, now: now)

        XCTAssertEqual(resolved(hit?.path), resolved(other.path))
    }

    func testFindRecentWithUDIDMatchesCaseInsensitively() throws {
        let now = Date()
        let own = try writeIPS(name: "own.ips", bundleID: "com.sutec.mobile", mtime: now, device: deviceA)

        let hit = SimulatorCrashReport.findRecent(bundleID: "com.sutec.mobile", udid: deviceA.lowercased(),
                                                  dir: dir, now: now)

        XCTAssertEqual(resolved(hit?.path), resolved(own.path))
    }

    func testDeviceUDIDReadsEscapedProcPathWhenCoalitionIsMissing() throws {
        let url = try writeIPS(name: "p.ips", bundleID: "com.sutec.mobile", mtime: Date(),
                               device: deviceB, procPathOnly: true)
        let content = try String(contentsOf: url, encoding: .utf8)

        XCTAssertEqual(SimulatorCrashReport.deviceUDID(inReport: content), deviceB)
    }

    func testDeviceUDIDReadsTextFormatCoalitionLine() {
        let text = """
        Identifier:            com.sutec.mobile
        Coalition:             com.apple.CoreSimulator.SimDevice.\(deviceA) [1234]
        """

        XCTAssertEqual(SimulatorCrashReport.deviceUDID(inReport: text), deviceA)
    }

    // MARK: - systemCrashes / systemCrashNotice

    /// 実物の SpringBoard / InputUI の .ips(macOS 27.2・iPhone Duo の開閉の後)と同じ形: ヘッダに bundleID と timestamp、本体に coalitionName
    private func writeSystemIPS(name: String, bundleID: String?, timestamp: String, device: String) throws {
        let id = bundleID.map { #","bundleID":"\#($0)""# } ?? ""
        let header = #"{"app_name":"X","timestamp":"\#(timestamp)"\#(id),"bug_type":"309"}"#
        let payload = #"{"coalitionName" : "com.apple.CoreSimulator.SimDevice.\#(device)","exception":{"type":"EXC_BREAKPOINT"}}"#
        try "\(header)\n\(payload)".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testSystemCrashesCountsOnlyThisDevicesSpringBoardAndInputUISinceTheStart() throws {
        let since = try XCTUnwrap(SimulatorCrashReport.reportTime(inReport: #"{"timestamp":"2026-11-13 10:44:00.00 +0900"}"#))
        try writeSystemIPS(name: "SpringBoard-a.ips", bundleID: "com.apple.springboard", timestamp: "2026-11-13 10:44:07.00 +0900", device: deviceA)
        try writeSystemIPS(name: "InputUI-a.ips", bundleID: "com.apple.InputUI", timestamp: "2026-11-13 10:44:23.00 +0900", device: deviceA)
        try writeSystemIPS(name: "SpringBoard-b.ips", bundleID: "com.apple.springboard", timestamp: "2026-11-13 10:44:24.00 +0900", device: deviceA)
        // 開始より前・別のデバイス・対象外のプロセス
        try writeSystemIPS(name: "SpringBoard-old.ips", bundleID: "com.apple.springboard", timestamp: "2026-11-13 10:43:59.00 +0900", device: deviceA)
        try writeSystemIPS(name: "InputUI-other.ips", bundleID: "com.apple.InputUI", timestamp: "2026-11-13 10:44:30.00 +0900", device: deviceB)
        try writeSystemIPS(name: "chronod-a.ips", bundleID: nil, timestamp: "2026-11-13 10:44:23.00 +0900", device: deviceA)

        let crashes = SimulatorCrashReport.systemCrashes(udid: deviceA.lowercased(), since: since, dir: dir)

        XCTAssertEqual(crashes.map(\.name), ["SpringBoard", "InputUI", "SpringBoard"])
        let notice = try XCTUnwrap(SimulatorCrashReport.systemCrashNotice(crashes, timeZone: TimeZone(identifier: "Asia/Tokyo")!))
        XCTAssertTrue(notice.contains("SpringBoard 2 times (the app goes to the background while it restarts)"), notice)
        XCTAssertTrue(notice.contains("InputUI 1 time (no keyboard is on screen while it restarts)"), notice)
        XCTAssertTrue(notice.contains("from 10:44:07 to 10:44:24"), notice)
        XCTAssertTrue(notice.hasSuffix("SpringBoard-b.ips)"), notice)
    }

    /// testmanagerd の .ips はヘッダに bundleID を持たない(実物: macOS 27.2・iPhone Duo を開いた直後)= app_name で照合する。
    /// 名前だけ同じで app_name の違う報告・別のデバイスは数えない
    func testSystemCrashesCountsTestmanagerdByAppNameWithoutBundleID() throws {
        let since = try XCTUnwrap(SimulatorCrashReport.reportTime(inReport: #"{"timestamp":"2026-12-02 14:54:00.00 +0900"}"#))
        func write(_ name: String, appName: String, device: String) throws {
            let header = #"{"app_name":"\#(appName)","timestamp":"2026-12-02 14:54:58.00 +0900","bug_type":"309","name":"\#(appName)"}"#
            let payload = #"{"procPath":"\/Volumes\/VOLUME\/*\/testmanagerd","coalitionName" : "com.apple.CoreSimulator.SimDevice.\#(device)"}"#
            try "\(header)\n\(payload)".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try write("testmanagerd-2026-12-02-145458.ips", appName: "testmanagerd", device: deviceA)
        try write("testmanagerd-other.ips", appName: "testmanagerd", device: deviceB)
        try write("testmanagerd-renamed.ips", appName: "X", device: deviceA)

        let crashes = SimulatorCrashReport.systemCrashes(udid: deviceA, since: since, dir: dir)

        XCTAssertEqual(crashes.map(\.name), ["testmanagerd"])
        let notice = try XCTUnwrap(SimulatorCrashReport.systemCrashNotice(crashes, timeZone: TimeZone(identifier: "Asia/Tokyo")!))
        XCTAssertTrue(notice.contains("testmanagerd 1 time (the XCUITest runner loses its test session"), notice)
    }

    func testSystemCrashNoticeIsNilWithoutCrashes() {
        XCTAssertNil(SimulatorCrashReport.systemCrashNotice([]))
    }
}
