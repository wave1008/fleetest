// 06_遷移_設定なし.swift
// 確かめること: Web アプリの画面遷移と通信の形(約40種。E2EZWeb/docs/catalog/flows.md)を、見えている文字だけで通せる(アクセシビリティを設定していない版)
// 文字は画面に見えているとおりに書き、`#id` は結果の表示(#txt_flow・#txt_last)を読むときだけに使う。

import FTDSL

@TestClass(platform: "android")
class 画面遷移を見た目どおりに通せること {

    @Test("移動の基本")
    func S0010() {
        scenario {
            scene(1, "進んで戻る") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/move")
                    exist("画面の切り替え", waitSeconds: 15)
                }.action {
                    tap("詳しい案内へ進む", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=push")
                }.action {
                    tap("戻る", scroll: .down)
                }.expectation {
                    exist("画面の切り替え")
                }
            }
            scene(2, "同じ画面のまま中身だけ替わる") {
                action {
                    tap("宿を順に見る", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=hotel:1")
                }.action {
                    tap("次の宿", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=hotel:2")
                }.action {
                    tap("戻る", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=hotel:1")
                }.action {
                    tap("戻る", scroll: .down)
                }.expectation {
                    exist("画面の切り替え")
                }
            }
            scene(3, "# だけの移動") {
                action {
                    tap("食事を見る", scroll: .down)
                }.expectation {
                    exist("夕食は京懐石、朝食は湯豆腐です", scroll: .down)
                    select("#txt_last").textIs("last=hash:#/meal")
                }
            }
            scene(4, "ページの中の移動") {
                action {
                    tap("ページの下の注意事項へ", scroll: .down)
                }.expectation {
                    exist("注意事項")
                    select("#txt_last").textIs("last=hash:#sec_bottom")
                }
            }
            scene(5, "読み込み直すと書きかけが消える") {
                action {
                    tap("ページの上へ戻る", scroll: .down)
                    type("書きかけのメモ:belowInput", "予定", scroll: .down)
                    hideKeyboard()
                }.expectation {
                    exist("メモ:予定", scroll: .down)
                }.action {
                    tap("このページを再読み込み", scroll: .down)
                    scrollTo("#txt_flow", direction: .up)
                }.expectation {
                    select("#txt_flow").textIs("flow=loaded:reload")
                    exist("メモ:なし", scroll: .down)
                }
            }
        }
    }

    @Test("サーバーの移動")
    func S0020() {
        scenario {
            scene(1, "2回の転送") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/server")
                    exist("転送", waitSeconds: 15)
                }.action {
                    tap("2回の転送で開く", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=arrived:redirect")
                }.action {
                    tap("移動の一覧へ戻る", scroll: .down)
                }.expectation {
                    exist("転送")
                }
            }
            scene(2, "自動で切り替わるページ") {
                action {
                    tap("自動で切り替わるページを開く", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=arrived:refresh")
                }.action {
                    tap("移動の一覧へ戻る", scroll: .down)
                }.expectation {
                    exist("転送")
                }
            }
            scene(3, "3秒後に移るページ") {
                action {
                    tap("3秒後に移るページを開く", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=arrived:later", waitSeconds: 10)
                }.action {
                    tap("移動の一覧へ戻る", scroll: .down)
                }.expectation {
                    exist("転送")
                }
            }
            scene(4, "サーバーで宿を探す") {
                action {
                    tap("サーバーで宿を探す", scroll: .down)
                }.action {
                    type("宿の名前:belowInput", "京都")
                    hideKeyboard()
                    tap("この名前で探す", scroll: .down)
                }.expectation {
                    select("#txt_flow").textContains("found:")
                }
            }
        }
    }

    @Test("戻ると復元")
    func S0030() {
        scenario {
            scene(1, "奥の客室を見て戻ると、送った位置のまま") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/history")
                    exist("戻ったときの復元", waitSeconds: 15)
                }.action {
                    tap("客室の一覧を開く", scroll: .down)
                    tap("客室 20 を見る", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=room:20")
                }.action {
                    tap("一覧へ戻る", scroll: .down)
                }.expectation {
                    exist("客室 20 を見る")
                }
            }
            scene(2, "地域を3段たどり、一気に戻る") {
                action {
                    tap("戻る")
                }.expectation {
                    exist("戻ったときの復元")
                }.action {
                    tap("地域から選ぶ", scroll: .down)
                    tap("関西", scroll: .down)
                    tap("京都", scroll: .down)
                    tap("嵐山の宿", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=depth:3")
                }.action {
                    tap("最初の階層へ一気に戻る", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=depth:0")
                }
            }
        }
    }

    @Test("切り替えの動き")
    func S0040() {
        scenario {
            scene(1, "滑り終わった面のボタンを押す") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/transition")
                    exist("横に滑る", waitSeconds: 15)
                }.action {
                    tap("滑る画面を開く", scroll: .down)
                    tap("次の面へ", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=step:2")
                }.action {
                    tap("この食事に決める", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=slide:pick2")
                }.action {
                    tap("戻る", scroll: .down)
                }.expectation {
                    exist("横に滑る")
                }
            }
            scene(2, "なめらかな切り替え") {
                action {
                    tap("なめらかな画面を開く", scroll: .down)
                    tap("客室の詳細を開く", scroll: .down)
                }.expectation {
                    exist("露天風呂付きの客室")
                    select("#txt_flow").textIs("flow=detail")
                }.action {
                    tap("一覧の面に戻す", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=list")
                }.action {
                    tap("戻る", scroll: .down)
                }.expectation {
                    exist("横に滑る")
                }
            }
            scene(3, "遅れて読む画面") {
                action {
                    tap("ご利用案内を開く", scroll: .down)
                    tap("読みました", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=loaded")
                }
            }
        }
    }

    @Test("窓と外部リンク")
    func S0050() {
        scenario {
            scene(1, "窓を開いて閉じる") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/window")
                    exist("新しい窓", waitSeconds: 15)
                }.action {
                    tap("地図の窓を開く", scroll: .down)
                }.expectation {
                    exist("宿は駅の北口から歩いて5分です。")
                }.action {
                    tap("この窓を閉じる", scroll: .down)
                }.expectation {
                    exist("新しい窓")
                    select("#txt_last").textIs("last=window:closed")
                }
            }
            scene(2, "枠の中だけが移る") {
                action {
                    tap("食事の案内へ", scroll: .down)
                }.expectation {
                    exist("お食事")
                    exist("新しい窓", scroll: .up)
                }
            }
        }
    }

    @Test("ログイン")
    func S0060() {
        scenario {
            scene(1, "ログインして、開こうとした画面に着く") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/auth")
                    exist("ログインが必要な画面", waitSeconds: 15)
                }.action {
                    tap("マイページを開く", scroll: .down)
                }.expectation {
                    exist("会員ログイン")
                }.action {
                    type("会員ID:belowInput", "guest")
                    type("パスワード:belowInput", "wrong")
                    hideKeyboard()
                    tap("ログインする", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=error")
                }.action {
                    type("パスワード:belowInput", "onsen123")
                    hideKeyboard()
                    tap("ログインする", scroll: .down)
                }.expectation {
                    exist("登録の電話に送った*")
                }.action {
                    type("確認コード:belowInput", "135790")
                    hideKeyboard()
                    tap("確認する", scroll: .down)
                }.expectation {
                    exist("ポイントを確かめる", scroll: .down)
                }
            }
            scene(2, "期限が切れると、次の操作でログインへ移る") {
                action {
                    tap("ログインの期限を切らす", scroll: .down)
                    tap("ポイントを確かめる", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=expired")
                    exist("ログインの期限が切れました。*")
                }
            }
        }
    }

    @Test("通信の状態")
    func S0070() {
        scenario {
            scene(1, "遅い応答を待つ") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/status")
                    exist("待つ", waitSeconds: 15)
                }.action {
                    tap("遅い応答を読む", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=done", waitSeconds: 10)
                }
            }
            scene(2, "失敗したら、もう一度読み込む") {
                action {
                    tap("一度失敗する読み込み", scroll: .down)
                }.expectation {
                    select("#txt_flow").textIs("flow=error")
                }.action {
                    scrollTo("もう一度読み込む", direction: .up)
                    tap("もう一度読み込む")
                }.expectation {
                    select("#txt_flow").textIs("flow=done")
                }
            }
            scene(3, "空の結果") {
                action {
                    tap("条件に合わない宿を探す", scroll: .down)
                }.expectation {
                    exist("条件に合う宿がありません", scroll: .up)
                }
            }
            scene(4, "後から押した方だけが残る") {
                action {
                    scrollTo("沖縄の料金")
                    tap("京都の料金")
                    tap("沖縄の料金")
                }.expectation {
                    select("#txt_last").textIs("last=stale:ignored", waitSeconds: 8)
                    exist("沖縄の最安値は*", scroll: .up)
                }
            }
        }
    }

    @Test("保存と確認")
    func S0080() {
        scenario {
            scene(1, "失敗すると元に戻る") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/save")
                    exist("押すとすぐ変わる", waitSeconds: 15)
                }.action {
                    tap("有馬の宿*", scroll: .down)
                }.expectation {
                    exist("保存できなかったので元に戻しました")
                }
            }
            scene(2, "自動で保存する") {
                action {
                    type("旅のメモ(自動で保存):belowInput", "傘を持つ", scroll: .down)
                    hideKeyboard()
                }.expectation {
                    exist("保存しました", scroll: .down)
                }
            }
            scene(3, "保存せずに離れようとすると確かめる") {
                action {
                    tap("プロフィールを編集する", scroll: .down)
                    type("表示する名前:belowInput", "はな")
                    hideKeyboard()
                    tap("一覧へ戻る", scroll: .down)
                }.expectation {
                    exist("入力を破棄しますか")
                }.action {
                    tap("破棄して戻る")
                }.expectation {
                    exist("押すとすぐ変わる")
                }
            }
            scene(4, "開いた直後のお知らせを閉じてから押す") {
                action {
                    tap("お知らせのある画面を開く", scroll: .down)
                    tap("確認しました")
                    tap("空室を確かめる", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=vacancy:opened")
                }
            }
        }
    }

    @Test("自動で変わる")
    func S0090() {
        scenario {
            scene(1, "勝手に減る残りの数が止まるのを待つ") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/live")
                    exist("定期的な更新", waitSeconds: 15)
                }.expectation {
                    exist("残り3室*", waitSeconds: 15)
                }
            }
            scene(2, "サーバーからの通知") {
                action {
                    tap("通知の受け取りを始める", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=events:done", waitSeconds: 10)
                }
            }
            scene(3, "残り時間があるうちに確定する") {
                action {
                    tap("客室を仮押さえする", scroll: .down)
                    tap("予約を確定する", scroll: .down)
                }.expectation {
                    exist("予約が確定しました")
                    select("#txt_last").textIs("last=hold:confirmed")
                }
            }
            scene(4, "進み具合が終わる") {
                action {
                    tap("見積書を作成する", scroll: .down)
                }.expectation {
                    exist("見積書ができました", waitSeconds: 10, scroll: .down)
                }
            }
        }
    }

    @Test("段階の入力")
    func S0100() {
        scenario {
            scene(1, "空のまま進むと誤りが出る") {
                condition {
                    launchApp(url: "fte2ezandroid://open?path=/noa11y/flows/wizard")
                    exist("宿泊日", waitSeconds: 15)
                }.action {
                    tap("次へ", scroll: .down)
                }.expectation {
                    exist("*入力してください")
                }
            }
        }
    }
}
