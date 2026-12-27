// 02_部品_設定あり.swift
// 確かめること: アクセシビリティを設定した部品を、設定していない版(01)と同じ書き方で操作できる
// 画面を見て書く: 文字は見えているとおりに書き、`#id` は結果の表示(#txt_*)を読むときだけに使う。
// Web アプリの契約は E2EZWeb/docs/ui-contract.md(サーバーは Scripts/e2ez.sh が起こす)。

import FTDSL

@TestClass(platform: "android")
class 設定ありの部品を同じ書き方で操作できること {

    @Test("見えている文字で押せる(チェック・ラジオ・横に並んだボタン・タブ)")
    func S0010() {
        scenario {
            scene(1, "チェックの文字を押す") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/parts")
                    exist("a11y=on", waitSeconds: 15)
                }.action {
                    tap("朝食付き", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=breakfast:on")
                }
            }
            scene(2, "ラジオの文字を押す") {
                action {
                    tap("ツイン", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=room:twin")
                }
            }
            scene(3, "横に並んだボタンの1つを押す") {
                action {
                    tap("空室を読む", scroll: .down)
                }.expectation {
                    select("#txt_rooms", scroll: .down).textIs("rooms=loaded:20")
                }
            }
            scene(4, "隣のボタンを押すと、隣の結果になる") {
                action {
                    tap("失敗する空室を読む", scroll: .down)
                }.expectation {
                    select("#txt_rooms", scroll: .down).textIs("rooms=error")
                }
            }
            scene(5, "横に並んだタブ") {
                action {
                    tap("アクセス", scroll: .down)
                }.expectation {
                    select("#tab_panel", scroll: .down).textIs("tab=access")
                }
            }
            scene(6, "内側だけ送れる一覧の行") {
                action {
                    tap("内側 行 02", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=row:02")
                }
            }
        }
    }

    @Test("欄を、画面に見えている名前から指して入力する")
    func S0020() {
        scenario {
            scene(1, "名前のすぐ下の欄") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/parts")
                    exist("a11y=on", waitSeconds: 15)
                }.action {
                    scrollTo("電話")
                    type("電話:belowInput", "0901234")
                    hideKeyboard()
                }.expectation {
                    select("#txt_last").textIs("last=tel:0901234")
                }
            }
            scene(2, "続けて次の欄") {
                action {
                    scrollTo("クーポン")
                    // 見えている「クーポン」の文字は aria-hidden(支援技術から隠した文字)で一覧に載らず、欄がその名前を持つ
                    type("クーポン", "SPRING")
                    hideKeyboard()
                }.expectation {
                    select("#txt_last").textIs("last=coupon:SPRING")
                }
            }
        }
    }

    @Test("ダイアログを出すボタンが、隣のボタンと取り違えられない")
    func S0030() {
        scenario {
            scene(1, "確認を出して取り消す") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/parts")
                    exist("a11y=on", waitSeconds: 15)
                }.action {
                    tap("確認を出す", scroll: .down)
                }.expectation {
                    exist("取り消しますか")
                }.action {
                    tap("キャンセル")
                }.expectation {
                    select("#txt_last").textIs("last=confirm:cancel")
                }
            }
            scene(2, "警告を出して閉じる") {
                action {
                    tap("警告を出す", scroll: .down)
                }.expectation {
                    exist("満室です")
                }.action {
                    tap("OK")
                }.expectation {
                    select("#txt_last").textIs("last=alert:closed")
                }
            }
        }
    }

    @Test("見えている数だけ数える")
    func S0040() {
        scenario {
            scene(1, "同じ語を含むボタンは3つ") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/parts")
                    exist("a11y=on", waitSeconds: 15)
                }.action {
                    scrollTo("失敗する空室を読む")
                }.expectation {
                    countIs("*空室を読む", 3)
                }
            }
            scene(2, "押せる外側と中の文字を2つと数えない") {
                expectation {
                    countIs("空室を読む", 1)
                }
            }
        }
    }
}
