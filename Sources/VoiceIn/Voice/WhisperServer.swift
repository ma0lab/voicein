import Foundation

// Manages a persistent whisper-server process.
// The model is loaded once at startup; subsequent transcriptions hit the local
// HTTP endpoint and avoid the per-call model-load overhead (~1-2s saved).
@MainActor
final class WhisperServer {
    static let shared = WhisperServer()

    private static let port = 19737
    private static let base = URL(string: "http://127.0.0.1:\(port)")!

    private var process: Process?
    private let log = AppLog.voice
    private(set) var isReady = false
    private var currentModelPath = ""
    private(set) var currentLanguage = ""

    private init() {}

    // MARK: - Lifecycle

    func start(modelPath: String, language: String = "ja") async {
        guard !modelPath.isEmpty else { return }
        if process != nil && currentModelPath == modelPath && currentLanguage == language { return }
        stop()
        currentModelPath = modelPath
        currentLanguage = language
        isReady = false

        let binary = findBinary()
        guard FileManager.default.fileExists(atPath: binary) else {
            log.error("whisper-server not found at \(binary)")
            return
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        p.arguments = [
            "-m", modelPath,
            "-l", language,
            "-t", "8",
            "--port", "\(Self.port)",
            "--host", "127.0.0.1",
        ]
        p.standardOutput = FileHandle.nullDevice
        p.standardError  = FileHandle.nullDevice
        do {
            try p.run()
            process = p
            log.info("whisper-server starting on port \(Self.port)")
        } catch {
            log.error("whisper-server launch failed: \(error.localizedDescription)")
            return
        }

        await waitUntilReady()
    }

    func stop() {
        guard let p = process else { return }
        p.terminate()
        process = nil
        isReady = false
        currentModelPath = ""
        currentLanguage = ""
        log.info("whisper-server stopped")
    }

    // MARK: - Transcribe

    func transcribe(audioURL: URL, prompt: String?) async throws -> String {
        guard isReady else { throw TranscribeError.notReady }

        var audioData: Data
        do { audioData = try Data(contentsOf: audioURL) }
        catch { throw TranscribeError.audioRead(error) }

        let boundary = "VoiceInBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()

        func append(_ string: String) {
            if let d = string.data(using: .utf8) { body.append(d) }
        }

        // file field
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n")
        append("Content-Type: audio/wav\r\n\r\n")
        body.append(audioData)
        append("\r\n")

        // language
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"language\"\r\n\r\n")
        append("\(currentLanguage.isEmpty ? "ja" : currentLanguage)\r\n")

        // response format
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"response_format\"\r\n\r\n")
        append("json\r\n")

        // temperature
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"temperature\"\r\n\r\n")
        append("0\r\n")

        // initial prompt
        if let prompt, !prompt.isEmpty {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"initial_prompt\"\r\n\r\n")
            append("\(prompt)\r\n")
        }

        append("--\(boundary)--\r\n")

        var request = URLRequest(url: Self.base.appendingPathComponent("inference"))
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 30

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = json["text"] as? String else {
            throw TranscribeError.badResponse(String(data: data, encoding: .utf8) ?? "")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Private

    private func waitUntilReady(maxSeconds: Double = 30) async {
        let deadline = Date().addingTimeInterval(maxSeconds)
        while Date() < deadline {
            if await ping() {
                isReady = true
                log.info("whisper-server ready")
                return
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        log.error("whisper-server did not become ready in \(Int(maxSeconds))s")
    }

    private func ping() async -> Bool {
        var req = URLRequest(url: Self.base)
        req.timeoutInterval = 1.0
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse else { return false }
        return http.statusCode == 200
    }

    private func findBinary() -> String {
        WhisperBinary.resolve(names: ["whisper-server"])
    }

    enum TranscribeError: Error {
        case notReady
        case audioRead(Error)
        case badResponse(String)
    }
}

// Shared binary resolution so WhisperServer and VoiceInputService use the same search paths.
enum WhisperBinary {
    private static let prefixes = ["/opt/homebrew/bin", "/usr/local/bin"]

    static func resolve(names: [String], bundled: String? = nil) -> String {
        if let bundled,
           let p = Bundle.main.path(forResource: bundled, ofType: nil),
           FileManager.default.isExecutableFile(atPath: p) { return p }
        for name in names {
            for prefix in prefixes {
                let path = "\(prefix)/\(name)"
                if FileManager.default.fileExists(atPath: path) { return path }
            }
        }
        return "\(prefixes[0])/\(names[0])"
    }
}
