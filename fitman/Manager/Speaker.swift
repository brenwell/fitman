import Foundation
import AVFoundation

@MainActor
class Speaker: NSObject, AVSpeechSynthesizerDelegate {

    var voiceIdentifier: String
    var rate: Float

    // Reused for the lifetime of this Speaker — creating a new synthesizer per
    // utterance causes main-thread stalls and scheduling jitter during workouts.
    private let synthesizer = AVSpeechSynthesizer()
    // Pre-resolved once in init so say() never blocks the main thread looking up voices.
    private let resolvedVoice: AVSpeechSynthesisVoice?

    init(voiceIdentifier: String, rate: Float = 0.5) {
        self.rate = rate
        self.voiceIdentifier = voiceIdentifier
        self.resolvedVoice = Self.resolveVoice(identifier: voiceIdentifier)
        super.init()
        synthesizer.delegate = self
    }

    func say(_ text: String, muted: Bool = false) {
        guard !muted else { return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = self.rate
        utterance.voice = self.resolvedVoice
        synthesizer.speak(utterance)
    }

    /// Resolves a voice from a stored identifier (or the system default when identifier is empty).
    static func resolveVoice(identifier: String) -> AVSpeechSynthesisVoice? {
        if identifier.isEmpty {
            return bestVoice(for: AVSpeechSynthesisVoice.currentLanguageCode())
        }
        return AVSpeechSynthesisVoice(identifier: identifier)
            ?? bestVoice(for: AVSpeechSynthesisVoice.currentLanguageCode())
    }

    /// Returns the highest-quality installed voice for the given language tag.
    /// Result is cached — speechVoices() is expensive and should not be called on hot paths.
    static func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        if let cached = voiceCache[language] { return cached }
        let prefix = String(language.prefix(5))
        let all = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }
        let result = all.first(where: { $0.quality != .default })
            ?? all.first
            ?? AVSpeechSynthesisVoice(language: language)
        voiceCache[language] = result
        return result
    }

    private static var voiceCache: [String: AVSpeechSynthesisVoice?] = [:]

    func stopSpeech() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    func pauseSpeech() {
        synthesizer.pauseSpeaking(at: .immediate)
    }

    func resumeSpeech() {
        synthesizer.continueSpeaking()
    }

    // AVSpeechSynthesizer calls these delegate methods synchronously from its own
    // internal thread. Marking them nonisolated prevents Swift Concurrency from
    // doing an unsafeForcedSync hop to the main actor for each utterance event.
    // All bodies are empty so no @MainActor state is accessed.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {}
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {}
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {}
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {}
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {}
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {}
}