import SwiftUI

struct SettingsView: View {
    @ObservedObject private var state = AppState.shared
    @State private var newVocabWord = ""
    @State private var newVocabReading = ""
    @State private var fillerWordsText = ""
    @State private var isEditingFillers = false

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("一般", systemImage: "gear") }

            vocabularyTab
                .tabItem { Label("語彙", systemImage: "text.book.closed") }

            historyTab
                .tabItem { Label("履歴", systemImage: "clock") }
        }
        .frame(width: 480, height: 420)
        .padding()
    }

    // MARK: - 一般タブ

    private var generalTab: some View {
        Form {
            Section("Whisper モデル") {
                HStack {
                    TextField("モデルファイルのパス", text: Binding(
                        get: { state.whisperModelPath },
                        set: { _ in }
                    ))
                    .disabled(true)

                    Button("選択...") {
                        selectModelFile()
                    }
                }
                Text("例: ~/Library/Application Support/VoiceIn/Whisper/ggml-base.bin")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("入力設定") {
                Picker("トリガーキー", selection: Binding(
                    get: { VoiceTriggerKey(rawValue: state.voiceTriggerKeyRaw) ?? .rightCommand },
                    set: { state.setVoiceTriggerKey($0) }
                )) {
                    ForEach(VoiceTriggerKey.allCases, id: \.self) { key in
                        Text(key.displayName).tag(key)
                    }
                }

                Toggle("フィラー除去", isOn: Binding(
                    get: { state.fillerRemovalEnabled },
                    set: { state.setFillerRemovalEnabled($0) }
                ))

                Toggle("自動補正（学習）", isOn: Binding(
                    get: { state.correctionEnabled },
                    set: { state.setCorrectionEnabled($0) }
                ))
            }

            Section("フィラー語") {
                if isEditingFillers {
                    TextEditor(text: $fillerWordsText)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: 80)
                    HStack {
                        Button("保存") {
                            let words = fillerWordsText
                                .components(separatedBy: "\n")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            state.setFillerWords(words)
                            isEditingFillers = false
                        }
                        Button("キャンセル") {
                            isEditingFillers = false
                        }
                    }
                } else {
                    Text(state.fillerWords.joined(separator: "  "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("編集") {
                        fillerWordsText = state.fillerWords.joined(separator: "\n")
                        isEditingFillers = true
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 語彙タブ

    private var vocabularyTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("whisper に渡すプロンプトトークンのリスト。固有名詞や認識精度を上げたい語を登録する。")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach(state.voiceVocabulary) { entry in
                    HStack {
                        Text(entry.word)
                        if !entry.reading.isEmpty {
                            Text("(\(entry.reading))")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .onDelete { indexSet in
                    var entries = state.voiceVocabulary
                    entries.remove(atOffsets: indexSet)
                    state.setVoiceVocabulary(entries)
                }
            }

            Divider()

            HStack(spacing: 8) {
                TextField("語", text: $newVocabWord)
                    .frame(width: 140)
                TextField("読み（省略可）", text: $newVocabReading)
                    .frame(width: 140)
                Button("追加") {
                    guard !newVocabWord.isEmpty else { return }
                    var entries = state.voiceVocabulary
                    entries.append(VocabularyEntry(word: newVocabWord, reading: newVocabReading))
                    state.setVoiceVocabulary(entries)
                    newVocabWord = ""
                    newVocabReading = ""
                }
                .disabled(newVocabWord.isEmpty)
            }
        }
        .padding()
    }

    // MARK: - 履歴タブ

    private var historyTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.voiceHistory.isEmpty {
                Spacer()
                Text("履歴はありません")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                List(state.voiceHistory, id: \.self) { entry in
                    HStack {
                        Text(entry)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            VoiceOverlayWindowController.shared.pasteText(entry)
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .buttonStyle(.borderless)
                        .help("クリップボードに貼り付け")
                    }
                }
            }
        }
        .padding()
    }

    // MARK: - Helpers

    private func selectModelFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.data]
        panel.title = "Whisper モデルファイルを選択"
        panel.message = "ggml-*.bin ファイルを選択してください"
        if panel.runModal() == .OK, let url = panel.url {
            state.setWhisperModelPath(url.path)
        }
    }
}
