// 注文の流れと通信.swift
// testbase: user-manual §5「カート」・§6「ご注文手続き」。ログイン・カート・注文を、状態を持つ代役(fake)で動かす。
// アカウントの登録やお届け先・お支払い方法の入力をせずに注文まで進め、アプリがサーバーへ送った内容も検証する。
//
// 代役が受け持つ範囲では本物のサーバーを検証していない。本物と通しで動くことは チェックアウト.swift が確かめる。
// 商品の一覧と詳細は本物のサーバーの応答を使う。

import FTDSL

/// 代役のサーバーが覚えておく内容
private struct 店 {
    var カート: [String: Int] = [:]
    var 注文: [JSONValue] = []

    static let 商品: [String: JSONValue] = ["fashion_5": [
        "id": "fashion_5", "nameJa": "ミニマルデザイン腕時計", "nameEn": "Minimalist Wrist Watch",
        "brandJa": "タイムミニマル", "brandEn": "TimeMinimal", "descriptionJa": "腕時計", "descriptionEn": "A watch",
        "priceYen": 18000, "categoryId": "fashion", "imageUrls": ["images/fashion_5-1.jpg"], "rating": 4.7, "reviewCount": 610,
    ]]
    static let お届け先: JSONValue = [
        "id": "adr_1", "fullName": "山田 太郎", "postalCode": "1000001", "prefecture": "東京都", "city": "千代田区",
        "line1": "千代田1-1", "phone": "09012345678", "isDefault": true,
    ]
    static let お支払い方法: JSONValue = [
        "id": "pay_1", "type": "CARD", "brand": "VISA", "last4": "1111", "holderName": "TARO YAMADA",
        "expMonth": 12, "expYear": 2030, "isDefault": true,
    ]
    static let 利用者: JSONValue = ["id": "usr_1", "name": "山田 太郎", "email": "taro@example.com"]

    var 明細: JSONValue {
        var items: JSONValue = []
        for (id, quantity) in カート.sorted(by: { $0.key < $1.key }) {
            items.append(["product": 店.商品[id] ?? .null, "quantity": JSONValue(quantity)])
        }
        return items
    }
    var 金額: JSONValue {
        ["subtotalYen": JSONValue(カート.values.reduce(0, +) * 18000), "shippingYen": 0, "taxYen": 0]
    }
    var 最後の注文の点数: Int { 注文.first?["items"][0]["quantity"].int ?? 0 }
    var カートの応答: ServerResponse { .json(["items": 明細, "totals": 金額]) }
}

@TestClass
class 注文の内容が正しくサーバーへ送られること {

    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
    }

    private func 代役の店を用意する() -> Fake<店> {
        fake("/api/v1/auth/login", "/api/v1/me", "/api/v1/cart*", "/api/v1/orders*", "/api/v1/addresses*",
             "/api/v1/payment-methods*", "/api/v1/wishlist*", state: 店()) { f in
            f.on("POST /api/v1/auth/login") { _, _ in .json(["token": "test-token", "user": 店.利用者]) }
            f.on("GET /api/v1/me") { _, _ in .json(店.利用者) }
            f.on("GET /api/v1/addresses") { _, _ in .json([店.お届け先]) }
            f.on("GET /api/v1/payment-methods") { _, _ in .json([店.お支払い方法]) }
            f.on("GET /api/v1/wishlist") { _, _ in .json([]) }

            f.on("GET /api/v1/cart") { _, state in state.カートの応答 }
            f.on("POST /api/v1/cart/items") { request, state in
                state.カート[request.json["productId"].string, default: 0] += request.json["quantity"].int
                return state.カートの応答
            }
            f.on("PATCH /api/v1/cart/items/*") { request, state in
                state.カート[request.pathComponents.last ?? ""] = request.json["quantity"].int
                return state.カートの応答
            }
            f.on("DELETE /api/v1/cart/items/*") { request, state in
                state.カート[request.pathComponents.last ?? ""] = nil
                return state.カートの応答
            }

            // アプリは注文が終わると、カートを空にするリクエストを送る
            f.on("DELETE /api/v1/cart") { _, state in
                state.カート = [:]
                return state.カートの応答
            }

            f.on("GET /api/v1/orders") { _, state in .json(state.注文) }
            f.on("POST /api/v1/orders") { _, state in
                let order: JSONValue = [
                    "id": JSONValue("ord_test\(state.注文.count + 1)"), "items": state.明細, "totals": state.金額, "status": "PROCESSING",
                    "placedAt": "2026-12-29T00:00:00Z", "shippingAddress": 店.お届け先, "paymentLabel": "VISA •••• 1111",
                ]
                state.注文.insert(order, at: 0)
                state.カート = [:]
                return .json(order, status: 201)
            }
        }
    }

    @DescribeCommands
    private func ログインする() {
        // アカウントタブをタップする
        tap("#tab_account")
        // 「ログイン / 登録」ボタンをタップする
        tap("#btn_login", waitSeconds: 5)
        // 「メールアドレス」欄にメールアドレスを入力する
        type("#field_email", "taro@example.com")
        // 「パスワード」欄にパスワードを入力する
        type("#field_password", "password123")
        // Enter を押す(キーボードを閉じるため)
        pressEnter()
        // 「ログイン」ボタンをタップする
        tap("#btn_login")
        // 「注文履歴」が表示されるまで待つ(ログインの完了)
        exist("#btn_orders", waitSeconds: 5)
    }

    @DescribeCommands
    private func 腕時計をカートに入れる() {
        // ホームタブをタップする
        tap("#tab_home")
        // おすすめの「ミニマルデザイン腕時計」をタップする
        tap("ミニマルデザイン腕時計", waitSeconds: 5)
        // 「カートに追加」ボタンをタップする
        tap("#btn_add_to_cart")
        // 右上のカートのアイコンをタップする
        tap("#btn_open_cart")
    }

    @Test("カートの中身はアプリを再起動しても残り、注文すると空になる")
    func S0010() {
        scenario {
            let shop = 代役の店を用意する()
            scene(1, "商品をカートに入れる") {
                condition {
                    // アプリを起動する
                    launchApp()
                    ログインする()
                }.action {
                    腕時計をカートに入れる()
                }.expectation {
                    // 合計が「¥18,000」であること
                    select("合計:right").textIs("¥18,000")
                    // サーバーのカートに腕時計が1点入っていること
                    shop.state.カート["fashion_5", default: 0].thisIs(1)
                }
            }
            scene(2, "アプリを再起動しても、カートの中身が残っている") {
                action {
                    // アプリを再起動する
                    restartApp()
                    // カートタブをタップする
                    tap("#tab_cart")
                }.expectation {
                    // カートに「ミニマルデザイン腕時計」が表示されていること
                    exist("ミニマルデザイン腕時計", waitSeconds: 5)
                }
            }
            scene(3, "カートから削除して、もう一度入れる") {
                action {
                    // 「削除」ボタンをタップする
                    tap("削除")
                    // 「カートは空です」と表示されていること
                    exist("カートは空です")
                    腕時計をカートに入れる()
                    // 「数量を増やす」ボタン(＋)をタップする
                    tap("#btn_qty_increment")
                }.expectation {
                    // 合計が「¥36,000」であること
                    select("合計:right").textIs("¥36,000")
                }
            }
            scene(4, "注文を確定すると、カートが空になる") {
                action {
                    // 「レジに進む」ボタンをタップする
                    tap("#btn_checkout")
                    // 「注文を確定する」ボタンをタップする
                    tap("#btn_place_order")
                }.expectation {
                    // 注文番号「#ord_test1」が表示されていること
                    select("#text_order_id").textIs("#ord_test1")
                    // サーバーのカートが空であること
                    shop.state.カート.count.thisIs(0)
                    // 注文の数量が2点であること
                    shop.state.最後の注文の点数.thisIs(2)
                }
            }
        }
    }

    @Test("応答を待つ間に続けてタップしても、注文は1回だけ送られる")
    func S0020() {
        scenario {
            let shop = 代役の店を用意する()
            scene(1, "注文を確定する手前まで進む") {
                action {
                    // アプリを起動する
                    launchApp()
                    ログインする()
                    腕時計をカートに入れる()
                    // 「レジに進む」ボタンをタップする
                    tap("#btn_checkout")
                }.expectation {
                    // 「注文を確定する」ボタンが押せる状態であること
                    select("#btn_place_order").enabledIsTrue()
                }
            }
            scene(2, "続けてタップしても、注文は1件だけになる") {
                condition {
                    // 注文の応答を3秒遅らせる(応答を待つ間に続けてタップするため)
                    stub("POST /api/v1/orders", delaySeconds: 3)
                }.action {
                    // 「注文を確定する」ボタンを続けて2回タップする
                    doubleTap("#btn_place_order")
                }.expectation {
                    // 「ご注文ありがとうございます」と表示されていること
                    exist("ご注文ありがとうございます", waitSeconds: 10)
                    // 注文のリクエストが1回だけ送られていること
                    let orders = receivedRequests("POST /api/v1/orders")
                    orders.count.thisIs(1)
                    // 選ばれているお届け先が送られていること
                    orders.last.json["addressId"].string.thisIs("adr_1")
                    // サーバーの注文が1件であること
                    shop.state.注文.count.thisIs(1)
                }
            }
        }
    }
}
