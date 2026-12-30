package com.example.ftbridge;

import android.app.UiAutomation;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;

/**
 * ACTION_SET_TEXT を受理した欄が、キーボードが出ている間だけ木から消えて読み返せないとき(横向きの Compose・Flutter)の、
 * 期限切れの直前の1回だけの読み直し。**閉じて読むだけで、書き直さない**(届いたか分からない入力を二重にしない)。
 * 成功と言うのは、受理した欄と同じ窓に、同じ id の欄(id が入れ物に付く作りでは、その入れ物の中のただ1つの欄)がちょうど1つあり、書いた文字列どおり(消去は空)に読めたときだけ
 * (「値が変わった」では足りない: 一覧の行のように id が重なる画面で、残った1つが別の欄のことがある)。
 */
final class HiddenFieldReadback {
    static final String NOTE = "closed the keyboard (back key) to read the value back"
            + " — the field was not on the screen while it was up";
    /** 閉じた後の並べ直しと木の更新を待つ上限。尽きたら fact に読めた状態を書いて従来の失敗にする */
    private static final long READ_BUDGET_MS = 1500;
    private static final long POLL_MS = 50;

    final boolean shown;
    final String fact;

    private HiddenFieldReadback(boolean shown, String fact) {
        this.shown = shown;
        this.fact = fact;
    }

    /** null = 条件に当たらず何もしていない(キーボードも閉じていない) */
    static HiddenFieldReadback closeKeyboardAndRead(UiAutomation ua, AccessibilityNodeInfo accepted, String shortId,
                                                    String written, String before, boolean masked) {
        if (written == null || written.isEmpty()) return null;
        return closeAndMatch(ua, accepted, shortId, written, before, masked);
    }

    /** 消去の側。同じ欄が空と読めたときだけ shown。before = 消す前に読んだ値(空でないこと)。
     *  空と読めても消えたと言えない欄(web の数値の欄)では呼ばない */
    static HiddenFieldReadback closeKeyboardAndConfirmEmpty(UiAutomation ua, AccessibilityNodeInfo accepted, String shortId,
                                                            String before, boolean masked) {
        if (before == null || before.isEmpty()) return null;
        return closeAndMatch(ua, accepted, shortId, "", before, masked);
    }

    private static HiddenFieldReadback closeAndMatch(UiAutomation ua, AccessibilityNodeInfo accepted, String shortId,
                                                     String written, String before, boolean masked) {
        if (accepted == null || shortId == null) return null;
        int window = accepted.getWindowId();
        // 別の窓・別のアプリが前面なら、戻るキーで関係の無いものを閉じない
        if (window < 0 || InputInjector.activeWindowId(ua) != window || !InputInjector.imeWindowVisible(ua)) return null;
        try {
            InputInjector.closeKeyboard(ua);
        } catch (RuntimeException e) {
            // 投げない: 受理の後なので、呼び手の「届いたか分からない」の失敗文を別のエラーに置き換えない(503 は「届いていない」と読まれる)
            return new HiddenFieldReadback(false, "tried to close the keyboard to read the field again, but the back key was refused");
        }
        String state = "the field was still not in the tree";
        long deadline = SystemClock.uptimeMillis() + READ_BUDGET_MS;
        do {
            try {
                AccessibilityNodeInfo root = ua.getRootInActiveWindow();
                AccessibilityNodeInfo field = root == null || root.getWindowId() != window
                        ? null : sameField(root, accepted, shortId);
                if (field != null && field.refresh()) {
                    CharSequence text = field.isShowingHintText() ? "" : field.getText();
                    String current = text == null ? "" : text.toString();
                    if (matches(current, written, before, masked)) return new HiddenFieldReadback(true, "");
                    state = written.isEmpty() ? "the field was not empty" : "the field did not show the typed value";
                }
            } catch (RuntimeException e) {
                state = "the field changed while it was being read";
            }
            SystemClock.sleep(POLL_MS);
        } while (SystemClock.uptimeMillis() < deadline);
        return new HiddenFieldReadback(false, "closed the keyboard (back key) to read the field again, but " + state);
    }

    /** 閉じた後の木で、受理した欄と同じ物と言える欄(言えなければ null)。Flutter は id を入れ物に付け、中の編集欄は id を持たない。
     *  受理した欄自身も id を持たず、その id の要素が木に1つだけで、中の編集欄も id の無い1つだけのとき、それを同じ欄とみなす */
    private static AccessibilityNodeInfo sameField(AccessibilityNodeInfo root, AccessibilityNodeInfo accepted, String shortId) {
        AccessibilityNodeInfo direct = InputInjector.soleEditableWithId(root, shortId);
        if (direct != null || ownId(accepted) != null) return direct;
        AccessibilityNodeInfo wrapper = null;
        java.util.ArrayDeque<AccessibilityNodeInfo> queue = new java.util.ArrayDeque<>();
        queue.add(root);
        while (!queue.isEmpty()) {
            AccessibilityNodeInfo node = queue.poll();
            if (shortId.equals(ownId(node))) {
                if (wrapper != null || node.isEditable()) return null;
                wrapper = node;
            }
            addChildren(node, queue);
        }
        AccessibilityNodeInfo inner = wrapper == null ? null : soleEditableIn(wrapper);
        return inner == null || ownId(inner) != null ? null : inner;
    }

    /** id の無い欄を、同じ枠で包むだけの入れ物の id。枠が違う祖先(フォーム・画面全体)は別の欄も含みうるので使わない。消えると親を辿れないので受理した時に読む */
    static String wrapperId(AccessibilityNodeInfo field) {
        try {
            if (ownId(field) != null) return null;
            android.graphics.Rect own = new android.graphics.Rect();
            android.graphics.Rect outer = new android.graphics.Rect();
            field.getBoundsInScreen(own);
            for (AccessibilityNodeInfo p = field.getParent(); p != null; p = p.getParent()) {
                p.getBoundsInScreen(outer);
                if (!outer.equals(own)) return null;
                if (ownId(p) != null) return soleEditableIn(p) == null ? null : ownId(p);
            }
        } catch (RuntimeException e) {
            return null;   // 読めなければ従来どおり(読み直さない)
        }
        return null;
    }

    private static AccessibilityNodeInfo soleEditableIn(AccessibilityNodeInfo top) {
        AccessibilityNodeInfo found = null;
        java.util.ArrayDeque<AccessibilityNodeInfo> queue = new java.util.ArrayDeque<>();
        queue.add(top);
        while (!queue.isEmpty()) {
            AccessibilityNodeInfo node = queue.poll();
            if (node.isEditable()) {
                if (found != null) return null;
                found = node;
            }
            addChildren(node, queue);
        }
        return found;
    }

    private static void addChildren(AccessibilityNodeInfo node, java.util.ArrayDeque<AccessibilityNodeInfo> queue) {
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child != null) queue.add(child);
        }
    }

    private static String ownId(AccessibilityNodeInfo node) {
        return SnapshotBuilder.shortResourceId(node.getViewIdResourceName());
    }

    /** 伏せ字の欄は長さしか読めないので、書く前から長さが変わったことも要る */
    private static boolean matches(String current, String written, String before, boolean masked) {
        if (!masked) return written.equals(current);
        return current.length() == written.length() && before != null && before.length() != written.length();
    }
}
