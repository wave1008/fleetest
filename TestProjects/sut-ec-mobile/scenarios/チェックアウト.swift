// チェックアウト.swift
// testbase: user-manual §6「ご注文手続き（チェックアウト）」/ §7 注文履歴の前段。
// SUT Store（com.sutec.mobile）の「カート → レジ → 注文確定」ハッピーパス。既存17本で唯一
// 未カバーだった金銭の経路。セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・inapp-boost モードで採取。
//
// 前提の作り方（このシナリオの肝）:
//   サーバーはユーザーをシードせず、DB は dev コンテナの再作成ごとに作り直される。さらに
//   チェックアウト画面の「住所を追加」「支払い方法を追加」には id が無い（MCP も「安定セレクタ
//   無し」と申告する）。そこで前提は **id のあるアカウント配下の画面から** 冪等に作る:
//     - 未登録なら登録、登録済みなら「登録に失敗しました」が出るのでログインへ回る
//     - 住所／支払い方法は空表示が出たときだけ追加する
//   どちらの環境から始めても同じ状態に収束する。
//
// 偽の成功の対策: カートはセッションを跨いで累積するので scene 2 で空に初期化する。
// 注文確定でカートが空になることを最後に確認するため、ここを飛ばすと「もともと空だった」
// のか「注文で空になった」のか区別できない。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class チェックアウトできること {

    private let 氏名 = "E2E チェックアウト"
    private let メール = "e2e-checkout@example.com"
    private let パスワード = "Passw0rd1!"

    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    /// **未ログイン状態へ戻す**。他のシナリオ(タブナビゲーション・言語切替 等)はアカウント画面に
    /// 「ログイン / 登録」が出ることを前提にしており、ログインしたまま抜けると軒並み落ちる
    /// (2026-08-10 に実際に5本落とした)。失敗はシナリオ全体を中断するので、緑経路の scene ではなく
    /// afterEach に置く。住所・支払い方法・注文履歴はサーバー側に残るが、未ログインなら見えない
    func afterEach() {
        // 戻るボタンがあればタップする
        ifCanSelect("#btn_back") {
            // 戻るボタンをタップする
            tap("#btn_back")
        }
        // アカウントタブがあればタップする
        ifCanSelect("#tab_account") {
            // アカウントタブをタップする
            tap("#tab_account")
        }
        // 「ログアウト」ボタンがあればタップする(1秒待って探す)
        ifCanSelect("#btn_logout", waitSeconds: 1) {
            // 「ログアウト」ボタンをタップする
            tap("#btn_logout")
        }
    }

    /// ログイン状態にする。**登録を先に試す** —— 未登録の環境では登録が唯一の入口で、
    /// 登録済みなら同じ画面に「登録に失敗しました」が出るのでログインへ回れる。
    /// 逆順（ログイン先行）だと失敗表示が出るまで待つ分だけ遅い。
    private func ensureSignedIn() {
        // アカウントタブをタップする
        tap("#tab_account")

        /* ログアウト中のときだけ入口ボタンが出る(ログイン中は #btn_logout) */
        // 「ログイン / 登録」ボタンがあれば、登録してログインする(1秒待って探す)
        ifCanSelect("#btn_login", waitSeconds: 1) {
            // 「ログイン / 登録」ボタンをタップする
            tap("#btn_login")
            // 「アカウントを作成」ボタンをタップする
            tap("#btn_goto_signup")
            // 「お名前」欄に氏名を入力する
            type("#field_name", 氏名)
            // 「メールアドレス」欄にメールアドレスを入力する
            type("#field_email", メール)
            // 「パスワード」欄にパスワードを入力する
            type("#field_password", パスワード)
            // Enter を押してキーボードを閉じる(「登録」ボタンがキーボードに隠れるため)
            pressEnter()
            // 「登録」ボタンをタップする
            tap("#btn_signup")
            // 「登録に失敗しました」が出ていれば、ログインし直す(2秒待って探す)
            ifCanSelect("登録に失敗しました", waitSeconds: 2) {
                // 「ログインへ」ボタンをタップする
                tap("#btn_goto_login")
                // 「メールアドレス」欄にメールアドレスを入力する
                type("#field_email", メール)
                // 「パスワード」欄にパスワードを入力する
                type("#field_password", パスワード)
                // Enter を押してキーボードを閉じる
                pressEnter()
                // 「ログイン」ボタンをタップする
                tap("#btn_login")
            }
        }
    }

    /// お届け先が1件も無ければ追加する。**チェックアウト画面の「住所を追加」は使わない** ——
    /// あちらには id が無く、シナリオから安定して指せない
    private func ensureAddress() {
        // アカウントタブをタップする
        tap("#tab_account")
        // 「お届け先住所」をタップする
        tap("#btn_addresses")
        // 「登録済みの住所がありません」が出ていれば、住所を追加する(1秒待って探す)
        ifCanSelect("登録済みの住所がありません", waitSeconds: 1) {
            // 右上の「追加」ボタンをタップする
            tap("#btn_add_address")
            // 「氏名」欄に氏名を入力する
            type("#field_full_name", 氏名)
            // 「郵便番号」欄に郵便番号を入力する
            type("#field_postal_code", "1000001")
            // 「都道府県」欄に都道府県を入力する
            type("#field_prefecture", "東京都")
            // 「市区町村」欄に市区町村を入力する
            type("#field_city", "千代田区")
            // 「番地・建物名」欄に番地を入力する
            type("#field_address_line", "千代田1-1")

            /* 住所のフォームはスクロールしない。キーボードが出ている間 #field_phone はその下。Compose の iOS は欄の外を叩いても
               閉じず Return でだけ閉じる(欄の確定操作なので type は自動で実行しない)。hideKeyboard は閉じなければ Enter まで送る */
            // キーボードを閉じる(電話番号欄がキーボードの下に隠れるため)
            hideKeyboard()
            // 「電話番号」欄に電話番号を入力する
            type("#field_phone", "09012345678")

            /* 電話番号のキーボードには Return が無い(pressEnter は断られる)。Return のある欄へ焦点を移してから閉じる */
            // 「番地・建物名」欄をタップする(電話番号のキーボードに Return が無いため)
            tap("#field_address_line")
            // Enter を押してキーボードを閉じる
            pressEnter()
            // 「保存」ボタンをタップする
            tap("#btn_save")
        }
        // 戻るボタンをタップする
        tap("#btn_back")
    }

    /// お支払い方法が1件も無ければ追加する（理由は ensureAddress と同じ）
    private func ensurePayment() {
        // アカウントタブをタップする
        tap("#tab_account")
        // 「お支払い方法」をタップする
        tap("#btn_payments")
        // 「登録済みのお支払い方法がありません」が出ていれば、お支払い方法を追加する(1秒待って探す)
        ifCanSelect("登録済みのお支払い方法がありません", waitSeconds: 1) {
            // 右上の「追加」ボタンをタップする
            tap("#btn_add_payment")
            // 「ブランド」欄にカードのブランドを入力する
            type("#field_card_brand", "VISA")
            // 「カード番号」欄にカード番号を入力する
            type("#field_card_number", "4111111111111111")
            // 「名義人」欄に名義人を入力する
            type("#field_card_holder", "E2E TEST")
            // 「有効期限（月）」欄に月を入力する
            type("#field_expiry_month", "12")
            // 「有効期限（年）」欄に年を入力する
            type("#field_expiry_year", "2030")

            /* 有効期限は数字のキーボードで Return が無い(pressEnter は断られる)。Return のある欄へ焦点を移してから閉じる */
            // 「名義人」欄をタップする(数字のキーボードに Return が無いため)
            tap("#field_card_holder")
            // Enter を押してキーボードを閉じる
            pressEnter()
            // 「保存」ボタンをタップする
            tap("#btn_save")
        }
        // 戻るボタンをタップする
        tap("#btn_back")
    }

    /// 対象商品の行を削除して空にする。行の削除ボタンは id=btn_remove_<productId> で一意。
    /// 空カートなら空振りして無害
    private func emptyCart() {
        // ミニマルデザイン腕時計の「削除」ボタンがあればタップする(1秒待って探す)
        ifCanSelect("#btn_remove_fashion_5", waitSeconds: 1) {
            // ミニマルデザイン腕時計の「削除」ボタンをタップする
            tap("#btn_remove_fashion_5")
        }
    }

    @Test("カートからレジに進み、注文を確定できる")
    func S0010() {
        scenario {
            scene(1, "ログイン状態とお届け先・お支払い方法を用意する") {
                action {
                    // ログインする
                    ensureSignedIn()
                    // お届け先を用意する
                    ensureAddress()
                    // お支払い方法を用意する
                    ensurePayment()
                }.expectation {
                    /* ログイン済みの証拠。未ログインなら #btn_login のままここで落ちる */
                    // 「ログアウト」ボタンが表示されていること(下にスクロールして探す)
                    exist("#btn_logout", scroll: .down)
                }
            }
            scene(2, "カートを空にして初期化する") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")
                    // カートの商品を削除する
                    emptyCart()
                }.expectation {
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                }
            }
            scene(3, "商品をカートに入れる") {
                action {
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」の商品カードをタップする(おすすめの読み込みを5秒まで待つ)
                    tap("#product_card_fashion_5", waitSeconds: 5)
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 1秒待つ(「カートに追加しました」の表示が落ち着くまで)
                    wait(1)
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                }.expectation {
                    // ミニマルデザイン腕時計が表示されていること(scene2 で空を確認済みなので存在=今回の追加)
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
                    /* 住所と支払い方法が選ばれるまで確定できない仕様（scene1 で用意済み） */
                    // 「注文を確定する」ボタンが表示されていること
                    exist("#btn_place_order")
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
                    // 「カートは空です」と表示されていること(scene3 で商品ありを確認済みなので空=注文で消えた)
                    exist("カートは空です")
                }
            }
        }
    }
}
