// 注文の準備.swift
// チェックアウト.swift と 注文履歴.swift が共有する前提づくり(新しいアカウントの登録・お届け先・お支払い方法)。
// アカウントは実行のたびに別のメールアドレスで登録する: カートと注文履歴はサーバー側でアカウント単位なので、
// 同じアカウントだと iOS と Android を同時に回したときに互いのカートが混ざり、相手の注文も履歴に並ぶ。
// 新しいアカウントはカート・注文履歴・お届け先・お支払い方法がどれも空から始まる。
// チェックアウト画面の「住所を追加」「支払い方法を追加」には id が無いので、id のあるアカウント配下の画面から作る。
// 氏名・パスワード・メールアドレスのひな形は dataset/accounts.json(キーは呼び手が渡す)。

import Foundation
import FTDSL

enum 注文の準備 {

    /// ひな形のメールアドレス(dataset の id)の @ の前に、実行ごとに違う8文字を足す
    static func 実行ごとのメールアドレス(_ key: String) -> String {
        let base = account("\(key).id")
        let suffix = UUID().uuidString.prefix(8).lowercased()
        return base.replacingOccurrences(of: "@", with: "-\(suffix)@")
    }

    /// ログアウトした状態(clearAppData() の直後)から、新しいアカウントを登録してログインする
    @DescribeCommands
    static func 新しいアカウントで登録する(_ key: String, email: String) {
        // アカウントタブをタップする
        tap("#tab_account")
        // 「ログイン / 登録」ボタンをタップする(ログイン状態の確認が終わって出るまで5秒まで待つ)
        tap("#btn_login", waitSeconds: 5)
        // 「アカウントを作成」ボタンをタップする
        tap("#btn_goto_signup")
        // 「お名前」欄に氏名を入力する
        type("#field_name", account("\(key).name"))
        // 「メールアドレス」欄にこの実行のメールアドレスを入力する
        type("#field_email", email)
        // 「パスワード」欄にパスワードを入力する
        type("#field_password", account("\(key).password"))
        // Enter を押す(「登録」ボタンがキーボードに隠れるので、キーボードを閉じるため)
        pressEnter()
        // 「登録」ボタンをタップする
        tap("#btn_signup")
    }

    /// 新しいアカウントにお届け先を1件追加する
    @DescribeCommands
    static func お届け先を追加する(_ key: String) {
        // アカウントタブをタップする
        tap("#tab_account")
        // 「お届け先住所」をタップする
        tap("#btn_addresses")
        // 右上の「追加」ボタンをタップする
        tap("#btn_add_address")
        // 「氏名」欄に氏名を入力する
        type("#field_full_name", account("\(key).name"))
        // 「郵便番号」欄に郵便番号を入力する
        type("#field_postal_code", "1000001")
        // 「都道府県」欄に都道府県を入力する
        type("#field_prefecture", "東京都")
        // 「市区町村」欄に市区町村を入力する
        type("#field_city", "千代田区")
        // 「番地・建物名」欄に番地を入力する
        type("#field_address_line", "千代田1-1")

        /* 住所のフォームはスクロールしない。キーボードが出ている間 #field_phone はその下。Compose の iOS は欄の外を叩いても
           閉じず Return でだけ閉じる(欄の確定操作なので type は自動で実行しない)。hideKeyboard は閉じなければ Enter も押す */
        // キーボードを閉じる操作をする(電話番号欄がキーボードの下に隠れるため)
        hideKeyboard()
        // 「電話番号」欄に電話番号を入力する
        type("#field_phone", "09012345678")

        /* 電話番号のキーボードには Return が無い(pressEnter はエラーになる)。Return のある欄へ焦点を移してから閉じる */
        // 「番地・建物名」欄をタップする(電話番号のキーボードに Return が無いため)
        tap("#field_address_line")
        // Enter を押す(キーボードを閉じるため)
        pressEnter()
        // 「保存」ボタンをタップする
        tap("#btn_save")
        // 戻るボタンをタップする
        tap("#btn_back")
    }

    /// 新しいアカウントにお支払い方法を1件追加する
    @DescribeCommands
    static func お支払い方法を追加する() {
        // アカウントタブをタップする
        tap("#tab_account")
        // 「お支払い方法」をタップする
        tap("#btn_payments")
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

        /* 有効期限は数字のキーボードで Return が無い(pressEnter はエラーになる)。Return のある欄へ焦点を移してから閉じる */
        // 「名義人」欄をタップする(数字のキーボードに Return が無いため)
        tap("#field_card_holder")
        // Enter を押す(キーボードを閉じるため)
        pressEnter()
        // 「保存」ボタンをタップする
        tap("#btn_save")
        // 戻るボタンをタップする
        tap("#btn_back")
    }
}
