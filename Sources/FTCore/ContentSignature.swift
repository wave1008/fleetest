// ContentSignature.swift
// 木の内容署名(位置・ラベル・値・状態)。飲まれたタップの診断・スクロール探索の「動いたか」・MCP が共有する純粋関数

import Foundation

public enum ContentSignature {

    /// 木の内容署名(**位置だけでなくラベル・値も含む**)。
    ///
    /// `settledSignature` の署名とは別物なので共用しないこと —— あちらは「動いているか」を見るので
    /// frame だけ(iOS の再利用セルはラベルが振れるため入れると収束しない)。こちらは
    /// 「何か変わったか」を見るので、**レイアウトが同じでテキストだけ変わる更新**
    /// (`selected=-` → `selected=row_30` がまさにこれ)を取りこぼしてはいけない。
    /// ラベルの振れは「変わった」側に倒れる = 誤って「無変化」と言うことはない(片側の誤りしか出ない)
    static func of(_ elements: [ElementInfo]) -> String {
        var text = ""
        text.reserveCapacity(elements.count * 48)
        for element in elements {
            let frame = element.frame
            text += "\(element.type)|\(element.identifier ?? "")|\(element.label ?? "")"
            text += "|\(element.value ?? "")|\(element.enabled)|\(element.checked ?? false)"
            text += "|\(Int(saturating: frame.x)),\(Int(saturating: frame.y)),\(Int(saturating: frame.width)),\(Int(saturating: frame.height));"
        }
        return text
    }

    /// 2つの木の内容が同じか(`of`)
    public static func same(_ a: [ElementInfo], _ b: [ElementInfo]) -> Bool {
        of(a) == of(b)
    }
}
