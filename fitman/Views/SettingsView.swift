import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

struct SettingsView: View {
    var settings: AppSettings
    var store: Store

    static let supportedLanguages: [(code: String, name: String)] = [
        ("",      "System default"),
        ("en",    "English"),
        ("fr",    "Français"),
        ("de",    "Deutsch"),
        ("es",    "Español"),
        ("pt-BR", "Português (Brasil)"),
        ("nl",    "Nederlands"),
        ("da",    "Dansk"),
        ("sv",    "Svenska"),
    ]

    @State private var previewSpeaker: Speaker?
    @State private var confirmReset = false
    // Populated once off the main thread in .task — avoids ~1 s stall on first render
    @State private var voiceGroups: [(language: String, voices: [AVSpeechSynthesisVoice])] = []

    private func qualityLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium:  return "Premium"
        case .enhanced: return "Enhanced"
        default:        return ""
        }
    }

    // Flat list of all voices with language label interleaved — avoids ForEach<Section> in Form
    private var flatVoiceItems: [(isHeader: Bool, language: String, voice: AVSpeechSynthesisVoice?)] {
        var items: [(isHeader: Bool, language: String, voice: AVSpeechSynthesisVoice?)] = []
        for group in voiceGroups {
            items.append((isHeader: true, language: group.language, voice: nil))
            for v in group.voices {
                items.append((isHeader: false, language: group.language, voice: v))
            }
        }
        return items
    }

    // Called from a detached Task — safe to call speechVoices() off main thread
    private static func buildVoiceGroups() -> [(language: String, voices: [AVSpeechSynthesisVoice])] {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.quality != .default }
            .sorted { $0.name < $1.name }
        var map: [(String, [AVSpeechSynthesisVoice])] = []
        for voice in voices {
            let locale = Locale(identifier: voice.language)
            let langName = locale.localizedString(forLanguageCode: voice.language)
                ?? locale.localizedString(forIdentifier: voice.language)
                ?? voice.language
            if let idx = map.firstIndex(where: { $0.0 == langName }) {
                map[idx].1.append(voice)
            } else {
                map.append((langName, [voice]))
            }
        }
        return map.sorted { $0.0 < $1.0 }.map { (language: $0.0, voices: $0.1) }
    }

    var body: some View {
        Form {
            formTop()
            formBottom()
        }
        .fitmanForm()
        .navigationTitle("Settings")
        .task {
            guard voiceGroups.isEmpty else { return }
            // speechVoices() blocks ~1s on first call — run off the main thread
            let groups = await Task.detached(priority: .userInitiated) {
                Self.buildVoiceGroups()
            }.value
            voiceGroups = groups
        }
#if os(iOS)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Settings")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
#endif
        .confirmationDialog(
            "Reset all routines to defaults?",
            isPresented: $confirmReset,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) { store.resetToDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will delete all your routines and restore the built-in ones.")
        }
    }

    @ViewBuilder private func formTop() -> some View {
        Section(header: FitmanSectionHeader(title: "Voice")) {
            ForEach(flatVoiceItems.indices, id: \.self) { i in
                voiceFlatItem(flatVoiceItems[i])
            }
        }
        Section {
            Button { openVoiceSettings() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle")
                    Text("Download more voices")
                }
                .foregroundStyle(stateAccentColor(.playing))
            }
            .fitmanRow()
        } footer: {
            Text("Opens: Settings → Accessibility → Read & Speak → Voices")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    @ViewBuilder private func formBottom() -> some View {
        Section(header: FitmanSectionHeader(title: "Sound Theme")) {
            ForEach(SoundTheme.allCases, id: \.rawValue) { theme in
                let isSelected = settings.soundTheme == theme
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.displayName)
                            .font(.system(size: 15, weight: isSelected ? .bold : .regular))
                            .foregroundStyle(.white)
                        Text(theme == .ice ? "Sharp digital beeps" : "Warm rounded tones")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(red: 0.0, green: 0.9, blue: 0.3))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { settings.soundTheme = theme }
                .fitmanRow()
            }
        }
        Section(header: FitmanSectionHeader(title: "Workout")) {
            HStack {
                Text("Default gap between exercises")
                Spacer()
                TextField("seconds", value: Binding(get: { settings.gap }, set: { settings.gap = $0 }), format: .number)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 60)
                Text("s").foregroundStyle(.secondary)
            }
            .fitmanRow()
            HStack {
                Text("Countdown interval")
                Spacer()
                TextField("seconds", value: Binding(get: { settings.announceInterval }, set: { settings.announceInterval = $0 }), format: .number)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 60)
                Text("s").foregroundStyle(.secondary)
            }
            .fitmanRow()
        }
        Section {
            ForEach(Self.supportedLanguages, id: \.code) { lang in
                languageRow(lang)
            }
        } header: {
            FitmanSectionHeader(title: "Language")
        } footer: {
            Text("Overrides the device language for this app only. Restart the app after changing.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.45))
        }
        Section(header: FitmanSectionHeader(title: "Data")) {
            Button(role: .destructive) { confirmReset = true } label: {
                Label("Reset routines to defaults", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(.red)
            }
            .fitmanRow()
        }
    }

    @ViewBuilder
    private func languageRow(_ lang: (code: String, name: String)) -> some View {
        let isSelected = settings.languageOverride == lang.code
        let weight: Font.Weight = isSelected ? .bold : .regular
        HStack {
            Text(lang.name)
                .font(.system(size: 15, weight: weight))
                .foregroundStyle(.white)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(red: 0.0, green: 0.9, blue: 0.3))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { settings.languageOverride = lang.code }
        .fitmanRow()
    }

    @ViewBuilder
    private func voiceFlatItem(_ item: (isHeader: Bool, language: String, voice: AVSpeechSynthesisVoice?)) -> some View {
        if item.isHeader {
            Text(item.language)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
                .textCase(.uppercase)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 2, trailing: 16))
        } else if let voice = item.voice {
            VoiceRow(
                voice: voice,
                qualityLabel: qualityLabel(voice),
                isSelected: settings.voiceIdentifier == voice.identifier,
                onSelect: { settings.voiceIdentifier = voice.identifier },
                onPreview: {
                    previewSpeaker = Speaker(voiceIdentifier: voice.identifier)
                    previewSpeaker?.say("Ready, set, go!")
                }
            )
            .fitmanRow()
        }
    }

    private func openVoiceSettings() {
#if os(iOS)
        // canOpenURL always returns false for prefs: unless scheme is whitelisted,
        // so we attempt each URL and fall back on failure.
        let candidates = [
            "prefs:root=ACCESSIBILITY&path=VOICEOVER_TITLE/SPEECH_TITLE",
            "prefs:root=ACCESSIBILITY&path=SPEECH_TITLE",
            "prefs:root=ACCESSIBILITY",
        ]
        func tryNext(_ index: Int) {
            guard index < candidates.count,
                  let url = URL(string: candidates[index]) else { return }
            UIApplication.shared.open(url) { success in
                if !success { tryNext(index + 1) }
            }
        }
        tryNext(0)
#endif
    }
}

// MARK: - Voice row

private struct VoiceRow: View {
    var voice: AVSpeechSynthesisVoice
    var qualityLabel: String
    var isSelected: Bool
    var onSelect: () -> Void
    var onPreview: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(voice.name)
                    .font(.system(size: 15, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(.white)
                Text(qualityLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(qualityLabel == "Premium" ? Color(red: 1, green: 0.8, blue: 0.2) : .white.opacity(0.4))
            }
            Spacer()
            Button(action: onPreview) {
                Image(systemName: "play.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .padding(.leading, 8)

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(red: 0.0, green: 0.9, blue: 0.3))
                    .padding(.leading, 6)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
    }
}
