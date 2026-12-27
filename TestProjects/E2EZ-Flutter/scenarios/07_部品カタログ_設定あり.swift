// 07_部品カタログ_設定あり.swift
// 確かめること: 部品カタログの操作が、アクセシビリティを設定した版でも**同じ書き方のまま**通る(05 と本文は同じ。名前の無い星だけは、付いた名前で押す)。最後の2本は、設定した名前と状態で指す

import FTDSL

@TestClass
class 部品カタログを同じ書き方で操作できること {

    @Test("ボタン")
    func S0010() {
        scenario {
            scene(1, "文字のボタン") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/buttons")
                    exist("基本の形", waitSeconds: 15)
                }.action {
                    tap("予約に進む", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=button:primary")
                }
            }
            scene(2, "押すと文字が変わるボタン") {
                action {
                    tap("宿をフォロー", scroll: .down)
                }.expectation {
                    exist("フォロー中")
                    select("#txt_last").textIs("last=follow:true")
                }
            }
            scene(3, "区切りボタンの選ばれていない側") {
                action {
                    tap("地図", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=segment:map")
                }
            }
            scene(4, "隙間なく並ぶボタン") {
                action {
                    tap("次の月", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=month:next")
                }
            }
            scene(5, "処理が終わるまで待つ") {
                action {
                    tap("空室を確認", scroll: .down)
                }.expectation {
                    exist("空室がありました")
                    select("#txt_last").textIs("last=busy:done")
                }
            }
            scene(6, "2行のボタンを、上の行の文字で押す") {
                action {
                    tap("朝食付きプラン", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=two:pressed")
                }
            }
            scene(7, "絞り込みを2つ選ぶ") {
                action {
                    tap("温泉", scroll: .down)
                    tap("禁煙", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=filter:onsen+nosmoke")
                }
            }
            scene(8, "宿の名前の右にある「詳細」") {
                action {
                    scrollTo("押せるカードの中のボタン")
                    tap("町家の宿 こもれび:right(詳細)", scroll: .up)
                }.expectation {
                    select("#txt_last").textIs("last=detail:2")
                }
            }
            scene(9, "押せるカードと、その中のハート") {
                action {
                    tap("花霞の離れ", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=card:open")
                }.action {
                    tap("花霞の離れ:aboveButton")
                }.expectation {
                    select("#txt_last").textIs("last=saved:true")
                }
            }
            scene(10, "人数を増やす") {
                action {
                    tap("口コミをもっと読み込む", scroll: .down)
                    tap("2名:rightButton")
                }.expectation {
                    exist("3名")
                    select("#txt_last").textIs("last=guests:3")
                }
            }
        }
    }

    @Test("選ぶ部品")
    func S0020() {
        scenario {
            scene(1, "チェックの文字を押す") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/choices")
                    exist("チェックボックス", waitSeconds: 15)
                }.action {
                    tap("お得な情報をメールで受け取る", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=mail:true")
                }
            }
            scene(2, "すべて選ぶ") {
                action {
                    tap("追加の内容をすべて選ぶ", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=extras:breakfast+dinner+shuttle")
                }
            }
            scene(3, "スイッチの行") {
                action {
                    scrollTo("夜間は知らせない")
                    tap("SMS で連絡を受ける:right")
                }.expectation {
                    select("#txt_last").textIs("last=switch:sms:true")
                }
            }
            scene(4, "ラジオ") {
                action {
                    tap("朝夕2食", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=meal:both")
                }
            }
            scene(5, "カード型のラジオを、題名で選ぶ") {
                action {
                    tap("眺望プラン", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=plan:view")
                }
            }
            scene(6, "区切り形のラジオ") {
                action {
                    tap("喫煙", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=smoke:yes")
                }
            }
            scene(7, "自作の選択リスト") {
                action {
                    tap("選んでください", scroll: .down)
                    tap("17:00", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=arrival:17:00")
                    exist("17:00")
                }
            }
            scene(8, "文字を打って絞り込み、候補を選ぶ") {
                action {
                    type("出発する駅:belowInput", "京都", scroll: .down)
                    tap("京都駅")
                }.expectation {
                    select("#txt_last").textIs("last=station:京都駅")
                }
            }
            scene(9, "タグを足す") {
                action {
                    tap("記念日", scroll: .down)
                }.expectation {
                    select("#txt_last").textContains("記念日")
                }
            }
            scene(10, "星を選ぶ(名前の無いボタンは、見出しの下の何番目かで指す)") {
                action {
                    scrollTo("お料理")
                    tap("星4つ")
                }.expectation {
                    select("#txt_last").textContains("clean:")
                }
            }
            scene(11, "文の途中のリンクは、チェックを変えない") {
                action {
                    tap("利用規約", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=terms:open")
                }
            }
        }
    }

    @Test("入力欄")
    func S0030() {
        scenario {
            scene(1, "名前の下の欄") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/inputs")
                    exist("1行の欄", waitSeconds: 15)
                }.action {
                    type("お名前:belowInput", "山田")
                }.expectation {
                    select("#txt_last").textIs("last=in_name:山田")
                }
            }
            scene(2, "横に並ぶ2つの欄") {
                action {
                    type("名:belowInput", "太郎")
                }.expectation {
                    select("#txt_last").textIs("last=in_mei:太郎")
                }
            }
            scene(3, "改行キーで検索する") {
                action {
                    type("キーワード(改行キーで検索):belowInput", "京都", scroll: .down)
                    pressEnter()
                }.expectation {
                    select("#txt_last").textIs("last=enter:京都")
                }
            }
            scene(4, "複数行の欄") {
                action {
                    type("ご要望:belowInput", "窓側を希望", scroll: .down)
                    hideKeyboard()
                }.expectation {
                    select("#txt_last").textIs("last=request:窓側を希望")
                    exist("5 / 100文字")
                }
            }
            scene(5, "書式の付く欄の、書きかけを置き換える") {
                action {
                    type("旅のメモ(書きかけあり):belowInput", "昼に出発", scroll: .down)
                    hideKeyboard()
                }.expectation {
                    select("#txt_last").textIs("last=memo:昼に出発")
                }
            }
            scene(6, "打つと整える欄") {
                action {
                    type("カード番号:belowInput", "4111111111111111", scroll: .down)
                    hideKeyboard()
                }.expectation {
                    select("#txt_last").textIs("last=card:4111 1111 1111 1111")
                }
            }
            scene(7, "遅れて出る候補を選ぶ") {
                action {
                    type("行き先:belowInput", "箱根", scroll: .down)
                    tap("箱根湯本")
                }.expectation {
                    select("#txt_last").textIs("last=dest:箱根湯本")
                }
            }
            scene(8, "欄の右のボタン") {
                action {
                    type("クーポンコード:belowInput", "AKI", scroll: .down)
                    hideKeyboard()
                    tap("適用")
                }.expectation {
                    select("#txt_last").textIs("last=coupon:AKI")
                }
            }
            scene(9, "郵便番号から住所が入る") {
                action {
                    type("郵便番号:belowInput", "1000001", scroll: .down)
                    hideKeyboard()
                }.expectation {
                    select("住所:belowInput", scroll: .down).valueIs("東京都千代田区千代田")
                }
            }
        }
    }

    @Test("日付と数")
    func S0040() {
        scenario {
            scene(1, "月をめくって日を選ぶ") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/pickers")
                    exist("端末の日付と時刻", waitSeconds: 15)
                }.action {
                    tap("›", scroll: .down)
                }.expectation {
                    exist("2027年4月")
                }.action {
                    tap("13", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=day:2027-04-13")
                }
            }
            scene(2, "泊まる期間を選ぶ") {
                action {
                    tap("4/7", scroll: .down)
                    tap("4/10", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=stay:4/7-4/10")
                }
            }
            scene(3, "同じ記号の並ぶ表は、行の名前の右の何番目かで指す") {
                action {
                    scrollTo("離れ")
                    tap("洋室:rightButton(2)")
                }.expectation {
                    select("#txt_last").textIs("last=vacancy:洋室/5/2")
                }
            }
            scene(4, "時間帯の枠") {
                action {
                    tap("13:00", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=slot:13:00")
                }
            }
            scene(5, "人数の増減は、名前の右のボタンで指す") {
                action {
                    scrollTo("小学生まで")
                    tap("大人:right(+)")
                }.expectation {
                    select("#txt_last").textIs("last=adult:3")
                }
            }
            scene(6, "つまみ") {
                action {
                    scrollTo("駅からの距離")
                    setSliderValue("#pk_slider", 40)
                }.expectation {
                    select("#txt_last").textIs("last=size:40")
                }.action {
                    setSliderValue("#pk_slider", 20)
                }.expectation {
                    select("#txt_last").textIs("last=size:20")
                }
            }
            scene(7, "回す列の見えている行を押す") {
                action {
                    scrollTo("生年月日")
                    tap("19時")
                }.expectation {
                    select("#txt_last").textIs("last=hour:19時")
                }
            }
        }
    }

    @Test("重なる物")
    func S0050() {
        scenario {
            scene(1, "お知らせを×で消す") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/overlays")
                    exist("ダイアログ", waitSeconds: 15)
                }.action {
                    tap("×")
                }.expectation {
                    notExist("春の早割を受け付けています")
                    select("#txt_last").textIs("last=banner:closed")
                }
            }
            scene(2, "ダイアログを閉じる") {
                action {
                    tap("宿の案内", scroll: .down)
                    tap("閉じる")
                }.expectation {
                    select("#txt_last").textIs("last=dialog:closed")
                    notExist("閉じる")
                }
            }
            scene(3, "ダイアログの上のダイアログ") {
                action {
                    tap("支払い方法", scroll: .down)
                    tap("カードを登録する")
                    tap("ひとつ戻る")
                }.expectation {
                    exist("支払いをやめる")
                }.action {
                    tap("支払いをやめる")
                }.expectation {
                    select("#txt_last").textIs("last=stack:closed")
                }
            }
            scene(4, "下から出るシート") {
                action {
                    tap("下から絞り込み", scroll: .down)
                    tap("朝食つき")
                }.expectation {
                    select("#txt_last").textIs("last=sheet:朝食つき")
                }
            }
            scene(5, "横から出るパネル") {
                action {
                    tap("横からお気に入り", scroll: .down)
                    tap("山の宿 こだま")
                }.expectation {
                    select("#txt_last").textIs("last=panel:yama")
                }
            }
            scene(6, "全画面の規約を最後まで送って同意する") {
                action {
                    tap("全画面で規約", scroll: .down)
                    tap("規約に同意する", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=full:agree")
                }
            }
            scene(7, "入れ子のメニュー") {
                action {
                    tap("予約の操作 ▾", scroll: .down)
                    tap("友だちに送る ▸", scroll: .down)
                    tap("メールで送る")
                }.expectation {
                    select("#txt_last").textIs("last=menu:mail")
                }
            }
            scene(8, "長押しのメニュー") {
                action {
                    scrollTo("宿の操作")
                    tap("箱根の湯宿 ふじみ", holdSeconds: 1)
                    tap("候補に入れる")
                }.expectation {
                    select("#txt_last").textIs("last=context:save")
                }
            }
            scene(9, "下の通知の「元に戻す」") {
                action {
                    tap("お気に入りを外す", scroll: .down)
                    tap("元に戻す")
                }.expectation {
                    select("#txt_last").textIs("last=saved:on")
                    exist("お気に入りを外す")
                }
            }
            scene(10, "画面を覆う読み込み中が終わるのを待つ") {
                action {
                    tap("空室を調べ直す", scroll: .down)
                }.expectation {
                    exist("読み込んでいます")
                    notExist("読み込んでいます")
                    select("#txt_last").textIs("last=loading:done")
                }
            }
            scene(11, "固定した帯の後ろの部品を押す") {
                action {
                    tap("予約の帯を固定する", scroll: .down)
                    tap("取り消しの決まりを読む", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=last:policy")
                }
            }
        }
    }

    @Test("操作の動き")
    func S0060() {
        scenario {
            scene(1, "左へ払って削除する") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/gestures")
                    exist("払って消す", waitSeconds: 15)
                }.action {
                    swipeBy("貸切風呂プラン", dxRatio: -0.35, dyRatio: 0)
                    tap("削除")
                }.expectation {
                    select("#txt_last").textIs("last=delete:yu")
                }
            }
            scene(2, "名前の右の ↓ で並べ替える") {
                action {
                    tap("和室:right(↓)", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=sort:洋室,和室,離れ,特別室")
                }
            }
            scene(3, "札を枠へ運ぶ") {
                action {
                    scrollTo("希望の条件(ここへ運ぶ)")
                    swipeElementToElement("温泉", "希望の条件(ここへ運ぶ)")
                }.expectation {
                    select("#txt_last").textIs("last=drop:温泉")
                }
            }
            scene(4, "長押しと二度押し") {
                action {
                    scrollTo("二度押しでいいね")
                    tap("長押しする", holdSeconds: 1)
                }.expectation {
                    select("#txt_last").textIs("last=hold:done")
                }.action {
                    doubleTap("二度押しでいいね")
                }.expectation {
                    select("#txt_last").textIs("last=double:liked")
                }
            }
            scene(5, "写真を次へ送る") {
                action {
                    tap("›", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=slide:2")
                }
            }
            scene(6, "読み直すと件数が増える") {
                action {
                    tap("新着を読み直す", scroll: .down)
                }.expectation {
                    exist("更新した回数 1")
                }
            }
            scene(7, "地図を拡大する") {
                action {
                    tap("100%:rightButton", scroll: .down)
                }.expectation {
                    exist("150%")
                    select("#txt_last").textIs("last=zoom:1.5")
                }
            }
        }
    }

    @Test("一覧と表")
    func S0070() {
        scenario {
            scene(1, "列の見出しを押して並べ替える") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/lists")
                    exist("並べ替えできる表", waitSeconds: 15)
                }.action {
                    tap("料金")
                }.expectation {
                    select("#txt_last").textIs("last=sort:price:asc")
                }
            }
            scene(2, "行を選んでまとめて取り消す") {
                action {
                    scrollTo("田中 様")
                    tap("鈴木 様:left")
                }.expectation {
                    exist("1件を選択中", scroll: .up)
                }.action {
                    tap("まとめて取り消す", scroll: .up)
                }.expectation {
                    select("#txt_last").textIs("last=bulk:suzuki")
                }
            }
            scene(3, "押すと開く行") {
                action {
                    tap("7月の予約", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=row:r101:open")
                }
            }
            scene(4, "送ると読み足す一覧") {
                action {
                    // 一覧の後ろまで送ると、広い画面では指が一覧の上に乗り、一覧が末尾まで進む
                    scrollTo("口コミ 5 件目")
                    withScrollDown(scrollFrame: "#box_infinite") { tap("口コミ 25 件目") }
                }.expectation {
                    select("#txt_last").textIs("last=review:25")
                }
            }
            scene(5, "1000行の一覧の奥の行") {
                action {
                    scrollTo("5号室")
                    withScrollDown(scrollFrame: "#box_virtual") { tap("30号室") }
                }.expectation {
                    select("#txt_last").textIs("last=vrow:30")
                }
            }
            scene(6, "絵のタイル") {
                action {
                    tap("金沢", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=tile:kanazawa")
                }
            }
            scene(7, "その場で直す行") {
                action {
                    scrollTo("静かな部屋を希望")
                    tap("代表者:rightButton")
                    type("代表者:rightInput", "鈴木 花子")
                    hideKeyboard()
                    tap("保存")
                }.expectation {
                    exist("鈴木 花子")
                }
            }
            scene(8, "同じ名前の行は、行の違う文字で指す") {
                action {
                    scrollTo("西館 3階")
                    tap("西館 3階:right(予約する)")
                }.expectation {
                    select("#txt_last").textIs("last=same:west")
                }
            }
        }
    }

    @Test("つくりの変わった画面")
    func S0080() {
        scenario {
            scene(1, "枠の中の枠を送って押す") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/structure")
                    exist("入れ子のスクロール", waitSeconds: 15)
                }.action {
                    scrollTo("蔵書 1")
                    scrollTo("蔵書 8", scrollFrame: "#box_inner")
                    tap("蔵書 8")
                }.expectation {
                    select("#txt_last").textIs("last=book:8")
                }
            }
            scene(2, "枠(iframe)の中のボタン") {
                action {
                    tap("クーポンを受け取る", scroll: .down, maxSwipes: 15)
                }.expectation {
                    select("#txt_last").textIs("last=frame:coupon")
                }
            }
            scene(3, "影の中のボタン(shadow DOM)") {
                action {
                    tap("1名:rightButton", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=shadow_adult:2")
                    exist("2名")
                }
            }
            scene(4, "縦書き・右から左") {
                action {
                    tap("注文する", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=tate:order")
                }.action {
                    tap("二番目", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=rtl:second")
                }
            }
            scene(5, "傾いた・横倒しの札") {
                action {
                    tap("傾いた札", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=rotate")
                }.action {
                    tap("横倒し")
                }.expectation {
                    select("#txt_last").textIs("last=quarter")
                }
            }
            scene(6, "重なったカードの奥") {
                action {
                    scrollTo("梅の間")
                    tap("松の間")
                }.expectation {
                    select("#txt_last").textIs("last=stack:a")
                }
            }
            scene(7, "見た目の順番で数える") {
                action {
                    tap("最後に書いた", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=order:3")
                }
            }
            scene(8, "末尾へ出る小窓") {
                action {
                    tap("末尾に出る小窓を開く", scroll: .down)
                    tap("小窓を閉じる")
                }.expectation {
                    select("#txt_last").textIs("last=portal:close")
                }
            }
            scene(9, "絵の上の押せる領域") {
                action {
                    tap("東の温泉", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=area:east")
                }
            }
            scene(10, "細切れの文字のボタン") {
                action {
                    tap("予約する", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=split")
                }
            }
        }
    }

    @Test("移動の部品")
    func S0090() {
        scenario {
            scene(1, "パンくず") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/navigation")
                    exist("パンくず", waitSeconds: 15)
                }.action {
                    tap("京都")
                }.expectation {
                    select("#txt_last").textIs("last=crumb:kyoto")
                }
            }
            scene(2, "ページ番号") {
                action {
                    tap("3", scroll: .down)
                }.expectation {
                    exist("3 / 9 ページ")
                }
            }
            scene(3, "画面の外のタブまで横に送る") {
                action {
                    scrollTo("表示中の条件: すべて")
                    scrollTo("駅から近い", direction: .right, scrollFrame: "#htabs")
                    tap("駅から近い")
                }.expectation {
                    exist("表示中の条件: 駅から近い")
                }
            }
            scene(4, "縦のタブ") {
                action {
                    tap("料金の目安", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=vtab:fee")
                }
            }
            scene(5, "手順を進める") {
                action {
                    scrollTo("お名前と人数を入力してください。")
                    tap("お名前と人数を入力してください。:below(次へ)")
                }.expectation {
                    select("#txt_last").textIs("last=step:2")
                }
            }
            scene(6, "質問を開いて閉じる") {
                action {
                    tap("ペットは泊まれますか", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=details:pet:open")
                }.action {
                    tap("ペットは泊まれますか")
                }.expectation {
                    select("#txt_last").textIs("last=details:pet:close")
                }
            }
            scene(7, "1つだけ開く質問") {
                action {
                    tap("チェックインは何時ですか", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=single:in:open")
                }
            }
            scene(8, "木の一覧をたどる") {
                action {
                    tap("京都府", scroll: .down)
                    tap("嵐山")
                }.expectation {
                    select("#txt_last").textIs("last=tree:arashiyama:pick")
                }
            }
            scene(9, "固定のタブバー") {
                action {
                    tap("下のタブバーを出す", scroll: .down)
                    tap("予約")
                }.expectation {
                    select("#txt_last").textIs("last=bar:cal")
                }
            }
            scene(10, "大きなメニュー") {
                action {
                    tap("下のタブバーを隠す", scroll: .down)
                    tap("特集から", scroll: .down)
                }.expectation {
                    select("#txt_last").textContains("mega:theme:open")
                }
            }
        }
    }

    @Test("飾りと図")
    func S0100() {
        scenario {
            scene(1, "仮の表示が本物に変わる") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/display")
                    exist("進み具合", waitSeconds: 15)
                }.action {
                    tap("おすすめの宿を読み込む", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=skeleton:loaded")
                }
            }
            scene(2, "上に寄せた文字・ルビ・飾りのある文を、見えているとおりに読む") {
                expectation {
                    exist("当日の取消は全額、前日は半額です。*", scroll: .down)
                    exist("祇園の白川沿いにあります。", scroll: .down)
                    exist("料金は 2食付き です。", scroll: .down)
                }
            }
            scene(3, "文の途中のリンク") {
                action {
                    tap("宿泊約款", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=terms:open")
                }
            }
            scene(4, "大きさの違う料金を1つずつ読む") {
                expectation {
                    exist("24,800", scroll: .down)
                    exist("23%引き", scroll: .down)
                }
            }
            scene(5, "CSS が足した文字と大文字") {
                expectation {
                    exist("必須", scroll: .down)
                    exist("AUTUMN SALE", scroll: .down)
                }
            }
            scene(6, "残り時間が終わる") {
                action {
                    tap("仮押さえを始める", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=countdown:done", waitSeconds: 10)
                }
            }
        }
    }

    @Test("名前と状態で指す")
    func S0110() {
        scenario {
            scene(1, "絵だけのボタンを、読み上げの名前で押す") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/buttons")
                    exist("基本の形", waitSeconds: 15)
                }.action {
                    tap("印刷する", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=icon:print")
                }
            }
            scene(2, "押し込まれた状態を読む") {
                action {
                    tap("お気に入り", scroll: .down)
                }.expectation {
                    select("お気に入り").checkIsON()
                }
            }
            scene(3, "押せないボタンを読む") {
                expectation {
                    select("満室です", scroll: .down).enabledIsFalse()
                    select("特典を受け取る", scroll: .down).enabledIsFalse()
                }
            }
            scene(4, "×で外すチップ") {
                action {
                    tap("京都を外す", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=removed:kyoto")
                    notExist("京都を外す")
                }
            }
        }
    }

    @Test("選んだ状態を読む")
    func S0120() {
        scenario {
            scene(1, "チェック・スイッチ・星") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/choices")
                    exist("チェックボックス", waitSeconds: 15)
                }.action {
                    tap("お得な情報をメールで受け取る", scroll: .down)
                }.expectation {
                    select("お得な情報をメールで受け取る").checkIsON()
                }.action {
                    tap("プッシュ通知", scroll: .down)
                }.expectation {
                    select("プッシュ通知").checkIsOFF()
                }.action {
                    tap("星4つ", scroll: .down)
                }.expectation {
                    select("#txt_last").textIs("last=clean:4")
                    select("星4つ").checkIsON()
                }
            }
        }
    }

    @Test("押してから遅れて焦点が移る欄")
    func S0130() {
        scenario {
            scene(1, "続けて打っても、前の欄の値は残る") {
                condition {
                    launchApp(url: "fte2ezflutter://open?path=/catalog/inputs")
                    exist("1行の欄", waitSeconds: 15)
                }.action {
                    type("招待コード:belowInput", "ONSEN", scroll: .down)
                    hideKeyboard()
                    // Flutter の iOS は、押した直後に焦点を確かめずに打つ(OI-1008)。先に押して、焦点が移るのを待つ
                    tap("合言葉:belowInput", scroll: .down)
                    wait(1)
                    type("合言葉:belowInput", "ゆけむり")
                    hideKeyboard()
                }.expectation {
                    select("合言葉:belowInput", scroll: .down).valueIs("ゆけむり")
                    select("招待コード:belowInput").valueIs("ONSEN")
                }
            }
        }
    }
}
