// **陽性対照**。貼り付く見出し(押されて少しだけ動く要素)が、逆走査の門(DR-337 = `ScrollRecoveryGeometry.reverseSweepWarranted`)の
// 「前の読みの行が窓の中に残った = 通り過ぎていない」の偽の証拠にならないことを確かめる。緑の run ではまず通らない経路(見つからない探索の終端)なので
// 通常実行の `scenarios/` 直下には置かない。期待は Scripts/negative-controls.json。
//
// 回し方: Scripts/e2e-negative.sh --project <この project> --file 89_貼り付く見出しの逆走査.swift

import FTDSL

@TestClass(platform: "ios")
class 貼り付く見出しの逆走査 {

    @Test("貼り付く見出しの一覧で無い行を探すと、端で見つからず赤になる")
    func S0010() {
        scenario {
            scene(1, "開く") {
                condition {
                    clearAppData()
                    launchApp()
                    tap("#nav_sticky", scroll: .down)
                }.expectation {
                    exist("#hdr_A")
                }
            }
            scene(2, "無い行を探す") {
                action {
                    scrollTo("#row_s_Z9", maxSwipes: 4)
                }
            }
        }
    }
}
