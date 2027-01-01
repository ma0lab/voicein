import SwiftUI

// MARK: - 録音・変換中インジケーター

struct VoiceIndicatorView: View {
    let isRecording: Bool
    let isTranscribing: Bool
    let audioLevel: Float
    var errorMessage: String? = nil
    var continuousActive: Bool = false

    @State private var dotScale: CGFloat = 1
    @State private var bounce: [CGFloat] = [0, 0, 0]
    @State private var bounceTimer: Timer? = nil

    var body: some View {
        ZStack {
            if let error = errorMessage {
                errorPill(error)
            } else if isRecording {
                recordingPill
            } else if isTranscribing {
                transcribingPill
            }
        }
        .onDisappear { bounceTimer?.invalidate() }
        .onChange(of: isTranscribing) { _, v in
            if v { startBounce() } else { bounceTimer?.invalidate(); bounceTimer = nil }
        }
    }

    // MARK: - Recording pill

    private var recordingPill: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(.red.opacity(0.25))
                    .frame(width: 22, height: 22)
                    .scaleEffect(dotScale)
                    .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: dotScale)
                Circle()
                    .fill(.red)
                    .frame(width: 9, height: 9)
            }
            .onAppear { dotScale = 1.6 }

            if continuousActive {
                continuousLabel
            } else {
                waveformBars
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(pill)
    }

    private var continuousLabel: some View {
        Text("連続録音中")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .frame(minWidth: 70, alignment: .leading)
    }

    // MARK: - Transcribing pill

    private var transcribingPill: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(.white.opacity(0.85))
                        .frame(width: 6, height: 6)
                        .offset(y: bounce[i])
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(pill)
    }

    // MARK: - Error pill

    private func errorPill(_ msg: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.yellow)
            Text(msg)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(pill)
    }

    // MARK: - Waveform bars

    private var waveformBars: some View {
        HStack(spacing: 3) {
            ForEach(0..<12, id: \.self) { i in
                Capsule()
                    .fill(barColor(i))
                    .frame(width: 3, height: barHeight(i))
                    .animation(.easeOut(duration: 0.08), value: audioLevel)
            }
        }
        .frame(height: 24)
    }

    private func barColor(_ i: Int) -> Color {
        let ratio = Float(i) / 12
        return ratio < audioLevel
            ? Color(red: 1, green: 0.35 + Double(ratio) * 0.2, blue: 0.35)
            : .white.opacity(0.2)
    }

    private func barHeight(_ i: Int) -> CGFloat {
        let center = 5.5
        let dist = abs(Double(i) - center) / center
        let envelope = 1 - dist * 0.5
        let dynamic = CGFloat(audioLevel) * 20 * envelope
        return max(3, dynamic + 4)
    }

    // MARK: - Helpers

    private var pill: some View {
        Capsule()
            .fill(.black.opacity(0.72))
            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.5), radius: 20, x: 0, y: 6)
    }

    private func startBounce() {
        bounceTimer?.invalidate()
        var phase = 0
        bounceTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in
            for i in 0..<3 {
                let t = Double(phase) / 30.0 * .pi * 2 + Double(i) * .pi * 2 / 3
                bounce[i] = CGFloat(sin(t) * 4)
            }
            phase += 1
        }
    }
}

// MARK: - テキスト確認・編集パネル

struct VoiceConfirmView: View {
    @Binding var editingText: String
    let originalText: String
    let onConfirm: (String) -> Void
    let onCancel: () -> Void

    @FocusState private var isFocused: Bool
    private var isEdited: Bool { editingText != originalText }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().background(.white.opacity(0.08))
            editor
            Divider().background(.white.opacity(0.08))
            footer
        }
        .frame(width: 540)
        .background(panelBackground)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { isFocused = true }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(red: 0.5, green: 0.3, blue: 1), Color(red: 0.3, green: 0.2, blue: 0.8)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .frame(width: 34, height: 34)
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("音声入力")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Text("編集して確定、またはそのまま挿入")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }

            Spacer()

            Button { onCancel() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 16)
    }

    // MARK: - Editor

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if editingText.isEmpty {
                Text("テキストを入力…")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.2))
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
            }
            TextEditor(text: $editingText)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .scrollContentBackground(.hidden)
                .background(.clear)
                .focused($isFocused)
                .frame(minHeight: 64, maxHeight: 160)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            confirmButton
            cancelButton
            Spacer()
            keyHints
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var confirmButton: some View {
        Button { onConfirm(editingText) } label: {
            HStack(spacing: 6) {
                Image(systemName: isEdited ? "pencil.and.sparkles" : "checkmark")
                    .font(.system(size: 11, weight: .bold))
                Text(isEdited ? "編集して確定" : "確定")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.5, green: 0.3, blue: 1), Color(red: 0.35, green: 0.2, blue: 0.85)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 9)
            )
            .shadow(color: Color(red: 0.4, green: 0.2, blue: 0.9).opacity(0.5), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }

    private var cancelButton: some View {
        Button { onCancel() } label: {
            Text("キャンセル")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.35))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private var keyHints: some View {
        HStack(spacing: 10) {
            KeyHintTag(key: "⌘↩", label: "確定")
            KeyHintTag(key: "Esc", label: "取消")
        }
    }

    // MARK: - Background

    private var panelBackground: some View {
        RoundedRectangle(cornerRadius: 22)
            .fill(.black.opacity(0.7))
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .fill(.ultraThinMaterial.opacity(0.15))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.18), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.55), radius: 40, x: 0, y: 16)
    }
}

// MARK: - Key hint tag

private struct KeyHintTag: View {
    let key: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.25))
        }
    }
}
