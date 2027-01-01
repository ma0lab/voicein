import Foundation
import AppKit

@MainActor
final class VoiceInputCoordinator {
    static let shared = VoiceInputCoordinator()

    let service = VoiceInputService()
    private let pttMonitor = VoicePTTMonitor()
    private let log = AppLog.voice
    private var isRunning = false
    private var appSwitchObserver: NSObjectProtocol?

    private init() {}

    func start() {
        guard !isRunning else { return }
        isRunning = true
        syncSettings()
        let state = AppState.shared
        log.info("coordinator start: triggerKey=\(state.voiceTriggerKeyRaw) model=\(state.whisperModelPath.isEmpty ? "(none)" : "set")")
        VoiceOverlayWindowController.shared.setup(service: service)
        pttMonitor.onStart = { [weak self] in
            guard let self else { return }
            let state = AppState.shared
            self.service.startRecording()
            if state.continuousModeEnabled && state.voiceHandsFreeEnabled {
                self.service.continuousModeState = .active
            }
        }
        pttMonitor.onStop = { [weak self] in
            guard let self else { return }
            if self.service.continuousModeState == .active {
                Task { await self.service.stopContinuousMode() }
            } else {
                Task { await self.service.stopRecording() }
            }
        }
        pttMonitor.isRecordingProvider = { [weak self] in self?.service.isRecording ?? false }
        pttMonitor.start()
        if !state.whisperModelPath.isEmpty {
            Task { await WhisperServer.shared.start(modelPath: state.whisperModelPath, language: state.whisperLanguage) }
        }
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updateVocabularyForActiveApp() } }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        log.info("coordinator stop")
        pttMonitor.stop()
        service.cancelIfActive()
        WhisperServer.shared.stop()
        if let obs = appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appSwitchObserver = nil
        }
    }

    func syncSettings() {
        let state = AppState.shared
        let prevModel = service.modelPath
        let prevLanguage = WhisperServer.shared.currentLanguage
        service.modelPath                = state.whisperModelPath
        service.language                 = state.whisperLanguage
        service.fillerRemovalEnabled     = state.fillerRemovalEnabled
        service.fillerWords              = state.fillerWords
        service.correctionEnabled        = state.correctionEnabled
        service.handsFreeEnabled         = state.voiceHandsFreeEnabled
        service.handsFreeSilenceTimeout  = state.handsFreeSilenceTimeout
        service.replacementRulesEnabled  = state.replacementRulesEnabled
        service.replacementRules         = state.replacementRules
        pttMonitor.triggerKey            = VoiceTriggerKey(rawValue: state.voiceTriggerKeyRaw) ?? .rightCommand
        pttMonitor.handsFreeEnabled      = state.voiceHandsFreeEnabled
        updateVocabularyForActiveApp()
        log.debug("syncSettings: model=\(state.whisperModelPath.isEmpty ? "(none)" : "set") lang=\(state.whisperLanguage) fillerRemoval=\(state.fillerRemovalEnabled) correction=\(state.correctionEnabled) handsFree=\(state.voiceHandsFreeEnabled)")
        if !state.whisperModelPath.isEmpty &&
           (state.whisperModelPath != prevModel || state.whisperLanguage != prevLanguage) {
            Task { await WhisperServer.shared.start(modelPath: state.whisperModelPath, language: state.whisperLanguage) }
        }
    }

    private func updateVocabularyForActiveApp() {
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let state = AppState.shared
        let extra = state.appVocabularyProfiles.first { $0.bundleID == bundleID }?.vocabulary ?? []
        service.vocabulary = state.voiceVocabulary + extra
    }
}
