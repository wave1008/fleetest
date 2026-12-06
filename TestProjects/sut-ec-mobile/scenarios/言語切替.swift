// 言語切替.swift
// testbase: TC-90(SC-90)言語トグル即時反映(日本語↔English)。
// アカウント画面の言語トグル(日本語 / English)で UI 表示言語が切り替わることを検証する。
// トグルボタンのラベルは常に「日本語」「English」(切替先の言語名)なので、どちらのモードでも id で押せる。
// 言語設定は永続する(実行を跨ぐ)ため、必ず日本語へ戻す(他シナリオは日本語ラベルを前提)。
// 戻しは scene 3(緑経路の往復検証を兼ねる)に加えて afterEach でも行う — 失敗はシナリオ全体を
// 中断するので、scene 3 だけだと失敗時に English が残り後続シナリオが全滅する。
// 入力を伴わないので inapp-boost/xcuitest どちらでも動く。セレクタは修正版ビルドで採取。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class 言語を切り替えられること {

    // 状態の正規化(各 @Test の前に毎回実行される)。launchApp は直前画面から再開するため、
    // 既知の開始点へ揃えてからテスト本体を走らせる
    func beforeEach() {
        // アプリを起動する
        launchApp()
        // 戻るボタンがあればタップする(前回の続きの画面から始まった場合に戻すため)
        ifCanSelect("#btn_back") {
            // 戻るボタンをタップする
            tap("#btn_back")
        }
        // アカウントタブをタップする
        tap("#tab_account")
    }

    // 失敗後でも必ず日本語へ戻す(afterEach は失敗後でも実行される)。ボタンは id 指定なので
    // English のままでも押せる。既に日本語なら押しても無害(トグルではなく選択)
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
        // 「日本語」ボタンがあればタップする(日本語へ戻す)
        ifCanSelect("#btn_toggle_language_ja", waitSeconds: 1) {
            // 「日本語」ボタンをタップする
            tap("#btn_toggle_language_ja")
        }
    }

    @Test("日本語とEnglishを切り替えられる")
    func S0010() {
        scenario {
            scene(1, "アカウントを開き日本語に初期化") {
                action {
                    // 「日本語」ボタンをタップする(前回の English が残っていても日本語にそろえる)
                    tap("#btn_toggle_language_ja")
                }.expectation {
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
            scene(3, "後処理: 日本語に戻す") {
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
