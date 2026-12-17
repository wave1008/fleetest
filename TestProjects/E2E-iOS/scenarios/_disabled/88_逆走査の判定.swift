// **陽性対照(xcuitest モード)**。逆走査(端で見つからなかった後に少しずつ戻して探し直す)を、通り過ぎた根拠のある探索でだけ
// 撃つこと(DR-337 = `ScrollRecoveryGeometry.reverseSweepWarranted`)を両方向で確かめる。緑の run ではまず通らない経路なので
// 通常実行の `scenarios/` 直下には置かない。
//
// - S0010(行を飛ばした形): 飛び越し画面(診断画面の `#btn_open_jump`。E2EAppIOS/Sources/Screens/JumpScreen.swift)の `#list_jump` は
//   画面の中央の高さ 160pt の UIScrollView(ボタンの行 56pt × 12)で、容器の外の行を a11y の木に出さない。XCUITest の枠なしの払い
//   (`app.swipeUp()` = 中央から)は慣性で容器の端から端まで流れ、`#jrow_05` は前向きのどの読みにも居ない。枠なしの
//   `scrollTo("#jrow_05")` は行を飛ばした根拠で逆走査し、拾って押せる。
//   **注記 `found by sweeping back after overshooting it` が無ければ逆走査の経路を通っていない**(前向きで見つけた)
// - S0020(行が木に残る形): スクロール画面(UITableView・帯の外のセルも木に出す)で枠なしの払いは容器の長さ近く(約 680pt)流れる。
//   共通の行は木に残るが容器の中には残らない = 通り過ぎた根拠ありとして、無い行を探して見つからなければ逆走査する(失敗文に `reverse sweep of`)。
//   画面の長さで量っていた版はこれを「通り過ぎていない」と読んで撃たなかった。撃たない側の証人は E2EX-Flutter の 89_貼り付く見出しの逆走査
//   **`scrollFrame:` を書いた探索も撃つ側**(XCUITest の座標の払いは慣性で 160pt の容器を 217〜295pt 流れる)
//
// inapp-boost モードでは witness にならない(in-app の送りは慣性が無く容器の半分ずつ進む = 行を飛ばさない)。
//
// 回し方: Scripts/e2e-negative.sh --project E2E-iOS --file 88_逆走査の判定.swift

import FTDSL

@TestClass(platform: "ios")
class 逆走査の判定 {

    @Test("枠なしの払いが行を飛ばした探索は、逆走査で拾って押せる")
    func S0010() {
        scenario {
            scene(1, "飛び越し画面を開く") {
                condition {
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                    tap("#btn_open_jump", scroll: .down)
                }.expectation {
                    select("#txt_jump_selected").textIs("jumped=-")
                }
            }
            scene(2, "枠なしの scrollTo は飛び越し、逆走査で拾い直す") {
                action {
                    scrollTo("#jrow_05")
                    tap("#jrow_05")
                }.expectation {
                    select("#txt_jump_selected").textIs("jumped=jrow_05")
                }
            }
        }
    }

    @Test("行が木に残っても容器の外へ出た探索は、端で見つからなければ逆走査する")
    func S0020() {
        scenario {
            scene(1, "スクロール画面を開く") {
                condition {
                    clearAppData()
                    launchApp()
                    tap("#nav_scroll")
                }.expectation {
                    exist("#row_01")
                }
            }
            scene(2, "枠なしの探索で、無い行を探す") {
                action {
                    scrollTo("#row_99", maxSwipes: 15)
                }
            }
        }
    }
}
