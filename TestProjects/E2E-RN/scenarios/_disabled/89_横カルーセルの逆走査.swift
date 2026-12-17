// **陽性対照**。横のカルーセル(`#carousel_tags`。RN の横の FlatList・項目 120pt × 20・画面に3〜4個・画面外の項目は木から外れる)で
// 見つからない探索が端で逆走査の門(DR-337 = `ScrollRecoveryGeometry.reverseSweepWarranted`)をどちらへ通るかを確かめる。
// 緑の run ではまず通らない経路(見つからない探索の終端)なので通常実行の `scenarios/` 直下には置かない。期待は Scripts/negative-controls.json。
//
// 回し方: Scripts/e2e-negative.sh --project E2E-RN --file 89_横カルーセルの逆走査.swift

import FTDSL

@TestClass
class 横カルーセルの逆走査 {

    @Test("横カルーセルで無い項目を探すと、端で見つからず赤になる")
    func S0010() {
        scenario {
            scene(1, "スクロール画面を開く") {
                condition {
                    clearAppData()
                    launchApp()
                    tap("#nav_scroll")
                }.expectation {
                    exist("#tag_01")
                }
            }
            scene(2, "横カルーセルで無い項目を探す") {
                action {
                    scrollTo("#tag_99", direction: .right, scrollFrame: "#carousel_tags", maxSwipes: 4)
                }
            }
        }
    }
}
