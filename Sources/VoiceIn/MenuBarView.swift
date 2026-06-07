import SwiftUI

struct MenuBarView: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var service = VoiceInputCoordinator.shared.service
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // ステータス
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

            // 有効/無効トグル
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

            // 設定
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

            // 最近の入力履歴（最新3件）
            if !state.voiceHistory.isEmpty {
                Text("最近の入力")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)

                ForEach(state.voiceHistory.prefix(3), id: \.self) { entry in
                    Button {
                        VoiceOverlayWindowController.shared.pasteText(entry)
                    } label: {
                        Text(entry)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                }

                Divider()
            }

            // 終了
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
