// 95_可視性の幾何.swift
// **陽性対照**(既定スイートには載せない): `visibility:`(実行プロファイル `fmTextVisibilityCheck` か
// `ocrTextVisibilityCheck` が true)の幾何 Tier-0 =「木に居ても収まる軸の中心が画面外なら不可視」が
// デバイスで効くことを確かめる。この経路は赤を出すときだけ通るので、緑の run では1度も実行されない。
// 回し方: scenarios/ 直下へ一時的に出し、`fleetest run --project E2E-iOS --profile ios-fpc --scenario 可視性の幾何`
// (ios-fpc = fmTextVisibilityCheck: true・1台)。**S0010 は落ちるのが正常**(失敗理由に
// `text visibility check failed (offscreen)` と中心座標が出る)。S0020 / S0030 / S0040 / S0050 は通る。S0060 も落ちるのが正常。
// witness はホーム直後の `#nav_diagnostics`(y=858・高さ62 → 中心 889 > 画面高 874。SwiftUI の
// ScrollView は画面外の子も frame ごと a11y に出す)。FM が死んでいても(このホストの
// ModelManagerError(1001))幾何は効く = FM 不在時のフォールバックの確認でもある。
import FTDSL

@TestClass(platform: "ios")
class 可視性の幾何 {

    @Test("木に居るが中心が画面外の要素への exist は落ちる(陽性対照・落ちるのが正常)")
    func S0010() {
        scenario {
            scene(1, "ホーム直後の #nav_diagnostics は中心が画面外") {
                condition { launchApp() }.expectation { exist("#nav_diagnostics", waitSeconds: 2) }
            }
        }
    }

    @Test("visibility: .any なら従来どおりツリー存在だけで通る")
    func S0020() {
        scenario {
            scene(1, "逃げ道") {
                condition { launchApp() }.expectation { exist("#nav_diagnostics", visibility: .any, waitSeconds: 2) }
            }
        }
    }

    @Test("スクロールで画面内に入れれば幾何は通る(陰性対照)")
    func S0030() {
        scenario {
            scene(1, "scrollTo 後の exist") {
                condition { launchApp() }.action { scrollTo("#nav_diagnostics") }.expectation { exist("#nav_diagnostics") }
            }
        }
    }

    @Test("visibility: .hidden は中心が画面外の要素で通る(陽性対照)")
    func S0040() {
        scenario {
            scene(1, "画面外 = 描かれていない") {
                condition { launchApp() }.expectation { exist("#nav_diagnostics", visibility: .hidden, waitSeconds: 2) }
            }
        }
    }

    @Test("select(visibility: .hidden) は画面外の要素を掴む(陽性対照)")
    func S0050() {
        scenario {
            scene(1, "掴めれば id が読める") {
                condition { launchApp() }.expectation {
                    select("#nav_diagnostics", visibility: .hidden, waitSeconds: 2).isEmpty.thisIsFalse()
                }
            }
        }
    }

    @Test("スクロールで画面内に入れた要素への visibility: .hidden は落ちる(落ちるのが正常・文言を読む)")
    func S0060() {
        scenario {
            scene(1, "scrollTo 後の exist(.hidden)") {
                condition { launchApp() }.action { scrollTo("#nav_diagnostics") }.expectation {
                    exist("#nav_diagnostics", visibility: .hidden, waitSeconds: 2)
                }
            }
        }
    }
}
