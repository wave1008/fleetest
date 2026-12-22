import XCTest
@testable import FTBridgeClient
import FTCore

/// `AppleSimulatorWipe`: group コンテナの列挙の読み取り・中身だけ消す規律・応答の事実
final class AppleSimulatorWipeTests: XCTestCase {
    func testParsesTabAndSpaceSeparatedGroupLines() {
        let parsed = AppleSimulatorWipe.parseGroupContainers(
            "group.com.apple.Maps\t/Users/x/Library/Developer/CoreSimulator/Devices/U/data/Containers/Shared/AppGroup/A\n"
            + "group.com.apple.maps.shared /tmp/with space/B\n")
        XCTAssertEqual(parsed.groups.map(\.id), ["group.com.apple.Maps", "group.com.apple.maps.shared"])
        XCTAssertEqual(parsed.groups[1].path, "/tmp/with space/B")
        XCTAssertEqual(parsed.unparsableLines, 0)
    }

    func testNoGroupsAndGarbageLines() {
        XCTAssertTrue(AppleSimulatorWipe.parseGroupContainers("").groups.isEmpty)
        XCTAssertEqual(AppleSimulatorWipe.parseGroupContainers("\n  \n").unparsableLines, 0)
        let garbage = AppleSimulatorWipe.parseGroupContainers(
            "An error was encountered\nnopath\ngroup.a relative/path\n/abs/only\ngroup.ok\t/ok\n")
        XCTAssertEqual(garbage.groups, [AppleSimulatorWipe.GroupContainer(id: "group.ok", path: "/ok")])
        XCTAssertEqual(garbage.unparsableLines, 4)
    }

    /// 印を消すと、次の Simulator の起動で OS が容器ごと消す
    func testEmptyContentsKeepsTheDirectoryAndSkipsMetadata() throws {
        let dir = NSTemporaryDirectory() + "apple-wipe-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir + "/Library/Preferences", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: dir + "/a.txt", contents: Data())
        FileManager.default.createFile(atPath: dir + "/" + AppleSimulatorWipe.containerMetadataName, contents: Data())
        let result = AppleSimulatorWipe.emptyContents(of: dir)
        XCTAssertEqual(result?.removed, 1)
        XCTAssertEqual(result?.failed, [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir).sorted(),
                       [AppleSimulatorWipe.containerMetadataName, "Library"])
    }

    /// インストール直後に在るフォルダは残して中身だけ消す(消すと、アプリの Documents・tmp への保存が失敗する)。それ以外は丸ごと消す
    func testStandardDirectoriesAreEmptiedButKept() throws {
        let fm = FileManager.default
        let dir = NSTemporaryDirectory() + "apple-wipe-\(UUID().uuidString)"
        defer { try? fm.removeItem(atPath: dir) }
        for folder in ["Documents/sub", "tmp", "SystemData", "Library/Caches/c", "Library/Preferences", "Library/Application Support/db", "Other"] {
            try fm.createDirectory(atPath: dir + "/" + folder, withIntermediateDirectories: true)
            fm.createFile(atPath: dir + "/" + folder + "/f", contents: Data())
        }
        let result = try XCTUnwrap(AppleSimulatorWipe.emptyContents(of: dir))
        XCTAssertEqual(result.failed, [])
        // 残したフォルダと、丸ごと消した項目の中は数えない
        XCTAssertEqual(result.removed, 7)
        XCTAssertEqual(try fm.subpathsOfDirectory(atPath: dir).sorted(),
                       ["Documents", "Library", "Library/Caches", "Library/Preferences", "SystemData", "tmp"])
    }

    /// 標準のフォルダの一覧が読めないのを「空にできた」と読まない
    func testAnUnlistableStandardDirectoryIsReportedAsAFailure() throws {
        let fm = FileManager.default
        let dir = NSTemporaryDirectory() + "apple-wipe-\(UUID().uuidString)"
        try fm.createDirectory(atPath: dir + "/Documents", withIntermediateDirectories: true)
        fm.createFile(atPath: dir + "/Documents/keep", contents: Data())
        defer {
            chmod(dir + "/Documents", 0o755)
            try? fm.removeItem(atPath: dir)
        }
        XCTAssertEqual(chmod(dir + "/Documents", 0), 0)
        XCTAssertEqual(AppleSimulatorWipe.emptyContents(of: dir)?.failed, ["Documents"])
        XCTAssertEqual(chmod(dir + "/Documents", 0o755), 0)
        XCTAssertTrue(fm.fileExists(atPath: dir + "/Documents/keep"))
    }

    /// 消せずに残った項目は失敗として返す(先に消えていた項目だけを数えない)
    func testAnItemThatCouldNotBeRemovedIsReportedAsAFailure() throws {
        let fm = FileManager.default
        let dir = NSTemporaryDirectory() + "apple-wipe-\(UUID().uuidString)"
        try fm.createDirectory(atPath: dir + "/Documents", withIntermediateDirectories: true)
        fm.createFile(atPath: dir + "/Documents/keep", contents: Data())
        defer {
            chmod(dir + "/Documents", 0o755)
            try? fm.removeItem(atPath: dir)
        }
        // 項目は見えるが消せない
        XCTAssertEqual(chmod(dir + "/Documents", 0o555), 0)
        let result = try XCTUnwrap(AppleSimulatorWipe.emptyContents(of: dir))
        XCTAssertEqual(result.failed, ["Documents/keep"])
        XCTAssertEqual(result.removed, 0)
        XCTAssertEqual(chmod(dir + "/Documents", 0o755), 0)
        XCTAssertTrue(fm.fileExists(atPath: dir + "/Documents/keep"))
    }

    /// 標準のフォルダの名前でも symlink なら先へ入らず、リンクだけを消す
    func testASymbolicLinkInPlaceOfAStandardDirectoryIsRemovedNotFollowed() throws {
        let fm = FileManager.default
        let base = NSTemporaryDirectory() + "apple-wipe-\(UUID().uuidString)"
        defer { try? fm.removeItem(atPath: base) }
        try fm.createDirectory(atPath: base + "/outside", withIntermediateDirectories: true)
        fm.createFile(atPath: base + "/outside/keep", contents: Data())
        try fm.createDirectory(atPath: base + "/container", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: base + "/container/Documents", withDestinationPath: base + "/outside")
        XCTAssertEqual(AppleSimulatorWipe.emptyContents(of: base + "/container")?.failed, [])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: base + "/container"), [])
        XCTAssertTrue(fm.fileExists(atPath: base + "/outside/keep"))
    }

    /// 在るのに一覧が読めないのを「空 = 0件消して成功」と読まない
    func testUnlistableDirectoryIsReportedAsAFailureNotAsEmpty() throws {
        // 在るのに一覧が読めない(ディレクトリでない)= 失敗
        let file = NSTemporaryDirectory() + "apple-wipe-file-\(UUID().uuidString)"
        FileManager.default.createFile(atPath: file, contents: Data("x".utf8))
        defer { try? FileManager.default.removeItem(atPath: file) }
        let result = try XCTUnwrap(AppleSimulatorWipe.emptyContents(of: file))
        XCTAssertEqual(result.removed, 0)
        XCTAssertEqual(result.failed.count, 1)
        XCTAssertTrue(result.failed[0].contains("could not be listed"), result.failed[0])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file))
        // 無いディレクトリは事実として空(消すものが無い)
        let missing = NSTemporaryDirectory() + "apple-wipe-missing-\(UUID().uuidString)"
        XCTAssertEqual(AppleSimulatorWipe.emptyContents(of: missing)?.failed, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing))
    }

    /// 読めない(たどれない)容器を「無い = 空」と読まない。読むと何も消さずに成功する
    func testUnreachableDirectoryIsNotReadAsMissing() throws {
        let parent = NSTemporaryDirectory() + "apple-wipe-locked-\(UUID().uuidString)"
        let container = parent + "/container"
        try FileManager.default.createDirectory(atPath: container, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: container + "/keep", contents: Data())
        defer {
            chmod(parent, 0o755)
            try? FileManager.default.removeItem(atPath: parent)
        }
        XCTAssertEqual(chmod(parent, 0), 0)
        let result = try XCTUnwrap(AppleSimulatorWipe.emptyContents(of: container))
        XCTAssertEqual(result.failed.count, 1)
    }

    func testSymbolicLinkRootIsNotFollowed() throws {
        let base = NSTemporaryDirectory() + "apple-wipe-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: base) }
        try FileManager.default.createDirectory(atPath: base + "/real", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: base + "/real/keep", contents: Data())
        try FileManager.default.createSymbolicLink(atPath: base + "/link", withDestinationPath: base + "/real")
        XCTAssertNil(AppleSimulatorWipe.emptyContents(of: base + "/link"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: base + "/real/keep"))
    }

    func testSummaryStatesCountsAndProblemsAsFacts() {
        var report = AppleSimulatorWipe.Report(dataContainerPath: "/d", dataItemsRemoved: 3)
        report.groups = [("group.com.apple.Maps", "/g", 5)]
        let ok = AppleSimulatorWipe.summary(bundleID: "com.apple.Maps", report: report)
        XCTAssertTrue(ok.contains("3 item(s)") && ok.contains("group.com.apple.Maps (5 item(s))"), ok)
        XCTAssertFalse(ok.contains("NOT done"), ok)
        // 連絡先は容器の外(端末全体のストア)に残る。成功と言い切らない
        XCTAssertTrue(ok.contains("NOT touched: device-wide stores") && ok.contains("Library/AddressBook"), ok)
        report.problems = ["could not list the app group containers"]
        let partial = AppleSimulatorWipe.summary(bundleID: "com.apple.Maps", report: report)
        XCTAssertTrue(partial.contains("NOT done: could not list the app group containers"), partial)
    }
}

/// Apple のアプリの消去は MCP だけが呼ぶ(DSL の子プロセスは SandboxBroker が `get_app_container … groups` を許さない)
final class AppleSimulatorWipeScopeTests: XCTestCase {
    func testOnlyTheMCPServerCallsTheWipe() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources").standardized
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var callers: [String] = []
        for case let url as URL in walker where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            if text.contains("AppleSimulatorWipe.wipe(") { callers.append(url.lastPathComponent) }
        }
        XCTAssertEqual(callers, ["MCPServer+SessionTools.swift"])
    }
}
