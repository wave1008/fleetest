package com.ftester.e2ey.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.ftester.e2ey.ui.TaggedText

// A13: 行 6 つ(スクロールしない・高さ 56・間 8・先頭は固定領域の下 16)の上に、row_q_03 の上端から 24 下へ
// 浮いたボタンを兄弟として手前に重ねる。罠は意図して残す(行の中心がボタンの下)。
private const val ROW_HEIGHT = 56
private const val ROW_GAP = 8
private const val ROWS_TOP = 16
private const val COVER_OFFSET_IN_ROW = 24

@Composable
fun PartialCoverScreen() {
    var result by remember { mutableStateOf("none") }
    Column(modifier = Modifier.fillMaxSize()) {
        TaggedText("txt_partial_result", "partial=$result", Modifier.padding(16.dp, 8.dp))
        Box(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.fillMaxWidth().padding(top = ROWS_TOP.dp)) {
                for (i in 0 until 6) {
                    val id = "row_q_0$i"
                    Box(
                        modifier = Modifier.fillMaxWidth().padding(bottom = ROW_GAP.dp).height(ROW_HEIGHT.dp)
                            .background(MaterialTheme.colorScheme.secondaryContainer)
                            .testTag(id)
                            .clickable { result = id },
                        contentAlignment = Alignment.CenterStart
                    ) { Text("行 Q0$i", Modifier.padding(start = 16.dp)) }
                }
            }
            Box(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)
                    .offset(y = (ROWS_TOP + 3 * (ROW_HEIGHT + ROW_GAP) + COVER_OFFSET_IN_ROW).dp)
                    .height(40.dp)
                    .background(MaterialTheme.colorScheme.primary)
                    .testTag("btn_partial_cover")
                    .clickable { result = "cover" },
                contentAlignment = Alignment.Center
            ) { Text("覆うボタン", color = MaterialTheme.colorScheme.onPrimary) }
        }
    }
}
