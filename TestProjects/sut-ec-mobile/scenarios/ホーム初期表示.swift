// ホーム初期表示.swift
// testbase TC-10(SC-10): ホーム初期表示。見出し/検索バー/バナー/カテゴリ/おすすめ/ベストセラーが並ぶ。
// セレクタは修正版ビルドで採取(#screen_home, #product_card_<pid>, #tab_*)。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class ホームが初期表示されること {

    // 状態の正規化(各 @Test の前に毎回実行される)。launchApp は直前画面から再開するため、
    // 既知の開始点へ揃えてからテスト本体を走らせる
    func beforeEach() {
        // アプリを起動する
        launchApp()
        // ホームタブをタップする(前回の続きの画面から始まってもホームにそろえる)
        tap("#tab_home")
    }

    @Test("ホームに主要セクションが表示される")
    func S0010() {
        scenario {
            scene(1, "ホームを開く") {
                expectation {
                    // 「SUT Store」と表示されていること
                    exist("SUT Store")

                    /* 検索バーは placeholder("商品を検索")のみ。Android は hint が label でなく
                       placeholder に載り exist(label 一致)で拾えないため iOS 限定で確認する */
                    // iOS なら、検索バーの「商品を検索」が表示されていること
                    ios {
                        // 検索バーの「商品を検索」が表示されていること
                        exist("商品を検索")
                    }
                    // キャンペーンバナー「今だけ全品送料無料」が表示されていること
                    exist("今だけ全品送料無料")
                    // 「カテゴリ」と表示されていること
                    exist("カテゴリ")
                    // 「おすすめ」と表示されていること
                    exist("おすすめ")

                    /* 4.7インチ実機ではここから下は画面外(667pt に収まらない)ため送りながら確認する */
                    // 「ベストセラー」と表示されていること(下にスクロールして探す)
                    exist("ベストセラー", scroll: .down)
                    // おすすめの「ミニマルデザイン腕時計」の商品カードが表示されていること(下にスクロールして探す)
                    exist("#product_card_fashion_5", scroll: .down)
                }
            }
        }
    }
}
