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
        for element in elements { text += part(of: element) }
        return text
    }

    private static func part(of element: ElementInfo) -> String {
        let frame = element.frame
        return "\(element.type)|\(element.identifier ?? "")|\(element.label ?? "")"
            + "|\(element.value ?? "")|\(element.enabled)|\(element.checked ?? false)"
            + "|\(Int(saturating: frame.x)),\(Int(saturating: frame.y)),\(Int(saturating: frame.width)),\(Int(saturating: frame.height));"
    }

    /// 署名の短い指紋(FNV-1a 64bit の16進。プロセスをまたいで同じ値 = ログで前後を突き合わせられる)
    public static func digest(_ elements: [ElementInfo]) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in of(elements).utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }

    /// 先頭 `count` 要素の署名の断片(ログ用)
    public static func head(_ elements: [ElementInfo], count: Int) -> [String] {
        elements.prefix(count).map(part(of:))
    }

    /// 2つの木の内容が同じか(`of`)
    public static func same(_ a: [ElementInfo], _ b: [ElementInfo]) -> Bool {
        of(a) == of(b)
    }
}
