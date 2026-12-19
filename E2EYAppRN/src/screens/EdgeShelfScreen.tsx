import React, { useState } from 'react';
import { FlatList, LayoutChangeEvent, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Tags } from '../tags';
import { EchoText, ScreenContainer } from '../ui';

const CARDS = Array.from({ length: 15 }, (_, j) => j);
const VISIBLE_PEEK = 40;

export function EdgeShelfScreen() {
  const [result, setResult] = useState('edge=none');
  const [spacer, setSpacer] = useState(0);
  // 固定の高さにしない: 一覧の見えている高さを測って決める(契約 A16)。
  const onLayout = (e: LayoutChangeEvent) =>
    setSpacer(Math.max(0, e.nativeEvent.layout.height - VISIBLE_PEEK));
  return (
    <ScreenContainer>
      <EchoText testID={Tags.txtEdgeShelfResult}>{result}</EchoText>
      <ScrollView testID={Tags.listEdgeShelf} style={styles.list} onLayout={onLayout}>
        <View testID={Tags.edgeSpacer} style={{ height: spacer }} />
        <FlatList
          testID={Tags.edgeShelf}
          style={styles.shelf}
          horizontal
          data={CARDS}
          keyExtractor={j => String(j)}
          showsHorizontalScrollIndicator={false}
          renderItem={({ item: j }) => (
            <Pressable
              testID={Tags.edgeCard(j)}
              accessible
              accessibilityRole="button"
              accessibilityLabel={`端カード ${String(j).padStart(2, '0')}`}
              onPress={() => setResult(`edge=${Tags.edgeCard(j)}`)}
              style={styles.card}
            >
              <Text
                importantForAccessibility="no-hide-descendants"
                accessibilityElementsHidden
              >{`端カード ${String(j).padStart(2, '0')}`}</Text>
            </Pressable>
          )}
        />
        <View style={styles.filler} />
      </ScrollView>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  list: { flex: 1 },
  shelf: { height: 120, flexGrow: 0 },
  filler: { height: 400 },
  card: {
    width: 140,
    height: 120,
    marginRight: 8,
    backgroundColor: '#dde6f0',
    borderRadius: 8,
    justifyContent: 'center',
    alignItems: 'center',
  },
});
