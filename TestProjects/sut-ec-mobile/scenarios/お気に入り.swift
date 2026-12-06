// お気に入り.swift
// testbase: TC-70(SC-70)登録と一覧 / TC-72(SC-72)一覧から解除。
// 商品詳細の ♡(#btn_wishlist_toggle)でお気に入り登録/解除ができ、お気に入りタブに反映されることを検証。
// ♡ はトグルでラベルが「お気に入りに追加」↔「お気に入りから削除」に切り替わる(状態依存)。
// 偽の成功の対策: トグルは状態依存なので、まず「未登録」に初期化してから登録→確認→後処理で解除する。
// セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・修正版ビルドで採取。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class お気に入りを登録解除できること {

    // launchApp は直前画面から再開する。各 @Test の前に毎回実行され、
    // 以降の正規化・初期化は各シナリオの scene 1 が担う
    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    // お気に入りは実行を跨いで永続する。緑経路の後処理は scene 4 が担い、失敗時はここで外す
    // (失敗はシナリオ全体を中断するので scene 4 は実行されない)。一覧の♡は iOS inapp で
    // 効かないため(scene 4 と同じ理由)、詳細に入って #btn_wishlist_toggle で外す
    func afterEach() {
        // 戻るボタンがあればタップする
        ifCanSelect("#btn_back") {
            // 戻るボタンをタップする
            tap("#btn_back")
        }
        // お気に入りタブがあればタップする
        ifCanSelect("#tab_wishlist") {
            // お気に入りタブをタップする
            tap("#tab_wishlist")
        }
        // お気に入りに「ミニマルデザイン腕時計」があれば、詳細を開いて♡を外す
        ifCanSelect("#product_card_fashion_5", waitSeconds: 1) {
            // 「ミニマルデザイン腕時計」の商品カードをタップする
            tap("#product_card_fashion_5")
            // ♡ボタンをタップする(詳細の読み込みを5秒まで待つ)
            tap("#btn_wishlist_toggle", waitSeconds: 5)
            // 戻るボタンをタップする
            tap("#btn_back")
        }
    }

    @Test("商品をお気に入りに登録してタブで確認できる")
    func S0010() {
        scenario {
            scene(1, "対象商品を未登録状態にする(初期化)") {
                action {
                    // ホームタブをタップする(前回の続きの画面から始まってもホームにそろえる)
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」の商品カードをタップする(おすすめの読み込みを5秒まで待つ)
                    tap("#product_card_fashion_5", waitSeconds: 5)
                    // 「お気に入りから削除」があれば(登録済みなら)外して未登録にする
                    ifCanSelect("お気に入りから削除") {
                        // ♡ボタンをタップする
                        tap("#btn_wishlist_toggle")
                    }
                }.expectation {
                    /* ♡ の状態は contentDescription。Android(Compose)ではトグルの状態ラベルが
                       実機ツリーに label として安定露出せず解決不能。登録成立の横断的証拠は scene3
                       (お気に入りタブに商品が出る)で取る。in-place の状態確認は iOS 限定。 */
                    // iOS では「お気に入りに追加」と表示されていること(♡が未登録の状態)
                    ios {
                        // 「お気に入りに追加」と表示されていること
                        exist("お気に入りに追加")
                    }
                }
            }
            scene(2, "お気に入りに登録する") {
                action {
                    // ♡ボタンをタップする
                    tap("#btn_wishlist_toggle")
                }.expectation {
                    // iOS では「お気に入りから削除」と表示されていること(♡が登録済みに変わった。Android は scene 3 で確認)
                    ios {
                        // 「お気に入りから削除」と表示されていること
                        exist("お気に入りから削除")
                    }
                }
            }
            scene(3, "お気に入りタブに表示される") {
                action {
                    // 戻るボタンをタップする
                    tap("#btn_back")
                    // お気に入りタブをタップする
                    tap("#tab_wishlist")
                }.expectation {
                    // 「ミニマルデザイン腕時計」が一覧に表示されていること
                    exist("ミニマルデザイン腕時計")
                }
            }
            scene(4, "後処理: 詳細で♡を外して空に戻す") {
                action {
                    /* 一覧の♡タップは iOS inapp で toggle が発火しない(id/ラベルとも解決はするが状態不変)。
                       詳細に入り #btn_wishlist_toggle(scene2 で iOS/Android とも実証済み)で確実に外す。 */
                    // 「ミニマルデザイン腕時計」の商品カードをタップする
                    tap("#product_card_fashion_5")
                    // ♡ボタンをタップする(一覧から詳細への読み込みが非同期なので5秒まで待つ)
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
