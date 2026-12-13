// 言語切替.swift
// testbase: TC-90(SC-90)言語トグル即時反映(日本語↔English)。
// アカウント画面の言語の選択ボタン(日本語 / English の2つ)で UI 表示言語が切り替わることを検証する。
// ボタンのラベルはどちらの言語でも「日本語」「English」のままで、id で押せる。
// 言語設定はアプリのデータに残るので、afterEach でも日本語へ戻す(他のシナリオは clearAppData() で日本語に戻してから始めるが、同じ実行の中で残さないため)。

import FTDSL

@TestClass
class 言語を切り替えられること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態・日本語から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
        // アカウントタブをタップする
        tap("#tab_account")
    }

    // 失敗後でも必ず日本語へ戻す(afterEach は失敗後でも実行される)。ボタンは id 指定なので
    // English のままでも押せる。既に日本語なら押しても無害(トグルではなく選択)
    func afterEach() {
        // アカウントタブがあれば
        ifCanSelect("#tab_account") {
            // アカウントタブをタップする
            tap("#tab_account")
        }
        // 「日本語」ボタンがあれば
        ifCanSelect("#btn_toggle_language_ja", waitSeconds: 1) {
            // 「日本語」ボタンをタップする(日本語へ戻す)
            tap("#btn_toggle_language_ja")
        }
    }

    @Test("日本語とEnglishを切り替えられる")
    func S0010() {
        scenario {
            scene(1, "アカウントを開き日本語であることを確かめる") {
                expectation {
                    // 「日本語」ボタンが選択されていること
                    select("#btn_toggle_language_ja").checkIsON()
                    // 「アカウント」と表示されていること
                    exist("アカウント")
                    // 「ログイン / 登録」と表示されていること
                    exist("ログイン / 登録")
                }
            }
            scene(2, "Englishに切り替える") {
                action {
                    // 「English」ボタンをタップする
                    tap("#btn_toggle_language_en")
                }.expectation {
                    // 「Account」と表示されていること
                    exist("Account")
                    // 「Log in / Sign up」と表示されていること(画面が英語になった)
                    exist("Log in / Sign up")
                }
            }
            scene(3, "日本語に戻す") {
                action {
                    // 「日本語」ボタンをタップする
                    tap("#btn_toggle_language_ja")
                }.expectation {
                    // 「アカウント」と表示されていること
                    exist("アカウント")
                    // 「ログイン / 登録」と表示されていること
                    exist("ログイン / 登録")
                }
            }
        }
    }
}
