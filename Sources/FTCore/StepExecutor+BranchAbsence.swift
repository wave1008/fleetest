import Foundation

// 分岐の条件(ifCanSelect / repeatWhileCanSelect)と select が「要素が無い」と答える前に、notExist と同じ材料で
// 「判定できない」か「層の裏」かを言う。判定は notExist と同じ関数(`EmptyTreeAbsence.isEmpty` / `emptyTreeAbsenceMessage` /
// `absenceBehindModalNote`)を通す = 同じ画面で DSL の判定が割れない。
extension StepExecutor {
    /// select の失敗文「cannot decide <subject>」の語(文言は呼び手ごと)
    private static let selectAbsenceSubject = "whether the element exists"

    public struct BranchAbsenceReading: Sendable {
        /// 木が空(0 要素。Android の全画面のキーボードが窓ごと隠した形を含む)= 「無い」と言えない。失敗の文(事実+対処)
        public let undecidable: String?
        /// 層(シート・メニュー・ダイアログ)の裏で読んだ = 「無い」は裏を見ていない。notExist と同じ注記
        public let behindModal: StepNote?
    }

    /// `snapshot` = 要素が見つからなかった最後の読み。`step` はセレクタの要約と層の中の容器の判定に使う。
    /// `subject` = 失敗文の「cannot decide <subject>」に入る呼び手ごとの語(判定は共有・文言は呼び手ごと。既定値は置かない)
    public func branchAbsenceReading(snapshot: SnapshotResponse, step: FlowStep, subject: String) async -> BranchAbsenceReading {
        if EmptyTreeAbsence.isEmpty(snapshot) {
            return BranchAbsenceReading(undecidable: Self.emptyTreeAbsenceMessage(subject, step: step, last: snapshot,
                                                                                inFront: await xcuitestTreeInFrontOfEmptyTree(snapshot)),
                                        behindModal: nil)
        }
        // 呼び手は天井で撮り直してから渡す。それでも打ち切られた木は「無い」と言えない(notExist と同じ)
        if snapshot.truncatedCount > 0 {
            return BranchAbsenceReading(undecidable: Self.undecidableTruncationMessage(
                subject, step: step, evidence: Self.ceilingTruncationEvidence(snapshot)), behindModal: nil)
        }
        return BranchAbsenceReading(undecidable: nil, behindModal: await absenceBehindModalNote(snapshot, step: step))
    }

    /// select が掴めなかった直後の1読み(select 自身の待ちは木が空の間の読み直しまで済んでいる)で上を答える。読めなければ何も言わない
    public func branchAbsenceReadingAfterSelect(step: FlowStep) async -> BranchAbsenceReading? {
        // スコープの照会(DR-199)が吹き出しだけの XCUITest の木を読んだ select(送りの探索を含む)は、その木で答える:
        // in-app の木を読み直すと吹き出しが出ず「無い」と結論する
        if let popover = keypadPopoverTreeThisStep {
            return await branchAbsenceReading(snapshot: popover, step: step, subject: Self.selectAbsenceSubject)
        }
        guard let first = try? await driver.snapshot(),
              let snapshot = try? await untruncated(first, bypassingCache: false) else { return nil }
        return await branchAbsenceReading(snapshot: snapshot, step: step, subject: Self.selectAbsenceSubject)
    }

    /// 空の間に読み直す上限(notExist と同じ `defaultTimeout`)。判定は `EmptyTreeAbsence.isAwaitingRead`
    public var emptyTreeRereadSeconds: Double { tunables.defaultTimeout }
}
