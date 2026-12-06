// 商品詳細表示.swift
// testbase TC-30(SC-30)詳細情報表示 + TC-32(SC-32)割引表示。
// TC-30 指定 SKU:「ワイヤレスイヤホン Pro(electronics_1)」= ブランド サウンドウェーブ / ¥8,900 /
//   定価 ¥12,000 取消線 / -25% / 在庫あり / ベストセラー・Prime タグ。
// TC-32 割引率は整数除算の切り捨て(四捨五入ではない):
//   electronics_1 = (12000-8900)*100/12000 = 25.83… → -25%
//   electronics_3(メカニカルキーボード)= (15000-12500)*100/15000 = 16.67… → -16%
// セレクタは修正版ビルドで採取(#product_card_electronics_1/3, #chip_category_electronics, #text_price)。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class 商品詳細が表示されること {

    // launchApp は直前画面から再開する。各 @Test の前に毎回実行され、
    // 以降の正規化・初期化は各シナリオの scene 1 が担う
    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    @Test("商品詳細に情報と割引が表示される")
    func S0010() {
        scenario {
            scene(1, "ワイヤレスイヤホン Pro の詳細を開く") {
                action {
                    // 検索タブをタップする
                    tap("#tab_search")
                    // 「家電・電化製品」カテゴリのチップをタップする
                    tap("#chip_category_electronics")
                    // 商品カード「ワイヤレスイヤホン Pro」をタップする
                    tap("#product_card_electronics_1")
                }.expectation {
                    // 商品名「ワイヤレスイヤホン Pro」が表示されていること
                    exist("ワイヤレスイヤホン Pro")
                    // ブランド「サウンドウェーブ」が表示されていること
                    exist("サウンドウェーブ")
                    // 「在庫あり」と表示されていること
                    exist("在庫あり")
                    // 「ベストセラー」と表示されていること
                    exist("ベストセラー")
                    // 「Prime」と表示されていること
                    exist("Prime")
                    // 「カートに追加」ボタンが表示されていること
                    exist("#btn_add_to_cart")
                }
            }
            scene(2, "割引価格と割引率(切り捨て)が表示される") {
                expectation {
                    // 「¥8,900」と表示されていること(割引後価格)
                    exist("¥8,900")
                    // 「¥12,000」と表示されていること(定価。取消線)
                    exist("¥12,000")
                    // 「-25%」と表示されていること(25.83を切り捨てて25)
                    exist("-25%")
                }
            }
            scene(3, "別商品でも割引率は切り捨て表示される(TC-32)") {
                action {
                    // 戻るボタンをタップする
                    tap("#btn_back")
                    // 商品カード「メカニカルキーボード」をタップする
                    tap("#product_card_electronics_3")
                }.expectation {
                    // 「¥12,500」と表示されていること(割引後価格)
                    exist("¥12,500")
                    // 「¥15,000」と表示されていること(定価)
                    exist("¥15,000")
                    // 「-16%」と表示されていること(16.67を切り捨てて16。四捨五入なら17で誤り)
                    exist("-16%")
                }
            }
        }
    }
}
