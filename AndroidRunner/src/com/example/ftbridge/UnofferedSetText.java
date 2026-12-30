package com.example.ftbridge;

import android.app.UiAutomation;
import android.os.SystemClock;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityNodeInfo;

/**
 * 欄が ACTION_SET_TEXT を申告していない間の扱い。**申告の無い欄へ performAction(ACTION_SET_TEXT) を呼ばない**:
 * Flutter のエンジンは、アプリ側に受け手が無くても true を返し、木の値だけを書いた文字列へ差し替える
 * (AccessibilityBridge.performSetText)= 読み返しが一致してもアプリには届いていない。申告はアプリ側の受け手の有無そのもの。
 * isFocused は代わりにならない(エンジンは焦点が外れても前の欄を焦点と答え続ける)。
 *
 * 空の欄で、そのアプリの入力接続が生きていれば(人がキーボードで打てる)、キー入力で**1回だけ**打つ。
 * 打った後の値は木の差し替えが無い = アプリから来た値なので、読み返しが証拠になる。
 */
final class UnofferedSetText {
    /** 焦点が移った直後は申告が木の更新1回ぶん遅れる。それを待つ上限(ms)。尽きたらキー入力へ回す(まだ何も送っていないので二重にならない) */
    private static final long OFFER_WAIT_MS = 700;
    /** キーで打つ条件を調べ直す間隔(ms)。dumpsys を1回撃つので入力の確認の周期(20ms)では呼ばない */
    private static final long ASK_INTERVAL_MS = 200;
    /** 打った後、値がこれだけ(ms)変わらず、書いた文字列の桁上限・区切りの整形と読める形(isTrimmedOrPunctuated)なら注記つきで通す */
    private static final long QUIET_MS = 700;
    /** 打った後、値がこれだけ(ms)動かず何も言えなければ「届いたか分からない」で失敗にする */
    private static final long GIVE_UP_MS = 2000;
    private static final long POLL_MS = 20;

    private static final String NOT_OFFERED = "the app offers no way to set this field's text right now (no ACTION_SET_TEXT), so nothing was written";
    private static final String STOPPED_OFFERING = "the app stopped offering a way to set this field's text after ACTION_SET_TEXT was accepted, and the field does not show the result";

    private static final String TYPED_BY_KEYS_NOTE = "typed as key events: the app offered no way to set this field's text (no ACTION_SET_TEXT)";
    private static final String EMPTIED_NOTE = "the field was empty again when it was read back: the app may have used the text and cleared the field";

    /** 直近に打てなかった理由(期限切れの失敗文に載る) */
    String state = NOT_OFFERED;
    private long since = 0;
    private long askedAt = 0;

    /** `node` は refresh 済みであること */
    static boolean offers(AccessibilityNodeInfo node) {
        return node.getActionList().contains(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_TEXT);
    }

    /** 申告の無い欄での期限切れの理由。`accepted` = この操作で ACTION_SET_TEXT が受理された回数(受理の後に「書いていない」と言わない) */
    static String notOffered(int accepted) {
        return accepted > 0 ? STOPPED_OFFERING : NOT_OFFERED;
    }

    /**
     * 申告の無い欄での1周ぶん。非 null = 済んだ(注記)・null = 何も送っていない(理由は state)。受理の後は打たない(二重になる)。
     * 受理の後に空で申告も消えた欄を「アプリが受け取って片付けた」と言うのは、**書く前の読み `before` が空でなかったときだけ**
     * (空のままなら届いていなくても同じ見え方)。書いた文字を途中の周で読めた回は、呼び手の applied がその周で成功にしている
     */
    String typeByKeysWhenReady(UiAutomation ua, AccessibilityNodeInfo field, String current, String text, int accepted, String before) {
        if (accepted > 0) {
            state = notOffered(accepted);
            return current.isEmpty() && before != null && !before.isEmpty() ? EMPTIED_NOTE : null;
        }
        KeyEvent[] keys = keysWhenReady(ua, field, current, text);
        return keys == null ? null : send(ua, field, keys, text, field.isPassword());
    }

    /** 打つキー。null = まだ・打てない(理由は state) */
    private KeyEvent[] keysWhenReady(UiAutomation ua, AccessibilityNodeInfo field, String current, String text) {
        long now = SystemClock.uptimeMillis();
        if (since == 0) since = now;
        if (now - since < OFFER_WAIT_MS || now - askedAt < ASK_INTERVAL_MS) return null;
        askedAt = now;
        if (!current.isEmpty()) {
            state = NOT_OFFERED + "; key events were not used because the field already holds text";
            return null;
        }
        // 改行・タブのキーは欄のアクションや焦点の移動になる
        for (int i = 0; i < text.length(); i++) {
            if (Character.isISOControl(text.charAt(i))) {
                state = NOT_OFFERED + "; key events were not used because the text has a line break or a control character";
                return null;
            }
        }
        KeyEvent[] keys = text.isEmpty() ? null
                : KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD).getEvents(text.toCharArray());
        if (keys == null) {
            state = NOT_OFFERED + "; the text has characters that key events cannot type";
            return null;
        }
        if (InputInjector.liveConnectionOwnedBy(ua, field.getPackageName()) == InputInjector.OWNED_NONE) {
            state = NOT_OFFERED + "; key events were not used because the app has no live input connection";
            return null;
        }
        return keys;
    }

    /** `keys` を1回だけ送り、アプリから来た値で確かめる。**送った後は送り直さない**。戻り値は注記、確かめられなければ 500 */
    private static String send(UiAutomation ua, AccessibilityNodeInfo field, KeyEvent[] keys, String text, boolean masked) {
        int sent = 0;
        try {
            for (KeyEvent key : keys) {
                InputInjector.injectKey(ua, KeyEvent.changeTimeRepeat(key, SystemClock.uptimeMillis(), 0));
                sent++;
            }
        } catch (RuntimeException e) {
            // 途中まで打った後の 503 は「届いていない」と読まれ、素の例外は呼び手のループが次の周で打ち直すので、どちらもそのまま投げない
            if (sent == 0 && e instanceof BridgeRouter.BridgeException) throw e;
            throw unknown("a key event was refused after " + sent + " of " + keys.length + " were sent");
        }
        String last = "";
        boolean seen = false;
        long changedAt = SystemClock.uptimeMillis();
        while (true) {
            long now = SystemClock.uptimeMillis();
            try {
                if (field.refresh()) {
                    CharSequence read = field.isShowingHintText() ? "" : field.getText();
                    String current = read == null ? "" : read.toString();
                    if (masked ? current.length() == text.length() : current.equals(text)) return TYPED_BY_KEYS_NOTE;
                    // 伏せ字は中身を比べられない: 途中の桁で消された回(エラーで空にする欄)を「使って消した」と言わない
                    if (current.isEmpty() && !last.isEmpty() && (masked ? last.length() >= text.length() : isTrimmedOrPunctuated(last, text))) return TYPED_BY_KEYS_NOTE + "; " + EMPTIED_NOTE;
                    if (!current.equals(last)) {
                        last = current;
                        seen = true;
                        changedAt = now;
                    } else if (!masked && now - changedAt >= QUIET_MS && isTrimmedOrPunctuated(current, text)) {
                        return InputInjector.joinNotes(TYPED_BY_KEYS_NOTE, InputInjector.joinNotes(
                                InputInjector.truncationNote(current, text, false), InputInjector.reformatNote(current, text, false)));
                    }
                }
            } catch (RuntimeException e) {
                android.util.Log.w(BridgeInstrumentation.TAG, "stale node while reading back typed keys: " + e);
            }
            if (now - changedAt >= GIVE_UP_MS) {
                throw unknown(seen ? "the field did not show the typed text (" + InputInjector.describeRead(last, masked) + ")"
                        : "the field never showed the text");
            }
            SystemClock.sleep(POLL_MS);
        }
    }

    /** 読めた値が、書いた文字列の先頭部分(桁上限)か、区切りだけが違う形(文字と数字の並びが同じ)か。
     *  ほかの違いは IME の変換・キーの取りこぼしと見分けられないので通さない */
    private static boolean isTrimmedOrPunctuated(String current, String text) {
        if (current.isEmpty()) return false;
        if (text.startsWith(current)) return true;
        String shown = lettersAndDigits(current);
        return !shown.isEmpty() && shown.equals(lettersAndDigits(text));
    }

    private static String lettersAndDigits(String s) {
        StringBuilder out = new StringBuilder();
        for (int i = 0; i < s.length(); ) {
            int cp = s.codePointAt(i);
            if (Character.isLetterOrDigit(cp)) out.appendCodePoint(cp);
            i += Character.charCount(cp);
        }
        return out.toString();
    }

    /** 「whether the text reached the field is unknown」は MCP の撃ち直しの案内を止める印(MCPServer.setTextDeliveryUnknownMarker) */
    private static BridgeRouter.BridgeException unknown(String fact) {
        return new BridgeRouter.BridgeException(500, TYPED_BY_KEYS_NOTE + ", but " + fact
                + "; whether the text reached the field is unknown: read the screen again before typing again; a retry can enter it twice");
    }
}
