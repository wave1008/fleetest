// タブナビゲーション.swift
// testbase: TC-120(SC-120)下タブ相互遷移。scene7 は修正済みバグ(タブスタック汚染)の回帰テスト(testbase外の追加)。
// 下部タブが各セクションへ正しく着地する回帰テスト。
// かつて「ホーム/検索タブがカートを開く(タブスタック汚染)」不具合があり修正済み。
// 特に scene7 は旧バグの発火条件(詳細→追加→🛒→カートで [Home,Detail,Cart] を作った後の
// ホームタブ操作)を再現し、ホームへ着地することを確認する = 退行の番人。
// セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・修正版ビルドで採取。前提: お気に入りが空。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class タブが正しく遷移すること {

    // launchApp は直前画面から再開する。各 @Test の前に毎回実行され、
    // 以降の正規化・初期化は各シナリオの scene 1 が担う
    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    /// 対象商品(fashion_5)の行を削除して空にする(前回残留の初期化)。各行の削除ボタンは
    /// id=btn_remove_<productId> で一意。空カートなら空振りして無害。本シナリオはこの1商品のみ扱う。
    private func emptyCart() {
        // カートに腕時計の「削除」ボタンがあれば、タップして削除する
        ifCanSelect("#btn_remove_fashion_5", waitSeconds: 1) {
            // 腕時計の「削除」ボタンをタップする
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

    @Test("下部タブが各セクションへ正しく着地する")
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
            scene(2, "ホームタブ → ホーム") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                }.expectation {
                    // 「SUT Store」と表示されていること
                    exist("SUT Store")
                    // 「おすすめ」と表示されていること
                    exist("おすすめ")
                }
            }
            scene(3, "検索タブ → 検索") {
                action {
                    // 検索タブをタップする
                    tap("#tab_search")
                }.expectation {
                    // 「カテゴリから探す」と表示されていること
                    exist("カテゴリから探す")
                }
            }
            scene(4, "お気に入りタブ → お気に入り") {
                action {
                    // お気に入りタブをタップする
                    tap("#tab_wishlist")
                }.expectation {
                    // 「お気に入りは空です」と表示されていること
                    exist("お気に入りは空です")
                }
            }
            scene(5, "アカウントタブ → アカウント") {
                action {
                    // アカウントタブをタップする
                    tap("#tab_account")
                }.expectation {
                    // 「ログイン / 登録」と表示されていること
                    exist("ログイン / 登録")
                }
            }
            scene(6, "カートタブ → カート(空)") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
            scene(7, "汚染トリガ後もホームタブが正常(回帰)") {
                action {
                    /* [Home, Detail, Cart] のスタックを作る(旧バグの発火条件) */
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」の商品カードをタップする(おすすめの読み込みを5秒まで待つ)
                    tap("#product_card_fashion_5", waitSeconds: 5)
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                    /* 旧バグではここでカートが復元されて残留した。修正版はホームへ着地する */
                    // ホームタブをタップする(ホームへ着地する)
                    tap("#tab_home")
                }.expectation {
                    // 「SUT Store」と表示されていること
                    exist("SUT Store")
                    // 「おすすめ」と表示されていること
                    exist("おすすめ")
                }
            }
            scene(8, "後処理: カートを空に戻す") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")
                    // カートの腕時計の「削除」ボタンをタップする
                    tap("#btn_remove_fashion_5")
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
        }
    }
}
