import React, { useState } from 'react';
import { StyleSheet, View } from 'react-native';

import { Tags } from '../tags';
import { EchoText, TaggedButton } from '../ui';

const ROW_COUNT = 6;
const ROW_HEIGHT = 56;
const ROW_GAP = 8;
const TOP_GAP = 16;
const COVER_HEIGHT = 40;
// 覆うボタンの上端 = #row_q_03 の上端から 24。行の中心(28)はボタンの下になる(契約 A13)。
const COVER_TOP = TOP_GAP + 3 * (ROW_HEIGHT + ROW_GAP) + 24;

export function PartialCoverScreen() {
  const [result, setResult] = useState('partial=none');
  return (
    <View style={styles.root}>
      <View style={styles.echo}>
        <EchoText testID={Tags.txtPartialResult}>{result}</EchoText>
      </View>
      <View style={styles.body}>
        {Array.from({ length: ROW_COUNT }, (_, i) => (
          <TaggedButton
            key={i}
            testID={Tags.rowQ(i)}
            label={`行 Q${String(i).padStart(2, '0')}`}
            onPress={() => setResult(`partial=${Tags.rowQ(i)}`)}
            style={styles.row}
          />
        ))}
        {/* 行の子にしない: 兄弟・手前の層(後から描くものが前面) */}
        <TaggedButton
          testID={Tags.btnPartialCover}
          label="覆うボタン"
          onPress={() => setResult('partial=cover')}
          style={styles.cover}
        />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: '#ffffff' },
  echo: { padding: 8 },
  body: { paddingTop: TOP_GAP },
  row: { height: ROW_HEIGHT, marginBottom: ROW_GAP },
  cover: {
    position: 'absolute',
    left: 16,
    right: 16,
    top: COVER_TOP,
    height: COVER_HEIGHT,
  },
});
