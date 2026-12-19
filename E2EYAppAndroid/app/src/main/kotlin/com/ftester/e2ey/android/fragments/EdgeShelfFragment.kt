package com.ftester.e2ey.android.fragments

import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import androidx.core.view.doOnLayout
import androidx.fragment.app.Fragment
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.ftester.e2ey.android.DynamicIds
import com.ftester.e2ey.android.R

private const val CARD_COUNT = 15

// A16: 空きの高さは一覧の高さ − 40dp を実行時に測って決める(固定値にしない)。開いた直後、棚は一覧の下端に上の 40dp だけ見える。
class EdgeShelfFragment : Fragment(R.layout.fragment_edge_shelf) {

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        val txtResult = view.findViewById<TextView>(R.id.txt_edge_shelf_result)
        txtResult.text = "edge=none"

        val list = view.findViewById<View>(R.id.list_edge_shelf)
        val spacer = view.findViewById<View>(R.id.edge_spacer)
        val peek = (40 * resources.displayMetrics.density).toInt()
        list.doOnLayout {
            spacer.layoutParams = spacer.layoutParams.apply { height = (it.height - peek).coerceAtLeast(0) }
        }

        val shelf = view.findViewById<RecyclerView>(R.id.edge_shelf)
        shelf.layoutManager = LinearLayoutManager(requireContext(), LinearLayoutManager.HORIZONTAL, false)
        shelf.adapter = object : RecyclerView.Adapter<TextHolder>() {
            override fun onCreateViewHolder(parent: ViewGroup, viewType: Int) = TextHolder(
                LayoutInflater.from(parent.context).inflate(R.layout.item_edge_card, parent, false) as TextView
            )

            override fun onBindViewHolder(holder: TextHolder, position: Int) {
                val nn = position.toString().padStart(2, '0')
                holder.text.id = DynamicIds.of(holder.text.context, "edge_card_$nn")
                holder.text.text = "端カード $nn"
                holder.text.setOnClickListener { txtResult.text = "edge=edge_card_$nn" }
            }

            override fun getItemCount() = CARD_COUNT
        }
    }
}
