// サインアップ入力バリデーション.swift
// testbase TC-133(SC-133): サインアップで必須(名前/メール/パスワード)を空にして登録 → 失敗しエラー表示、登録されない。
// 全欄を空のまま「登録」を押す。バリデーションで弾かれ、アカウントは作成されない=サーバ副作用なし。
// ログアウト状態が前提: clearAppData() でログイン状態も消える(iOS / Android で確認)。

import FTDSL

@TestClass
class サインアップ入力バリデーションが働くこと {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
        // アカウントタブをタップする
        tap("#tab_account")
    }

    @Test("必須項目が空だと登録できない")
    func S0010() {
        scenario {
            scene(1, "サインアップ画面を開く") {
                action {
                    // 「ログイン / 登録」ボタンをタップする(ログイン状態の確認が終わって出るまで5秒まで待つ)
                    tap("#btn_login", waitSeconds: 5)
                    // 「アカウントを作成」ボタンをタップする
                    tap("#btn_goto_signup")
                }.expectation {
                    // 「お名前」欄が表示されていること
                    exist("#field_name")
                    // 「登録」ボタンが表示されていること
                    exist("#btn_signup")
                    // 「登録に失敗しました」が表示されていないこと
                    notExist("登録に失敗しました")
                }
            }
            scene(2, "全欄空のまま登録すると弾かれる") {
                action {
                    // 「登録」ボタンをタップする(何も入力しない)
                    tap("#btn_signup")
                }.expectation {
                    // 「登録に失敗しました」と表示されていること
                    exist("登録に失敗しました")
                    // 「お名前」欄が表示されていること(サインアップ画面に留まる=登録されていない)
                    exist("#field_name")
                }
            }
        }
    }
}
