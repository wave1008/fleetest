package com.example.ftbridge;

import android.app.UiAutomation;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;

/**
 * 書く前に、キーボードが欄を木から消した回(横向きの Flutter・Compose)の復帰。**1回の入力につき1度だけ**キーボードを閉じ、
 * 呼び手のループに欄を引き直させる(ここからは書かない・押さない)。**ACTION_SET_TEXT を1度も送っていない間だけ**呼ぶ
 * (送った後は届いたか分からない = HiddenFieldReadback の読むだけの確かめ)。
 */
final class HiddenBeforeWriting {
    static final String NOTE = "closed the keyboard (back key) to reach the field"
            + " — it was not on the screen while the keyboard was up";
    /** 欄が続けてこれだけ(ms)引けなければ閉じる。キーボードが出る間の並べ直し(300ms 前後のアニメーション)で一瞬引けないだけの欄では閉じない */
    private static final long MISSING_MS = 700;
    /** 閉じた後に欄を引き直して書くための猶予(ms)。呼び手の締め切りがこれより近ければ延ばす */
    private static final long RETRY_BUDGET_MS = 1500;

    private long missingSince = 0;
    private boolean closed = false;

    /**
     * true = 今閉じた(呼び手は控えを捨てて引き直す)。`seen` = この入力で欄として読めたノード(無ければ null)。
     * 閉じるのは、押す前と同じ窓が前面のまま・キーボードが出ていて・別の欄が焦点を持っていないときだけ。
     * id の要素が木に残るのに中の欄を1度も読めていない形は、欄でない要素(OTP の箱)なので閉じない
     */
    boolean closeIfHidden(UiAutomation ua, AccessibilityNodeInfo root, AccessibilityNodeInfo seen, String shortId,
                          int windowBeforePress, boolean found) {
        long now = SystemClock.uptimeMillis();
        if (found || closed || shortId == null || root == null) {
            missingSince = 0;
            return false;
        }
        if (missingSince == 0) missingSince = now;
        if (now - missingSince < MISSING_MS) return false;
        if (seen == null && InputInjector.hasNodeWithId(root, shortId)) return false;
        int window = seen != null ? seen.getWindowId() : windowBeforePress;
        if (window < 0 || root.getWindowId() != window) return false;
        AccessibilityNodeInfo focus = InputInjector.focusedEditable(root);
        if (focus != null && focus.refresh()) return false;
        if (InputInjector.activeWindowId(ua) != window || !InputInjector.imeWindowVisible(ua)) return false;
        closed = true;
        InputInjector.closeKeyboard(ua);
        return true;
    }

    long extend(long deadline) {
        return Math.max(deadline, SystemClock.uptimeMillis() + RETRY_BUDGET_MS);
    }

    /** 閉じていなければ null */
    String note() {
        return closed ? NOTE : null;
    }

    /** 失敗文に載せる事実(閉じていなければ空) */
    String fact() {
        return closed ? "closed the keyboard (back key) to reach the field before writing; " : "";
    }
}
