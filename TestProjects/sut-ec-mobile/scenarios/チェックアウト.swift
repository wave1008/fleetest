// チェックアウト.swift
// testbase: user-manual §6「ご注文手続き（チェックアウト）」/ §7 注文履歴の前段。
// 「カート → レジ → 注文確定」ハッピーパス。前提(実行ごとに新しいアカウント・お届け先・お支払い方法)は 注文の準備.swift で作る。
//
// 誤った緑の対策: 注文確定でカートが空になることを最後に確認するため、scene 2 で最初に空であることを確かめる
// (ここを飛ばすと「もともと空だった」のか「注文で空になった」のか区別できない)。
// clearAppData() で始めるので、ログアウトした状態から始まる(前の実行のログインは残らない)。

import FTDSL

@TestClass
class チェックアウトできること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("カートからレジに進み、注文を確定できる")
    func S0010() {
        scenario {
            scene(1, "新しいアカウントで登録し、お届け先・お支払い方法を追加する") {
                action {
                    let email = 注文の準備.実行ごとのメールアドレス("[checkout]")
                    注文の準備.新しいアカウントで登録する("[checkout]", email: email)
                    注文の準備.お届け先を追加する("[checkout]")
                    注文の準備.お支払い方法を追加する()
                }.expectation {
                    /* ログイン済みの証拠。未ログインなら #btn_login のままここで落ちる */
                    // 「ログアウト」ボタンが表示されていること(下にスクロールして探す)
                    exist("#btn_logout", scroll: .down)
                }
            }
            scene(2, "新しいアカウントのカートが空であることを確かめる") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
            scene(3, "商品をカートに入れる") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                }.expectation {
                    // 「ミニマルデザイン腕時計」が表示されていること(scene 2 で空を確認済みなので存在=今回の追加)
                    exist("ミニマルデザイン腕時計")
                    // 「レジに進む」ボタンが表示されていること
                    exist("#btn_checkout")
                }
            }
            scene(4, "レジに進み、両方が選択済みで注文を確定できる") {
                action {
                    // 「レジに進む」ボタンをタップする
                    tap("#btn_checkout")
                }.expectation {
                    /* 住所と支払い方法が選ばれるまで確定できない仕様(scene 1 で用意済み) */
                    // 「注文を確定する」ボタンが表示されていること
                    exist("#btn_place_order")
                    // 「注文を確定する」ボタンが押せる状態であること(住所と支払い方法が選ばれている)
                    select("#btn_place_order").enabledIsTrue()
                    // 注文の合計金額が表示されていること
                    exist("#text_order_total")
                }
            }
            scene(5, "注文完了画面に注文番号が出る") {
                action {
                    // 「注文を確定する」ボタンをタップする
                    tap("#btn_place_order")
                }.expectation {
                    // 「ご注文ありがとうございます」と表示されていること
                    exist("ご注文ありがとうございます")
                    // 注文番号が表示されていること
                    exist("#text_order_id")
                }
            }
            scene(6, "注文でカートが空になる") {
                action {
                    // 「買い物を続ける」ボタンをタップする
                    tap("#btn_continue_shopping")
                    // カートタブをタップする
                    tap("#tab_cart")
                }.expectation {
                    // 「カートは空です」と表示されていること(scene 3 で商品ありを確認済みなので空=注文で消えた)
                    exist("カートは空です")
                }
            }
        }
    }
}
