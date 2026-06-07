import Foundation

@MainActor
final class VoiceInputCoordinator {
    static let shared = VoiceInputCoordinator()

    let service = VoiceInputService()
    private let pttMonitor = VoicePTTMonitor()
    private let log = AppLog.voice
    private var isRunning = false

    private init() {}

    func start() {
        guard !isRunning else { return }
        isRunning = true
        syncSettings()
        let state = AppState.shared
        log.info("coordinator start: triggerKey=\(state.voiceTriggerKeyRaw) model=\(state.whisperModelPath.isEmpty ? "(none)" : "set")")
        VoiceOverlayWindowController.shared.setup(service: service)
        pttMonitor.onStart = { [weak self] in self?.service.startRecording() }
        pttMonitor.onStop = { [weak self] in
            guard let self else { return }
            Task { await self.service.stopRecording() }
        }
        pttMonitor.start()
        if !state.whisperModelPath.isEmpty {
            Task { await WhisperServer.shared.start(modelPath: state.whisperModelPath) }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        log.info("coordinator stop")
        pttMonitor.stop()
        service.cancelIfActive()
        WhisperServer.shared.stop()
    }

    func syncSettings() {
        let state = AppState.shared
        let prevModel = service.modelPath
        service.modelPath             = state.whisperModelPath
        service.fillerRemovalEnabled  = state.fillerRemovalEnabled
        service.fillerWords           = state.fillerWords
        service.correctionEnabled     = state.correctionEnabled
        service.vocabulary             = state.voiceVocabulary
        pttMonitor.triggerKey = VoiceTriggerKey(rawValue: state.voiceTriggerKeyRaw) ?? .rightCommand
        log.debug("syncSettings: model=\(state.whisperModelPath.isEmpty ? "(none)" : "set") fillerRemoval=\(state.fillerRemovalEnabled) correction=\(state.correctionEnabled)")
        if !state.whisperModelPath.isEmpty && state.whisperModelPath != prevModel {
            Task { await WhisperServer.shared.start(modelPath: state.whisperModelPath) }
        }
    }
}
