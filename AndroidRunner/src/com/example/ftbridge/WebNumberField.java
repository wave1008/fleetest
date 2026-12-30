package com.example.ftbridge;

import android.view.accessibility.AccessibilityNodeInfo;

/**
 * web ページの中の数値の欄(type=number)。Chrome はこの欄の a11y の text に、値があるとき空・空のとき欄の名前(ラベル・
 * プレースホルダー)を出す = 読みは値の根拠にならない。アプリの WebView では値がそのまま読める。
 */
final class WebNumberField {
    private WebNumberField() {}

    /** 親をたどる段数の上限(web の DOM の深さ。尽きたら言わない) */
    private static final int ANCESTOR_LIMIT = 64;

    /** 消去の応答の note(合否は変えない) */
    static final String UNVERIFIABLE_CLEAR_NOTE =
            "the clear was sent, but this number field in a web page does not report its value to accessibility,"
            + " so whether it is empty could not be verified (check the screen with a screenshot)";

    /** 「受理されたが、この欄は値を読ませない」失敗の目印。ホスト(AndroidWebNumberField.unreadMarker)がブラウザの回だけ注記つきの成功に読み替える */
    static final String UNREAD_MARKER = " [web-number-unread]";

    /** web ページの中の数値の欄か。読めないときは false */
    static boolean matches(AccessibilityNodeInfo node) {
        try {
            if (node == null || (node.getInputType() & android.text.InputType.TYPE_MASK_CLASS)
                    != android.text.InputType.TYPE_CLASS_NUMBER) return false;
            AccessibilityNodeInfo parent = node.getParent();
            for (int up = 0; parent != null && up < ANCESTOR_LIMIT; up++) {
                CharSequence cls = parent.getClassName();
                if (cls != null && cls.toString().endsWith("WebView")) return true;
                parent = parent.getParent();
            }
            return false;
        } catch (RuntimeException e) {
            return false;
        }
    }

    /** 欄の中身。ヒントと、数値の欄の「数値になりえない文字」(= 欄の名前)は中身と読まない */
    static CharSequence content(AccessibilityNodeInfo node) {
        if (node.isShowingHintText()) return "";
        CharSequence text = node.getText();
        return text != null && !canBeNumber(text.toString()) && matches(node) ? "" : text;
    }

    /** 数値の欄の値になりうる文字だけか(桁区切り・小数点の表記は言語で違うので字の種類だけを見る)。
     *  同期相手: Swift の AndroidWebNumberField.canBeNumber */
    static boolean canBeNumber(String text) {
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            if (!Character.isDigit(c) && !Character.isWhitespace(c) && "+-.,eE".indexOf(c) < 0) return false;
        }
        return true;
    }

    /** 失敗文に足す事実。該当しない・読めないときは "" */
    static String fact(AccessibilityNodeInfo node) {
        if (!matches(node)) return "";
        return "; this is a number field in a web page, which may not report its value to accessibility (it can"
                + " read empty when filled, or read its own name when empty), so typing and clearing cannot be"
                + " verified here: check the screen with a screenshot";
    }

    /** 入力が受理され、受理の後の読みが空のままで、送ったのが数値なら目印。数値でない文字は欄が本当に受けないので付けない */
    static String unread(AccessibilityNodeInfo node, int accepted, String lastRead, String sent) {
        return accepted > 0 && sent != null && !sent.isEmpty() && canBeNumber(sent) && lastRead != null && lastRead.isEmpty()
                && matches(node) ? UNREAD_MARKER : "";
    }
}
