// PreTouchEntrance.swift
// 撃つ前の入口(`reachBeforeTouch`)を通すかの計画と、その分類に使う「大きな面か」

import Foundation

enum PreTouchEntrance {
    /// 撃つ前の入口の使い方
    enum EntrancePlan: Equatable {
        /// 通さない(tap の押すだけの形は自前の経路 / 要素を触らない操作 / 大きな面への swipeBy)
        case skip
        case full
        /// 容器を送って覆いを外す段(`liftCoveredTarget`)を除く。大きな面へのピンチ・ジェスチャは対象そのものが容器で、送ると
        /// 操作の対象が動く
        case withoutLift
    }
    /// 大きな面か: スクロールの容器と申告した・高さが画面の半分以上。**キーボードの下まで伸びるのが通常**で、中心が下でも
    /// swipeBy の払いは画面の中で切られる = 閉じて撃つ・断る対象にしない(緑を赤にしない)
    static func isSurfaceTarget(_ element: ElementInfo, screen: FTRect) -> Bool {
        element.scrollable == true || (screen.height > 0 && element.frame.height >= screen.height / 2)
    }

    /// この手が撃つ前の入口(`reachBeforeTouch`)を通るか。分類は `StepAction.touchClass`(手書きの集合を持たない)。
    /// tap の押すだけの形は自前の経路(lift → 閉じる → 撃つ)で同じ部品を通るので含めない。tap の hold > 0 は通す
    static func entrancePlan(action: String, step: FlowStep, element: ElementInfo, screen: FTRect) -> EntrancePlan {
        guard let known = StepAction(rawValue: action) else { return .skip }
        switch known.touchClass {
        case .noElementTouch: return .skip
        case .ownGuardedPath:
            return known == .tap && (step.duration ?? FlowStep.defaultTapHoldSeconds) > 0 ? .full : .skip
        case .touchesElement:
            guard isSurfaceTarget(element, screen: screen) else { return .full }
            switch known {
            case .swipeBy: return .skip
            case .pinchOut, .pinchIn, .gesture: return .withoutLift
            case .doubleTap, .holdStart, .swipeElementToElement: return .full
            case .tap, .type, .clearInput, .findImage, .findImages, .existImage, .swipe, .scroll, .scrollToEdge,
                 .flick, .scrollTo, .swipePointToPoint, .fold, .unfold, .hinge, .rotateTo, .pressEnter,
                 .hideKeyboard, .holdEnd, .waitForSettle, .select, .setPickerValue, .setSliderValue:
                return .full
            }
        }
    }
}
