import Foundation

// 分岐の条件(ifCanSelect / repeatWhileCanSelect)と select が「要素が無い」と答える前に、notExist と同じ材料で
// 「判定できない」か「層の裏」かを言う。判定は notExist と同じ関数(`treeIsEmptyForAbsence` / `emptyTreeAbsenceMessage` /
// `absenceBehindModalNote`)を通す = 同じ画面で DSL の判定が割れない。
extension StepExecutor {
    public struct BranchAbsenceReading: Sendable {
        /// 木が空(0 要素。Android の全画面のキーボードが窓ごと隠した形を含む)= 「無い」と言えない。失敗の文(事実+対処)
        public let undecidable: String?
        /// 層(シート・メニュー・ダイアログ)の裏で読んだ = 「無い」は裏を見ていない。notExist と同じ注記
        public let behindModal: StepNote?
    }

    /// `snapshot` = 要素が見つからなかった最後の読み。`step` はセレクタの要約と層の中の容器の判定に使う
    public func branchAbsenceReading(snapshot: SnapshotResponse, step: FlowStep) async -> BranchAbsenceReading {
        if Self.treeIsEmptyForAbsence(snapshot) {
            return BranchAbsenceReading(undecidable: Self.emptyTreeAbsenceMessage("the branch condition", step: step, last: snapshot),
                                        behindModal: nil)
        }
        return BranchAbsenceReading(undecidable: nil, behindModal: await absenceBehindModalNote(snapshot, step: step))
    }

    /// select が掴めなかった直後の1読み(select 自身の待ちは木が空の間の読み直しまで済んでいる)で上を答える。読めなければ何も言わない
    public func branchAbsenceReadingAfterSelect(step: FlowStep) async -> BranchAbsenceReading? {
        guard let snapshot = try? await driver.snapshot() else { return nil }
        return await branchAbsenceReading(snapshot: snapshot, step: step)
    }

    /// 木が空で「無い」を言えない読みか(`treeIsEmptyForAbsence` と同じ)・空の間に読み直す上限(notExist と同じ `defaultTimeout`)。
    /// 全画面のキーボードが窓ごと隠した木は閉じるまで戻らないので読み直さない
    public static func isEmptyTreeAwaitingRead(_ snapshot: SnapshotResponse) -> Bool {
        treeIsEmptyForAbsence(snapshot) && KeyboardWait.fullScreenKeyboardHidingTree(snapshot) == nil
    }
    public var emptyTreeRereadSeconds: Double { tunables.defaultTimeout }
}
