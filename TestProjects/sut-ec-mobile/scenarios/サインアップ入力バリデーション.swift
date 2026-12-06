// サインアップ入力バリデーション.swift
// testbase TC-133(SC-133): サインアップで必須(名前/メール/パスワード)を空にして登録 → 失敗し登録されない。
// 全欄を空のまま「登録」を押すだけでタイピングを伴わない → iOS の両モード・Android のすべてで通る
// (旧コメントの「xcuitest モード専用」は type しないため不要。撤回)。
// 安全策: 空のまま登録するとバリデーションで弾かれ、アカウントは作成されない=サーバ副作用なし。
// 「登録されない」= サインアップ画面に留まる(#field_name が残存)ことで確認する。セレクタは修正版ビルドで採取。

import FTDSL

@TestClass  // iOS/Android 両対応(#id は testTag→resource-id/accessibilityId で共通)
class サインアップ入力バリデーションが働くこと {

    // ログアウト状態が前提。待ち2つの理由と実害は ログイン失敗.swift の beforeEach を参照
    func beforeEach() {
        // アプリを起動する
        launchApp()
        // 戻るボタンがあればタップする
        ifCanSelect("#btn_back") {
            // 戻るボタンをタップする
            tap("#btn_back")
        }
        // アカウントタブをタップする
        tap("#tab_account")
        // 「UIベンチマーク」が表示されるまで待つ
        waitForDisplay("#btn_benchmark")
        // アカウントの読み込み表示が消えるまで待つ
        waitForClose("#account_loading")
        /* 4.7インチ実機ではアカウント画面の下端が下部タブバーに潜る(D-02)。末尾まで送ってから
           押さないと、タップがタブ「カート」に当たりログアウトできない */
        // 「ログアウト」ボタンがあれば、画面の末尾まで送ってタップする
        ifCanSelect("#btn_logout") {
            // 画面の末尾までスクロールする
            scrollToBottom()
            // 「ログアウト」ボタンをタップする
            tap("#btn_logout")
        }
    }

    @Test("必須項目が空だと登録されない")
    func S0010() {
        scenario {
            scene(1, "サインアップ画面を開く") {
                action {
                    // 「ログイン / 登録」ボタンをタップする(セッション判定は非同期なので、ログアウト状態で出るまで5秒まで待つ)
                    tap("#btn_login", waitSeconds: 5)
                    // 「アカウントを作成」ボタンをタップする
                    tap("#btn_goto_signup")
                }.expectation {
                    // 「お名前」欄が表示されていること
                    exist("#field_name")
                    // 「登録」ボタンが表示されていること
                    exist("#btn_signup")
                }
            }
            scene(2, "全欄空のまま登録すると弾かれる") {
                action {
                    // 「登録」ボタンをタップする(何も入力しない。バリデーションで失敗しアカウントは作られない)
                    tap("#btn_signup")
                }.expectation {
                    // 「お名前」欄が表示されていること(サインアップ画面に留まる=登録されていない)
                    exist("#field_name")
                    // 「登録」ボタンが表示されていること
                    exist("#btn_signup")
                }
            }
        }
    }
}
