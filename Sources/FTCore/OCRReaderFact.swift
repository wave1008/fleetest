// OCRReaderFact.swift
// OCR が何も読めなかった回の「読み手の側の事実」(死・取り合い)。type の読み返し・リンク文字の tap・clearInput の消え残りの確かめが共有する

import Foundation

enum OCRReaderFact {
    /// 確かめたのは「このプロセスの OCR が今、既知の文字の絵も読めなかった」だけ —— 機械全体の死とは言わない
    /// (同じ時刻に別のプロセスの OCR が読めていた例がある。一時的な失敗のこともある)
    static let dead = "OCR read nothing from a built-in image with known text either, just now"
        + " (the reader itself failed at that moment)"
    static let contended = "another OCR check was holding this Mac's OCR check lock at that moment (two OCR runs that overlap"
        + " can leave one reading nothing), so the reader could not be checked"

    /// OCR が何も読めなかった回の読み手の事実。nil = 読み手は働いている(読めなかったのは絵の側)。
    /// 死・取り合いのどちらも呼び手は「判定できない」へ倒す(描かれていないと読まない・撃ち直さない)
    static func unusable() async -> String? {
        switch await RegionText.readerCheckWithoutOverlap() {
        case .alive: return nil
        case .dead: return dead
        case .contended: return contended
        }
    }
}
