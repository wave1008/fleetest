// 03_予約_設定なし.swift
// 確かめること: 宿を探して予約し、一覧で確かめて取り消すまでを、画面に見えている文字だけで書いて通せる(アクセシビリティを設定していない版)
// 画面を見て書く: 文字は見えているとおりに書き、`#id` は結果の表示(#txt_*)を読むときだけに使う。
// 予約はセッションに残るので clearAppData() から始める。契約は E2EZWeb/docs/ui-contract.md。

import FTDSL

@TestClass(platform: "android")
class 宿を予約して取り消せること_設定なし {

    @Test("探す → 詳細 → 予約 → 一覧 → 取消")
    func S0010() {
        scenario {
            scene(1, "宿を絞り込む") {
                condition {
                    clearAppData()
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/search")
                    exist("45件の宿", waitSeconds: 15, scroll: .down)
                }.action {
                    scrollToTop()
                    type("キーワード:belowInput", "京都")
                    hideKeyboard()
                    tap("検索")
                }.expectation {
                    notExist("45件の宿")
                    exist("京都旅館 01", scroll: .down)
                }
            }
            scene(2, "宿を開く") {
                action {
                    tap("京都旅館 01", scroll: .down)
                }.expectation {
                    exist("予約へ進む", waitSeconds: 10)
                    exist("概要", scroll: .down)
                }
            }
            scene(3, "タブを切り替える") {
                action {
                    tap("設備", scroll: .down)
                }.expectation {
                    select("#txt_room", scroll: .up).textIs("room=loaded")
                }
            }
            scene(4, "文の途中のリンクを押す") {
                action {
                    tap("取消料", scroll: .down)
                }.expectation {
                    exist("閉じる")
                }.action {
                    tap("閉じる")
                }.expectation {
                    notExist("閉じる")
                }
            }
            scene(5, "入力せずに確認すると、誤りが出る") {
                action {
                    tap("予約へ進む")
                    tap("内容を確認する", scroll: .down)
                }.expectation {
                    select("#txt_book").textIs("book=invalid:5")
                    exist("名前を入力してください", scroll: .up)
                }
            }
            scene(6, "入力して確認する") {
                action {
                    type("名前:belowInput", "山田")
                    type("電話:belowInput", "09012345678")
                    type("メール:belowInput", "taro@example.com")
                    hideKeyboard()
                }.expectation {
                    select("#txt_book").textIs("book=invalid:2")
                }
            }
        }
    }

    @Test("予約して、一覧から取り消す")
    func S0020() {
        scenario {
            scene(1, "日付を引き継いで予約の画面を開く") {
                condition {
                    clearAppData()
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/book/1%3Fdate%3D2027-01-10")
                    exist("内容を確認する", waitSeconds: 15, scroll: .down)
                }.action {
                    scrollTo("名前", direction: .up)
                    type("名前:belowInput", "山田")
                    type("電話:belowInput", "09012345678")
                    type("メール:belowInput", "taro@example.com")
                    hideKeyboard()
                    tap("利用規約に同意する", scroll: .down)
                    tap("内容を確認する", scroll: .down)
                }.expectation {
                    exist("この内容で予約しますか")
                    exist("京都旅館 01 / 2027-01-10 / 1名 / 山田 様")
                }
            }
            scene(2, "予約する") {
                action {
                    tap("予約する")
                }.expectation {
                    select("#txt_bookings", waitSeconds: 10).textIs("bookings=1")
                    exist("2027-01-10 / 1名 / 山田 様")
                }
            }
            scene(3, "やめると残り、確定すると消える") {
                action {
                    tap("取り消す")
                    tap("やめる")
                }.expectation {
                    exist("2027-01-10 / 1名 / 山田 様")
                }.action {
                    tap("取り消す")
                    tap("取り消しを確定")
                }.expectation {
                    exist("予約はありません")
                }
            }
        }
    }
}
