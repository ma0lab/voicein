import SwiftUI

struct MenuBarView: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var service = VoiceInputCoordinator.shared.service
    @Environment(\.openWindow) private var openWindow
    @State private var isAXTrusted = AXIsProcessTrusted()
    private let axTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: statusIcon)
                    .foregroundStyle(statusColor)
                Text(statusLabel)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)

            Divider()

            if !isAXTrusted {
                Button {
                    openAccessibilitySetup()
                } label: {
                    Label("アクセシビリティを許可...", systemImage: "exclamationmark.shield")
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)

                Divider()
            }

            Toggle(isOn: Binding(
                get: { state.voiceInputEnabled },
                set: { state.setVoiceInputEnabled($0) }
            )) {
                Label("音声入力を有効にする", systemImage: "mic")
            }
            .toggleStyle(.checkbox)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider()

            Button {
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("設定...", systemImage: "gear")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider()

            Button {
                NSApp.terminate(nil)
            } label: {
                Label("VoiceIn を終了", systemImage: "power")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .padding(.bottom, 6)
        }
        .frame(width: 240)
        .onAppear { isAXTrusted = AXIsProcessTrusted() }
        .onReceive(axTimer) { _ in isAXTrusted = AXIsProcessTrusted() }
    }

    private var statusIcon: String {
        if service.isRecording    { return "mic.fill" }
        if service.isTranscribing { return "waveform" }
        return state.voiceInputEnabled ? "mic" : "mic.slash"
    }

    private var statusColor: Color {
        if service.isRecording    { return .red }
        if service.isTranscribing { return .orange }
        return state.voiceInputEnabled ? .green : .secondary
    }

    private var statusLabel: String {
        if service.isRecording    { return "録音中..." }
        if service.isTranscribing { return "変換中..." }
        return state.voiceInputEnabled ? "待機中" : "無効"
    }
}
