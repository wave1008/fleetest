// ログイン入力バリデーション.swift
// testbase TC-130/131/132(SC-130/131/132): ログインの空欄・空白入力は失敗しエラー表示(isBlank 判定)。
// type を伴う。iOS の inapp-boost モード(all/ios プロファイル)は Compose 自動判定で type だけ XCUITest ブリッジに
// 切り替わるためそのまま通る(2026-07-20〜)。
// in-app ブリッジ単独の構成にだけは載せない(type が 409)。
// Android は type 可(ACTION_SET_TEXT・IME 不要)。
// 失敗ログインはサーバ状態を作らないため副作用なし。セレクタは修正版ビルドで採取。

import FTDSL

@TestClass  // iOS(xcuitest)/Android(inapp)対応。#id は両プラットフォーム共通
class ログイン入力バリデーションが働くこと {

    // 3 本の @Test すべてが「ログイン画面を開いた状態」から始まるので前提整備は beforeEach に置く
    // (各 @Test の前に毎回実行される)。**ログアウト状態が前提**: アプリのデータは launchApp で
    // 消えないため、前のシナリオのセッションが残っているとアカウント画面がプロフィール表示になり
    // #btn_login が存在しない。beforeEach の失敗はシナリオごと中断されるので前提が崩れたまま走らない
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
        /* 待ち2つの理由と実害は ログイン失敗.swift の beforeEach を参照 */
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
        // 「ログイン / 登録」ボタンをタップする(セッション判定は非同期なので、ログアウト状態で出るまで5秒まで待つ)
        tap("#btn_login", waitSeconds: 5)
    }

    @Test("メール空欄ではログインできずエラーが出る")
    func S0010() {
        scenario {
            scene(1, "メール空・パスワードのみで失敗") {
                action {
                    /* Compose 入力欄はフォーカスして input connection が張られるまで ACTION_SET_TEXT を
                       受け付けず 500 になる(Android inapp)。tap で先にフォーカスしてから type する */
                    // 「パスワード」欄をタップする(先にフォーカスする)
                    tap("#field_password")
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
                    // 「メールアドレス」欄をタップする(先にフォーカスしないと Android で入力が通らないため)
                    tap("#field_email")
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
                    // 「メールアドレス」欄をタップする(先にフォーカスしないと Android で入力が通らないため)
                    tap("#field_email")
                    // 「メールアドレス」欄に空白だけを入力する
                    type("#field_email", "   ")
                    // 「パスワード」欄をタップする(先にフォーカスする)
                    tap("#field_password")
                    // 「パスワード」欄に空白だけを入力する
                    type("#field_password", "   ")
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
