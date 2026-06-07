import OSLog
import Foundation

struct AppLog {
    let category: String
    private let oslog: Logger

    init(_ category: String) {
        self.category = category
        self.oslog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.maolab.VoiceIn", category: category)
    }

    func debug(_ msg: @autoclosure () -> String) { emit(msg(), level: "D") }
    func info(_ msg: @autoclosure () -> String)  { emit(msg(), level: "I") }
    func error(_ msg: @autoclosure () -> String) { emit(msg(), level: "E") }

    private func emit(_ msg: String, level: String) {
        switch level {
        case "E": oslog.error("\(msg, privacy: .public)")
        case "I": oslog.info("\(msg, privacy: .public)")
        default:  oslog.debug("\(msg, privacy: .public)")
        }
        AppLog.appendToFile("[\(level)/\(category)] \(msg)")
    }

    private static let logURL = URL(fileURLWithPath: "/tmp/voicein.log")
    private static let queue = DispatchQueue(label: "com.maolab.VoiceIn.log", qos: .utility)
    nonisolated(unsafe) private static var fileHandle: FileHandle? = {
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        return try? FileHandle(forWritingTo: logURL)
    }()

    private static func appendToFile(_ msg: String) {
        var tv = timeval()
        gettimeofday(&tv, nil)
        var tm = tm()
        localtime_r(&tv.tv_sec, &tm)
        let ms = tv.tv_usec / 1000
        let ts = String(format: "%02d:%02d:%02d.%03d", tm.tm_hour, tm.tm_min, tm.tm_sec, ms)
        guard let data = "\(ts) \(msg)\n".data(using: .utf8) else { return }
        queue.async {
            if let fh = Self.fileHandle {
                fh.seekToEndOfFile()
                fh.write(data)
            }
        }
    }
}

extension AppLog {
    static let voice = AppLog("voice")
    static let app   = AppLog("app")
}
