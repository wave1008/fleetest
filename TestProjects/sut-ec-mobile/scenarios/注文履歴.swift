// 注文履歴.swift
// testbase: user-manual §7「注文履歴」。「自分で確定した注文が『準備中』で追加されていく」を検証する。
// セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・inapp-boost モードで採取。
//
// **自己完結させる理由**: シナリオの実行順は保証されない(_Main.swift は discovery のみ)ので、
// 「チェックアウトが先に走っている」に依存できない。よって注文を1件自分で確定してから履歴を見る。
// チェックアウト.swift と前提の作り方が重なるが、**主張が違う** —— あちらは完了画面、
// こちらは履歴への反映とステータス。準備が重なるのは準備だから。
//
// **注文詳細を開く手順は入れていない**: 履歴の行は id が生成 ID(#order_row_ord_b26b7852)で、
// 一覧のコンテナにも画面にも id が無い。行を安定して指す手段が現状のアプリには無く、
// MCP も生成 ID をそのまま勧めてくる(別環境では存在しない値)。行に安定 id が付いたら足す。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class 注文履歴に確定した注文が並ぶこと {

    // **アカウントはシナリオごとに分ける**。カートも注文履歴もサーバ側でアカウント単位なので、
    // チェックアウト.swift と同じアカウントだと並列実行で互いのカートに商品が混ざり、
    // 合計が 18,000 でなく 36,000 になって履歴の照合が落ちる(2026-08-27 に DB の実データで確認)
    private let 氏名 = "E2E 注文履歴"
    private let メール = "e2e-orderhistory@example.com"
    private let パスワード = "Passw0rd1!"

    func beforeEach() {
        // アプリを起動する
        launchApp()
    }

    /// **未ログイン状態へ戻す**(理由は チェックアウト.swift の afterEach と同じ)。
    /// 他のシナリオはアカウント画面に「ログイン / 登録」が出ることを前提にしている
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

        /* 4.7インチ実機ではアカウント画面の下端が下部タブバーに潜る(D-02)。末尾まで送ってから
           押さないと、タップがタブ「カート」に当たりログアウトできない */
        // 「ログアウト」ボタンがあれば、画面の末尾までスクロールしてタップする(1秒待って探す)
        ifCanSelect("#btn_logout", waitSeconds: 1) {
            // 画面の末尾までスクロールする
            scrollToBottom()
            // 「ログアウト」ボタンをタップする
            tap("#btn_logout")
        }
    }

    /// ログイン状態にする。未登録なら登録、登録済みなら「登録に失敗しました」からログインへ回る
    /// (サーバーはユーザーをシードせず、dev の DB はコンテナ再作成ごとに作り直されるため)
    private func ensureSignedIn() {
        // アカウントタブをタップする
        tap("#tab_account")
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

    /// お届け先・お支払い方法を1件ずつ用意する。**チェックアウト画面の追加ボタンは使わない**
    /// —— あちらには id が無く、シナリオから安定して指せない
    private func ensureAddressAndPayment() {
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

    @Test("確定した注文が注文履歴に準備中で並ぶ")
    func S0010() {
        scenario {
            scene(1, "ログイン状態とお届け先・お支払い方法を用意する") {
                action {
                    // ログインする
                    ensureSignedIn()
                    // お届け先とお支払い方法を用意する
                    ensureAddressAndPayment()
                }.expectation {
                    // 「ログアウト」ボタンが表示されていること(下にスクロールして探す)
                    exist("#btn_logout", scroll: .down)
                }
            }
            scene(2, "注文を1件確定して履歴に載せる材料を作る") {
                action {
                    // カートタブをタップする
                    tap("#tab_cart")

                    /* カートは実行を跨いで累積する。空に初期化しないと「入れた1点」が曖昧になる */
                    // ミニマルデザイン腕時計の「削除」ボタンがあればタップする(1秒待って探す)
                    ifCanSelect("#btn_remove_fashion_5", waitSeconds: 1) {
                        // ミニマルデザイン腕時計の「削除」ボタンをタップする
                        tap("#btn_remove_fashion_5")
                    }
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
                    // 「レジに進む」ボタンをタップする
                    tap("#btn_checkout")
                    // 「注文を確定する」ボタンをタップする
                    tap("#btn_place_order")
                }.expectation {
                    // 「ご注文ありがとうございます」と表示されていること
                    exist("ご注文ありがとうございます")
                    // 注文番号が表示されていること
                    exist("#text_order_id")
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
                    /* §7 の表示項目。scene2 で確定した注文がここに出る */
                    // 「準備中」と表示されていること
                    exist("準備中")
                    // 「¥18,000」と表示されていること(ミニマルデザイン腕時計1点の合計。送料無料)
                    exist("¥18,000")
                    // 「1点」と表示されていること
                    exist("1点")
                }
            }
        }
    }
}
