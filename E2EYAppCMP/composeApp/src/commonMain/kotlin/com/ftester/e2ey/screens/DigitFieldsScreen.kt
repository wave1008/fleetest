package com.ftester.e2ey.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.OutlinedTextField
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.ftester.e2ey.ui.TaggedText

// A18: 1文字入るたびに焦点を次の欄へ進める。**1文字に切り詰めない**(打ち終えた欄へ戻った誤りが結果に出なくなる)
@Composable
fun DigitFieldsScreen() {
    val values = remember { mutableStateListOf("", "", "", "") }
    val focus = remember { List(4) { FocusRequester() } }
    Column(modifier = Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
        TaggedText("txt_digit_result", "digits=" + values.joinToString("|") { it.ifEmpty { "-" } })
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (i in 0..3) {
                OutlinedTextField(
                    value = values[i],
                    onValueChange = { new ->
                        val grew = new.length > values[i].length
                        values[i] = new
                        if (grew && i < 3) focus[i + 1].requestFocus()
                    },
                    singleLine = true,
                    modifier = Modifier.weight(1f).fillMaxWidth().focusRequester(focus[i]).testTag("field_digit_${i + 1}")
                )
            }
        }
    }
}
