import AVFoundation

/// Keeps the app running while it works in other apps. iOS lets an app with an active microphone session go on in the background;
/// the sound itself is thrown away the moment it arrives. The approach is stardive's; see NOTICE.
@MainActor
final class Presence {
    private var engine: AVAudioEngine?
    private var watchers: [NSObjectProtocol] = []
    /// The system took the microphone away, for example for a phone call.
    var onLost: () -> Void = {}
    var isOn: Bool { engine != nil }

    static func allowed() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func start() throws {
        guard engine == nil else { return }
        let session = AVAudioSession.sharedInstance()
        #if targetEnvironment(simulator)
        // The simulator's audio service can fail to open the Mac's microphone and then ends the app. Playing silence keeps a test run awake as well.
        try session.setCategory(.playback, options: .mixWithOthers)
        try session.setActive(true)
        let silent = AVAudioEngine()
        silent.mainMixerNode.outputVolume = 0
        try silent.start()
        engine = silent
        #else
        // Mixing lets other apps go on playing.
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
        try session.setActive(true)
        let e = AVAudioEngine(), format = e.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw CocoaError(.featureUnsupported)
        }
        e.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { _, _ in }
        e.prepare()
        do { try e.start() } catch {
            e.inputNode.removeTap(onBus: 0)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
        engine = e
        let c = NotificationCenter.default
        watchers = [
            c.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] n in
                guard n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { self?.onLost() }
            },
            // Headphones came or went: the engine stops and must start with the new input.
            c.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.engine != nil else { return }
                    self.stop()
                    do { try self.start() } catch { self.onLost() }
                }
            }
        ]
        #endif
    }

    func stop() {
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
        guard let e = engine else { return }
        engine = nil
        #if !targetEnvironment(simulator)
        e.inputNode.removeTap(onBus: 0)
        #endif
        e.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
