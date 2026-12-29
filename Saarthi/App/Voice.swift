import AVFoundation
import Observation
import Speech

/// Dictation into the message field with Apple's speech recognition. It ends at a pause. Nothing is recorded to a file.
@MainActor @Observable
final class Voice {
    private(set) var listening = false
    private(set) var problem: String?
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var heard = ""
    @ObservationIgnored private var finish: (String) -> Void = { _ in }

    /// `onText` gets the words so far; `onEnd` the cleaned-up sentence.
    func start(onText: @escaping (String) -> Void, onEnd: @escaping (String) -> Void) async {
        guard !listening else { return }
        problem = nil
        let allowed = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
        guard allowed, await AVAudioApplication.requestRecordPermission() else { problem = "Allow the microphone and speech recognition in the Settings app."; return }
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else { problem = "Speech recognition is not available right now."; return }
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { problem = "No microphone found."; return }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in r.append(buffer) }
            engine.prepare()
            try engine.start()
        } catch { problem = "The microphone could not start."; stop(); return }
        request = r
        heard = ""
        finish = onEnd
        listening = true
        waitForPause(4)
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString, last = result?.isFinal ?? false
            Task { @MainActor in
                guard let self, self.listening else { return }
                if let text, !text.isEmpty {
                    self.heard = text
                    onText(text)
                    self.waitForPause(1.6)
                }
                if last || error != nil { self.stop() }
            }
        }
    }

    private func waitForPause(_ seconds: Double) {
        pause?.cancel()
        pause = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { self?.stop() }
        }
    }

    func stop() {
        pause?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        guard listening else { return }
        listening = false
        let text = SpokenText.clean(heard)
        if !text.isEmpty { finish(text) }
    }
}

/// Clean-up of a transcript. The filler list follows mobile-dive's `OwnerWords`; see NOTICE.
enum SpokenText {
    private static let filler = ["um", "umm", "uh", "hmm", "so", "well", "okay", "ok", "hey", "can you please", "could you please", "can you", "could you", "would you", "will you",
                                 "i want you to", "i need you to", "i'd like you to", "go ahead and", "please"]

    /// Without "Um, okay, can you" in front, and with a capital letter.
    static func clean(_ text: String) -> String {
        var rest = text.replacingOccurrences(of: "\u{2019}", with: "'")[...]
        while true {
            rest = rest.drop { !$0.isLetter && !$0.isNumber && $0 != "\"" }
            let low = rest.lowercased()
            guard let f = filler.first(where: { low.hasPrefix($0) && (low.dropFirst($0.count).first.map { !$0.isLetter && !$0.isNumber && $0 != "'" } ?? true) }) else { break }
            rest = rest.dropFirst(f.count)
        }
        let t = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// The site to open while the user is still speaking. Opening a page is safe, and a later word proves that the address is complete.
    static func earlySite(_ partial: String) -> URL? {
        let words = clean(partial).split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first?.lowercased() else { return nil }
        let i = ["open", "visit"].contains(first) ? 1 : first == "go" && words.count > 1 && words[1].lowercased() == "to" ? 2 : nil
        guard let i, words.count > i + 1, case .open(let u)? = LocalCommand("open " + words[i].trimmingCharacters(in: CharacterSet(charactersIn: ",.;"))) else { return nil }
        return u
    }
}
