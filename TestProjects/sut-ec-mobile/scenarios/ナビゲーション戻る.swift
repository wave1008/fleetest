// ナビゲーション戻る.swift
// testbase TC-121(SC-121): 非タブ画面(商品詳細)では下タブが隠れ、TopBar の戻るで前画面へ復帰する。
// (下タブの非表示は exist で否定できないため、戻るで前画面へ戻れることを検証する)
// launchApp はプロセスを起動し直し、このアプリはホームから始まる(iOS / Android で確認)。

import FTDSL

@TestClass
class 詳細から戻れること {

    func beforeEach() {
        // アプリのデータを消去する(前のシナリオが残した言語やログイン状態に左右されないため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("商品詳細から戻るでホームへ戻れる")
    func S0010() {
        scenario {
            scene(1, "ホームから商品詳細へ") {
                action {
                    /* おすすめは表示の後に読み込まれ、Android の初回起動では既定の待ちで空振りした */
                    // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                }.expectation {
                    // 商品詳細の戻るボタンが表示されていること
                    exist("#btn_back")
                    // 「カートに追加」ボタンが表示されていること
                    exist("#btn_add_to_cart")
                }
            }
            scene(2, "戻るでホームへ復帰") {
                action {
                    // 戻るボタンをタップする
                    tap("#btn_back")
                }.expectation {
                    // 「SUT Store」と表示されていること
                    exist("SUT Store")
                    // 下のホームタブが選択されていること
                    select("#tab_home").checkIsON()
                }
            }
        }
    }
}
