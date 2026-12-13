// 検索と絞り込み.swift
// testbase: TC-21(SC-21)カテゴリ絞り込み(そのカテゴリの商品のみ表示)。TC-20 キーワード/TC-22 価格帯/TC-23 並び替えは扱わない。
// キーワード検索は IME 確定/submit の発火条件が不透明でフレーク源のため本シナリオでは扱わない。
// カテゴリチップは #chip_category_<カテゴリ>(fashion/electronics)で指す(言語に依らない)。

import FTDSL

@TestClass
class 検索で絞り込めること {

    func beforeEach() {
        // アプリのデータを消去する(前のシナリオが残した言語やログイン状態に左右されないため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("カテゴリで商品を絞り込める")
    func S0010() {
        scenario {
            scene(1, "検索ランディングを開く") {
                action {
                    // 検索タブをタップする
                    tap("#tab_search")
                }.expectation {
                    // 「カテゴリから探す」と表示されていること
                    exist("カテゴリから探す")
                }
            }
            scene(2, "ファッションで絞り込む") {
                action {
                    // 上部カテゴリチップの「ファッション」をタップする
                    tap("#chip_category_fashion")
                }.expectation {
                    // 「ファッション」のチップが選ばれていること
                    select("#chip_category_fashion").checkIsON()
                    // ファッションの商品「メンズ デニムジャケット」が表示されていること
                    exist("メンズ デニムジャケット")

                    /* 商品カードの id は product_card_<カテゴリ>_<番号>。番号はデータの並びで変わるので、カテゴリまでの前方一致で指す。
                       notExist は画面に出ている付近しか調べないので補助の確認。先に exist で id が出ていることを確かめ、
                       id が変わって何にも一致しないまま通るのを防ぐ */
                    // ファッションの商品カードが表示されていること
                    exist("#product_card_fashion_*")
                    // 家電の商品カードが表示されていないこと
                    notExist("#product_card_electronics_*")
                }
            }
            scene(3, "家電・電化製品に切り替えると結果が変わる") {
                action {
                    // 上部カテゴリチップの「家電・電化製品」をタップする
                    tap("#chip_category_electronics")
                }.expectation {
                    // 「家電・電化製品」のチップが選ばれていること
                    select("#chip_category_electronics").checkIsON()
                    // 家電の商品「ワイヤレスイヤホン Pro」が表示されていること
                    exist("ワイヤレスイヤホン Pro")
                    // 家電の商品カードが表示されていること
                    exist("#product_card_electronics_*")
                    // ファッションの商品カードが表示されていないこと
                    notExist("#product_card_fashion_*")
                }
            }
        }
    }
}
