import SwiftUI
import ApplicationServices

// MARK: - モデルダウンロードマネージャー

@MainActor
final class ModelDownloadManager: NSObject, ObservableObject {
    static let shared = ModelDownloadManager()

    enum State {
        case idle
        case downloading(progress: Double)
        case done
        case failed(String)
    }

    @Published var state: State = .idle

    private static let modelURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin")!
    nonisolated private static let destURL: URL =
        VoiceInputService.whisperDirectory.appendingPathComponent("ggml-small.bin")

    private var task: URLSessionDownloadTask?
    private var session: URLSession?

    private override init() {}

    var isModelInstalled: Bool {
        FileManager.default.fileExists(atPath: Self.destURL.path)
    }

    var destPath: String { Self.destURL.path }

    func download() {
        guard task == nil else { return }
        state = .downloading(progress: 0)

        let s = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        session = s
        let t = s.downloadTask(with: Self.modelURL)
        task = t
        t.resume()
    }

    func cancel() {
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
        state = .idle
    }

    private func finishSession() {
        session?.finishTasksAndInvalidate()
        session = nil
        task = nil
    }
}

extension ModelDownloadManager: URLSessionDownloadDelegate, @unchecked Sendable {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                     didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                     totalBytesExpectedToWrite: Int64) {
        let pct = totalBytesExpectedToWrite > 0
            ? Int(totalBytesWritten * 100 / totalBytesExpectedToWrite)
            : 0
        Task { @MainActor in
            if case let .downloading(p) = self.state, Int(p * 100) == pct { return }
            self.state = .downloading(progress: Double(pct) / 100)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                     didFinishDownloadingTo location: URL) {
        let dest = ModelDownloadManager.destURL
        do {
            let dir = dest.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: location, to: dest)
            Task { @MainActor in
                self.finishSession()
                self.state = .done
                AppState.shared.setWhisperModelPath(dest.path)
            }
        } catch {
            Task { @MainActor in
                self.finishSession()
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                     didCompleteWithError error: Error?) {
        guard let error else { return }
        let msg = error.localizedDescription
        Task { @MainActor in
            self.finishSession()
            self.state = .failed(msg)
        }
    }
}

// MARK: - 設定画面

struct SettingsView: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var downloader = ModelDownloadManager.shared
    @State private var newVocabWord = ""
    @State private var newVocabReading = ""
    @State private var fillerWordsText = ""
    @State private var isEditingFillers = false
    @State private var isAXTrusted = AXIsProcessTrusted()
    private let axTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
    @State private var showingAddProfile = false
    @State private var editingProfile: AppVocabularyProfile? = nil
    @State private var newRulePattern = ""
    @State private var newRuleReplacement = ""
    @State private var newRuleIsRegex = false

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("一般", systemImage: "gear") }

            vocabularyTab
                .tabItem { Label("語彙", systemImage: "text.book.closed") }

            replacementTab
                .tabItem { Label("変換", systemImage: "arrow.left.arrow.right") }

            historyTab
                .tabItem { Label("履歴", systemImage: "clock") }
        }
        .frame(width: 480, height: 500)
        .padding()
        .onAppear { isAXTrusted = AXIsProcessTrusted() }
        .onReceive(axTimer) { _ in isAXTrusted = AXIsProcessTrusted() }
        .safeAreaInset(edge: .bottom) {
            axBanner
        }
    }

    @ViewBuilder
    private var axBanner: some View {
        if isAXTrusted {
            bannerRow(icon: "checkmark.shield.fill", tint: .green,
                      title: "アクセシビリティ権限が付与されています",
                      subtitle: "テキスト挿入が有効です")
        } else {
            bannerRow(icon: "exclamationmark.shield", tint: .orange,
                      title: "アクセシビリティ権限が必要です",
                      subtitle: "システム設定を開いて VoiceIn.app をドラッグして追加してください") {
                HStack(spacing: 8) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    } label: {
                        Label("アプリを表示", systemImage: "arrow.right.circle")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        openAccessibilitySetup()
                    } label: {
                        Label("システム設定を開く", systemImage: "gear")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }

    private func bannerRow(
        icon: String, tint: Color, title: String, subtitle: String,
        @ViewBuilder footer: () -> some View = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.bold())
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            footer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(tint.opacity(0.12))
    }

    // MARK: - 一般タブ

    private var generalTab: some View {
        Form {
            Section("Whisper モデル") {
                if state.whisperModelPath.isEmpty {
                    modelDownloadArea
                } else {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(URL(fileURLWithPath: state.whisperModelPath).lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("変更") { selectModelFile() }
                    }
                }
            }

            Section("入力設定") {
                Picker("言語", selection: Binding(
                    get: { state.whisperLanguage },
                    set: { state.setWhisperLanguage($0) }
                )) {
                    Text("日本語").tag("ja")
                    Text("English").tag("en")
                    Text("中文").tag("zh")
                    Text("한국어").tag("ko")
                    Text("Français").tag("fr")
                    Text("Deutsch").tag("de")
                    Text("Español").tag("es")
                    Text("自動検出").tag("auto")
                }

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

                Toggle("ハンズフリーモード", isOn: Binding(
                    get: { state.voiceHandsFreeEnabled },
                    set: { state.setVoiceHandsFreeEnabled($0) }
                ))

                if state.voiceHandsFreeEnabled {
                    HStack {
                        Text("無音停止まで")
                        Slider(value: Binding(
                            get: { state.handsFreeSilenceTimeout },
                            set: { state.setHandsFreeSilenceTimeout($0) }
                        ), in: 0.5...3.0, step: 0.1)
                        Text(String(format: "%.1fs", state.handsFreeSilenceTimeout))
                            .monospacedDigit()
                            .frame(width: 40)
                    }
                }

                Toggle("即時挿入（確認パネルをスキップ）", isOn: Binding(
                    get: { state.voiceInstantInsertEnabled },
                    set: { state.setVoiceInstantInsertEnabled($0) }
                ))

                Toggle("連続転写モード", isOn: Binding(
                    get: { state.continuousModeEnabled },
                    set: { state.setContinuousModeEnabled($0) }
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
                        Button("キャンセル") { isEditingFillers = false }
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

    // MARK: - モデルダウンロードエリア

    @ViewBuilder
    private var modelDownloadArea: some View {
        switch downloader.state {
        case .idle:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.secondary)
                    Text("ggml-small（約488MB）をダウンロード")
                        .font(.subheadline)
                }
                HStack {
                    Button("ダウンロード") {
                        downloader.download()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("ファイルを選択...") { selectModelFile() }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 4)

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("ダウンロード中...")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int(progress * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                Button("キャンセル") { downloader.cancel() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.vertical, 4)

        case .done:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("ダウンロード完了")
                    .font(.subheadline)
            }

        case .failed(let msg):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Text("失敗: \(msg)")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
                Button("再試行") { downloader.download() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 語彙タブ

    private var vocabularyTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("whisper に渡すプロンプトトークンのリスト。固有名詞や認識精度を上げたい語を登録する。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding([.horizontal, .top])
                .padding(.bottom, 6)

            List {
                ForEach(state.voiceVocabulary) { entry in
                    HStack {
                        Text(entry.word)
                        if !entry.reading.isEmpty {
                            Text("(\(entry.reading))").foregroundStyle(.secondary)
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
            .frame(height: 120)

            HStack(spacing: 8) {
                TextField("語", text: $newVocabWord).frame(width: 140)
                TextField("読み（省略可）", text: $newVocabReading).frame(width: 140)
                Button("追加") {
                    guard !newVocabWord.isEmpty else { return }
                    var entries = state.voiceVocabulary
                    entries.append(VocabularyEntry(word: newVocabWord, reading: newVocabReading))
                    state.setVoiceVocabulary(entries)
                    newVocabWord = ""; newVocabReading = ""
                }
                .disabled(newVocabWord.isEmpty)
            }
            .padding([.horizontal, .bottom])
            .padding(.top, 8)

            Divider()

            HStack {
                Text("アプリ別語彙")
                    .font(.headline)
                Spacer()
                Button { showingAddProfile = true } label: {
                    Label("追加", systemImage: "plus")
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal)
            .padding(.top, 8)

            List {
                ForEach(state.appVocabularyProfiles) { profile in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.appName)
                            Text("\(profile.vocabulary.count)語")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { editingProfile = profile } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onDelete { indexSet in
                    var profiles = state.appVocabularyProfiles
                    profiles.remove(atOffsets: indexSet)
                    state.setAppVocabularyProfiles(profiles)
                }
            }
        }
        .sheet(isPresented: $showingAddProfile) { AddProfileSheetView() }
        .sheet(item: $editingProfile) { profile in
            EditProfileSheetView(profile: profile) { updated in
                var profiles = state.appVocabularyProfiles
                if let idx = profiles.firstIndex(where: { $0.id == updated.id }) {
                    profiles[idx] = updated
                    state.setAppVocabularyProfiles(profiles)
                }
            }
        }
    }

    // MARK: - 変換タブ

    private var replacementTab: some View {
        Form {
            Section {
                Toggle("変換ルールを有効化", isOn: Binding(
                    get: { state.replacementRulesEnabled },
                    set: { state.setReplacementRulesEnabled($0) }
                ))
            } footer: {
                Text("転写後のテキストにパターンを適用して置換します")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if state.replacementRulesEnabled {
                Section("ルール") {
                    ForEach(state.replacementRules) { rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(rule.pattern)
                                        .lineLimit(1)
                                    if rule.isRegex {
                                        Text("正規表現")
                                            .font(.caption2)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(.blue.opacity(0.2), in: RoundedRectangle(cornerRadius: 3))
                                    }
                                }
                                Text("→ \(rule.replacement)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .opacity(rule.isEnabled ? 1 : 0.4)
                    }
                    .onDelete { indexSet in
                        var rules = state.replacementRules
                        rules.remove(atOffsets: indexSet)
                        state.setReplacementRules(rules)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField("パターン", text: $newRulePattern)
                            TextField("置換後", text: $newRuleReplacement)
                        }
                        HStack {
                            Toggle("正規表現", isOn: $newRuleIsRegex)
                                .toggleStyle(.checkbox)
                            Spacer()
                            Button("追加") {
                                guard !newRulePattern.isEmpty else { return }
                                var rules = state.replacementRules
                                rules.append(ReplacementRule(
                                    pattern: newRulePattern,
                                    replacement: newRuleReplacement,
                                    isRegex: newRuleIsRegex
                                ))
                                state.setReplacementRules(rules)
                                newRulePattern = ""; newRuleReplacement = ""; newRuleIsRegex = false
                            }
                            .disabled(newRulePattern.isEmpty)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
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

// MARK: - アプリ追加シート

private struct AddProfileSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [(bundleID: String, name: String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("アプリを選択").font(.headline)
            List(apps, id: \.bundleID) { app in
                Button {
                    let existing = AppState.shared.appVocabularyProfiles
                    if !existing.contains(where: { $0.bundleID == app.bundleID }) {
                        var profiles = existing
                        profiles.append(AppVocabularyProfile(bundleID: app.bundleID, appName: app.name, vocabulary: []))
                        AppState.shared.setAppVocabularyProfiles(profiles)
                    }
                    dismiss()
                } label: {
                    Text(app.name).foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            }
            Button("キャンセル") { dismiss() }
                .buttonStyle(.bordered)
        }
        .frame(width: 300, height: 320)
        .padding()
        .onAppear { loadApps() }
    }

    private func loadApps() {
        apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (bundleID: String, name: String)? in
                guard let bid = app.bundleIdentifier, let name = app.localizedName else { return nil }
                return (bid, name)
            }
            .sorted { $0.name < $1.name }
    }
}

// MARK: - プロファイル語彙編集シート

private struct EditProfileSheetView: View {
    let profile: AppVocabularyProfile
    let onSave: (AppVocabularyProfile) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var vocabulary: [VocabularyEntry]
    @State private var newWord = ""
    @State private var newReading = ""

    init(profile: AppVocabularyProfile, onSave: @escaping (AppVocabularyProfile) -> Void) {
        self.profile = profile
        self.onSave = onSave
        _vocabulary = State(initialValue: profile.vocabulary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(profile.appName) の語彙").font(.headline)
            List {
                ForEach(vocabulary) { entry in
                    HStack {
                        Text(entry.word)
                        if !entry.reading.isEmpty {
                            Text("(\(entry.reading))").foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .onDelete { vocabulary.remove(atOffsets: $0) }
            }
            HStack(spacing: 8) {
                TextField("語", text: $newWord).frame(width: 140)
                TextField("読み（省略可）", text: $newReading).frame(width: 140)
                Button("追加") {
                    guard !newWord.isEmpty else { return }
                    vocabulary.append(VocabularyEntry(word: newWord, reading: newReading))
                    newWord = ""; newReading = ""
                }
                .disabled(newWord.isEmpty)
            }
            HStack {
                Spacer()
                Button("キャンセル") { dismiss() }
                Button("保存") {
                    var updated = profile
                    updated.vocabulary = vocabulary
                    onSave(updated)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(width: 400, height: 340)
        .padding()
    }
}
