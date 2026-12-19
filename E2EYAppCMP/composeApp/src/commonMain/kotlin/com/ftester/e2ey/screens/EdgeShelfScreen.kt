package com.ftester.e2ey.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.ftester.e2ey.ui.TaggedText

// A16: 空きの高さ = 一覧の測った高さ - 40dp(測る前は 0)。固定値にしない(機種によらず棚の上 40dp だけが見える形が契約)。
private const val SHELF_PEEK = 40

@Composable
fun EdgeShelfScreen() {
    var result by remember { mutableStateOf("none") }
    var listHeightPx by remember { mutableStateOf(0) }
    val density = LocalDensity.current
    val spacer: Dp = if (listHeightPx == 0) 0.dp else with(density) { listHeightPx.toDp() } - SHELF_PEEK.dp
    Column(modifier = Modifier.fillMaxSize()) {
        TaggedText("txt_edge_shelf_result", "edge=$result", Modifier.padding(16.dp, 8.dp))
        LazyColumn(
            modifier = Modifier.fillMaxWidth().weight(1f)
                .onSizeChanged { listHeightPx = it.height }
                .testTag("list_edge_shelf")
        ) {
            item { Box(Modifier.fillMaxWidth().height(spacer.coerceAtLeast(0.dp)).testTag("edge_spacer")) }
            item {
                LazyRow(
                    modifier = Modifier.fillMaxWidth().testTag("edge_shelf"),
                    contentPadding = PaddingValues(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(15) { j ->
                        val id = "edge_card_" + j.toString().padStart(2, '0')
                        Box(
                            modifier = Modifier
                                .width(140.dp).height(120.dp)
                                .background(MaterialTheme.colorScheme.secondaryContainer)
                                .testTag(id)
                                .clickable { result = id },
                            contentAlignment = Alignment.Center
                        ) { Text("端カード " + j.toString().padStart(2, '0')) }
                    }
                }
            }
            item { Box(Modifier.fillMaxWidth().height(400.dp)) }
        }
    }
}
