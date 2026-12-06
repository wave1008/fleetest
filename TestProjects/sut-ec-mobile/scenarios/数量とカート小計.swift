// 数量とカート小計.swift
// testbase: TC-33(SC-33)数量指定でカート追加(数量3→カートに数量3で反映)。
// 商品詳細の数量ステッパー(#btn_qty_increment)で個数を増やして追加すると、
// カートの小計/合計に単価×個数が反映されることを検証する。
// 偽の成功の対策: カートを空にしてから 3 個(¥18,000×3=¥54,000)追加し、¥54,000 の出現で確認。
// セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・修正版ビルドで採取。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class 数量を指定してカートに追加できること {

    // launchApp は直前画面から再開する。各 @Test の前に毎回実行され、
    // 以降の正規化・初期化は各シナリオの scene 1 が担う
    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    /// 対象商品(fashion_5)の行を削除して空にする(初期化)。各行の削除ボタンは id=btn_remove_<productId> で一意。
    /// 空カートなら空振りして無害。本スイートはこの1商品のみ扱う。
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

    @Test("数量を3にして追加すると小計に反映される")
    func S0010() {
        scenario {
            scene(1, "初期化: カートを空にする") {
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
            scene(2, "詳細で数量を3にしてカートに追加する") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」の商品カードをタップする(おすすめの読み込みを5秒まで待つ)
                    tap("#product_card_fashion_5", waitSeconds: 5)
                    // 「数量を増やす」ボタン(＋)をタップする(1から2へ)
                    tap("#btn_qty_increment")
                    // 「数量を増やす」ボタン(＋)をタップする(2から3へ)
                    tap("#btn_qty_increment")
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                }.expectation {
                    // 「合計」が表示されていること
                    exist("合計")
                    // 「¥54,000」が表示されていること(¥18,000 × 3。カートを空にしてあるので数量が反映された証拠)
                    exist("¥54,000")
                }
            }
            scene(3, "後処理: カートを空に戻す") {
                action {
                    // 商品の「削除」ボタンをタップする
                    tap("#btn_remove_fashion_5")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
        }
    }
}
