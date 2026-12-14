// OrientationCheck.swift
// 画面の縦横が、求めた向きと合っているか

import Foundation

enum OrientationCheck {
    static func screenMatches(_ orientation: FTOrientation, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0, screen.width != screen.height else { return true }
        return (screen.width > screen.height) == (orientation == .landscape)
    }
}
