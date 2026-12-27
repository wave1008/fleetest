/**
 * E2EZWeb を開くだけの殻。契約は E2EZWeb/docs/ui-contract.md「殻」(RN 固有の差は docs/ui-contract.md)。
 * 画面の中身はここに足さない(Web 側だけを直す)。
 * ダイアログの文言と Android の裏の WebView の非表示はネイティブ側(AppDelegate.swift / ShellWebViews.kt)。
 *
 * @format
 */
import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  BackHandler,
  KeyboardAvoidingView,
  Linking,
  Platform,
  Pressable,
  StyleSheet,
  Text,
  useColorScheme,
  useWindowDimensions,
  View,
} from 'react-native';
import { SafeAreaProvider, SafeAreaView } from 'react-native-safe-area-context';
import { WebView } from 'react-native-webview';

const BASE = Platform.OS === 'ios' ? 'http://127.0.0.1:18090' : 'http://10.0.2.2:18090';

type PageState = 'loading' | 'loaded' | 'failed';
/** key = WebView を作り直す番号。新しい番号 = 履歴はそこから始まる */
type Page = { key: number; url: string };

/** `fte2ezrn://open?path=/parts`。path は自分のサーバーの中だけ。不正なら null(判定はネイティブ側にも同じ形である) */
function deepLinkPath(link: string): string | null {
  const query = link.split('#')[0].split('?')[1] ?? '';
  const item = query.split('&').find(q => q.startsWith('path='));
  if (!item) {
    return null;
  }
  try {
    const path = decodeURIComponent(item.slice('path='.length));
    return path.startsWith('/') && !path.startsWith('//') ? path : null;
  } catch {
    return null;
  }
}

function Shell() {
  const [main, setMain] = useState<Page | null>(null);
  const [popup, setPopup] = useState<Page | null>(null);
  // ページごとの状態。1つにまとめると、閉じた窓の loading / failed が本体の表示に残る
  const [mainState, setMainState] = useState<PageState>('loading');
  const [popupState, setPopupState] = useState<PageState>('loading');
  // 不正なリンクを受けた。次の正しいリンクまで表示に残す(ページの読み込みでは消さない)
  const [badLink, setBadLink] = useState(false);
  const serial = useRef(0);
  const mainRef = useRef<WebView<object>>(null);
  const canGoBack = useRef(false);

  // loading は開始の通知を待たずに出す(待つと、前のページの loaded がリンクの直後に読めてしまう)
  const openFresh = useCallback((url: string) => {
    canGoBack.current = false;
    setPopup(null);
    setMainState('loading');
    setMain({ key: ++serial.current, url });
  }, []);

  const openWindow = useCallback((url: string) => {
    setPopupState('loading');
    setPopup({ key: ++serial.current, url });
  }, []);

  const open = useCallback(
    (link: string) => {
      const path = deepLinkPath(link);
      setBadLink(path === null);
      if (path !== null) {
        openFresh(BASE + path);
      }
      return path !== null;
    },
    [openFresh],
  );

  useEffect(() => {
    const subscription = Linking.addEventListener('url', ({ url }) => open(url));
    Linking.getInitialURL().then(url => {
      // 起動時のリンクが正しければホームは開かない(履歴に混ぜない)
      if (!(url && open(url)) && serial.current === 0) {
        openFresh(BASE);
      }
    });
    return () => subscription.remove();
  }, [open, openFresh]);

  /** 新しい窓が出ていれば閉じ、無ければページを1つ戻る */
  const back = useCallback(() => {
    if (popup) {
      setPopup(null);
    } else {
      mainRef.current?.goBack();
    }
  }, [popup]);

  useEffect(() => {
    const subscription = BackHandler.addEventListener('hardwareBackPress', () => {
      if (!popup && !canGoBack.current) {
        return false;
      }
      back();
      return true;
    });
    return () => subscription.remove();
  }, [popup, back]);

  const { fontScale } = useWindowDimensions();
  const color = useColorScheme() === 'dark' ? '#fff' : '#000';
  const background = useColorScheme() === 'dark' ? '#000' : '#fff';
  const state = badLink ? 'bad-link' : popup ? popupState : mainState;

  const page = (target: Page, setState: (s: PageState) => void) => (
    <WebView<object>
      key={target.key}
      ref={target === main ? mainRef : undefined}
      source={{ uri: target.url }}
      webviewDebuggingEnabled
      // 既定(http / https だけ)だと、iOS は iframe の srcDoc(about:srcdoc)を読み込まない
      originWhitelist={['http://*', 'https://*', 'about:*']}
      // Android の WebView は文字の倍率を作った時にしか読まない
      textZoom={Math.round(fontScale * 100)}
      onLoadStart={({ nativeEvent }) => {
        // Android はページ内の履歴の移動(pushState・戻る)でも呼ぶ。そのときは読み込み中でなく、完了の通知が来ない
        if (Platform.OS === 'ios' || nativeEvent.loading) {
          setState('loading');
        }
      }}
      onLoad={() => setState('loaded')}
      onError={() => setState('failed')}
      onNavigationStateChange={nav => {
        if (target === main) {
          canGoBack.current = nav.canGoBack;
        }
      }}
      // これを渡すと target="_blank" / window.open は本体を遷移させず、ここへ届く
      onOpenWindow={({ nativeEvent }) => openWindow(nativeEvent.targetUrl)}
    />
  );

  return (
    <View style={[styles.fill, { backgroundColor: background }]}>
      {/* Android は MainActivity がバーとキーボードのぶんを余白にする */}
      <SafeAreaView style={styles.fill} edges={Platform.OS === 'ios' ? ['top', 'right', 'bottom', 'left'] : []}>
        <KeyboardAvoidingView style={styles.fill} behavior="padding" enabled={Platform.OS === 'ios'}>
          <View style={styles.bar}>
            <Pressable testID="btn_shell_back" accessibilityRole="button" style={styles.back} onPress={back}>
              <Text style={[styles.label, { color }]}>戻る</Text>
            </Pressable>
            <Text testID="txt_shell_state" style={[styles.label, { color }]}>{`shell=${state}`}</Text>
          </View>
          {/* WebView は左右に余白を置かない(ページの幅の段階が WebView の幅で決まる) */}
          <View style={styles.fill}>
            {main && (
              // 裏のページは画面と読み上げの木から外す。大きさは変えない(変えると幅の段階が変わる)
              <View
                style={[StyleSheet.absoluteFill, popup !== null && Platform.OS === 'ios' && styles.hidden]}
                pointerEvents={popup ? 'none' : 'auto'}
                accessibilityElementsHidden={popup !== null}
                collapsable={false}>
                {page(main, setMainState)}
              </View>
            )}
            {popup && (
              <View style={[StyleSheet.absoluteFill, { backgroundColor: background }]} collapsable={false}>
                {page(popup, setPopupState)}
              </View>
            )}
          </View>
        </KeyboardAvoidingView>
      </SafeAreaView>
    </View>
  );
}

const styles = StyleSheet.create({
  fill: { flex: 1 },
  bar: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: 8 },
  back: { minWidth: 64, minHeight: 44, justifyContent: 'center', alignItems: 'center' },
  label: { fontSize: 17 },
  hidden: { opacity: 0 },
});

export default function App() {
  return (
    <SafeAreaProvider>
      <Shell />
    </SafeAreaProvider>
  );
}
