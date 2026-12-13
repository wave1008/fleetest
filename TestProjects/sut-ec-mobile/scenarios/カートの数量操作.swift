// カートの数量操作.swift
// testbase TC-41(SC-41)数量増減と再計算 / TC-42(SC-42)数量1→0で自動削除。
// 対象:「ミニマルデザイン腕時計」¥18,000。clearAppData() でゲストの空のカートから始める
// (ゲストのカートは起動し直すと空になる。iOS / Android で確認)。
// #btn_qty_increment / #btn_qty_decrement はカート行のもの(1商品なので一意)。

import FTDSL

@TestClass
class カートの数量を操作できること {

    // 2 本の @Test がどちらも「空カート + 腕時計1点」から始まるので前提整備は beforeEach に置く。
    // 着地の確認は各シナリオの scene 1 で行う
    func beforeEach() {
        // アプリのデータを消去する(ゲストの空のカートから始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
        // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
        tap("ミニマルデザイン腕時計", waitSeconds: 5)
        // 「カートに追加」ボタンをタップする
        tap("#btn_add_to_cart")
        // 右上のカートのアイコンをタップする
        tap("#btn_open_cart")
    }

    @Test("カートで数量を増減でき、合計が再計算される")
    func S0010() {
        scenario {
            scene(1, "腕時計を入れたカートが表示されている(beforeEach の着地確認)") {
                expectation {
                    // 「合計」と表示されていること
                    exist("合計")
                    /* 行の金額・小計も同じ金額になるので、「合計」の右の金額だけを読む(iOS では #text_cart_total の中に子が出ない) */
                    // 合計が「¥18,000」であること(1点の金額)
                    select("合計:right").textIs("¥18,000")
                }
            }
            scene(2, "数量を増やすと合計が倍になる") {
                action {
                    // 「数量を増やす」ボタン(＋)をタップする
                    tap("#btn_qty_increment")
                }.expectation {
                    // 合計が「¥36,000」であること(¥18,000 × 2 に再計算)
                    select("合計:right").textIs("¥36,000")
                }
            }
            scene(3, "数量を減らすと合計が元に戻る") {
                action {
                    // 「数量を減らす」ボタン(−)をタップする(2から1へ)
                    tap("#btn_qty_decrement")
                }.expectation {
                    // 合計が「¥18,000」であること(¥18,000 × 1 に再計算)
                    select("合計:right").textIs("¥18,000")
                }
            }
            scene(4, "削除するとカートが空に戻る") {
                action {
                    // 腕時計の「削除」ボタンをタップする
                    tap("削除")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
        }
    }

    // TC-42(SC-42)準拠: 数量1で − → 明細が自動削除される、を期待する。
    // 【現状 RED / 不具合 D-01】実装は数量1で #btn_qty_decrement が disabled で削除されない
    // (削除はゴミ箱のみ)。仕様違反のため本テストは意図的に RED。修正(1→0自動削除の実装)で緑化する。
    @Test("数量1から減らしてカートから削除できる")
    func S0020() {
        scenario {
            scene(1, "腕時計を入れたカートが表示されている(beforeEach の着地確認)") {
                expectation {
                    // 「合計」と表示されていること
                    exist("合計")
                }
            }
            scene(2, "数量1で − を押すと明細が削除される(TC-42)") {
                action {
                    // 「数量を減らす」ボタン(−)をタップする(期待: 1→0 で自動削除)
                    tap("#btn_qty_decrement")
                }.expectation {
                    // 「カートは空です」と表示されていること(現状は削除されず RED。不具合 D-01)
                    exist("カートは空です")
                }
            }
        }
    }
}
