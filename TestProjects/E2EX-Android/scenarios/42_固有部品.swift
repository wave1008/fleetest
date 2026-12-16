// 42_固有部品.swift
// 確かめる癖(Android View 固有): Spinner(ドロップダウンは別ウィンドウ)/ MotionLayout の遷移 / ホイール形の日付・時刻ピッカーと
// NumberPicker(一周しない・文字の値・連動する2本)を setPickerValue で合わせる・ホイールの並ぶページを送ってもホイールが回らない。
// 契約は E2EXAppAndroid/docs/ui-contract.md §第2弾の実装(Android)

import FTDSL

@TestClass
class Androidの固有部品を操作できること {

    @Test("Spinner・MotionLayout")
    func S0010() {
        scenario {
            scene(1, "Spinner で B を選ぶ") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    tap("#spinner_native")
                    tap("B")
                }.expectation {
                    select("#txt_native_result").textIs("native=spinner:B")
                }
            }
            scene(2, "MotionLayout の遷移") {
                action {
                    tap("#btn_motion", scroll: .down)
                }.expectation {
                    select("#txt_native_result", waitSeconds: 5).textIs("native=motion:end")
                }
            }
        }
    }

    @Test("NumberPicker を値で合わせる")
    func S0020() {
        scenario {
            scene(1, "NumberPicker を 7 にする") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    setPickerValue(".pickerWheel[1]", "7")   // 日付ピッカーの3本も pickerWheel(1本目が NumberPicker)
                }.expectation {
                    select("#txt_native_result").textIs("native=number_picker:7")
                }
            }
        }
    }

    /// ホイールを1行ずつ送るので、近道で端を越えると隣のホイールが繰られる。ツールが戻すので日付は頼んだ値になる。
    /// ホイールの並びはロケールで変わる(ja = 年・月・日 / en = 月・日・年)ので位置で数えず、日のホイールを値で指す。
    /// 月の値もロケールで変わる(1 / Jan)ので、どのロケールでも数字の日だけで繰り上がりを起こす
    /// (戻さないと 日 31→1 で 2026-02-01・続く 1→31 で 2025-12-31 になる)
    @Test("DatePicker(ホイール形)を値で合わせる")
    func S0030() {
        scenario {
            scene(1, "2026-01-31 から日を 1 にする(近道で 31→1 を越え月が進む)") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    withScrollDown {
                        setPickerValue("#date_picker_native >> .pickerWheel&&value=31", "1")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=date_picker:2026-01-01")
                }
            }
            scene(2, "日を 31 に戻す(近道で 1→31 を越え前の月・年へ戻る)") {
                action {
                    withScrollDown {
                        setPickerValue("#date_picker_native >> .pickerWheel&&value=01", "31")   // 日は 2 桁(01)。月の値 1 と分ける
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=date_picker:2026-01-31")
                }
            }
        }
    }

    /// 12 時間制のホイール形の時刻ピッカー(初期 23:58 = 午後 11:58)。分を近道で回すと 59→00 を越えて時と午前午後が繰られ、
    /// 時を近道で回すと午前午後が繰られる(ロケールで割れる: 時が 1〜12 なら 11↔12 で入れ替わる・0〜11 なら入れ替わらない)。
    /// ツールが戻すので、どのロケールでも echo(24 時間表記)は頼んだ時刻になる
    @Test("TimePicker(ホイール形・12 時間制)を値で合わせる")
    func S0040() {
        scenario {
            scene(1, "分を 3 にする(近道で 59→00 を越え、時と午前午後が繰られる)") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    withScrollDown {
                        setPickerValue("#time_picker_native >> .pickerWheel&&value=58", "3")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=time_picker:23:03")
                }
            }
            scene(2, "時を 1 にする(近道で 11→12 / 11→0 を越える)") {
                action {
                    withScrollDown {
                        setPickerValue("#time_picker_native >> .pickerWheel&&value=11", "1")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=time_picker:13:03")
                }
            }
        }
    }

    /// 一周しないホイール(0〜20・初期 2)。近道の向き(小さい側)へ試すとすぐ端に着き、数値の向きへ戻って合わせる。
    /// 最初の場面は、ホイールが並ぶページを下端まで送っても、どのホイールも回らない(回れば echo がその部品の値に変わる)こと
    @Test("一周しない NumberPicker を値で合わせる")
    func S0050() {
        scenario {
            scene(1, "ホイールの並ぶページを下端まで送っても値は変わらない") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    withScrollDown {
                        exist("#box_city")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=none")
                }
            }
            scene(2, "2 から 9 にする(近道の向きで端に着いてから戻る)") {
                action {
                    withScrollDown {
                        setPickerValue("#box_nowrap >> .pickerWheel", "9")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=nowrap:9")
                }
            }
        }
    }

    /// 文字の値のホイール(S・M・L・XL・XXL・一周しない・初期 M)。数で向きが決まらないので前へ回し、端で一度だけ反対へ振る
    @Test("文字の値の NumberPicker を値で合わせる")
    func S0060() {
        scenario {
            scene(1, "M から S にする(前へ回して端の XXL で折り返す)") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    withScrollDown {
                        setPickerValue("#box_size >> .pickerWheel", "S")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=size:S")
                }
            }
        }
    }

    /// 連動する2本(国 → 都市。初期 Japan / Osaka)。国を替えると都市の一覧が入れ替わり先頭へ戻る = アプリが決めた値なので、
    /// ツールは都市を戻さない(戻すと国の選び直しを壊す)
    @Test("連動する NumberPicker は相手を戻さない")
    func S0070() {
        scenario {
            scene(1, "国を France にすると都市は Paris になる") {
                condition {
                    launchApp()
                    tap("#nav_native", scroll: .down)
                }.action {
                    withScrollDown {
                        setPickerValue("#box_country >> .pickerWheel", "France")
                    }
                }.expectation {
                    select("#txt_native_result").textIs("native=place:France/Paris")
                }
            }
        }
    }
}
