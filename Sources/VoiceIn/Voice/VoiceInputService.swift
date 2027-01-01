import Foundation
import AppKit
import AVFoundation
import ApplicationServices

enum ContinuousModeState {
    case inactive, active, stopping
}

@MainActor
final class VoiceInputService: ObservableObject {
    @Published var isRecording = false
    @Published var isTranscribing = false
    @Published var pendingText: String? = nil
    @Published var audioLevel: Float = 0
    @Published var errorMessage: String? = nil
    @Published var continuousModeState: ContinuousModeState = .inactive
    private var pendingIsStreaming = false

    func consumePendingStreaming() -> Bool {
        let v = pendingIsStreaming
        pendingIsStreaming = false
        return v
    }

    var modelPath: String = ""
    var language: String = "ja"
    var fillerRemovalEnabled = true
    var fillerWords: [String] = []
    var correctionEnabled = true
    var vocabulary: [VocabularyEntry] = []
    var handsFreeEnabled = false
    var handsFreeSilenceTimeout: TimeInterval = 1.5
    var replacementRulesEnabled = false
    var replacementRules: [ReplacementRule] = []

    private var axContext: String = ""
    private var silenceTicks = 0
    private var hasSpokeYet = false
    private static let handsFreeSilenceThreshold: Float = 0.15

    private let log = AppLog.voice
    private var audioRecorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var levelTimer: Timer?
    private var whisperProcess: Process?
    private var recordingStartTime: Date?

    nonisolated static let whisperDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("VoiceIn")
        return base.appendingPathComponent("Whisper")
    }()

    func startRecording() {
        guard !isRecording else { return }
        guard !modelPath.isEmpty else {
            log.error("startRecording: modelPath empty")
            showError("Whisper モデルが設定されていません")
            return
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voicein_recording_\(UUID().uuidString).wav")
        recordingURL = url

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            recorder.prepareToRecord()
            guard recorder.record() else {
                try? FileManager.default.removeItem(at: url)
                recordingURL = nil
                log.error("startRecording: mic unavailable")
                showError("マイクが利用できません")
                return
            }
            audioRecorder = recorder
            isRecording = true
            recordingStartTime = Date()
            silenceTicks = 0
            hasSpokeYet = false
            axContext = Self.fetchAXContext()
            log.debug("startRecording: OK axContext=\(axContext.count)chars")
            let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateAudioLevel() }
            }
            RunLoop.main.add(timer, forMode: .common)
            levelTimer = timer
        } catch {
            log.error("startRecording failed: \(error.localizedDescription)")
            showError("録音開始失敗: \(error.localizedDescription)")
        }
    }

    func stopRecording() async {
        guard isRecording else { return }
        levelTimer?.invalidate()
        levelTimer = nil
        audioRecorder?.stop()
        audioRecorder = nil
        let duration = recordingStartTime.map { Date().timeIntervalSince($0) } ?? 0
        recordingStartTime = nil
        isRecording = false
        audioLevel = 0

        guard let url = recordingURL else {
            log.error("stopRecording: no recordingURL")
            return
        }
        recordingURL = nil

        log.debug("stopRecording: duration=\(String(format: "%.2f", duration))s")
        guard duration >= 0.5 else {
            log.debug("stopRecording: too short (<0.5s), skip")
            try? FileManager.default.removeItem(at: url)
            rearmContinuousMode()
            return
        }
        let hasVoice = await Task.detached(priority: .userInitiated) { Self.hasVoiceContent(url: url) }.value
        guard hasVoice else {
            log.debug("stopRecording: no sustained voice detected, skip")
            try? FileManager.default.removeItem(at: url)
            rearmContinuousMode()
            return
        }

        await transcribe(audioURL: url)
    }

    func stopContinuousMode() async {
        guard continuousModeState == .active else { return }
        continuousModeState = .stopping
        if isRecording {
            await stopRecording()
        } else if !isTranscribing {
            continuousModeState = .inactive
        }
    }

    func cancelIfActive() {
        log.debug("cancelIfActive: recording=\(isRecording) transcribing=\(isTranscribing)")
        pendingText = nil
        continuousModeState = .inactive
        _ = consumePendingStreaming()
        if isRecording {
            levelTimer?.invalidate()
            levelTimer = nil
            audioRecorder?.stop()
            audioRecorder = nil
            isRecording = false
            audioLevel = 0
            recordingStartTime = nil
            silenceTicks = 0
            hasSpokeYet = false
            if let url = recordingURL {
                try? FileManager.default.removeItem(at: url)
                recordingURL = nil
            }
        }
        if isTranscribing {
            whisperProcess?.terminate()
            whisperProcess = nil
            isTranscribing = false
        }
    }

    private func updateAudioLevel() {
        audioRecorder?.updateMeters()
        let db = audioRecorder?.averagePower(forChannel: 0) ?? -160
        let level = max(0, min(1, (db + 50) / 50))
        if level != audioLevel { audioLevel = level }

        if handsFreeEnabled && isRecording {
            if level > Self.handsFreeSilenceThreshold {
                hasSpokeYet = true
                silenceTicks = 0
            } else if hasSpokeYet {
                silenceTicks += 1
                let elapsed = TimeInterval(silenceTicks) * 0.15
                if elapsed >= handsFreeSilenceTimeout {
                    hasSpokeYet = false
                    silenceTicks = 0
                    Task { await self.stopRecording() }
                }
            }
        }
    }

    // Runs off MainActor (called via Task.detached). Reads PCM16 16kHz mono WAV,
    // looks for the longest consecutive run of 20ms frames above the RMS threshold.
    // Transient pops produce runs of 2-3 frames; voiced speech produces 6+.
    nonisolated private static func hasVoiceContent(url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return true }
        let headerSize = 44
        guard data.count > headerSize + 640 else { return true }

        let pcm = data[headerSize...]
        let frameLen = 320               // 20ms × 16kHz = 320 samples
        let bytesPerFrame = frameLen * 2
        let totalFrames = pcm.count / bytesPerFrame
        let rmsThreshold: Float = 0.018  // ~-35dB
        let requiredRun = 6              // 6 × 20ms = 120ms continuous voicing

        var consecutive = 0
        var maxRun = 0

        for i in 0..<totalFrames {
            var sumSq: Float = 0
            let base = pcm.startIndex + i * bytesPerFrame
            for j in 0..<frameLen {
                let lo = pcm[base + j * 2]
                let hi = pcm[base + j * 2 + 1]
                let s = Int16(bitPattern: UInt16(lo) | (UInt16(hi) << 8))
                sumSq += Float(s) * Float(s)
            }
            let rms = sqrt(sumSq / Float(frameLen)) / 32768.0
            if rms > rmsThreshold {
                consecutive += 1
                if consecutive > maxRun { maxRun = consecutive }
            } else {
                consecutive = 0
            }
        }

        return maxRun >= requiredRun
    }

    private func transcribe(audioURL: URL) async {
        guard !modelPath.isEmpty else {
            log.error("transcribe: modelPath empty")
            return
        }
        isTranscribing = true

        let prompt = buildPrompt()
        let rawOut: String

        if WhisperServer.shared.isReady {
            log.info("transcribe: via server")
            do {
                rawOut = try await WhisperServer.shared.transcribe(audioURL: audioURL, prompt: prompt.isEmpty ? nil : prompt)
            } catch {
                log.error("transcribe: server error \(error.localizedDescription), falling back to CLI")
                rawOut = await transcribeCLI(audioURL: audioURL, prompt: prompt)
            }
        } else {
            let modelName = modelPath.split(separator: "/").last.map(String.init) ?? ""
            log.info("transcribe: via CLI model=\(modelName)")
            rawOut = await transcribeCLI(audioURL: audioURL, prompt: prompt)
        }

        log.info("transcribe: rawOut=\(rawOut.count)chars")
        guard isTranscribing else {
            log.debug("transcribe: cancelled mid-flight")
            try? FileManager.default.removeItem(at: audioURL)
            return
        }

        var filtered = filterNoise(rawOut)
        if fillerRemovalEnabled { filtered = filterFillers(filtered) }
        if replacementRulesEnabled { filtered = applyReplacements(filtered) }
        if correctionEnabled { filtered = VoiceCorrectionService.shared.apply(filtered) }
        try? FileManager.default.removeItem(at: audioURL)
        log.info("transcribe: filtered=\(filtered.count)chars")

        switch continuousModeState {
        case .active:
            if !filtered.isEmpty {
                pendingIsStreaming = true
                pendingText = appendSuffixIfNeeded(filtered, "、")
            }
            isTranscribing = false
            startRecording()
        case .stopping:
            if !filtered.isEmpty {
                pendingIsStreaming = true
                pendingText = appendSuffixIfNeeded(filtered, "。")
            }
            continuousModeState = .inactive
            isTranscribing = false
        case .inactive:
            guard !filtered.isEmpty else {
                log.debug("transcribe: filtered empty, no pendingText set")
                isTranscribing = false
                return
            }
            pendingText = filtered
            isTranscribing = false
        }
    }

    // Whisper の initial_prompt に渡す。先頭に句読点スタイルの例文を置くと
    // モデルが続きを同じスタイルで書こうとするため句読点が出やすくなる。
    private static let punctuationStylePrompt =
        "はい、そうですね。確認しました、ありがとうございます。どうぞよろしくお願いします。それで、どうなりましたか？"

    private func buildPrompt() -> String {
        var tokens: [String] = correctionEnabled
            ? VoiceCorrectionService.shared.vocabularyPrompt
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            : []
        tokens += vocabulary.map { $0.promptToken }
        var seen = Set<String>()
        let unique = tokens.filter { !$0.isEmpty && seen.insert($0).inserted }
        if !unique.isEmpty { log.debug("transcribe: prompt tokens=\(unique.count)") }
        let vocab = unique.joined(separator: ", ")
        let base = vocab.isEmpty
            ? Self.punctuationStylePrompt
            : "\(Self.punctuationStylePrompt) \(vocab)"
        let ctx = axContext
        axContext = ""
        return ctx.isEmpty ? base : "\(ctx) \(base)"
    }

    private func transcribeCLI(audioURL: URL, prompt: String) async -> String {
        var args: [String] = [
            "-m", modelPath,
            "-f", audioURL.path,
            "-l", language,
            "--no-timestamps",
            "-nt",
            "-t", "8",
            "-bs", "3",
        ]
        if !prompt.isEmpty { args += ["--prompt", prompt] }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: findWhisperBinary())
        process.arguments = args
        let outPipe = Pipe()
        process.standardOutput = outPipe
        // Redirect stderr to null: whisper-cli is chatty and an undrained Pipe can deadlock
        process.standardError  = FileHandle.nullDevice
        self.whisperProcess = process

        let out = await Task.detached(priority: .userInitiated) {
            do {
                try process.run()
                process.waitUntilExit()
                return String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            } catch {
                return ""
            }
        }.value

        self.whisperProcess = nil
        return out
    }

    private func rearmContinuousMode() {
        switch continuousModeState {
        case .active: startRecording()
        case .stopping: continuousModeState = .inactive
        case .inactive: break
        }
    }

    private static let terminators = Set<Character>(["。", "、", "？", "！", ".", ",", "?", "!"])

    private func appendSuffixIfNeeded(_ text: String, _ suffix: String) -> String {
        guard let last = text.last, !Self.terminators.contains(last) else { return text }
        return text + suffix
    }

    private func applyReplacements(_ text: String) -> String {
        replacementRules.filter { $0.isEnabled }.reduce(text) { acc, rule in
            guard !rule.pattern.isEmpty else { return acc }
            if rule.isRegex {
                return (try? acc.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: .regularExpression)) ?? acc
            } else {
                return acc.replacingOccurrences(of: rule.pattern, with: rule.replacement)
            }
        }
    }

    private func filterFillers(_ text: String) -> String {
        var result = text
        for word in fillerWords { result = result.replacingOccurrences(of: word, with: "") }
        return result.components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func filterNoise(_ text: String) -> String {
        var cleaned = text.replacingOccurrences(of: "\\([^)]+\\)", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "\\[[^\\]]+\\]", with: "", options: .regularExpression)
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func fetchAXContext() -> String {
        guard AXIsProcessTrusted() else { return "" }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focused = focusedRef, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return "" }
        let element = focused as! AXUIElement

        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success,
              let text = valueRef as? String, !text.isEmpty else { return "" }

        var rangeRef: CFTypeRef?
        let cursorPos: Int
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rv = rangeRef, CFGetTypeID(rv) == AXValueGetTypeID() {
            var cfRange = CFRange()
            AXValueGetValue(rv as! AXValue, .cfRange, &cfRange)
            cursorPos = min(cfRange.location, text.count)
        } else {
            cursorPos = text.count
        }

        guard cursorPos > 0 else { return "" }
        let chars = Array(text.unicodeScalars)
        let start = max(0, min(cursorPos, chars.count) - 150)
        let end = min(cursorPos, chars.count)
        return String(String.UnicodeScalarView(chars[start..<end]))
    }

    private func findWhisperBinary() -> String {
        WhisperBinary.resolve(names: ["whisper-cli", "whisper-cpp"], bundled: "whisper-cli")
    }

    private func showError(_ message: String) {
        errorMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if self.errorMessage == message { self.errorMessage = nil }
        }
    }
}
