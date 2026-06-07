import Foundation
import Combine

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var voiceInputEnabled: Bool
    @Published var whisperModelPath: String
    @Published var voiceTriggerKeyRaw: String
    @Published var fillerRemovalEnabled: Bool
    @Published var fillerWords: [String]
    @Published var correctionEnabled: Bool
    @Published var voiceVocabulary: [VocabularyEntry]
    @Published var voiceHandsFreeEnabled: Bool
    @Published var handsFreeSilenceTimeout: Double
    @Published var voiceInstantInsertEnabled: Bool
    @Published var appVocabularyProfiles: [AppVocabularyProfile]
    @Published private(set) var voiceHistory: [String] = []

    private enum Keys {
        static let voiceInputEnabled  = "voiceInputEnabled"
        static let whisperModelPath   = "whisperModelPath"
        static let voiceTriggerKeyRaw = "voiceTriggerKeyRaw"
        static let fillerRemovalEnabled = "fillerRemovalEnabled"
        static let fillerWords        = "fillerWords"
        static let correctionEnabled  = "correctionEnabled"
        static let voiceVocabulary    = "voiceVocabulary"
        static let voiceHandsFreeEnabled     = "voiceHandsFreeEnabled"
        static let handsFreeSilenceTimeout   = "handsFreeSilenceTimeout"
        static let voiceInstantInsertEnabled = "voiceInstantInsertEnabled"
        static let appVocabularyProfiles     = "appVocabularyProfiles"
    }

    static let defaultFillerWords = [
        "あー","あーあー","えー","えーと","えっと","うー","うーん","んー",
        "まあ","そのー","なんか","なんかー",
    ]

    private init() {
        self.voiceInputEnabled  = UserDefaults.standard.bool(forKey: Keys.voiceInputEnabled)
        self.whisperModelPath   = UserDefaults.standard.string(forKey: Keys.whisperModelPath) ?? ""
        self.voiceTriggerKeyRaw = UserDefaults.standard.string(forKey: Keys.voiceTriggerKeyRaw)
            ?? VoiceTriggerKey.rightCommand.rawValue
        self.fillerRemovalEnabled = UserDefaults.standard.object(forKey: Keys.fillerRemovalEnabled) as? Bool ?? true
        self.correctionEnabled    = UserDefaults.standard.object(forKey: Keys.correctionEnabled) as? Bool ?? true

        if let data = UserDefaults.standard.data(forKey: Keys.fillerWords),
           let words = try? JSONDecoder().decode([String].self, from: data) {
            self.fillerWords = words
        } else {
            self.fillerWords = AppState.defaultFillerWords
        }

        if let data = UserDefaults.standard.data(forKey: Keys.voiceVocabulary),
           let entries = try? JSONDecoder().decode([VocabularyEntry].self, from: data) {
            self.voiceVocabulary = entries
        } else {
            self.voiceVocabulary = []
        }

        self.voiceHandsFreeEnabled     = UserDefaults.standard.object(forKey: Keys.voiceHandsFreeEnabled) as? Bool ?? false
        self.handsFreeSilenceTimeout   = UserDefaults.standard.object(forKey: Keys.handsFreeSilenceTimeout) as? Double ?? 1.5
        self.voiceInstantInsertEnabled = UserDefaults.standard.object(forKey: Keys.voiceInstantInsertEnabled) as? Bool ?? false

        if let data = UserDefaults.standard.data(forKey: Keys.appVocabularyProfiles),
           let profiles = try? JSONDecoder().decode([AppVocabularyProfile].self, from: data) {
            self.appVocabularyProfiles = profiles
        } else {
            self.appVocabularyProfiles = []
        }
    }

    func appendVoiceHistory(_ text: String) {
        var h = voiceHistory
        h.insert(text, at: 0)
        if h.count > 50 { h = Array(h.prefix(50)) }
        voiceHistory = h
    }

    func setVoiceInputEnabled(_ value: Bool) {
        voiceInputEnabled = value
        UserDefaults.standard.set(value, forKey: Keys.voiceInputEnabled)
        if value {
            VoiceInputCoordinator.shared.start()
        } else {
            VoiceInputCoordinator.shared.stop()
        }
    }

    func setWhisperModelPath(_ value: String) {
        whisperModelPath = value
        UserDefaults.standard.set(value, forKey: Keys.whisperModelPath)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setVoiceTriggerKey(_ key: VoiceTriggerKey) {
        voiceTriggerKeyRaw = key.rawValue
        UserDefaults.standard.set(key.rawValue, forKey: Keys.voiceTriggerKeyRaw)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setFillerRemovalEnabled(_ value: Bool) {
        fillerRemovalEnabled = value
        UserDefaults.standard.set(value, forKey: Keys.fillerRemovalEnabled)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setFillerWords(_ words: [String]) {
        fillerWords = words
        if let data = try? JSONEncoder().encode(words) {
            UserDefaults.standard.set(data, forKey: Keys.fillerWords)
        }
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setCorrectionEnabled(_ value: Bool) {
        correctionEnabled = value
        UserDefaults.standard.set(value, forKey: Keys.correctionEnabled)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setVoiceVocabulary(_ entries: [VocabularyEntry]) {
        voiceVocabulary = entries
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Keys.voiceVocabulary)
        }
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setVoiceHandsFreeEnabled(_ value: Bool) {
        voiceHandsFreeEnabled = value
        UserDefaults.standard.set(value, forKey: Keys.voiceHandsFreeEnabled)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setHandsFreeSilenceTimeout(_ value: Double) {
        handsFreeSilenceTimeout = value
        UserDefaults.standard.set(value, forKey: Keys.handsFreeSilenceTimeout)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setVoiceInstantInsertEnabled(_ value: Bool) {
        voiceInstantInsertEnabled = value
        UserDefaults.standard.set(value, forKey: Keys.voiceInstantInsertEnabled)
        VoiceInputCoordinator.shared.syncSettings()
    }

    func setAppVocabularyProfiles(_ profiles: [AppVocabularyProfile]) {
        appVocabularyProfiles = profiles
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Keys.appVocabularyProfiles)
        }
        VoiceInputCoordinator.shared.syncSettings()
    }
}
