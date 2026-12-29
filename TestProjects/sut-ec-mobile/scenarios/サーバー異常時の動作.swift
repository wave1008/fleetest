// サーバー異常時の動作.swift
// testbase: test-viewpoints §7(E)「画像取得失敗」「ロード失敗時の ErrorState と再試行」・§8「401自動ログアウト+失効トースト」、
// user-manual §6(注文の確定)。サーバーの応答を stub で差し替えて、正常なサーバーでは起こせない状態を作る。
//
// 誤った緑の対策: 失敗の表示を確かめた後に、同じ画面が正常に戻ることも確かめる(差し替えが効いていないのか、
// アプリが失敗を無視したのかを区別できる)。使われなかった stub は run のログに警告が出る。

import FTDSL

@TestClass
class サーバー異常時に案内が出て操作を続けられること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトし、画像のキャッシュも無い状態から始めるため)
        clearAppData()
    }

    @Test("ホームの読み込みに失敗しても、再試行で表示できる")
    func S0010() {
        scenario {
            scene(1, "おすすめ商品の取得が失敗すると、エラーと再試行ボタンが出る") {
                condition {
                    // おすすめ商品の取得を失敗(500)させる
                    stub("GET /api/v1/products/featured", status: 500)
                }.action {
                    // アプリを起動する
                    launchApp()
                }.expectation {
                    // 「読み込みに失敗しました」と表示されていること
                    exist("読み込みに失敗しました")
                    // 「再試行」ボタンが表示されていること
                    exist("#btn_retry")
                }
            }
            scene(2, "再試行すると、おすすめ商品が表示される") {
                condition {
                    // サーバーの応答を元に戻す
                    clearStubs()
                }.action {
                    // 「再試行」ボタンをタップする
                    tap("#btn_retry")
                }.expectation {
                    // おすすめの「ミニマルデザイン腕時計」が表示されていること
                    exist("ミニマルデザイン腕時計", waitSeconds: 5)
                    // 「読み込みに失敗しました」が表示されていないこと
                    notExist("読み込みに失敗しました")
                }
            }
        }
    }

    @Test("応答が遅い間は読み込み中を表示し、届いたら商品を表示する")
    func S0020() {
        scenario {
            scene(1, "応答を待つ間は読み込み中の表示になる") {
                condition {
                    // おすすめ商品の応答を7秒遅らせる(中身は本物のまま。10秒を超えるとアプリが待つのをやめて失敗を表示する)
                    stub("GET /api/v1/products/featured", delaySeconds: 7)
                }.action {
                    // アプリを起動する
                    launchApp()
                }.expectation {
                    // 読み込み中の表示が出ていること
                    exist("#view_loading")
                    // 普段の応答なら読み終わっている時間(3秒)が過ぎるまで待つ
                    wait(3)
                    // 読み込み中の表示が続いていること
                    exist("#view_loading")
                    // 「ミニマルデザイン腕時計」がまだ表示されていないこと
                    notExist("ミニマルデザイン腕時計")
                }
            }
            scene(2, "応答が届くと商品が表示される") {
                expectation {
                    // おすすめの「ミニマルデザイン腕時計」が表示されていること(遅らせた7秒を含めて15秒まで待つ)
                    exist("ミニマルデザイン腕時計", waitSeconds: 15)
                    // 読み込み中の表示が消えていること
                    notExist("#view_loading")
                }
            }
        }
    }

    @Test("商品画像を取得できなくても、カートに追加できる")
    func S0030() {
        scenario {
            scene(1, "画像が無くても、商品の一覧が表示される") {
                condition {
                    // 商品画像の取得を全部失敗(404)させる
                    stub("GET /images/*", status: 404)
                }.action {
                    // アプリを起動する
                    launchApp()
                }.expectation {
                    // おすすめの「ミニマルデザイン腕時計」が表示されていること
                    exist("ミニマルデザイン腕時計", waitSeconds: 5)
                }
            }
            scene(2, "商品詳細を開いてカートに追加できる") {
                action {
                    // おすすめの「ミニマルデザイン腕時計」をタップする
                    tap("ミニマルデザイン腕時計")
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                }.expectation {
                    // カートに「ミニマルデザイン腕時計」が表示されていること
                    exist("ミニマルデザイン腕時計")
                    // 「レジに進む」ボタンが表示されていること
                    exist("#btn_checkout")
                }
            }
        }
    }

    @Test("ログイン中にセッションが切れると、通知が出てログアウトする")
    func S0040() {
        scenario {
            scene(1, "新しいアカウントで登録する") {
                action {
                    // アプリを起動する
                    launchApp()
                    let email = 注文の準備.実行ごとのメールアドレス("[orderhistory]")
                    注文の準備.新しいアカウントで登録する("[orderhistory]", email: email)
                }.expectation {
                    // 「ログアウト」ボタンが表示されていること(下にスクロールして探す)
                    exist("#btn_logout", scroll: .down)
                }
            }
            scene(2, "注文履歴を開くと、セッション切れの通知が出る") {
                condition {
                    // 注文履歴の取得に、認証切れ(401)を返させる
                    stub("GET /api/v1/orders", status: 401,
                         body: #"{"error":{"code":"UNAUTHORIZED","message":"invalid or missing token"}}"#)
                }.action {
                    // 「注文履歴」をタップする(上にスクロールして探す)
                    tap("#btn_orders", scroll: .up)
                }.expectation {
                    // 「セッションが切れました。再度ログインしてください」と表示されていること
                    exist("セッションが切れました。再度ログインしてください")
                }
            }
            scene(3, "ログアウトした状態になる") {
                action {
                    // 戻るボタンをタップする
                    tap("#btn_back")
                }.expectation {
                    // 「ログイン / 登録」ボタンが表示されていること
                    exist("#btn_login", waitSeconds: 5)
                }
            }
        }
    }

    @Test("注文の確定に失敗してもカートの中身は残り、もう一度確定できる")
    func S0050() {
        scenario {
            scene(1, "新しいアカウントで、注文を確定する手前まで進む") {
                action {
                    // アプリを起動する
                    launchApp()
                    let email = 注文の準備.実行ごとのメールアドレス("[checkout]")
                    注文の準備.新しいアカウントで登録する("[checkout]", email: email)
                    注文の準備.お届け先を追加する("[checkout]")
                    注文の準備.お支払い方法を追加する()
                    // ホームタブをタップする
                    tap("#tab_home")
                    // おすすめの「ミニマルデザイン腕時計」をタップする(おすすめの読み込みを5秒まで待つ)
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                    // 「カートに追加」ボタンをタップする
                    tap("#btn_add_to_cart")
                    // 右上のカートのアイコンをタップする
                    tap("#btn_open_cart")
                    // 「レジに進む」ボタンをタップする
                    tap("#btn_checkout")
                }.expectation {
                    // 「注文を確定する」ボタンが押せる状態であること
                    select("#btn_place_order").enabledIsTrue()
                }
            }
            scene(2, "確定に失敗すると、失敗の案内が出て画面に留まる") {
                condition {
                    // 注文の確定を失敗(500)させる
                    stub("POST /api/v1/orders", status: 500)
                }.action {
                    // 「注文を確定する」ボタンをタップする
                    tap("#btn_place_order")
                }.expectation {
                    // 「注文に失敗しました。時間をおいて再度お試しください」と表示されていること
                    exist("注文に失敗しました。時間をおいて再度お試しください")
                    // 注文内容に「ミニマルデザイン腕時計」が残っていること
                    exist("ミニマルデザイン腕時計", scroll: .down)
                }
            }
            scene(3, "もう一度確定すると、注文が完了する") {
                condition {
                    // サーバーの応答を元に戻す
                    clearStubs()
                }.action {
                    // 失敗の案内が消えるまで10秒まで待つ(「注文を確定する」ボタンに重なるため)
                    waitForClose("注文に失敗しました。時間をおいて再度お試しください", waitSeconds: 10)
                    // 「注文を確定する」ボタンをタップする
                    tap("#btn_place_order")
                }.expectation {
                    // 「ご注文ありがとうございます」と表示されていること
                    exist("ご注文ありがとうございます")
                }
            }
        }
    }

    @Test("通信が切れても、再試行で表示できる")
    func S0060() {
        scenario {
            scene(1, "おすすめ商品の取得中に通信が切れると、エラーと再試行ボタンが出る") {
                condition {
                    // おすすめ商品の取得で、応答を返さずに通信を切る
                    stub("GET /api/v1/products/featured", disconnect: true)
                }.action {
                    // アプリを起動する
                    launchApp()
                }.expectation {
                    // 「読み込みに失敗しました」と表示されていること
                    exist("読み込みに失敗しました")
                }
            }
            scene(2, "通信が戻って再試行すると、おすすめ商品が表示される") {
                condition {
                    // 通信を元に戻す
                    clearStubs()
                }.action {
                    // 「再試行」ボタンをタップする
                    tap("#btn_retry")
                }.expectation {
                    // おすすめの「ミニマルデザイン腕時計」が表示されていること
                    exist("ミニマルデザイン腕時計", waitSeconds: 5)
                }
            }
        }
    }

    @Test("在庫が切れた商品には、在庫切れと表示する")
    func S0070() {
        scenario {
            scene(1, "在庫のある商品には「在庫あり」と表示される") {
                action {
                    // アプリを起動する
                    launchApp()
                    // おすすめの「ミニマルデザイン腕時計」をタップする
                    tap("ミニマルデザイン腕時計", waitSeconds: 5)
                }.expectation {
                    // 「在庫あり」と表示されていること
                    exist("在庫あり")
                }
            }
            scene(2, "在庫が切れると「在庫切れ」と表示される") {
                condition {
                    // 商品の在庫だけを「無し」に変える(名前や価格は本物のまま)
                    stub("GET /api/v1/products/fashion_5") { request in
                        var response = request.forward()
                        response.json["inStock"] = false
                        return response
                    }
                }.action {
                    // 戻るボタンをタップする
                    tap("#btn_back")
                    // もう一度「ミニマルデザイン腕時計」をタップする
                    tap("ミニマルデザイン腕時計")
                }.expectation {
                    // 「在庫切れ」と表示されていること
                    exist("在庫切れ")
                    // 商品名は本物のまま表示されていること
                    exist("ミニマルデザイン腕時計")
                }
            }
        }
    }
}
