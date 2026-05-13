import SwiftUI
import Observation
import AVFoundation

// MARK: - SoundTheme

enum SoundTheme: String, CaseIterable {
    case ice   = "ice"
    case ember = "ember"

    var displayName: String {
        switch self {
        case .ice:   return "Ice"
        case .ember: return "Ember"
        }
    }
}

// MARK: - AppSettings

@Observable
final class AppSettings {
    var voiceIdentifier: String {
        didSet { UserDefaults.standard.set(voiceIdentifier, forKey: "voiceIdentifier") }
    }
    var speechRate: Float {
        didSet { UserDefaults.standard.set(speechRate, forKey: "speechRate") }
    }
    var gap: Double {
        didSet { UserDefaults.standard.set(gap, forKey: "gap") }
    }
    var announceInterval: Int {
        didSet { UserDefaults.standard.set(announceInterval, forKey: "announceInterval") }
    }
    var languageOverride: String {
        didSet { UserDefaults.standard.set(languageOverride, forKey: "languageOverride") }
    }
    var playSounds: Bool {
        didSet { UserDefaults.standard.set(playSounds, forKey: "playSounds") }
    }
    var playAnnouncements: Bool {
        didSet { UserDefaults.standard.set(playAnnouncements, forKey: "playAnnouncements") }
    }
    var soundTheme: SoundTheme {
        didSet { UserDefaults.standard.set(soundTheme.rawValue, forKey: "soundTheme") }
    }

    init() {
        let defaults = UserDefaults.standard
        let jamieId = AVSpeechSynthesisVoice.speechVoices()
            .first(where: { $0.name == "Jamie" && $0.quality != .default })?.identifier ?? ""
        self.voiceIdentifier = defaults.string(forKey: "voiceIdentifier") ?? jamieId
        self.speechRate = defaults.object(forKey: "speechRate") as? Float ?? 0.5
        self.gap = defaults.object(forKey: "gap") as? Double ?? 6.0
        self.announceInterval = defaults.object(forKey: "announceInterval") as? Int ?? 10
        self.languageOverride = defaults.string(forKey: "languageOverride") ?? ""
        self.playSounds = defaults.object(forKey: "playSounds") as? Bool ?? true
        self.playAnnouncements = defaults.object(forKey: "playAnnouncements") as? Bool ?? true
        let themeRaw = defaults.string(forKey: "soundTheme") ?? SoundTheme.ice.rawValue
        self.soundTheme = SoundTheme(rawValue: themeRaw) ?? .ice
    }
}


