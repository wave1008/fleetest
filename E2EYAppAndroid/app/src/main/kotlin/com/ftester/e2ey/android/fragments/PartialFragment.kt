package com.ftester.e2ey.android.fragments

import android.os.Bundle
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import androidx.fragment.app.Fragment
import com.ftester.e2ey.android.R

// A13: 行 Q03 の上端から 24dp 下へ、行の兄弟(手前の層)としてボタンを重ねる。行の中心はボタンの下。
class PartialFragment : Fragment(R.layout.fragment_partial) {

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        val txtResult = view.findViewById<TextView>(R.id.txt_partial_result)
        txtResult.text = "partial=none"
        val rowIds = listOf(R.id.row_q_00, R.id.row_q_01, R.id.row_q_02, R.id.row_q_03, R.id.row_q_04, R.id.row_q_05)
        val names = listOf("row_q_00", "row_q_01", "row_q_02", "row_q_03", "row_q_04", "row_q_05")
        rowIds.forEachIndexed { i, id ->
            view.findViewById<View>(id).setOnClickListener { txtResult.text = "partial=${names[i]}" }
        }
        val cover = view.findViewById<View>(R.id.btn_partial_cover)
        cover.setOnClickListener { txtResult.text = "partial=cover" }
        val row3 = view.findViewById<View>(R.id.row_q_03)
        val offset = (24 * resources.displayMetrics.density).toInt()
        row3.addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
            val lp = cover.layoutParams as FrameLayout.LayoutParams
            val top = (v.parent as View).top + v.top + offset
            if (lp.topMargin != top) {
                lp.topMargin = top
                cover.layoutParams = lp
            }
        }
    }
}
