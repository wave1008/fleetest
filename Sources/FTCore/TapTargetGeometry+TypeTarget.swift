// TapTargetGeometry+TypeTarget.swift
// TapTargetGeometry の「type の宛先」(入力欄でないものへ打つ警告・焦点・chrome 帯)と、覆いを外す送り(uncover)・固定帯(pinned band)の判定。ホスト専用で、ブリッジのソース集合には入れない。

import Foundation

extension TapTargetGeometry {

    // MARK: - type の宛先

    /// **ブリッジのソース集合には置かない**(TypeReadback.swift はランナーが
    /// コンパイルするので、ホスト専用の関数を足すと dylib に無駄が入り指紋ゲートが鳴る)
    /// **入力欄でないものへ打とうとしている**ときの警告(内側の入力欄を名指しする)。
    ///
    /// 実測(iOS ヘルスケアの初期設定・Simulator): 行は
    /// `clickable id=…HeightEntry` が「姓/名/身長…」のラベルと入力欄を包む形で、**id を持つのは
    /// 包み側だけ**(欄は無ラベル・プレースホルダが5つとも "オプション")。素直に
    /// `type '#…HeightEntry' '170'` と書くと **ok が返るのに欄の値は "168 cm"** になった ——
    /// 行タップでホイールピッカーが開き、要求した文字とは無関係な値が確定していた。
    ///
    /// **検証が両側とも空になる**のが原因: ホスト側の読み返しは
    /// 「`!verifiesTypedText` かつ対象が入力型」でしか走らず(StepExecutor)、xcuitest は
    /// 自前検証を名乗るので前段で外れる。そのランナーの検証も、値を持たない包み要素に対しては
    /// 何とも突き合わせられない。
    ///
    /// **内側に入力欄がちょうど1つあるときだけ**言う(0個 = そもそも入力欄でない可能性が高く、
    /// Compose のように型が `clickable` で報告される本物の欄を誤って責める。2個以上 = どれを
    /// 指すべきか言えない)。**警告であって拒否ではない** —— 包みへ打って通っている既存の
    /// 書き方を壊さない
    public static func nonInputTypeTargetNote(_ target: ElementInfo,
                                          in elements: [ElementInfo]) -> String? {
        guard !TypeReadback.isTextInput(target) else { return nil }
        guard let index = elements.firstIndex(where: { $0.ref == target.ref }) else { return nil }
        var inner: [ElementInfo] = []
        var cursor = elements.index(after: index)
        while cursor < elements.endIndex, elements[cursor].depth > target.depth {
            if TypeReadback.isTextInput(elements[cursor]) { inner.append(elements[cursor]) }
            cursor = elements.index(after: cursor)
        }
        guard inner.count == 1, let field = inner.first else { return nil }
        // **書ける形で名指しする**(実画面で判明): 内側の欄は無ラベル・無 id の
        // ことが多く、素の `describe` だと "textField" としか言えない —— 同型が5つ並ぶ画面では
        // 選べないので助言にならない。包み側の id があればスコープ記法、無ければ ref を出す。
        // **id の記法エスケープは `FTSelector.serialize` に委ねる** —— 手で
        // `"#\(id)"` と組み立てると、id が(稀だが)`*` で始まる/終わるとき `#` 短縮形は
        // ワイルドカードに化ける(`FTSelector.idToken` の規約)。唯一の正しい変換元を通す
        let how: String
        if let id = target.identifier, !id.isEmpty {
            how = "\(FTSelector.serialize(FlowLocator(id: id))) >> .\(field.type)"
        } else {
            how = "ref \(field.ref)"
        }
        return "the target is \(EnglishArticle.indefinite(target.type)), not a text field — typing into a container relies"
            + " on focus landing on the field inside it, which is not guaranteed (the value can"
            + " end up something you did not type). Target the field itself: \(how)"
    }

    /// type / clear の対象の判定(DSL の `nonTextInputPreflightRefusal`・MCP の ft_type / ft_clear_input が共有。
    /// 文言と「どこまで断るか」は呼び手ごと)。入力欄でないものへ撃つと、ドライバはまず対象をタップしてから入力する =
    /// ボタンなら押してしまい、in-app では焦点のある**別の**欄へ入って黙って通る。容器(内側に入力欄がちょうど1つ)は警告して撃つ。
    /// `positively`: 型だけで入力欄でないと言い切れる(`TypeReadback.positivelyNonTextInputTypes` = ボタン等)。
    /// false は `clickable` 等 —— 自前描画の本物の欄がこの型で来ることがあるので、DSL は撃ち、MCP は断る
    public enum TypeTargetVerdict: Equatable, Sendable {
        case textInput
        /// `note` nil = 欄が包みと同じ枠で重なる(Flutter の `other#id`)。撃つ先は欄そのものなので警告は要らない
        case containerWithOneField(note: String?)
        case notATextField(positively: Bool)
    }

    public static func typeTargetVerdict(_ target: ElementInfo, in elements: [ElementInfo]) -> TypeTargetVerdict {
        if TypeReadback.isTextInput(target) { return .textInput }
        if let note = nonInputTypeTargetNote(target, in: elements) { return .containerWithOneField(note: note) }
        let positively = TypeReadback.positivelyNonTextInputTypes.contains(target.type)
        if !positively, TypeReadback.sameFrameInput(of: target, in: elements) != nil { return .containerWithOneField(note: nil) }
        return .notATextField(positively: positively)
    }

    /// type を撃つ ref の要素。**iOS の XCUITest(欄を叩き直さないドライバ)だけ**、入力欄でない対象の中の欄が1つに決まるならその欄:
    /// 包み(Flutter の `other#id` + 同じ枠の textField)の ref へ打つと、キーボードが出て欄が木から消える画面で打鍵が落ちて ok になる。
    /// in-app は包みのまま(内側の欄は id を持たず、直前の tap の焦点の記録と突き合わせられない)
    public static func typeRefElement(_ element: ElementInfo, in elements: [ElementInfo], isAndroid: Bool,
                                      bridgeRetapsFocused: Bool) -> ElementInfo {
        guard !isAndroid, !bridgeRetapsFocused, let inner = TypeReadback.enclosedInput(of: element, in: elements)
        else { return element }
        return inner
    }

    /// in-app ブリッジが焦点のために叩く点が欄に残っていないか(欄が丸ごとキーボードの下 = ブリッジは撃たずに断る)。
    /// 規則は `FocusLanding.focusTapPoint`(ブリッジと同じ関数)
    public static func focusTapWouldBeUnderKeyboard(_ element: ElementInfo, keyboard: FTRect?) -> Bool {
        guard let keyboard else { return false }
        let f = element.frame
        let field = CGRect(x: f.x, y: f.y, width: f.width, height: f.height)
        return FocusLanding.focusTapPoint(centre: CGPoint(x: field.midX, y: field.midY), field: field,
                                          keyboard: CGRect(x: keyboard.x, y: keyboard.y,
                                                           width: keyboard.width, height: keyboard.height)) == nil
    }

    /// **人が読む名指しであって、セレクタとして貼れる保証はしない**。
    /// `#id` はそのまま貼れることが多いが、ラベル側は `型 "ラベル"` という複合表示で、
    /// 記法として読まれる先頭文字(`#`/`.` 等)のエスケープも通していない —— ここを直すなら
    /// `SelectorNaming` を使う経路(MCP の graded セレクタ)へ寄せるべきで、この関数は
    /// あくまで「どれの話をしているか」を短く言うためのもの
    /// **申告が無い木でキーボードの帯を推定する**(送る判断専用)。
    /// `KeyboardOcclusion` は「申告が無い = キーボード無し」の意味を守る(警告の意味を
    /// 変えないため)。しかしランナーは `elementType == .keyboard` のノードでしか申告せず、
    /// キーボードが `other id=inputView` として出る画面がある(E2E-iOS の UIKit 入力で実測:
    /// `[17] other id=inputView (0,573 402x301)`)。そこで**送る判断のときだけ** chrome から
    /// 推定する —— 送った結果は呼び手が撮り直して再判定するので、外れても撃つ前に戻せる。
    ///
    /// **画面の下端に接している帯だけ**採る(同名要素が画面の別の場所にあると矩形が暴発する。
    /// `KeyboardOcclusion.resolve` の同名 chrome の扱いと同じ警戒)
    public static func keyboardBandFromChrome(in elements: [ElementInfo], screen: FTRect,
                                              tolerance: Double = 4) -> FTRect? {
        let chrome = elements.filter {
            guard let id = $0.identifier else { return false }
            return keyboardChromeIdentifiers.contains(id)
        }
        guard let first = chrome.first else { return nil }
        let minX = chrome.reduce(first.frame.x) { min($0, $1.frame.x) }
        let minY = chrome.reduce(first.frame.y) { min($0, $1.frame.y) }
        let maxX = chrome.reduce(first.frame.x + first.frame.width) {
            max($0, $1.frame.x + $1.frame.width)
        }
        let maxY = chrome.reduce(first.frame.y + first.frame.height) {
            max($0, $1.frame.y + $1.frame.height)
        }
        // 上端が画面の下端より下 = 画面の外へ隠れたキーボードの chrome(KeyboardWait.onScreen と同じ線)
        guard maxY >= screen.y + screen.height - tolerance, minY < screen.y + screen.height else { return nil }
        return FTRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// **送るときに指を当てる領域**(覆いを避けた容器の残り)。
    /// `ScrollGeometry.dragGesture` は容器の下端付近から指を動かし始めるので、容器をそのまま
    /// 渡すと**覆いの上をなぞる**ことになり何も動かない(実測: キーボードが
    /// 573..874 を占める画面で、容器 117..817 の下端付近 712 から始まっていた)。
    /// 下側の帯なら覆いの上、上側の帯なら覆いの下を返す。ドラッグに足りない高さなら nil
    public static func uncoverDragArea(container: FTRect, cover: FTRect,
                                       minimumHeight: Double = 120) -> FTRect? {
        let containerBottom = container.y + container.height
        let coverBottom = cover.y + cover.height
        let area: FTRect
        // 覆いが容器の下端まで届くなら上側の帯(覆いの上端が容器の真ん中でも下側へ回らない。半分のシートが容器の下半分を占める形)
        if cover.y > container.y + container.height / 2
            || (cover.y > container.y && coverBottom >= containerBottom - 1) {
            area = FTRect(x: container.x, y: container.y,
                          width: container.width, height: cover.y - container.y)
        } else {
            area = FTRect(x: container.x, y: coverBottom,
                          width: container.width, height: containerBottom - coverBottom)
        }
        return area.height >= minimumHeight ? area : nil
    }

    /// 覆い(木に居る1要素)が属する面の枠: 覆い自身と祖先のうち、`container`(送る容器)を丸ごと含まず、画面より小さい最大の枠。
    /// 覆いの行だけを避けて指を当てると、行の外のシートの余白・取っ手・隣の行に落ちてシートを動かす。
    /// 木の親子(depth)だけで決める = 塗り順は推測しない。祖先が取れなければ覆い自身の枠
    public static func coverFootprint(of cover: ElementInfo, in elements: [ElementInfo], excluding container: FTRect,
                                      screen: FTRect, paintOrderIsReal: Bool = false) -> FTRect {
        let chain = [cover] + ancestors(of: cover, in: elements, paintOrderIsReal: paintOrderIsReal)
        let candidates = chain.map(\.frame).filter {
            $0.width > 0 && $0.height > 0 && !contains($0, container) && !contains($0, screen)
        }
        return candidates.max { $0.width * $0.height < $1.width * $1.height } ?? cover.frame
    }

    /// 縦ドラッグの始点 y が**入力欄の上に乗るなら、入力欄の無い高さへずらす**(距離・向きは保つ)。
    /// SwiftUI の TextField から始めたドラッグはスクロールにならず、何も動かない
    /// (実測 E2EX-iOS 入力画面・XCUITest: 始点が「名」の欄 425..459 で 0pt、文字の行からなら 91pt 動いた)。
    /// `fingerUp` = 指を上へ(終点 = 始点 − distance)。ずらす先は `area` の中で終点も収まる範囲、元の始点に最も近い所。
    /// 入力欄に乗っていなければ元の y・置き場が無ければ nil(撃っても動かないので呼び手は諦める)
    public static func dragStartAvoidingTextInputs(fromY: Double, x: Double, distance: Double, fingerUp: Bool,
                                                   area: FTRect, elements: [ElementInfo]) -> Double? {
        let inputs = elements.filter {
            TypeReadback.isTextInput($0) && x >= $0.frame.x && x <= $0.frame.x + $0.frame.width
        }.map(\.frame)
        func onInput(_ y: Double) -> Bool { inputs.contains { y >= $0.y && y <= $0.y + $0.height } }
        guard onInput(fromY) else { return fromY }
        let low = fingerUp ? area.y + distance : area.y + dragStartEdgeClearance
        let high = fingerUp ? area.y + area.height - dragStartEdgeClearance : area.y + area.height - distance
        guard low <= high else { return nil }
        // 候補は欄の上下の縁のすぐ外側(欄と欄の隙間・文字の行に当たる)
        // 1つの式に戻さない: 型検査が時間切れになる(Build failed)
        let beside: [Double] = inputs.flatMap { (input: FTRect) -> [Double] in
            [input.y - dragStartEdgeClearance, input.y + input.height + dragStartEdgeClearance]
        }
        let candidates = beside
            // 0.01 = 浮動小数の誤差: `area` の下端が欄の上端(覆いの上端)のとき、欄のすぐ上の候補は計算上ちょうど high になる
            .filter { $0 >= low - 0.01 && $0 <= high + 0.01 && !onInput($0) }
        return candidates.min { abs($0 - fromY) < abs($1 - fromY) }
    }
    /// `advisoryKind` が `.overlayCovering` を選んだときの覆いだけを返す薄い口。
    /// **チェーンの優先順を迂回しない**ため、直接 `OcclusionGeometry.overlayCovering` を
    /// 呼ばずにここを通す(zero-frame・画面外・容器外が先に当たる形では nil)
    /// `paintOrderIsReal` = `PaintOrder.isReal`(`advisoryKind` へ転送。z の逆転した「祖先」を除く)。呼び手は木の判定を渡す
    /// (既定 false の呼び手は従来どおり)
    public static func overlayCoveringForUncover(_ element: ElementInfo, in elements: [ElementInfo],
                                                 screen: FTRect, paintOrderIsReal: Bool = false) -> ElementInfo? {
        guard case .overlayCovering(let over)? = advisoryKind(for: element, in: elements,
                                                              screen: screen, naming: .alwaysName,
                                                              paintOrderIsReal: paintOrderIsReal) else { return nil }
        return over
    }

    /// **覆いを1回のスクロールで外せるか**(外せるなら送る量。`ScrollGeometry.dragGesture` の
    /// jump 規約 = 正なら指を上へ = 対象は画面の上へ動く)。
    ///
    /// 対象にできるのは「容器の縁に貼り付いた**帯**が中心を覆っている」形だけ
    /// —— タブバー・下部の固定ボタン・上部のナビゲーションバーで、**実アプリで頻出**
    /// (受け手の SUT の 4.7 インチ実機で7本が巻き添えで落ちた: 画面下端の
    /// ログアウトがタブバーに潜り、タップがタブ「カート」に当たっていた)。
    ///
    /// 次の3つは**送っても外せない**ので nil を返す(呼び手は警告付きで撃つ):
    /// - 覆いが**操作可能でない**(暗幕・装飾)—— 送っても同じ物が付いてくることが多く、
    ///   「別の物に当たる」実害も薄い。**ただし容器の縁に揃った名前つきの帯(貼り付く見出し)は外す**
    ///   (`isPinnedTextBand`。見出しはタッチを吸うので対象に届かず、送れば行のほうが離れる)
    /// - 覆いが**容器の半分以上**を占める(全画面のモーダル。送っても外に出ない)
    /// - 覆いが対象の**上下どちらとも言えない**(横方向の重なり・中心を跨ぐ)
    ///
    /// `minimumJump` は `dragGesture` が 50pt 未満のドラッグを捨てるため(0.9 掛けも入る)。
    /// **足りない分を切り上げて送る**のは、送りすぎても呼び手が撮り直して再判定するから。
    public static func uncoverScrollJump(target: ElementInfo, coveredBy over: ElementInfo,
                                         container: FTRect,
                                         minimumJump: Double = 60, margin: Double = 8) -> Double? {
        // 操作可能でない覆い(暗幕・装飾)は送っても実害が薄く、送っても同じ物が付いてくる
        guard BridgeSnapshotThinning.operableTypes.contains(over.type)
            || isPinnedTextBand(over, in: container) else { return nil }
        return uncoverScrollJump(target: target, coveredBy: over.frame, container: container,
                                 minimumJump: minimumJump, margin: margin)
    }

    /// **容器の縁に貼り付いた名前つきの帯(`isPinnedTextBand`)が対象の中心を覆っているか**(覆っていればその帯)。
    /// 貼り付く見出しは木の並びでは行より前(= 奥)に出るので `OcclusionGeometry.overlayCovering` は拾えない
    /// (実測 E2EX-RN の sticky・XCUITest: 上へ探して止まった `#row_s_B1` 159..203 の中心が `#hdr_B` 157..190 の下で、
    /// 撃つと見出しに当たった)。撃つ前の送り(`StepExecutor.liftCoveredTarget`)だけが使う = 送るだけで撃たない。
    /// 自分自身・祖先・子孫と、操作できる要素(縁に寄った行もこの形に見える)は覆いにしない。
    ///
    /// **文字の幅しか申告しない見出しは帯を推定する**(`inferredPinnedBand`): Flutter の貼り付く見出しは木では文字
    /// (`#hdr_F` 16,180 83x20)だけで、描画は容器の幅いっぱい・文字の上下に同じ余白の帯(実測 170..210)。返す要素の枠は
    /// 推定した帯に置き換える(呼び手が送る量をその枠で測る)
    public static func pinnedBandCovering(_ element: ElementInfo, in elements: [ElementInfo],
                                          container: FTRect) -> ElementInfo? {
        let cx = element.frame.centerX, cy = element.frame.centerY
        // 祖先は木に出した祖先の数(`keptAncestors`)で引く。keptDepth の無い木だけ preorder + depth の復元で、木で容器の直前に並んだ
        // 貼り付く見出しが「祖先」と読まれる(Flutter)ので、本物の祖先は対象の枠を含むことを使い、含まないものは祖先に数えない
        let trueAncestors = LocatorResolver.keptAncestors(of: element, in: elements)
            ?? ancestors(of: element, in: elements).filter { frameContains($0.frame, element.frame) }
        let related = Set(trueAncestors.map(\.ref))
            .union(LocatorResolver.descendants(of: element, in: elements).map(\.ref))
        func covers(_ f: FTRect) -> Bool { cx >= f.x && cx <= f.x + f.width && cy >= f.y && cy <= f.y + f.height }
        // 操作できる要素は型か Android の `clickable` の申告で見る(押せる TextView の行は staticText に写る。キューの容器の上端に揃った
        // 裏の本文の行を見出しと読んで送り、何も押さずに ✅ だった = 37周目 amax F2・8/8)
        for band in elements where band.ref != element.ref && !related.contains(band.ref)
            && !isOperableCover(band)
            // DOM の読みは見えている部分の中心の当たりを確かめた物だけを載せる = 容器に収まる Web の部品は、同じページの物に覆われていない
            // (枠の先頭のカードの題名を見出しと読み、2行目を覆うと言った)。縁で切れた部品は枠の中心と確かめた点がずれるので除かない
            && !(band.web == true && element.web == true && frameContains(container, element.frame))
            // 容器そのもの(スクロール容器・枠が容器と一致する要素)は見出しでない。縁をまたぐ行は祖先に数えられず、容器が上端に揃う帯に見えていた
            && band.scrollable != true
            && !(frameContains(band.frame, container) && frameContains(container, band.frame)) {
            if isPinnedTextBand(band, in: container), covers(band.frame) { return band }
            if let inferred = inferredPinnedBand(band, over: element, in: container), covers(inferred) {
                var widened = band
                widened.frame = inferred; widened.visibleFrame = nil
                return widened
            }
        }
        return nil
    }

    /// 容器の枠が、scrollable を申告した要素の枠と一致するか(推定した容器と申告した容器を分ける門。`pinnedBandNote` と共有)
    public static func isDeclaredScrollerFrame(_ container: FTRect, in elements: [ElementInfo]) -> Bool {
        elements.contains(where: { $0.scrollable == true && frameContains($0.frame, container) && frameContains(container, $0.frame) })
    }

    /// **貼り付く見出しが対象の中心を覆っているときの注記**(MCP の ref の経路が使う。DSL は `liftCoveredTarget` が送って外す)。
    /// 判定は `pinnedBandCovering` の1つ。容器が分からなければ nil。**警告のみ**。
    /// **容器が scrollable を申告した要素の枠のときだけ言う**: 推定の容器は行そのものになり、行の上端の題名を「容器の上端の帯」と
    /// 読んで同じ行の兄弟を見出しと名指した(固定コーパス 53 画面で 94 件・ほぼ全部が誤検知。OI-282)。
    /// 代償: 一覧が申告しない CMP iOS の貼り付く見出しには言わない(申告は画面全体の scrollView だけ)。DSL の送り(`liftCoveredTarget`)も塗り順のある木では同じ門を通る(塗り順の無い iOS は画素で読む別の段)
    public static func pinnedBandNote(for element: ElementInfo, in elements: [ElementInfo],
                                      inferContainer: Bool = true, operation: String) -> String? {
        guard let band = pinnedBandInDeclaredScroller(for: element, in: elements, inferContainer: inferContainer) else { return nil }
        return " (warning: \(describe(element))'s centre is under the sticky header \(describe(band)), so this \(operation)"
            + " may land on the header instead — scroll the element clear of it first with ft_scroll_to or by dragging)"
    }

    /// MCP が見る貼り付く見出しの帯(申告された一覧の枠の中だけ = `pinnedBandNote` と撃つ点の選び直しが共有する門)
    public static func pinnedBandInDeclaredScroller(for element: ElementInfo, in elements: [ElementInfo],
                                                    inferContainer: Bool) -> ElementInfo? {
        guard let container = ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferContainer),
              isDeclaredScrollerFrame(container, in: elements) else { return nil }
        return pinnedBandCovering(element, in: elements, container: container)
    }

    /// 外枠が内枠を含むか(丸めの差を `pinnedBandEdgeTolerance` で許す)
    static func frameContains(_ outer: FTRect, _ inner: FTRect) -> Bool {
        let t = pinnedBandEdgeTolerance
        return inner.x >= outer.x - t && inner.y >= outer.y - t
            && inner.x + inner.width <= outer.x + outer.width + t
            && inner.y + inner.height <= outer.y + outer.height + t
    }

    /// 文字の幅しか申告しない貼り付く見出しの帯(容器の幅 × 文字の上下に同じ余白)。名前を持つ文字が**容器の上端から
    /// 文字の高さ以内**で、かつ**容器の中**(上端が容器の下端より上)に居るときだけ。**対象との縦の重なりは見ない**(帯の中に中心があるかは呼び手 `pinnedBandCovering` が決める =
    /// 見出しの下に数 pt だけ残った行は文字と縦に重ならないが、帯には覆われている)。
    /// **対象自身のラベルの文字は除く** —— XCUITest の木は行のラベルを行の子でなく兄弟として出すことがあり、上端の行が自分の
    /// ラベルを見出しと読むと、覆われていない行を送ってしまう
    static func inferredPinnedBand(_ text: ElementInfo, over target: ElementInfo, in container: FTRect) -> FTRect? {
        // 推定するのは**文字(ラベル)を持つ**要素だけ。id だけの要素は文字の幅を申告している見出しではない
        // (Apple マップの経路の地点の行の中の `#RoutePlanningWaypointCell` = ラベル無しの小さな other を帯へ広げ、
        // 押せた「出発地を選択」に貼り付く見出しの警告を出した。Flutter の見出しはデバイスの木で `staticText "セクション F"`)
        // 見逃しの幅(固定コーパス RealAppSnapshots + OcclusionTrees の全要素で前後を突き合わせ): 消えた発火 102 件は全部 id だけの
        // 入れ物(地図の表示域 `ChromeViewController.Viewport` 75・設定の行 13・ズームの切替・アイコン・題の上の画像 等)で、
        // 貼り付く見出しは0件・新しい発火も0件。ラベルの無い本物の見出しはコーパスに無い = 見つけたら実例を足して測り直す
        let name = text.label ?? ""
        let gap = text.frame.y - container.y
        // 幅のある文字は推定しない(縁に揃っているかは isPinnedTextBand の側で決まる)
        guard !name.isEmpty, name != target.label,
              text.frame.width < container.width * pinnedBandMinimumWidthRatio,
              text.frame.height > 0, gap >= 0, gap <= text.frame.height,
              // 文字は容器の中に居る(上端が容器の下端より上)。横に送るタブの列のように容器が文字より背が低いと、真下の別の文字が
              // gap だけで通り、列に貼り付いた見出しと読まれて事実と違う覆いを名指した
              gap < container.height,
              // 見出しの帯は容器の幅いっぱいで、対象の上に重なる = 文字は対象の横の範囲に居る。横に離れた文字(同じ行の右の
              // カウンタ等)は見出しでなく、帯と読むと覆われていない対象の手前で隠れたドラッグを撃つ
              text.frame.x < target.frame.x + target.frame.width,
              text.frame.x + text.frame.width > target.frame.x else { return nil }
        return FTRect(x: container.x, y: container.y, width: container.width, height: text.frame.height + gap * 2)
    }

    /// 覆いを**矩形**で渡す版。ソフトキーボードのように木の要素として渡せない覆い用
    /// (`KeyboardOcclusion.frame`)。操作可能かの判定は呼び手の責務 —— キーボードは
    /// 常にタッチを飲むので、呼び手はその判定を持たない
    /// 容器の上端か下端に**揃って**(差 `pinnedBandEdgeTolerance` 以内)、容器の幅の大半(`pinnedBandMinimumWidthRatio`)を
    /// 占める、**文字(ラベル)を持つ**帯か = 貼り付く見出し・固定の小見出し。文字の無い暗幕・縁から浮いたラベルは違う。
    /// **id だけの要素は見出しにしない**: Google マップの地図の部品の容器 `#compass_container`(ラベル無しの other・幅いっぱい)が
    /// 候補の一覧の上端に揃い、1行目を覆う見出しと読まれた。本物の貼り付く見出しは E2EX の全 SUT・両 OS のデバイスの木で
    /// `staticText "セクション A"` 等の文字を持つ
    static func isPinnedTextBand(_ over: ElementInfo, in container: FTRect) -> Bool {
        let named = !(over.label ?? "").isEmpty
        guard named, container.width > 0,
              over.frame.width >= container.width * pinnedBandMinimumWidthRatio else { return false }
        let atTop = abs(over.frame.y - container.y) <= pinnedBandEdgeTolerance
        let atBottom = abs((over.frame.y + over.frame.height) - (container.y + container.height))
            <= pinnedBandEdgeTolerance
        return atTop || atBottom
    }

    /// **容器の外に居る対象**(スクロールで隠れる上部バー等)が、**容器の縁に接する名前つきの物**に
    /// 中心を覆われているとき、画面の主たる縦の容器を少し戻す量(`uncoverScrollJump` と同じ符号規約)。
    /// 対象を含む容器が無いので送る容器を決められない —— 隠れるバーは「内容を少し戻すと出る」定番なので
    /// 主たる容器(`primaryScrollContainer`)を `minimumJump` だけ戻す。**送るだけで撃たないので取り消せない
    /// 操作にならない**。覆いが容器の縁に接していない・対象が容器の中に居る(= 既存の `uncoverScrollJump` の領分)
    /// 形では nil
    public static func uncoverOutsideScrollJump(target: ElementInfo, coveredBy over: ElementInfo,
                                                container: FTRect, minimumJump: Double = 60) -> Double? {
        let named = !(over.label ?? "").isEmpty || !(over.identifier ?? "").isEmpty
        guard named, container.height > 0 else { return nil }
        let targetCentreY = target.frame.y + target.frame.height / 2
        guard targetCentreY < container.y || targetCentreY > container.y + container.height else { return nil }
        let overBottom = over.frame.y + over.frame.height
        if abs(overBottom - container.y) <= pinnedBandEdgeTolerance { return -minimumJump }
        if abs(over.frame.y - (container.y + container.height)) <= pinnedBandEdgeTolerance { return minimumJump }
        return nil
    }

    /// **容器の外の対象が、容器の縁に接しない名前つきの覆いに中心を覆われている**形(`uncoverOutsideScrollJump` が nil を返す側)の覆い。
    /// 実測 E2EY-RN の折りたたみヘッダ(iOS): フォロー 83..127 がナビゲーションバー 62..116 の下・容器は 187.. で
    /// 間に縮んだヘッダの中身があり、容器を60pt戻してもヘッダは戻らない(一覧が先頭に着くまで動かない)ので、
    /// 1回の送りでは外せない。**利用者が `scroll:` を書いたときの探索が「見つかった」と言わないための判定**で、送る量は決めない
    public static func coveredOutsideContainerBeyondOneLift(_ element: ElementInfo, in elements: [ElementInfo],
                                                            screen: FTRect, inferring: Bool) -> ElementInfo? {
        guard let container = primaryScrollContainer(in: elements, screen: screen)?.frame,
              // 一覧と交わらない容器(隠れる上部バー自身 = 実測 RN iOS の #bar_top_hiding 84..140・一覧 168..)は
              // スクロールで切る容器ではない = 外の対象として扱う。一覧と交わる容器の中の対象は見切れの回収の領分
              ContainerGeometry.clippingContainer(of: element, in: elements, inferring: inferring)
                .map({ ScrollGeometry.intersection($0, container) == nil }) ?? true,
              let over = overlayCoveringForUncover(element, in: elements, screen: screen),
              !(over.label ?? "").isEmpty || !(over.identifier ?? "").isEmpty else { return nil }
        let centreY = element.frame.centerY
        guard centreY < container.y || centreY > container.y + container.height,
              uncoverOutsideScrollJump(target: element, coveredBy: over, container: container) == nil
        else { return nil }
        return over
    }

    /// **入れ子のスクロールで、外側の一覧に切り取られて見えない対象**の、切り取っている外側の容器。nil = その形ではない。
    /// 内側の容器(横の棚)とは交わるので `isOutsideContainer` も見えている部分の判定も外側を見ない。中心が外側の容器の外で、
    /// 外側の容器の中に見えている部分が床(`minimumVisibleTapExtent` × scale)に届かないときだけ返す(撃つと切り取られた所 =
    /// 画面の上端・ステータスバーを叩いて何も押さない。RN の入れ子のスクロール・10周目の探索 ilocal F2)
    public static func clippedByOuterScroller(_ element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                                              scale: Double) -> FTRect? {
        let floor = minimumVisibleTapExtent * scale
        let scrollers = ancestors(of: element, in: elements).filter { $0.scrollable == true }
        // 最も内側の申告容器(棚)と、その外側で画面の大部分を占める一覧(主たる容器と同じ面積の比)。深さの復元で直前の小さな
        // 容器が棚の親に見える形(E2EX-RN のタブ列の上の小さな横の容器)は面積で外れる
        guard let shelf = scrollers.first,
              let outer = scrollers.dropFirst().first(where: {
                  $0.frame.width * $0.frame.height >= screen.width * screen.height * primaryContainerMinimumAreaRatio
              })?.frame,
              // 外側の一覧の枠は送っても動かない = 画面からはみ出た枠は遷移の途中で滑っている前の画面の一覧
              // (SwiftUI の push の途中の木: 前の画面の一覧 x=-121 を外側と読み、丸ごと見えているタブを断った = 12周目 ilocal F16)
              TapTargetGeometry.contains(screen, outer),
              // 内側の容器が外側より大きい = 外側の中身ではない。in-app の木は前の画面の一覧の枠を画面で切って返す(0,0 281x874)ので
              // 上の「画面からはみ出た枠」で外れず、新しい画面の全幅の一覧(402x874)の中のステッパーを断った(M1Max の soak で約 3.5%)
              shelf.frame.width <= outer.width + 1, shelf.frame.height <= outer.height + 1,
              // 棚が外側と交わる(一部見えている = 外側の中身)か、棚ごと外側の外へ送り出された残り(`isOutsideContainer`)のときだけ。
              // 外側と隣り合うだけの別の容器(シートのキュー)を外側の中身と読むと、押せる行を断った(E2EY-CMP の Android の回帰)
              ScrollGeometry.intersection(shelf.frame, outer) != nil
                || ContainerGeometry.isOutsideContainer(shelf, in: elements, screen: screen) else { return nil }
        let cx = element.frame.centerX, cy = element.frame.centerY
        guard !(outer.x <= cx && cx <= outer.x + outer.width && outer.y <= cy && cy <= outer.y + outer.height) else { return nil }
        let visible = ScrollGeometry.intersection(element.frame, outer)
        return visible.map({ min($0.width, $0.height) < floor }) ?? true ? outer : nil
    }
}
