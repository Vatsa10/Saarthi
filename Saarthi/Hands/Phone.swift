// Copyright 2026 Daniel Ou. Licensed under the Apache License, Version 2.0; see vendor/LICENSE-stardive.
// From stardive (https://github.com/DanielOu1208/stardive), Core/RunnerClient/RunnerClient+PhoneControl.swift. Changed for Saarthi (2026):
// one method for each touch, `tap` in place of `tap_points`, and the system alert is part of a look.

import Foundation

enum SwipeDirection: String, CaseIterable { case up, down, left, right }

/// The phone as the agent uses it. Tests put a fake runner behind the real client.
protocol Phone: AnyObject {
    func look() async throws -> Screen
    /// A JPEG at one pixel per point, in base64.
    func picture() async throws -> String
    func locked() async throws -> Bool
    func tap(x: Double, y: Double) async throws
    func type(_ text: String) async throws
    /// The Return, Search or Send key.
    func enter() async throws
    func swipe(_ d: SwipeDirection, in s: Screen) async throws
    func home() async throws
    func launch(_ bundleID: String) async throws
}

extension RunnerClient: Phone {
    func look() async throws -> Screen {
        var tree = try await call("page_source", ["visible_only": true])
        // After a long feed, iCTRL can suppress the whole tree for a minute, even
        // after navigating away. A cap above 200 opts out; bound depth instead.
        if tree["tree_growth"]?.bool == true, tree["source"]?.string == "", let app = tree["bundle_id"]?.string, !app.isEmpty {
            try Task.checkCancellation()
            let controls = try await call("page_source", ["visible_only": true, "max_children": 201, "max_depth": 18])
            guard controls["bundle_id"]?.string == app else { throw RunnerError.invalidResponse("the app changed while its controls were read") }
            tree = controls
        }
        guard let source = tree["source"]?.string else { throw RunnerError.invalidResponse("page_source returned no tree text") }
        let nodes = PageSource.parse(source)
        let frame = try await screen(root: nodes.first { $0.kind == "Application" })
        return Screen(width: frame.width, height: frame.height, elements: ElementList.elements(from: nodes, screen: frame),
                      app: tree["bundle_id"]?.string ?? "",
                      keyboard: tree["keyboard"]?["visible"]?.bool ?? nodes.contains { $0.kind == "Keyboard" },
                      alert: tree["system_alert"]?.bool == true ? tree["system_alert_title"]?.string ?? "" : nil)
    }

    func picture() async throws -> String {
        let shot = try await call("screenshot", ["format": "jpeg", "scale": 1, "quality": .double(0.5)])
        guard let data = shot["data"]?.string, Data(base64Encoded: data) != nil else { throw RunnerError.invalidResponse("screenshot returned no image") }
        return data
    }

    func locked() async throws -> Bool { try await call("is_locked")["locked"]?.bool ?? true }

    /// The runner's own `tap`, not stardive's quicker `tap_points`: with a system alert up it refuses a point beside the alert's buttons, and it says when an alert came up.
    func tap(x: Double, y: Double) async throws { _ = try await call("tap", ["x": .double(x), "y": .double(y), "settle": false]) }

    /// The runner's optional append warning needs a full accessibility query that can hang a composer.
    func type(_ text: String) async throws { _ = try await call("type", ["text": .string(text), "check_existing": false, "settle": false]) }

    func enter() async throws { _ = try await call("type", ["text": "", "submit": true, "settle": false]) }

    /// Up and down page through content without momentum. Up means the finger moves up, so it shows what is below.
    func swipe(_ d: SwipeDirection, in s: Screen) async throws {
        switch d {
        case .up: _ = try await call("page", ["direction": "down", "settle": false])
        case .down: _ = try await call("page", ["direction": "up", "settle": false])
        case .left, .right:
            _ = try await call("swipe", ["direction": .string(d.rawValue), "x": .double(d == .left ? s.width * 0.8 : s.width * 0.2),
                                         "y": .double(s.height / 2), "distance": .double(s.width * 0.6), "settle": false])
        }
    }

    func home() async throws { _ = try await call("home") }
    func launch(_ bundleID: String) async throws { _ = try await call("launch_app", ["bundle_id": .string(bundleID)]) }

    /// Apps that go by this name, for adding one in Settings. The runner may ask the App Store.
    func resolve(_ name: String) async throws -> [HandsApp] {
        let found = try await call("resolve_app", ["text": .string(name)], timeout: 40)["apps"]?.array ?? []
        return found.compactMap { a in
            guard let id = a["bundle_id"]?.string, !id.isEmpty else { return nil }
            return HandsApp(name: a["name"]?.string ?? id, id: id)
        }
    }
}
