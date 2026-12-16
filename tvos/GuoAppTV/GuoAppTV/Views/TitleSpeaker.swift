import AVFoundation

@MainActor
final class TitleSpeaker {
    static let shared = TitleSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var speakTask: Task<Void, Never>?
    private var owner: UUID?
    private var generation: UInt64 = 0

    func schedule(_ text: String, owner: UUID) {
        stop()
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "speakDramaTitle") as? Bool ?? true
        guard enabled, !text.isEmpty else { return }
        self.owner = owner
        generation &+= 1
        let currentGen = generation
        let language = defaults.string(forKey: "speakDramaLanguage") ?? "zh-CN"
        speakTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, self.generation == currentGen else { return }
            let data = await EdgeTTS.shared.synthesize(text: text, code: language)
            guard !Task.isCancelled, self.generation == currentGen else { return }
            if let data, playAudio(data) { return }
            guard !Task.isCancelled, self.generation == currentGen else { return }
            speakFallback(text, language: language == "zh-CN-male" ? "zh-CN" : language)
        }
    }

    func stop(owner: UUID? = nil) {
        guard owner == nil || owner == self.owner else { return }
        self.owner = nil
        generation &+= 1
        speakTask?.cancel()
        speakTask = nil
        stopPlaybackOnly()
    }

    private func stopPlaybackOnly() {
        player?.stop()
        player = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    private func playAudio(_ data: Data) -> Bool {
        stopPlaybackOnly()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
        try? session.setActive(true)
        guard let audio = try? AVAudioPlayer(data: data) else { return false }
        audio.prepareToPlay()
        guard audio.play() else { return false }
        player = audio
        return true
    }

    private func speakFallback(_ text: String, language: String) {
        stopPlaybackOnly()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }
}
