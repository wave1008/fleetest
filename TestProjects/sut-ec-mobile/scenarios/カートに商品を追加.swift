// カートに商品を追加.swift
// testbase: TC-40(SC-40)カート表示 / TC-01 手順1-3(商品→カート追加→カートに表示)の基礎ハッピーパス。
// SUT Store（com.sutec.mobile）の「商品をカートに追加」ハッピーパス。
// セレクタは iPhone 17 Pro（iOS 27.0）/ja_JP・修正版ビルド（2026-07-20）で実機採取済み。
// 主要導線に accessibilityIdentifier が付いたため id 指定へ移行（旧・順序依存の .button[N] を撤去）。
// タブスタック汚染バグ（ホームタブがカートを開く）は修正済みで、#tab_home が正常にホームへ遷移する。
//
// 偽の成功の対策（維持）: カートはセッションを跨いで保持され累積する。単なる存在確認だと前回残留で緑になり
// 追加失敗を見逃す。→ 冒頭で全行削除して「空」に初期化し（scene1）、追加後の存在確認を意味あるものにする。
// 末尾で追加分を削除して副作用を残さない（scene4 + 失敗時は afterEach）。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class カートに商品を追加できること {

    // launchApp は直前画面から再開する。各 @Test の前に毎回実行され、
    // 以降の正規化・初期化は各シナリオの scene 1 が担う
    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    /// 対象商品(fashion_5)の行を削除して空にする（偽の成功の防止の初期化）。
    /// 各行の削除ボタンは id=btn_remove_<productId> で一意。空カートなら空振りして無害。本スイートはこの1商品のみ扱う。
    private func emptyCart() {
        // 商品の「削除」ボタンがあればタップする(カートが空でなければ)
        ifCanSelect("#btn_remove_fashion_5", waitSeconds: 1) {
            // 商品の「削除」ボタンをタップする
            tap("#btn_remove_fashion_5")
        }
    }

    // カートは実行を跨いで累積する。緑経路の後処理 scene に加えて afterEach でも空へ戻す —
    // 失敗はシナリオ全体を中断するので、後処理 scene は失敗時に実行されない
    func afterEach() {
        // 戻るボタンがあればタップする
        ifCanSelect("#btn_back") {
            // 戻るボタンをタップする
            tap("#btn_back")
        }
        // カートタブがあればタップする
        ifCanSelect("#tab_cart") {
            // カートタブをタップする
            tap("#tab_cart")
        }
        // カートを空にする
        emptyCart()
    }

    @Test("おすすめの商品をカートに追加できる")
    func S0010() {
        scenario {
            scene(1, "カートを空にして初期化する") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")
                    // カートを空にする
                    emptyCart()
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
            scene(2, "ホームからおすすめ商品の詳細を開く") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」の商品カードをタップする(おすすめの読み込みを5秒まで待つ)
                    tap("#product_card_fashion_5", waitSeconds: 5)
                }.expectation {
                    // 「在庫あり」と表示されていること
                    exist("在庫あり")
                    // 「カートに追加」ボタンが表示されていること
                    exist("#btn_add_to_cart")
                }
            }
            scene(3, "カートに追加し、空だったカートに入ることを確認する") {
                action {
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 1秒待つ(「カートに追加しました」の表示が落ち着くまで)
                    wait(1)
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                }.expectation {
                    // 「合計」が表示されていること(合計は商品があるときだけ出る)
                    exist("合計")
                    // 「ミニマルデザイン腕時計」が表示されていること(scene 1 で空を確認済みなので今回の追加が成立した)
                    exist("ミニマルデザイン腕時計")
                }
            }
            scene(4, "後処理: カートを空に戻す") {
                action {
                    // 追加した商品の「削除」ボタンをタップする(副作用を残さない)
                    tap("#btn_remove_fashion_5")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
        }
    }
}
