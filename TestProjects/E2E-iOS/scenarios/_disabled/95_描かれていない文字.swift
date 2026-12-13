// 95_描かれていない文字.swift
// **陽性対照**(既定スイートには載せない): `visibility: .hidden` が**画素の経路**(FM か OCR が「読める文字が無い」と読み、
// 領域にインクが無い = 輝度の標準偏差 1.0 以下)で緑になることをデバイスで確かめる。95_可視性の幾何 の `.hidden` は
// 画面外(幾何の赤)の経路しか通さない。画素の経路は緑の run では1度も実行されない(`.hidden` を書く自前シナリオが無い)。
//
// witness は覆い画面の `#txt_paint_target`(**文字の無い不透明な無地の面**で覆われるテキスト。96_遮蔽の反転 と同じ)。
// 覆いが無地なので、FM も OCR も文字を読めず、領域のインクも 1.0 以下になる = 描かれていないと数える形。
// 塗る前に画面内に居ることは condition の `exist`(`.visible`。画面外なら幾何の段で赤)が確かめる。S0030(同じ手順で `.visible` が
// 「on screen … [notRendered]」の赤)は、塗るタップで画面が送られていないことと、読める文字が無く画面全体は描かれていることを
// 失敗文で固定する(インク無しまで文で縛れるのは ios-fpc だけ = OCR だけの経路の失敗文にインクの事実は出ない)。
// ios-fpc の緑は表の `fmCallsAtLeast` で FM を呼んだことを見る(run 全体の回数なので、condition で FM を呼んだ回の
// 画面外の緑とは見分けられない)。ios-ocr-only の緑は結果に経路の足跡が無いので、この2つの確かめで支える。
//
// 回し方(Scripts/e2e-negative.sh が表 Scripts/negative-controls.json に従って回す):
//   ios-fpc(FM の段あり)と ios-ocr-only(fmTextVisibilityCheck: false = OCR の段だけ)の2つで同じ4本を回す。
//   S0010・S0020 は緑・S0030・S0040 は落ちるのが正常。
import FTDSL

@TestClass(platform: "ios")
class 描かれていない文字 {

    @Test("無地の面で覆われた文字への exist(visibility: .hidden) は通る(画素の経路)")
    func S0010() {
        scenario {
            scene(1, "覆いを塗ってから描かれていないことを確かめる") {
                condition {
                    launchApp()
                    tap("#nav_cover", scroll: .down)
                    exist("#txt_paint_target")
                }.action {
                    tap("#btn_toggle_paint")
                }.expectation {
                    exist("#txt_paint_target", visibility: .hidden, waitSeconds: 3)
                }
            }
        }
    }

    @Test("無地の面で覆われた文字を select(visibility: .hidden) で掴める(画素の経路)")
    func S0020() {
        scenario {
            scene(1, "覆いを塗ってから掴む") {
                condition {
                    launchApp()
                    tap("#nav_cover", scroll: .down)
                    exist("#txt_paint_target")
                }.action {
                    tap("#btn_toggle_paint")
                }.expectation {
                    select("#txt_paint_target", visibility: .hidden, waitSeconds: 3).isEmpty.thisIsFalse()
                }
            }
        }
    }

    @Test("同じ要素への exist は画面内の画素の判定で落ちる(落ちるのが正常・S0010 の要素が画面内にあることの確かめ)")
    func S0030() {
        scenario {
            scene(1, "覆いを塗ってから見えていることを確かめる") {
                condition {
                    launchApp()
                    tap("#nav_cover", scroll: .down)
                    exist("#txt_paint_target")
                }.action {
                    tap("#btn_toggle_paint")
                }.expectation {
                    exist("#txt_paint_target", waitSeconds: 2)
                }
            }
        }
    }

    @Test("覆いを塗らなければ exist(visibility: .hidden) は「描かれている」で落ちる(落ちるのが正常)")
    func S0040() {
        scenario {
            scene(1, "覆いの無い文字") {
                condition {
                    launchApp()
                    tap("#nav_cover", scroll: .down)
                }.expectation {
                    exist("#txt_paint_target", visibility: .hidden, waitSeconds: 2)
                }
            }
        }
    }
}
