// ナビゲーション戻る.swift
// testbase TC-121(SC-121): 非タブ画面(商品詳細)では下タブが隠れ、TopBar の戻るで前画面へ復帰する。
// (下タブの非表示は exist で否定できないため、戻るで前画面へ戻れることを検証する)
// セレクタは修正版ビルドで採取。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class 詳細から戻れること {

    // launchApp は直前画面から再開する。各 @Test の前に毎回実行され、
    // 以降の正規化・初期化は各シナリオの scene 1 が担う
    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    @Test("商品詳細から戻るでホームへ復帰する")
    func S0010() {
        scenario {
            scene(1, "ホームから商品詳細へ") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")

                    /* ホームおすすめは非同期ロード(Android cold で既定0.7sは空振り) */
                    // おすすめの「ミニマルデザイン腕時計」の商品カードをタップする(おすすめの読み込みを5秒まで待つ)
                    tap("#product_card_fashion_5", waitSeconds: 5)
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
                    // 下のホームタブが再表示されていること
                    exist("#tab_home")
                }
            }
        }
    }
}
