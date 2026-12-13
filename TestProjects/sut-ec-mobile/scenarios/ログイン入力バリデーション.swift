// ログイン入力バリデーション.swift
// testbase TC-130/131/132(SC-130/131/132): ログインの空欄・空白入力は失敗しエラー表示(isBlank 判定)。
// 限界: 期待する文言「ログインに失敗しました」はサーバーの認証失敗(ログイン失敗.swift)と同じなので、
// 画面からはアプリ側の空欄・空白の判定とサーバーの拒否を見分けられない(確かめているのは「ログインできない」まで)。
// 失敗ログインはサーバ状態を作らないため副作用なし。
// ログアウト状態が前提: clearAppData() でログイン状態も消える(iOS / Android で確認)。

import FTDSL

@TestClass
class ログイン入力バリデーションが働くこと {

    // 3 本の @Test すべてが「ログイン画面を開いた状態」から始まるので前提整備は beforeEach に置く
    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
        // アカウントタブをタップする
        tap("#tab_account")
        // 「ログイン / 登録」ボタンをタップする(ログイン状態の確認が終わって出るまで5秒まで待つ)
        tap("#btn_login", waitSeconds: 5)
    }

    @Test("メール空欄ではログインできずエラーが出る")
    func S0010() {
        scenario {
            scene(1, "メール空・パスワードのみで失敗") {
                action {
                    // 「パスワード」欄に「somepassword」を入力する
                    type("#field_password", "somepassword")
                    // 「ログイン」ボタンをタップする
                    tap("#btn_login")
                }.expectation {
                    // 「ログインに失敗しました」と表示されていること
                    exist("ログインに失敗しました")
                }
            }
        }
    }

    @Test("パスワード空欄ではログインできずエラーが出る")
    func S0020() {
        scenario {
            scene(1, "パスワード空・メールのみで失敗") {
                action {
                    // 「メールアドレス」欄に「someone@example.com」を入力する
                    type("#field_email", "someone@example.com")
                    // 「ログイン」ボタンをタップする
                    tap("#btn_login")
                }.expectation {
                    // 「ログインに失敗しました」と表示されていること
                    exist("ログインに失敗しました")
                }
            }
        }
    }

    @Test("空白のみの入力ではログインできずエラーが出る")
    func S0030() {
        scenario {
            scene(1, "メール/パスワードに空白のみで失敗") {
                action {
                    // 「メールアドレス」欄に空白だけを入力する
                    type("#field_email", "   ")
                    // 「パスワード」欄に空白だけを入力する
                    type("#field_password", "   ")

                    /* 空白が入らず空欄のままだと、S0010・S0020 と同じ「空欄のエラー」で通ってしまう。
                       メール欄は iOS が空白だけの値を返さない(値なしになる)ので、伏せ字の長さが読めるパスワード欄で確かめる */
                    // 「パスワード」欄に3文字入っていること(伏せ字の長さで確かめる)
                    select("#field_password").valueIs("•••")
                    // 「ログイン」ボタンをタップする
                    tap("#btn_login")
                }.expectation {
                    // 「ログインに失敗しました」と表示されていること
                    exist("ログインに失敗しました")
                }
            }
        }
    }
}
