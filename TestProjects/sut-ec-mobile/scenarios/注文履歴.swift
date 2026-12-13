// 注文履歴.swift
// testbase: user-manual §7「注文履歴」。「自分で確定した注文が『準備中』で追加されていく」を検証する。
//
// 自己完結させる: シナリオの実行順は保証されないので、注文を1件自分で確定してから履歴を見る。
// チェックアウト.swift と前提の作り方が重なるが(注文の準備.swift で共有)、主張が違う ——
// あちらは完了画面、こちらは履歴への反映とステータス。
//
// 誤った緑の対策: 完了画面の注文番号(#text_order_id。表示は「#ord_…」)を控え、履歴ではその番号の行
// (#order_row_ord_…)の中を確かめる(アカウントは実行ごとに新しいが、別の注文の行で通らないようにする)。

import FTDSL

@TestClass
class 注文履歴に確定した注文が並ぶこと {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("確定した注文を注文履歴で確認できる")
    func S0010() {
        scenario {
            scene(1, "新しいアカウントで登録し、お届け先・お支払い方法を追加する") {
                action {
                    let email = 注文の準備.実行ごとのメールアドレス("[orderhistory]")
                    注文の準備.新しいアカウントで登録する("[orderhistory]", email: email)
                    注文の準備.お届け先を追加する("[orderhistory]")
                    注文の準備.お支払い方法を追加する()
                }.expectation {
                    // 「ログアウト」ボタンが表示されていること(下にスクロールして探す)
                    exist("#btn_logout", scroll: .down)
                }
            }
            scene(2, "注文を1件確定して注文番号をメモする") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                    // 「レジに進む」ボタンをタップする
                    tap("#btn_checkout")
                    // 「注文を確定する」ボタンをタップする
                    tap("#btn_place_order")
                    // 完了画面の注文番号をメモする
                    select("#text_order_id").memoTextAs("orderNo")
                }.expectation {
                    // 「ご注文ありがとうございます」と表示されていること
                    exist("ご注文ありがとうございます")
                }
            }
            scene(3, "注文履歴にその注文が準備中で並ぶ") {
                action {
                    // 「買い物を続ける」ボタンをタップする
                    tap("#btn_continue_shopping")
                    // アカウントタブをタップする
                    tap("#tab_account")
                    // 「注文履歴」をタップする
                    tap("#btn_orders")
                }.expectation {
                    /* 完了画面の表示は「#ord_…」、履歴の行の id は「order_row_ord_…」 */
                    // メモした注文番号から行を特定する
                    let row = "#order_row_" + String(readMemo("orderNo").drop(while: { $0 == "#" }))
                    // メモした注文番号の行に「準備中」と表示されていること
                    exist(row + " >> 準備中")
                    // メモした注文番号の行に「¥18,000」と表示されていること(ミニマルデザイン腕時計1点の合計。送料無料)
                    exist(row + " >> ¥18,000")
                    // メモした注文番号の行に「1点」と表示されていること
                    exist(row + " >> 1点")
                }
            }
        }
    }
}
