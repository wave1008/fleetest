// ログイン画面.swift
// testbase: ログイン画面表示(TC-80/TC-130 の前段=アカウント→ログイン画面への遷移と入力導線の表示)。
// ログイン画面が開き、必要な導線(メール/パスワード欄・ログイン・アカウント作成)が表示されることを検証。
// タイピングは行わない表示専用テストなので inapp/iOS/Android すべてで通る(入力を伴う負テストは
// ログイン失敗.swift / ログイン入力バリデーション.swift 側)。
// 入力欄・ボタンは #field_email/#field_password/#btn_login/#btn_goto_signup(testTag)で指す。
// セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・修正版ビルドで採取。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class ログイン画面を開けること {

    // 状態の正規化まで(**ログイン画面を開く操作そのものはこのテストの検証対象**なので本体に残す)。
    // ログアウト状態が前提: 前のシナリオのセッションが残っているとアカウント画面がプロフィール
    // 表示になり #btn_login が存在しない(ログイン失敗.swift と同じ理由)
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

        /* 待ち2つの理由と実害は ログイン失敗.swift の beforeEach を参照 */
        // 「UIベンチマーク」が表示されるまで待つ
        waitForDisplay("#btn_benchmark")
        // アカウント画面の読み込み表示が消えるまで待つ
        waitForClose("#account_loading")

        /* 4.7インチ実機ではアカウント画面の下端が下部タブバーに潜る(D-02)。末尾まで送ってから
           押さないと、タップがタブ「カート」に当たりログアウトできない */
        // 「ログアウト」ボタンがあれば、画面の末尾までスクロールしてタップする
        ifCanSelect("#btn_logout") {
            // 画面の末尾までスクロールする
            scrollToBottom()
            // 「ログアウト」ボタンをタップする
            tap("#btn_logout")
        }
    }

    @Test("アカウントからログイン画面を開き入力導線が表示される")
    func S0010() {
        scenario {
            scene(1, "アカウントからログイン画面を開く") {
                action {
                    // アカウントの「ログイン / 登録」ボタンをタップする(セッション判定は非同期のため5秒待って探す)
                    tap("#btn_login", waitSeconds: 5)
                }.expectation {
                    // 「メールアドレス」欄が表示されていること
                    exist("#field_email")
                    // 「パスワード」欄が表示されていること
                    exist("#field_password")
                    // ログイン画面の「ログイン」ボタンが表示されていること
                    exist("#btn_login")
                    // 「アカウントを作成」ボタンが表示されていること
                    exist("#btn_goto_signup")
                }
            }
        }
    }
}
