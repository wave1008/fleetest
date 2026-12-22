// LogGenerations.swift
// 起動のたびに作り直すログ(ブリッジ)の、前の回の残し方。

import Foundation

public enum LogGenerations {
    /// 残す世代の数。根拠: 失敗した起動は自動の起動し直しで数回続くので、1世代だと調べたい回のログが2回目の起動で消える。
    /// 多くしないのは総量のため(1本最大 1.3 MB × ポート数 × 世代。`RetentionPolicy.defaultLogsMaxBytes`)。
    /// 尽きたら最も古い世代を黙って捨てる(置き場の総量の上限は `RetentionSweeper` のログ分類が持つ)
    public static let kept = 3

    /// `bridge-8123.log` の n 世代前: 1 = `bridge-8123.prev.log`、2 以降 = `bridge-8123.prev2.log` …。
    /// **`.log` で終わり、`bridge-` の後がポート番号だけにならない名前を保つ**(前者は `DoctorBundle` の収集、
    /// 後者は `RetentionSweeper` が前の世代を「稼働中のログ」と扱わない条件)
    public static func url(of log: URL, generation: Int) -> URL {
        let suffix = generation <= 1 ? "" : "\(generation)"
        return log.deletingPathExtension().appendingPathExtension("prev\(suffix)")
            .appendingPathExtension(log.pathExtension)
    }

    /// 今のログを1世代前へずらす(古い世代は順に1つ後ろへ)。**空のログではずらさない** —— 起動直後に終わった回の空のファイルが、
    /// 中身のある世代を押し出す。動かせなくても投げない(ログの退避の失敗で起動を止めない)
    public static func rotate(_ log: URL) {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: log.path))?[.size] as? Int, size > 0 else { return }
        try? fm.removeItem(at: url(of: log, generation: kept))
        for generation in stride(from: kept - 1, through: 1, by: -1) {
            try? fm.moveItem(at: url(of: log, generation: generation), to: url(of: log, generation: generation + 1))
        }
        try? fm.moveItem(at: log, to: url(of: log, generation: 1))
    }
}
