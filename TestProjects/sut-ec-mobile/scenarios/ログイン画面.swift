// ログイン画面.swift
// testbase: ログイン画面表示(TC-80/TC-130 の前段=アカウント→ログイン画面への遷移と入力導線の表示)。
// ログイン画面が開き、必要な導線(メール/パスワード欄・アカウント作成)が表示されることを検証。
// ログイン画面の「ログイン」ボタンはアカウント画面の「ログイン / 登録」と同じ #btn_login なので、遷移の確認には使わない。
// 入力を伴う負テストは ログイン失敗.swift / ログイン入力バリデーション.swift 側。
// ログアウト状態が前提: clearAppData() でログイン状態も消える(iOS / Android で確認)。

import FTDSL

@TestClass
class ログイン画面を開けること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
        // アカウントタブをタップする
        tap("#tab_account")
    }

    @Test("アカウントからログイン画面を開ける")
    func S0010() {
        scenario {
            scene(1, "アカウントからログイン画面を開く") {
                action {
                    // 「ログイン / 登録」ボタンをタップする(ログイン状態の確認が終わって出るまで5秒まで待つ)
                    tap("#btn_login", waitSeconds: 5)
                }.expectation {
                    // 「メールアドレス」欄が表示されていること
                    exist("#field_email")
                    // 「パスワード」欄が表示されていること
                    exist("#field_password")
                    // 「アカウントを作成」ボタンが表示されていること
                    exist("#btn_goto_signup")
                }
            }
        }
    }
}
