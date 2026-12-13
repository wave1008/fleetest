// お気に入り.swift
// testbase: TC-70(SC-70)登録と一覧 / TC-72(SC-72)解除。TC-72 の「一覧から解除」は、一覧の ♡ が iOS の
// inapp-boost モードで状態を変えなかったため、一覧から開いた詳細の ♡ で解除する形で代える。
// 商品詳細の ♡(#btn_wishlist_toggle)でお気に入り登録/解除ができ、お気に入りタブに反映されることを検証。
// ♡ はトグルでラベルが「お気に入りに追加」↔「お気に入りから削除」に切り替わる(iOS / Android とも読める)。
// 誤った緑の対策: clearAppData() でゲストの空のお気に入りから始め(ゲストのお気に入りは起動し直すと空になる)、
// 未登録を確かめてから登録→確認→解除する。

import FTDSL

@TestClass
class お気に入りを登録解除できること {

    func beforeEach() {
        // アプリのデータを消去する(ゲストの空のお気に入りから始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("商品をお気に入りに登録し、解除できる")
    func S0010() {
        scenario {
            scene(1, "対象商品が未登録であることを確かめる") {
                action {
                    // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                }.expectation {
                    /* 下の「関連商品」のカードの ♡ も同じ名前なので ♡ボタンに絞る。iOS はボタン自身、Android はボタンの中の文字がこの名前を持つ */
                    // 上部の♡ボタンが「お気に入りに追加」であること(未登録の状態。iOS と Android で名前の持ち方が違うので両方の書き方で探す)
                    exist("#btn_wishlist_toggle&&お気に入りに追加||#btn_wishlist_toggle >> お気に入りに追加")
                }
            }
            scene(2, "お気に入りに登録する") {
                action {
                    // ♡ボタンをタップする
                    tap("#btn_wishlist_toggle")
                }.expectation {
                    // 上部の♡ボタンが「お気に入りから削除」に変わったこと(iOS と Android で名前の持ち方が違うので両方の書き方で探す)
                    exist("#btn_wishlist_toggle&&お気に入りから削除||#btn_wishlist_toggle >> お気に入りから削除")
                }
            }
            scene(3, "お気に入りタブに表示される") {
                action {
                    // 戻るボタンをタップする
                    tap("#btn_back")
                    // お気に入りタブをタップする
                    tap("#tab_wishlist")
                }.expectation {
                    // お気に入りタブが選ばれていること(ホームの同名の商品で通らないようにする)
                    select("#tab_wishlist").checkIsON()
                    // 「ミニマルデザイン腕時計」が一覧に表示されていること
                    exist("ミニマルデザイン腕時計")
                }
            }
            scene(4, "詳細で♡を外すとお気に入りが空に戻る") {
                action {
                    /* 一覧の♡のタップは iOS の inapp-boost モードで状態が変わらなかったので、詳細の ♡ で外す */
                    // お気に入りの「ミニマルデザイン腕時計」をタップする
                    tap("ミニマルデザイン腕時計")
                    // ♡ボタンをタップする(詳細の読み込みを5秒まで待つ)
                    tap("#btn_wishlist_toggle", waitSeconds: 5)
                    // 戻るボタンをタップする
                    tap("#btn_back")
                }.expectation {
                    // 「お気に入りは空です」と表示されていること
                    exist("お気に入りは空です")
                }
            }
        }
    }
}
