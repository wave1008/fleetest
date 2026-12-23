// タップ・長押しを注入する直前の確かめ(DR-358 の Android 側)。ホストが見た木から注入までの間に一覧が動くと、古い中心は隣の行に当たる。
// 控えた節を1回(文字を借りた子があるときだけ2回)読み直すだけで、木は撮り直さない。
package com.example.ftbridge;

import android.graphics.Rect;
import android.view.accessibility.AccessibilityNodeInfo;

final class TouchTargetCheck {

    /** 同期相手: Sources/FTCore/BridgeOperations.swift の StaleRefGuard.textChangedMarker(DSL の失敗文が対処を足す目印) */
    static final String TEXT_CHANGED_MARKER = "the frame is unchanged but the text there changed";

    /** snapshot が ref ごとに控える、節とその時点の値 */
    static final class Target {
        final AccessibilityNodeInfo node;
        final Rect bounds;
        /** 控えた時点の isVisibleToUser。元から false と申告する節は、見えないことを理由に断らない */
        final boolean visible;
        /** 短縮 resource-id(無ければ null) */
        final String id;
        final String text;
        final String desc;
        /**
         * 文字も比べるか。id が木の中で一意な要素は比べない(時計・カウンタを落とし続けない)。id が無い・行で共有する要素は、
         * 使い回しの一覧で同じ節が別の行の中身になるので比べる。入力欄の文字は値なので比べない
         */
        final boolean compareText;
        /** 名前を子から借りた要素のその子(自分は文字を持たない)。借りていなければ null */
        final AccessibilityNodeInfo labelNode;
        final String labelText;
        final String labelDesc;

        Target(AccessibilityNodeInfo node, Rect bounds, String id, String text, String desc, boolean compareText,
               AccessibilityNodeInfo labelNode, String labelText, String labelDesc) {
            this.node = node;
            this.bounds = new Rect(bounds);
            this.visible = node.isVisibleToUser();
            this.id = id;
            this.text = text;
            this.desc = desc;
            this.compareText = compareText;
            this.labelNode = labelNode;
            this.labelText = labelText;
            this.labelDesc = labelDesc;
        }
    }

    private TouchTargetCheck() {}

    /**
     * (x, y) を撃ってよければ null、だめなら断る理由。**控えが無い・読めない(例外)ときは null** = 確かめられないことを理由に
     * 撃てていた操作を失敗させない。refresh() の false は節がもう無いこと。
     * 枠は「撃つ点が今の枠の中にあるか」で見る(点が中にある限り当たる相手は同じ。脈打つアニメーションで断り続けない)
     */
    static String refusal(Target target, double x, double y) {
        if (target == null) return null;
        try {
            AccessibilityNodeInfo node = target.node;
            if (!node.refresh() || (target.visible && !node.isVisibleToUser())) return "the element is no longer on screen";
            Rect now = new Rect();
            node.getBoundsInScreen(now);
            if (x < now.left || x > now.right || y < now.top || y > now.bottom) {
                return "the element moved from " + target.bounds.toShortString() + " to " + now.toShortString();
            }
            if (!equal(target.id, SnapshotBuilder.shortResourceId(node.getViewIdResourceName()))) {
                return "another element now occupies that node";
            }
            if (!target.compareText) return null;
            boolean sameFrame = now.equals(target.bounds);
            String changed = textChange(node, target.text, target.desc, sameFrame);
            if (changed != null || target.labelNode == null) return changed;
            if (!target.labelNode.refresh()) return "the text of the element is no longer on screen";
            return textChange(target.labelNode, target.labelText, target.labelDesc, sameFrame);
        } catch (RuntimeException e) {
            return null;
        }
    }

    private static String textChange(AccessibilityNodeInfo node, String text, String desc, boolean sameFrame) {
        String nowText = SnapshotBuilder.shownText(node);
        String nowDesc = SnapshotBuilder.charSeq(node.getContentDescription());
        if (text.equals(nowText) && desc.equals(nowDesc)) return null;
        String was = text.isEmpty() ? desc : text;
        String is = nowText.isEmpty() ? nowDesc : nowText;
        return (sameFrame ? TEXT_CHANGED_MARKER : "the element now shows different text")
                + " from \"" + was + "\" to \"" + is + "\"";
    }

    private static boolean equal(String a, String b) {
        return a == null ? b == null : a.equals(b);
    }
}
