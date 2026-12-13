// ログイン失敗.swift
// testbase: TC-80 の負側/第2段階の実認証。登録されていないメールアドレスではログインできないことを確かめる
// (登録済みのアカウントに誤ったパスワードを入れる経路は扱わない)。
// 誤った資格情報ではログインできずエラーが出ることを検証する(負テスト・入力を伴う)。
// 失敗ログインはサーバ状態を作らないため副作用なし。
// ログアウト状態が前提: clearAppData() でログイン状態も消える(iOS / Android で確認)。

import FTDSL

@TestClass
class ログイン失敗が表示されること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
        // アカウントタブをタップする
        tap("#tab_account")
    }

    @Test("誤った資格情報ではログインできずエラーが出る")
    func S0010() {
        scenario {
            scene(1, "ログイン画面を開く") {
                action {
                    // 「ログイン / 登録」ボタンをタップする(ログイン状態の確認が終わって出るまで5秒まで待つ)
                    tap("#btn_login", waitSeconds: 5)
                }.expectation {
                    // 「メールアドレス」欄が表示されていること
                    exist("#field_email")
                    // 「アカウントを作成」ボタンが表示されていること
                    exist("#btn_goto_signup")
                    // 「ログインに失敗しました」が表示されていないこと
                    notExist("ログインに失敗しました")
                }
            }
            scene(2, "誤った資格情報でエラーが出る") {
                action {
                    // 「メールアドレス」欄に誤ったメールアドレスを入力する
                    type("#field_email", "nouser@example.com")
                    // 「パスワード」欄に誤ったパスワードを入力する
                    type("#field_password", "wrongpass123")
                    // ログイン画面の「ログイン」ボタンをタップする
                    tap("#btn_login")
                }.expectation {
                    // 「ログインに失敗しました」と表示されていること
                    exist("ログインに失敗しました")
                }
            }
        }
    }
}
