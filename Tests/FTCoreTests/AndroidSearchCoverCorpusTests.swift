// 探索の始めの覆いの控え(`ScrollStartCover.coverUnderSearchStart` = 注記の `coveringScrim` より緩い)が、固定コーパスの実アプリの木で立たないこと。
// 破ると: 控えた要素が払いの後に消えたと読み、裏の一覧を送るだけの探索を「覆いが消えた」で止める(誤った赤)
import XCTest
@testable import FTCore

final class AndroidSearchCoverCorpusTests: XCTestCase {
    func testRealAppCorpusRecordsNoCoverUnderTheSearchStart() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 40, "コーパスに届いていない")
        var fired: [String] = []
        for file in files {
            let snap = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            for finger in [FTSwipeDirection.up, .down, .left, .right] {
                let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: .search, screen: snap.screen)
                if let cover = ScrollStartCover.coverUnderSearchStart(in: snap, at: start, vertical: finger == .up || finger == .down) {
                    fired.append("\(file.lastPathComponent) \(finger): \(cover.traceText)")
                }
                if let element = ScrollStartCover.dismissibleBehindVoidStart(in: snap, at: start) {
                    fired.append("\(file.lastPathComponent) \(finger): void+dismissible \(TapTargetGeometry.describe(element))")
                }
            }
        }
        // 基準 0 件(コーパスに前面の暗幕・シートの木は無い)。増えたら1件ずつ見てから変える
        XCTAssertEqual(fired, [], fired.joined(separator: "\n"))
    }
}
