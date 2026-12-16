package com.ftester.e2ex.android.fragments

import android.os.Bundle
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.DatePicker
import android.widget.NumberPicker
import android.widget.Spinner
import android.widget.TextView
import android.widget.TimePicker
import androidx.constraintlayout.motion.widget.MotionLayout
import androidx.fragment.app.Fragment
import com.ftester.e2ex.android.R

private val SPINNER_ITEMS = listOf("A", "B", "C")
private val SIZES = arrayOf("S", "M", "L", "XL", "XXL")
private val COUNTRIES = arrayOf("Japan", "France")
private val CITIES = arrayOf(arrayOf("Tokyo", "Osaka", "Sapporo"), arrayOf("Paris", "Lyon", "Nice"))

class NativeFragment : Fragment(R.layout.fragment_native) {

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        val txtResult = view.findViewById<TextView>(R.id.txt_native_result)
        txtResult.text = "native=none"

        val spinner = view.findViewById<Spinner>(R.id.spinner_native)
        spinner.adapter = ArrayAdapter(requireContext(), android.R.layout.simple_spinner_dropdown_item, SPINNER_ITEMS)
        // Spinner は setAdapter 直後に初期位置(0)の選択が自動で走ることがあるため、
        // 最初の1回はユーザー操作でないとみなして無視する(誤って native=spinner:A を出さない)。
        var spinnerInitialized = false
        spinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, v: View?, position: Int, id: Long) {
                if (!spinnerInitialized) {
                    spinnerInitialized = true
                    return
                }
                txtResult.text = "native=spinner:${SPINNER_ITEMS[position]}"
            }
            override fun onNothingSelected(parent: AdapterView<*>?) = Unit
        }

        val numberPicker = view.findViewById<NumberPicker>(R.id.number_picker)
        numberPicker.minValue = 0
        numberPicker.maxValue = 9
        numberPicker.setOnValueChangedListener { _, _, newVal ->
            txtResult.text = "native=number_picker:$newVal"
        }

        // 初期値は 1/31 固定(月を替えると日が詰められる・日が端を越えると月が繰られる、を再現できる日)。月は 0 始まり
        view.findViewById<DatePicker>(R.id.date_picker_native).init(2026, 0, 31) { _, year, month, day ->
            txtResult.text = "native=date_picker:%04d-%02d-%02d".format(year, month + 1, day)
        }

        // 12 時間制に固定・初期 23:58(午後 11:58)= 分が 59↔00 で時を、時が 11↔12 で午前午後を繰る境のすぐ手前。
        // リスナーは値を置いた後に付ける(置いた時点で echo が変わらないように)
        view.findViewById<TimePicker>(R.id.time_picker_native).apply {
            setIs24HourView(false)
            hour = 23
            minute = 58
            setOnTimeChangedListener { _, h, m -> txtResult.text = "native=time_picker:%02d:%02d".format(h, m) }
        }

        // 一周しない(端で止まる)数値のホイール。初期 2 = 近道の向き(小さい側)へ試すとすぐ端に着く
        view.findViewById<NumberPicker>(R.id.number_picker_nowrap).apply {
            minValue = 0
            maxValue = 20
            value = 2
            wrapSelectorWheel = false
            setOnValueChangedListener { _, _, v -> txtResult.text = "native=nowrap:$v" }
        }

        // 文字の値のホイール(数で向きが決まらない)。一周しない・初期 M
        view.findViewById<NumberPicker>(R.id.number_picker_size).apply {
            minValue = 0
            maxValue = SIZES.size - 1
            displayedValues = SIZES
            value = 1
            wrapSelectorWheel = false
            setOnValueChangedListener { _, _, v -> txtResult.text = "native=size:${SIZES[v]}" }
        }

        // 連動する2本: 国を替えると都市の一覧が入れ替わり先頭へ戻る(戻すと国の選び直しを壊す = ツールは戻さない)。初期 Japan / Osaka
        val city = view.findViewById<NumberPicker>(R.id.picker_city)
        val country = view.findViewById<NumberPicker>(R.id.picker_country)
        fun echoPlace() {
            txtResult.text = "native=place:${COUNTRIES[country.value]}/${CITIES[country.value][city.value]}"
        }
        country.apply {
            minValue = 0
            maxValue = COUNTRIES.size - 1
            displayedValues = COUNTRIES
            value = 0
        }
        city.apply {
            minValue = 0
            maxValue = 2  // 都市はどの国も3つ(displayedValues の長さを替えずに入れ替える)
            displayedValues = CITIES[0]
            value = 1
        }
        country.setOnValueChangedListener { _, _, v ->
            city.displayedValues = CITIES[v]
            city.value = 0
            echoPlace()
        }
        city.setOnValueChangedListener { _, _, _ -> echoPlace() }

        val motionLayout = view.findViewById<MotionLayout>(R.id.motion_layout)
        motionLayout.setTransitionListener(object : MotionLayout.TransitionListener {
            override fun onTransitionStarted(motionLayout: MotionLayout?, startId: Int, endId: Int) = Unit
            override fun onTransitionChange(motionLayout: MotionLayout?, startId: Int, endId: Int, progress: Float) = Unit
            override fun onTransitionCompleted(motionLayout: MotionLayout?, currentId: Int) {
                if (currentId == R.id.motion_end) {
                    txtResult.text = "native=motion:end"
                }
            }
            override fun onTransitionTrigger(motionLayout: MotionLayout?, triggerId: Int, positive: Boolean, progress: Float) = Unit
        })

        view.findViewById<View>(R.id.btn_motion).setOnClickListener {
            motionLayout.transitionToEnd()
        }
    }
}
