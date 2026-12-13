// タブナビゲーション.swift
// testbase: TC-120(SC-120)下タブ相互遷移(各画面へ遷移し、選択タブがハイライトされる)。
// scene 6・7 は修正済みバグ(タブスタック汚染)の回帰テスト(testbase外の追加):
// 旧バグの発火条件(詳細→「カートに追加」→右上のカートのアイコンで [Home,Detail,Cart] を作った後のホームタブ操作)を再現し、
// ホームへ着地することを確認する。
// clearAppData() で始めるので、ログアウト・空のカート・空のお気に入りの状態から始まる(iOS / Android で確認)。

import FTDSL

@TestClass
class タブが正しく遷移すること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウト・空のカート・空のお気に入りから始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("下部タブで各セクションへ移動できる")
    func S0010() {
        scenario {
            scene(1, "カートタブ → カート(空)") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                    // カートタブが選択されていること
                    select("#tab_cart").checkIsON()
                }
            }
            scene(2, "ホームタブ → ホーム") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                }.expectation {
                    // 「SUT Store」と表示されていること
                    exist("SUT Store")
                    // 「おすすめ」と表示されていること
                    exist("おすすめ")
                    // ホームタブが選択されていること
                    select("#tab_home").checkIsON()
                }
            }
            scene(3, "検索タブ → 検索") {
                action {
                    // 検索タブをタップする
                    tap("#tab_search")
                }.expectation {
                    // 「カテゴリから探す」と表示されていること
                    exist("カテゴリから探す")
                    // 検索タブが選択されていること
                    select("#tab_search").checkIsON()
                }
            }
            scene(4, "お気に入りタブ → お気に入り") {
                action {
                    // お気に入りタブをタップする
                    tap("#tab_wishlist")
                }.expectation {
                    // 「お気に入りは空です」と表示されていること
                    exist("お気に入りは空です")
                    // お気に入りタブが選択されていること
                    select("#tab_wishlist").checkIsON()
                }
            }
            scene(5, "アカウントタブ → アカウント") {
                action {
                    // アカウントタブをタップする
                    tap("#tab_account")
                }.expectation {
                    // 「ログイン / 登録」と表示されていること
                    exist("ログイン / 登録")
                    // アカウントタブが選択されていること
                    select("#tab_account").checkIsON()
                }
            }
            scene(6, "汚染トリガのスタックを作る(回帰の前提)") {
                action {
                    /* [Home, Detail, Cart] のスタックを作る(旧バグの発火条件) */
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                }.expectation {
                    // カートの合計が表示されていること(発火条件のカート画面に着いた)
                    exist("#text_cart_total")
                }
            }
            scene(7, "汚染トリガ後にホームタブを押すとホームへ着地する(回帰)") {
                action {
                    /* 旧バグではここでカートが復元されて残留した */
                    // ホームタブをタップする
                    tap("#tab_home")
                }.expectation {
                    // 「SUT Store」と表示されていること
                    exist("SUT Store")
                    // 「おすすめ」と表示されていること
                    exist("おすすめ")
                    // ホームタブが選択されていること
                    select("#tab_home").checkIsON()
                }
            }
        }
    }
}
