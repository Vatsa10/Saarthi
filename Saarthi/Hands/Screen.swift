// Copyright 2026 Daniel Ou. Licensed under the Apache License, Version 2.0; see vendor/LICENSE-stardive.
// From stardive (https://github.com/DanielOu1208/stardive), Core/StardiveProtocol/Contract.swift and Core/AgentLoop/ScreenReading.swift. Changed for Saarthi (2026): `Observation` became `Screen` with the system alert and without the image; helpers for `Action` left out.

import Foundation

struct ScreenElement: Equatable {
    /// 1-based position in the list shown to the model.
    var index: Int
    var kind: String
    var label: String
    var identifier = ""
    /// Frame in points, origin at the top left of the screen.
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var centerX: Double { x + width / 2 }
    var centerY: Double { y + height / 2 }
    var name: String { label.isEmpty ? identifier : label }
}

/// One look at the screen.
struct Screen: Equatable {
    var width: Double
    var height: Double
    var elements: [ScreenElement]
    /// Bundle identifier of the app in front; empty when unknown.
    var app: String
    var keyboard = false
    /// The title of a system alert over the app, or "" when it has none.
    var alert: String?
}

extension ScreenElement {
    /// A keyboard or keypad key. Tapping one enters a character and leaves the layout alone.
    var isKey: Bool { kind == "Key" }

    /// A field that takes the keyboard when tapped.
    var isTextInput: Bool { ["TextField", "SecureTextField", "SearchField", "TextView"].contains(kind) }

    /// An on/off control. Tapping one changes a setting; it never sends or deletes.
    var isToggle: Bool { kind == "Switch" || kind == "Toggle" }

    func contains(x pointX: Double, y pointY: Double) -> Bool {
        pointX >= x && pointX <= x + width && pointY >= y && pointY <= y + height
    }
}

extension Screen {
    /// Every listed element whose frame contains the point, smallest first.
    func elements(atX x: Double, y: Double) -> [ScreenElement] {
        elements
            .filter { $0.contains(x: x, y: y) }
            .sorted { $0.width * $0.height < $1.width * $1.height }
    }

    /// The smallest listed element whose frame contains the point: the control a tap there
    /// most plausibly lands on. Nil when no listed element covers the point.
    func element(atX x: Double, y: Double) -> ScreenElement? {
        elements(atX: x, y: y).first
    }

    /// Whether a point is a key of the keypad or keyboard on screen, including a key the
    /// element list left out (Calculator's "=" is one).
    ///
    /// The keypad is the box around every listed key. A point inside it is a key unless it
    /// lands on a listed control that sits inside the keypad and is not a key, such as the
    /// keyboard's Return button. A larger element that merely contains the keypad is a backdrop
    /// and does not count.
    func isOnKeypad(x: Double, y: Double) -> Bool {
        let keys = elements.filter(\.isKey)
        guard let first = keys.first else { return false }
        var left = first.x, top = first.y, right = first.x + first.width, bottom = first.y + first.height
        for key in keys.dropFirst() {
            left = min(left, key.x)
            top = min(top, key.y)
            right = max(right, key.x + key.width)
            bottom = max(bottom, key.y + key.height)
        }
        guard x >= left, x <= right, y >= top, y <= bottom else { return false }
        guard let hit = element(atX: x, y: y), !hit.isKey else { return true }
        let hitIsInsideKeypad = hit.x >= left && hit.y >= top && hit.x + hit.width <= right && hit.y + hit.height <= bottom
        return !hitIsInsideKeypad
    }
}
