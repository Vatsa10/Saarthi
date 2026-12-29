// Copyright 2026 Daniel Ou. Licensed under the Apache License, Version 2.0; see vendor/LICENSE-stardive.
// From stardive (https://github.com/DanielOu1208/stardive), Core/AgentLoop/RiskGate.swift. Changed for Saarthi (2026): takes the elements under a point instead of an `Action`; the user is asked, there is no countdown.

import Foundation

/// The deterministic check, outside the model, for actions that send, post, pay, buy or delete.
/// The user is asked before any action this gate flags.
///
/// Taps are judged by every listed element under the point touched (the centre of the element
/// for `tap`), because a tap on the price text inside a "Pay" button presses the button. An
/// element's label and identifier are split into words, so "sendButton" and "Place Order" match
/// and "Posts" or "Payments" do not. Three kinds of element are never flagged, and a tap aimed
/// at one is never risky: keys (the keyboard's and Calculator's "Delete" erase a character),
/// text fields (tapping "Reply" or "Message" only focuses it) and switches. A label longer than
/// `longestControlName` words is content, such as a mail preview that happens to say "confirm",
/// and only its identifier is checked.
///
/// `enter` has no target element, and whether Return sends depends on the app. It is flagged
/// when the observed screen looks like a place where Return commits something: a control named
/// for sending or paying is visible (including a keyboard Return key that reads "Send"), or a
/// text field is named like a message box ("Message", "iMessage", "Reply", "Add a comment").
/// A text field's label is read whatever its length, because a phone client may append the
/// field's contents to its name ("Message (the draft so far)").
/// A search field on a screen with none of those is not flagged, so ordinary searches run
/// without a question. Where Return only adds a line the question is a false alarm; that is the
/// side this gate errs on.
enum RiskGate {
    /// What is about to happen, when `action` needs a countdown; nil when it does not.
    static func risk(atX x: Double, y: Double, in screen: Screen) -> Risk? {
        guard let target = screen.element(atX: x, y: y), !isNeverRisky(target) else { return nil }
        for element in screen.elements(atX: x, y: y) where !isNeverRisky(element) {
            let named = names(of: element)
            if named.contains(where: { mentions($0, deleting) }) { return Risk(category: "delete", name: element.name) }
            if named.contains(where: { mentions($0, committing) }) {
                return Risk(category: named.contains { mentions($0, paying) } ? "purchase" : "send", name: element.name)
            }
        }
        return nil
    }

    /// The Return key.
    static func riskOfReturn(in screen: Screen) -> Risk? {
        commitsOnReturn(screen) ? Risk(category: "send", name: "Return") : nil
    }

    private static let paying: [[String]] = [
        ["pay"], ["buy"], ["purchase"], ["subscribe"], ["donate"], ["checkout"], ["transfer"], ["place", "order"], ["order", "now"], ["complete", "order"],
    ]

    static let longestControlName = 6

    /// Words and phrases that name sending, posting, paying or buying.
    private static let committing: [[String]] = [
        ["send"], ["resend"], ["post"], ["repost"], ["reply"], ["tweet"], ["retweet"], ["publish"], ["submit"],
        ["pay"], ["buy"], ["purchase"], ["subscribe"], ["donate"], ["checkout"], ["transfer"], ["confirm"],
        ["place", "order"], ["order", "now"], ["complete", "order"],
    ]

    /// Words that name destroying something.
    private static let deleting: [[String]] = [["delete"], ["remove"], ["erase"], ["trash"]]

    /// Words in a text field's name that mark it as a message or comment box.
    private static let messaging: [[String]] = [
        ["message"], ["imessage"], ["reply"], ["comment"], ["chat"], ["send"], ["post"], ["tweet"],
    ]

    private static func isNeverRisky(_ element: ScreenElement) -> Bool {
        element.isKey || element.isTextInput || element.isToggle
    }

    private static func commitsOnReturn(_ screen: Screen) -> Bool {
        screen.elements.contains { element in
            let vocabulary = element.isTextInput ? messaging : committing
            return !element.isToggle && names(of: element).contains { mentions($0, vocabulary) }
        }
    }

    /// The word lists that name an element: its label, unless that is long enough to be
    /// content and the element is not a text field, and its identifier.
    private static func names(of element: ScreenElement) -> [[String]] {
        let label = words(in: element.label)
        let labelIsAName = label.count <= longestControlName || element.isTextInput
        return [labelIsAName ? label : [], words(in: element.identifier)]
    }

    /// Whether `words` contains one of `phrases` as consecutive whole words.
    private static func mentions(_ words: [String], _ phrases: [[String]]) -> Bool {
        phrases.contains { phrase in
            guard words.count >= phrase.count else { return false }
            return (0...(words.count - phrase.count)).contains { Array(words[$0..<($0 + phrase.count)]) == phrase }
        }
    }

    /// Lower-case words of a label or identifier, split at punctuation, spaces and camel-case
    /// humps: "sendButton" gives ["send", "button"].
    static func words(in text: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previousWasLowercase = false
        for character in text {
            let isWordCharacter = character.isLetter || character.isNumber
            if !current.isEmpty, !isWordCharacter || (character.isUppercase && previousWasLowercase) {
                words.append(current)
                current = ""
            }
            if isWordCharacter { current += character.lowercased() }
            previousWasLowercase = character.isLowercase
        }
        if !current.isEmpty { words.append(current) }
        return words
    }
}
