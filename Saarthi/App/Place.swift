import CoreLocation
import Observation

/// Roughly where the phone is, in words: the area, town and postal code, never coordinates.
@MainActor @Observable
final class Place: NSObject, CLLocationManagerDelegate {
    private(set) var label: String?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var found = Date.distantPast
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var refused: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    /// Asks iOS for permission the first time. Returns once the place is known, was refused, or took too long.
    func refresh() async {
        guard Date().timeIntervalSince(found) > 600, !refused else { return }
        let asks = manager.authorizationStatus == .notDetermined
        await withCheckedContinuation { c in
            waiting.append(c)
            if asks { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
            Task { try? await Task.sleep(for: .seconds(asks ? 30 : 4)); done() }
        }
    }

    func forget() { label = nil; found = .distantPast }

    private func done() {
        let w = waiting
        waiting = []
        w.forEach { $0.resume() }
    }

    private func show(_ l: CLLocation) async {
        if let p = try? await CLGeocoder().reverseGeocodeLocation(l).first {
            label = Self.words([p.subLocality, p.locality, p.administrativeArea, p.postalCode, p.country])
            found = Date()
        }
        done()
    }

    nonisolated static func words(_ parts: [String?]) -> String? {
        var out: [String] = []
        for case let s? in parts where !s.isEmpty && !out.contains(s) { out.append(s) }
        return out.isEmpty ? nil : out.joined(separator: ", ")
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            guard !waiting.isEmpty, manager.authorizationStatus != .notDetermined else { return }
            if refused { done() } else { manager.requestLocation() }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        Task { @MainActor in if let last = l.last { await show(last) } }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) { Task { @MainActor in done() } }
}
