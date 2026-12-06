// ログイン失敗.swift
// testbase: TC-80 の負側/第2段階の実認証(user-manual「誤ったパスワードでのログインはできません」)。
// 誤った資格情報ではログインできずエラーが出ることを検証する(負テスト・入力を伴う)。
// type を伴う。入力欄は id 付与済み(#field_email/#field_password)で解決は全ブリッジ共通:
//   - iOS: inapp-boost モード(all/ios プロファイル)は Compose 自動判定で type だけ XCUITest ブリッジに切り替わる
//     ためそのまま通る(2026-07-20〜)。in-app ブリッジ単独の構成にだけは載せない(type が 409)。
//   - Android: type 可(ACTION_SET_TEXT・IME 不要)。
// 失敗ログインはサーバ状態を作らないため副作用なし(正常ログイン/アカウント作成は専用テストアカウントが要る)。
// セレクタは iPhone 17 Pro(iOS 27.0)/ja_JP・修正版ビルドで採取。

import FTDSL

@TestClass  // iOS(xcuitest)/Android(inapp)対応。#id は両プラットフォーム共通
class ログイン失敗が表示されること {

    // このテストは**ログアウト状態**が前提。アプリのデータは launchApp で消えないため、
    // 前のシナリオのセッションが残っているとアカウント画面がプロフィール表示になり
    // #btn_login が存在しない(実害: この前提が無くて 07/27 に解決失敗で落ちた)。
    // beforeEach の失敗はシナリオごと中断されるので、前提が崩れたまま本体が走ることはない。
    //
    // **ログアウト分岐の前に2つ待つ**(2026-08-08 実測。同型4本の理由はここに集約):
    //   1. #btn_benchmark = タブ直後は AX ツリーが前画面のまま残る(実測 ~1.5s)ので葉要素で着地を待つ
    //   2. #account_loading の消失 = セッション復元中はログイン/ログアウトのどちらも描画されない
    // どちらか欠けると、ログイン残留状態で ifCanSelect が #btn_logout を見逃し、
    // ログインしたまま本体へ進んで #btn_login の解決失敗で落ちる(決定的に再現)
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
        // 「UIベンチマーク」が表示されるまで待つ(タブ切替直後は前の画面のままのため)
        waitForDisplay("#btn_benchmark")
        // 読み込み中の表示が消えるまで待つ(セッション復元中はログイン/ログアウトどちらも出ないため)
        waitForClose("#account_loading")
        /* 4.7インチ実機ではアカウント画面の下端が下部タブバーに潜る(D-02)。末尾まで送ってから
           押さないと、タップがタブ「カート」に当たりログアウトできない */
        // 「ログアウト」ボタンがあれば(ログイン済みなら)ログアウトする
        ifCanSelect("#btn_logout") {
            // 画面の末尾までスクロールする(下部タブバーに隠れないようにするため)
            scrollToBottom()
            // 「ログアウト」ボタンをタップする
            tap("#btn_logout")
        }
    }

    @Test("誤った資格情報ではログインできずエラーが出る")
    func S0010() {
        scenario {
            scene(1, "ログイン画面を開く") {
                action {
                    // アカウント画面の「ログイン / 登録」ボタンをタップする(セッション判定が非同期なので5秒まで待つ)
                    tap("#btn_login", waitSeconds: 5)
                }.expectation {
                    // 「メールアドレス」欄が表示されていること
                    exist("#field_email")
                    // 「アカウントを作成」ボタンが表示されていること
                    exist("#btn_goto_signup")
                }
            }
            scene(2, "誤った資格情報でエラーが出る") {
                action {
                    /* Compose 入力欄はフォーカスして input connection が張られるまで ACTION_SET_TEXT を
                       受け付けず 500 になる(Android inapp)。tap で先にフォーカスしてから type する */
                    // 「メールアドレス」欄をタップする(先にフォーカスしないと Android で入力が通らないため)
                    tap("#field_email")
                    // 「メールアドレス」欄に誤ったメールアドレスを入力する
                    type("#field_email", "nouser@example.com")
                    // 「パスワード」欄をタップする
                    tap("#field_password")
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
