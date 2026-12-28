// KeyboardGeometry.swift
// ソフトキーボードと画面・容器の幾何(キーボードの外に残る帯・表示中の払いの容器・容器の下端を覆うか押さえるか)

import Foundation

enum KeyboardGeometry {
    /// キーボードが容器の下部か全体を覆っているか(縦にも横にも重なり、上端が容器の下端より上)。容器の下に離れて出る・容器より上で終わる画面は false。
    /// 丸ごと覆う形も含める: 横向きで一覧が丸ごとキーボードの下に入ると、どこから払っても届かない(人も閉じてから探す)
    static func keyboardCoversContainerBottom(_ keyboard: FTRect, container: FTRect) -> Bool {
        keyboard.y < container.y + container.height - 1 && keyboard.y + keyboard.height > container.y + 1
            && keyboard.x < container.x + container.width && keyboard.x + keyboard.width > container.x
    }

    /// キーボードが縦の一覧の下端を押さえているか: キーボードの上端が容器の中か下端ちょうど(1 = 枠の端数の丸めの許し。単位は木と同じ)に
    /// あり、横も重なる。窓がキーボードの上へ縮んだ一覧(下端 = キーボードの上端)と、縮まずに下部を覆われた一覧の両方を含む
    static func keyboardBoundsContainerBottom(_ keyboard: FTRect, container: FTRect) -> Bool {
        keyboard.y > container.y && keyboard.y <= container.y + container.height + 1
            && keyboard.x < container.x + container.width && keyboard.x + keyboard.width > container.x
    }

    /// 「1度も動かなかった」救済の入口の形
    enum RescueForm: Equatable {
        /// キーボードが容器の下部を覆っている(窓は縮まない)
        case covered
        /// 窓がキーボードの上へ縮み、容器の下端がキーボードの上端に接して潰れた(Flutter の横向き)。値は見えている高さ
        case squeezed(visibleHeight: Double)
    }

    /// キーボードの上に見えている高さと、閉じて伸びる高さ。窓が縮んだ一覧(下端 = キーボードの上端)はキーボードの見えている高さ全部、
    /// キーボードの下へ伸びている一覧は容器の下端まで(閉じても容器の外へは伸びない)
    static func heldAreaGain(keyboard: FTRect, held: FTRect, screen: FTRect) -> (visible: Double, gained: Double) {
        let visible = min(held.y + held.height, keyboard.y) - held.y
        let screenBottom = screen.y + screen.height
        let gained = held.y + held.height > keyboard.y + 1
            ? min(held.y + held.height, screenBottom) - keyboard.y
            : min(keyboard.y + keyboard.height, screenBottom) - keyboard.y
        return (visible, gained)
    }

    /// 救済(閉じて探し直す)を撃つ形。覆う形は従来どおり。**縮んだ形は、閉じて伸びる高さが今の見えている高さより大きいときだけ**
    /// (健全に縮んだ一覧 = 閉じても伸びが小さい一覧は撃たない。`closeKeyboardHoldingMovingList` と同じ門)
    static func rescueForm(_ keyboard: FTRect, container: FTRect, screen: FTRect) -> RescueForm? {
        if keyboardCoversContainerBottom(keyboard, container: container) { return .covered }
        guard keyboardBoundsContainerBottom(keyboard, container: container) else { return nil }
        let height = heldAreaGain(keyboard: keyboard, held: container, screen: screen)
        return height.gained > height.visible ? .squeezed(visibleHeight: height.visible) : nil
    }

    static func keyboardFreeBand(screen: FTRect, keyboard: FTRect, topReserve: Double = 0) -> FTRect? {
        if keyboard.y + keyboard.height >= screen.y + screen.height - 1 {
            let top = screen.y + topReserve
            guard keyboard.y - top > 0 else { return nil }
            return FTRect(x: screen.x, y: top, width: screen.width, height: keyboard.y - top)
        }
        if keyboard.y <= screen.y + 1 {
            let top = keyboard.y + keyboard.height
            return FTRect(x: screen.x, y: top, width: screen.width, height: screen.y + screen.height - top)
        }
        return nil
    }

    /// 画面の上端にも下端にも付かない(浮いた・分割した)キーボードの上と下の空きのうち、高い側。
    /// `keyboardFreeBand` と分けるのは、見切れの寄せの容器(`keyboardAvoidingViewport`)には使わないため
    static func floatingKeyboardFreeBand(screen: FTRect, keyboard: FTRect, topReserve: Double = 0) -> FTRect? {
        let bottom = keyboard.y + keyboard.height, screenBottom = screen.y + screen.height
        guard keyboard.y > screen.y + 1, bottom < screenBottom - 1 else { return nil }
        let top = screen.y + topReserve
        let above = keyboard.y - top, below = screenBottom - bottom
        return above >= below
            ? FTRect(x: screen.x, y: top, width: screen.width, height: above)
            : FTRect(x: screen.x, y: bottom, width: screen.width, height: below)
    }

    /// キーボード表示中の枠なし払いの容器。画面全体を容器にすると始点が一覧の外(固定ヘッダ・反転チャットの上の帯)に落ちて
    /// 何も動かない(払いの始点は枠の比で決まる)ので、**キーボードの上に残った領域の中心を含む最大の scrollable**を採る
    /// (最大 = 入れ子なら外側。ブリッジ既定の全画面払いが外側を動かしていたのと同じ側)。払う軸と違う軸だけを申告する容器と、
    /// キーボードの外に見えている部分の無い容器(キーボードの部品・その下に丸ごと隠れた欄)は外す。
    /// 無ければ nil = 画面全体のまま
    static func keyboardScrollContainer(in snapshot: SnapshotResponse, vertical: Bool) -> ElementInfo? {
        let occlusion = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame,
                                                  in: snapshot.elements, screen: snapshot.screen)
        let viewport = ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: occlusion.frame)
        let cx = viewport.centerX, cy = viewport.centerY
        let onAxis = snapshot.elements.filter { element in
            element.scrollable == true
                && !ScrollActionsAxis.declaresOnlyOtherAxis(element.scrollActions, vertical: vertical)
        }
        // 見えている面積 = 画面の中でキーボードの実効矩形(部品を含む)に重ならない部分。viewport と交わらせない: キーボードが中心線を
        // またぐ(横向き)と viewport は画面全体に戻り、中心がキーボードの部品(自動入力バー)に入る・キーボードの下に丸ごと隠れた欄を
        // 見えていると数える = 容器の下部を覆わない形に読んで、探索がキーボードを閉じてやり直す手順を外す
        func visibleArea(_ element: ElementInfo) -> Double {
            guard let onScreen = ScrollGeometry.intersection(element.frame, snapshot.screen) else { return 0 }
            let hidden = occlusion.frame.flatMap { ScrollGeometry.intersection(onScreen, $0) }.map { $0.width * $0.height } ?? 0
            return onScreen.width * onScreen.height - hidden
        }
        let centred = onAxis.filter({ $0.frame.containsClosed(x: cx, y: cy) && visibleArea($0) > 0 })
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
        // Web のページは scrollable と申告されないことがあり、中の小さい一覧(回して選ぶ列)が選ばれて利用者の選択を書き換えた。
        // 残りの領域の中心を覆うページがあれば、中の容器ではなくページを払う(キーボードが無いときの既定の払いと同じ)。
        // 見えているページの半分以上を占める容器はページの本文(ページ自体は動かず中の一覧だけが動く作り)なので替えない
        let chosen = centred ?? onAxis.filter { visibleArea($0) > 0 }.max { visibleArea($0) < visibleArea($1) }
        if let chosen, let page = snapshot.elements.first(where: {
            $0.type == "webView" && $0.ref != chosen.ref && $0.frame.containsClosed(x: cx, y: cy)
                && TapTargetGeometry.frameContains($0.frame, chosen.frame)
                && visibleArea($0) > visibleArea(chosen) * 2
        }) {
            return page
        }
        // 中心を含む容器が無い(一覧が画面の下寄せで、上半分が固定の帯)ときは、キーボードの上に見えている面積が最大の容器。
        // 画面全体へ落とすと、探索が容器の上へはみ出した行を「見えている」と読んで1本も払わずに止まり、払っても始点が一覧の外で動かない
        // (E2E-iOS のキーボードの覆い画面: 一覧 (0,380 402x460)・キーボード上端 573 = 中心 286 を含まない)
        return chosen
    }
}

extension KeyboardGeometry {
    /// `slowDrag` に渡す枠: 容器のうち画面に出ていてキーボードに覆われていない部分(slowDrag は渡した枠を始点・終点の両方に使う)。
    /// キーボードは実効矩形(`KeyboardOcclusion.resolve` = 画面の外に申告された隠れたキーボードを捨てる)を画面から除き、容器と交わらせる
    /// (探索のループと同じ順。`ScrollGeometry.viewport` は画面を受け取る前提)。交わらなければ nil = 撃たない
    static func visibleDragArea(_ container: FTRect, in snapshot: SnapshotResponse) -> FTRect? {
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                 screen: snapshot.screen).frame
        guard let shown = ScrollGeometry.intersection(container, ScrollGeometry.viewport(snapshot.screen, excludingKeyboard: keyboard))
        else { return nil }
        // viewport は帯が画面の中心線をまたぐ(横向き)と画面全体を返す。画面の端に付いたキーボードの分はここで除く
        guard let keyboard, let hidden = ScrollGeometry.intersection(shown, keyboard), hidden.width > 0, hidden.height > 0,
              keyboard.y + keyboard.height >= snapshot.screen.y + snapshot.screen.height - 1 || keyboard.y <= snapshot.screen.y + 1
        else { return shown }
        return keyboardFreeBand(screen: snapshot.screen, keyboard: keyboard).flatMap { ScrollGeometry.intersection(shown, $0) }
    }

    /// キーボードの案内を添えてよいか。対象がキーボードの出る前の木に居たときだけ。
    /// 例外: 全画面のキーボードが窓ごと木を隠しているときは、どの対象も解決できない(対象によらない事実)ので常に添える
    static func mayExplainMissing(_ step: FlowStep, _ snapshot: SnapshotResponse?, keyboardFree: SnapshotResponse?) -> Bool {
        if let snapshot, KeyboardWait.fullScreenKeyboardHidingTree(snapshot) != nil { return true }
        return targetWasInTreeBeforeKeyboard(step, keyboardFree)
    }

    /// 対象が、キーボードの出る前に読んだ木に居たか。木が無い・居なかったときは false = キーボードの帰属を言わない
    static func targetWasInTreeBeforeKeyboard(_ step: FlowStep, _ before: SnapshotResponse?) -> Bool {
        guard let before else { return false }
        return LocatorResolver.resolve(step: step, in: before) != nil
    }
}
