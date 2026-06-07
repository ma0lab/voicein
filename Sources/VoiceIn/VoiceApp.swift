import SwiftUI
import AppKit

@main
struct VoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
        } label: {
            MenuBarIconView()
        }
        .menuBarExtraStyle(.window)

        Window("設定", id: "settings") {
            SettingsView()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

// MARK: - メニューバーアイコン

private struct MenuBarIconView: View {
    @ObservedObject private var service = VoiceInputCoordinator.shared.service
    @ObservedObject private var state = AppState.shared

    var body: some View {
        Image(systemName: iconName)
            .symbolRenderingMode(.hierarchical)
    }

    private var iconName: String {
        if service.isRecording    { return "mic.fill" }
        if service.isTranscribing { return "waveform" }
        return state.voiceInputEnabled ? "mic" : "mic.slash"
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = AppLog.app

    func applicationDidFinishLaunching(_ notification: Notification) {
        log.info("VoiceIn launched")
        if AppState.shared.voiceInputEnabled {
            VoiceInputCoordinator.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        VoiceInputCoordinator.shared.stop()
        log.info("VoiceIn terminated")
    }
}
