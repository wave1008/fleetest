// 覆いの相手を名指してよいか(DR-230)。名指す文言を出す出口(注記・失敗の文言・失敗後の案内・見本保存の断り・残像の警告)だけが
// 呼ぶ。判定(幾何・疑い・FM へ回す門)と撃ち方には使わない。

import Foundation

public enum OccluderNaming {
    /// 名指してよいか。偽は Android で、アプリが `.flutter` と分かっていて、かつ `inOverlayWindow` が同じ組だけ。
    /// - Android の Flutter は z が木の順で塗り順ではない(DR-230)ので、同じウィンドウの中の「手前」は根拠にならない。
    /// - `.compose` は「Compose を含む」の意味で View/XML のアプリも入るので含めない。
    /// - 別ウィンドウの組はウィンドウの順位が z に入る = 本物の塗り順なので名指す(`inOverlayWindow` は true のときだけ届く欄)。
    /// - 両方にブリッジの申告(renderer)があれば申告で決める(アプリの答えへ落とさない): 偽は両方 `virtual` で `renderHost` が
    ///   同じ(同じ仮想の土台の中どうし)ときだけ。`renderHost` が片方でも欠ければ申告の無い組として下のアプリの枝へ。
    public static func mayName(occluder: ElementInfo, target: ElementInfo,
                               isAndroid: Bool, framework: AppUIFramework?) -> Bool {
        if isAndroid, let o = occluder.renderer, let t = target.renderer {
            if o == "virtual", t == "virtual", let oh = occluder.renderHost, let th = target.renderHost {
                return oh != th
            }
            if !(o == "virtual" && t == "virtual") { return true }
        }
        return !(isAndroid && framework == .flutter
          && ((occluder.inOverlayWindow == true) == (target.inOverlayWindow == true)))
    }
}

/// 出口へ渡す「名指し」の材料(OS とアプリの答え・アプリの VM サービスの塗り順)。**既定値を置かない** —— 呼び忘れをコンパイルで止める。
public struct OccluderNamingContext: Equatable, Sendable {
    public let isAndroid: Bool
    public let framework: AppUIFramework?
    /// `OccluderNaming.mayName` が偽の組だけに効く塗り順(DR-235)。nil = 取っていない・取れなかった(DR-230 のまま)
    public let paintRanks: PaintRankAnswer?
    /// 常に名指す。`advisoryKind` を撃ち方(`overlayCoveringForUncover` 等)に使う呼び手と、名指しを抑える理由が無い呼び手用
    public static let alwaysName = OccluderNamingContext(isAndroid: false, framework: nil, paintRanks: nil)

    public init(isAndroid: Bool, framework: AppUIFramework?, paintRanks: PaintRankAnswer?) {
        self.isAndroid = isAndroid
        self.framework = framework
        self.paintRanks = paintRanks
    }

    /// OS だけ差し替えた文脈(アプリの答えと塗り順は保つ)
    public func withOS(isAndroid: Bool) -> OccluderNamingContext {
        OccluderNamingContext(isAndroid: isAndroid, framework: framework, paintRanks: paintRanks)
    }

    /// 今の規則(`OccluderNaming.mayName`)が偽の組は、塗り順が「覆いが手前」と答えたときだけ名指す。
    /// ただし同じ段落の折り返した片(`coverIsWrappedTextOfSameRun`。対象の前後を問わない)は名指さない: 段落は字の位置で当たりを決めるので
    /// 折り返した片の外接矩形は覆いではない(塗り順の条件を足さない = 前の片は奥と答えられ、答えの無い候補の側で拾い直す)
    public func mayName(_ occluder: ElementInfo, _ target: ElementInfo) -> Bool {
        if OccluderNaming.mayName(occluder: occluder, target: target, isAndroid: isAndroid, framework: framework) { return true }
        if paintRanks?.coverIsWrappedTextOfSameRun(occluder, of: target) == true { return false }
        return paintRanks?.inFront(occluder, of: target) == true
    }

    /// 覆いが対象より手前だと言える材料があるか(本物の塗り順・塗り順の答え)。偽の組は木の順で推しただけなので、
    /// 文言は「枠が重なる」までにする。**文言にだけ使う**(疑いの判定は変えない)
    public func knowsFront(_ occluder: ElementInfo, _ target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        if paintRanks?.inFront(occluder, of: target) == true { return true }
        if PaintOrder.isReal(in: elements, isAndroid: isAndroid, framework: framework) { return true }
        if PaintOrder.isRealForPair(occluder, target) { return true }
        // Android の別ウィンドウの組はウィンドウの順位が z に入る(`OccluderNaming.mayName` の doc)
        return isAndroid && occluder.z != nil && target.z != nil
            && (occluder.inOverlayWindow == true) != (target.inOverlayWindow == true)
    }

    /// 今の規則では名指せない組で、塗り順が「覆いは対象より奥」と答えた・覆いは同じ段落の折り返した片だと答えた(2行の
    /// 外接矩形が中心を含むだけ)= 覆いの疑い自体が当たらない(注意も出さない。範囲を狭める向き)
    public func answeredBehind(_ occluder: ElementInfo, _ target: ElementInfo) -> Bool {
        guard !OccluderNaming.mayName(occluder: occluder, target: target, isAndroid: isAndroid, framework: framework) else { return false }
        if paintRanks?.coverIsWrappedTextOfSameRun(occluder, of: target) == true { return true }
        return paintRanks?.inFront(occluder, of: target) == false
    }

    /// 木の順で選んだ覆い `cover` を、塗り順の答えで見直す(DR-235)。`candidates` = 呼び手の判定が同じ点・枠に重なると数えた相手の全部
    /// (木の順で選ぶ前の集合)。`cover` が奥と答えられた組・同じ段落の折り返した片の組だけ見直す(それ以外は `cover` のまま):
    /// 手前と答えられた候補(同じ段落の折り返した片を除く = 外した `cover` と同じ形の片を拾い直さない)があればその最前面(名指せる)/ 答えの無い候補が残れば木の順でその最前面(今の規則のまま = 注意)/
    /// 全部が奥と答えられたら nil(疑いごと外す)。**`cover` 1つの答えで外すと、木の順で選ばれなかった本当の覆いを黙って素通しする**
    /// (Flutter の木の順は塗り順ではない = 選ばれた1つが奥でも、同じ点に手前の別の要素がありうる)
    public func reconsideredCover(_ cover: ElementInfo, target: ElementInfo,
                                  candidates: @autoclosure () -> [ElementInfo]) -> ElementInfo? {
        guard answeredBehind(cover, target), let ranks = paintRanks else { return cover }
        let others = candidates().filter { $0.ref != cover.ref && $0.ref != target.ref }
        // 今の規則で名指せる候補(別ウィンドウ・別の描画の層)は木の手前がそのまま塗り順 = 塗り順の答えより先に覆いと数える
        if let nameable = others.filter({
            OccluderNaming.mayName(occluder: $0, target: target, isAndroid: isAndroid, framework: framework)
        }).max(by: { PaintOrder.drawnAbove($1, $0) }) { return nameable }
        let inFront = others.filter { ranks.inFront($0, of: target) == true && !ranks.coverIsWrappedTextOfSameRun($0, of: target) }
        if let front = inFront.max(by: { (ranks.ranks[$0.ref] ?? 0) < (ranks.ranks[$1.ref] ?? 0) }) { return front }
        return others.filter { ranks.inFront($0, of: target) == nil && !ranks.coverIsWrappedTextOfSameRun($0, of: target) }
            .max { PaintOrder.drawnAbove($1, $0) }
    }
}

public enum DescriptionHoldsDrawnText {
    /// 描いた文字を説明(contentDescription)に入れる作りか。nil = 分からない。
    /// 申告(renderer)が `view` / `compose` なら false(描いた文字は説明に入れない)。`web` / `virtual` / 無しはアプリの答え。
    public static func answer(element: ElementInfo, framework: AppUIFramework?) -> Bool? {
        if element.renderer == "view" || element.renderer == "compose" { return false }
        guard let framework else { return nil }
        return framework == .flutter
    }
}

/// ブリッジの申告(`ElementInfo.renderer`)を読む側の述語。
public enum ElementRenderer {
    /// 木のどれかが Compose の要素か(申告があるときだけ true。申告が無ければ false = 分からない)
    public static func containsCompose(_ elements: [ElementInfo]) -> Bool {
        elements.contains { $0.renderer == "compose" }
    }
}
