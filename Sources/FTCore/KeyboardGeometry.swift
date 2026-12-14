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
        if let centred = onAxis.filter({ $0.frame.containsClosed(x: cx, y: cy) && visibleArea($0) > 0 })
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
            return centred
        }
        // 中心を含む容器が無い(一覧が画面の下寄せで、上半分が固定の帯)ときは、キーボードの上に見えている面積が最大の容器。
        // 画面全体へ落とすと、探索が容器の上へはみ出した行を「見えている」と読んで1本も払わずに止まり、払っても始点が一覧の外で動かない
        // (E2E-iOS のキーボードの覆い画面: 一覧 (0,380 402x460)・キーボード上端 573 = 中心 286 を含まない)
        return onAxis.filter { visibleArea($0) > 0 }.max { visibleArea($0) < visibleArea($1) }
    }
}
