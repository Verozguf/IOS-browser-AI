import SwiftUI
import UIKit

struct SettingsSheetView: View {
    @ObservedObject var aiSettings: AISettingsStore
    let chatMemoryCount: Int
    let onClearChatMemory: () -> Void
    let onClearCache: (@escaping () -> Void) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var audioSpeaker = WhisperAudioSpeaker.shared
    @State private var revealKey = false
    @State private var showClearAlert = false
    @State private var cacheCleared = false
    @State private var memoryCleared = false
    @State private var testResult: ConnectionTestResult = .idle
    @State private var activeTestID = UUID()
    @State private var activeTestTask: URLSessionDataTask?

    @State private var newSiteTitle = ""
    @State private var newSiteURL = ""
    @State private var showAddSiteForm = false
    @State private var showProviderOrder = false
    @State private var isAISettingsUnlocked = false
    @State private var versionTapCount = 0
    @State private var lastVersionTapAt: TimeInterval = 0

    private var showFullSettings: Bool {
        !aiSettings.hideAISettingsEnabled || isAISettingsUnlocked
    }

    private var provider: AIProvider {
        aiSettings.selectedProvider
    }

    private var currentKey: String {
        aiSettings.apiKey(for: provider)
    }

    private var currentModel: String {
        aiSettings.rawModelID(for: provider)
    }

    private var hasCustomPrompt: Bool {
        !aiSettings.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var candidateNewBookmark: BookmarkSite? {
        guard let site = BookmarkSite.custom(title: newSiteTitle, urlString: newSiteURL) else {
            return nil
        }
        let key = BookmarkSite.normalizedURLKey(site.urlString)
        let alreadyExists = aiSettings.bookmarks.contains {
            BookmarkSite.normalizedURLKey($0.urlString) == key
        }
        return alreadyExists ? nil : site
    }

    private var availableTemplates: [BookmarkSite] {
        BookmarkSite.suggestedTemplates.filter { template in
            let templateKey = BookmarkSite.normalizedURLKey(template.urlString)
            return !aiSettings.bookmarks.contains {
                BookmarkSite.normalizedURLKey($0.urlString) == templateKey
            }
        }
    }

    var body: some View {
        NavigationView {
            Form {
                if showFullSettings {
                    workModeSection
                    providerSelectorSection
                    connectionSection
                    modelSection
                    promptAndAppearanceSection
                    immersiveWhisperSection
                    browserAndDisplaySection
                } else {
                    neutralBrowserSection
                }
                versionSection
            }
            .onAppear {
                audioSpeaker.refreshAudioRoute()
            }
            .onChange(of: aiSettings.hideAISettingsEnabled) { enabled in
                if enabled {
                    isAISettingsUnlocked = true
                }
            }
            .navigationTitle("Налаштування")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        dismiss()
                    }
                }
            }
            .alert("Очистити дані сайтів?", isPresented: $showClearAlert) {
                Button("Скасувати", role: .cancel) {}
                Button("Очистити", role: .destructive) {
                    onClearCache {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            cacheCleared = true
                        }
                        Haptics.success()
                    }
                }
            } message: {
                Text("Буде видалено кеш, cookies та збережені сесії входу на сайтах.")
            }
        }
        .navigationViewStyle(.stack)
        .onDisappear {
            cancelConnectionTest()
        }
        .onChange(of: currentKey) { _ in
            if testResult != .idle { cancelConnectionTest() }
        }
        .onChange(of: currentModel) { _ in
            if testResult != .idle { cancelConnectionTest() }
        }
        .onChange(of: aiSettings.customEndpoint) { _ in
            if testResult != .idle { cancelConnectionTest() }
        }
    }

    // MARK: - Work Mode (At Home / In Class)

    private var workModeSection: some View {
        Section(
            header: Text("Режим роботи"),
            footer: Text("У режимі «На уроці» верхня й нижня панелі лишаються як у звичайного браузера, але без жодної кнопки ШІ. Кнопка ⤢ або тап 2 пальцями додатково ховають самі панелі.")
        ) {
            Picker("Режим роботи", selection: $aiSettings.workMode) {
                ForEach(AppWorkMode.allCases) { mode in
                    Text(mode.segmentedTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: aiSettings.workMode) { _ in
                Haptics.selection()
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: aiSettings.workMode.iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(aiSettings.workMode == .inClass ? .orange : .green)
                    .padding(.top, 2)
                Text(aiSettings.workMode.description)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Provider Selector

    private var providerSelectorSection: some View {
        Section(
            header: Text("Провайдер ШІ"),
            footer: Text("Підказка: свайпайте вліво або вправо по кнопці ШІ на нижній панелі (або утримуйте її), щоб миттєво перемикати провайдерів.")
        ) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(aiSettings.orderedProviders) { item in
                            providerChip(for: item) {
                                cancelConnectionTest()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    aiSettings.selectedProvider = item
                                    proxy.scrollTo(item, anchor: .center)
                                }
                            }
                            .id(item)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: aiSettings.orderedProviders)
                .onAppear {
                    proxy.scrollTo(provider, anchor: .center)
                }
            }

            Toggle(isOn: $aiSettings.autoFallbackEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Авто-резервний ШІ")
                        .font(.system(size: 15, weight: .medium))
                    Text(fallbackSubtitle)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }

            Button(action: {
                Haptics.light()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    showProviderOrder.toggle()
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Порядок ШІ (свайп і резерв)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                        Text("Змініть позиції для свайпу на кнопці ШІ та пріоритету резерву")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(showProviderOrder ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showProviderOrder {
                VStack(spacing: 6) {
                    ForEach(Array(aiSettings.orderedProviders.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundColor(.secondary)
                                .frame(width: 16, alignment: .center)

                            Image(systemName: item.iconName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 24, height: 24)
                                .background(item.accentColor)
                                .clipShape(Circle())

                            Text(item.displayName)
                                .font(.system(size: 13.5, weight: item == provider ? .semibold : .medium))
                                .foregroundColor(.primary)

                            if aiSettings.isConfigured(provider: item) {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 6, height: 6)
                            }

                            Spacer(minLength: 4)

                            Button(action: {
                                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                    if aiSettings.moveProvider(item, by: -1) {
                                        Haptics.selection()
                                    }
                                }
                            }) {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(index == 0 ? .secondary.opacity(0.3) : .primary)
                                    .frame(width: 28, height: 26)
                                    .background(Color(uiColor: .secondarySystemFill))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .accessibilityLabel("Підняти \(item.displayName)")

                            Button(action: {
                                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                    if aiSettings.moveProvider(item, by: 1) {
                                        Haptics.selection()
                                    }
                                }
                            }) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(index == aiSettings.orderedProviders.count - 1 ? .secondary.opacity(0.3) : .primary)
                                    .frame(width: 28, height: 26)
                                    .background(Color(uiColor: .secondarySystemFill))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == aiSettings.orderedProviders.count - 1)
                            .accessibilityLabel("Опустити \(item.displayName)")
                        }
                        .padding(.vertical, 2)
                    }

                    if !aiSettings.isDefaultProviderOrder {
                        HStack {
                            Spacer()
                            Button("Скинути порядок") {
                                Haptics.light()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                    aiSettings.resetProviderOrder()
                                }
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .buttonStyle(.borderless)
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.vertical, 4)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }

    private var fallbackSubtitle: String {
        let count = aiSettings.configuredFallbackCount
        if provider == .gemini {
            if count == 0 {
                return "При 503 / high demand або ліміті 429 сам повторить запит і перемкнеться на резервні моделі Gemini (3.8 / 3.6 / 3.5 Lite)."
            }
            return "Резервні моделі Gemini + ще \(count) провайдер(и). Сам обходить 503 та ліміти 429."
        }
        if count == 0 {
            return "Додайте ще один ключ (наприклад, DeepSeek, Groq або OpenRouter), щоб при 503 / 429 запит йшов на запасний ШІ."
        }
        return "Готових запасних провайдерів: \(count). Переключиться сам при ліміті чи збої."
    }

    // MARK: - Connection & Ping Test

    private var connectionSection: some View {
        Section(
            header: Text("Підключення (\(provider.displayName))"),
            footer: Text(provider.keyFooterHint)
        ) {
            HStack(spacing: 8) {
                let ready = aiSettings.isConfigured(provider: provider)
                Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(ready ? .green : .orange)
                Text(connectionStatusText(ready: ready))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(ready ? .primary : .orange)
            }
            .animation(.easeInOut(duration: 0.2), value: aiSettings.isConfigured(provider: provider))

            if provider == .custom {
                HStack(spacing: 8) {
                    TextField("https://api.example.com/v1/chat/completions", text: $aiSettings.customEndpoint)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)

                    if !aiSettings.customEndpoint.isEmpty {
                        Button(action: {
                            Haptics.light()
                            aiSettings.customEndpoint = ""
                            cancelConnectionTest()
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            HStack(spacing: 8) {
                Group {
                    if revealKey {
                        TextField(provider.keyPlaceholder, text: aiSettings.apiKeyBinding(for: provider))
                    } else {
                        SecureField(provider.keyPlaceholder, text: aiSettings.apiKeyBinding(for: provider))
                    }
                }
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)

                Button(action: {
                    Haptics.light()
                    revealKey.toggle()
                }) {
                    Image(systemName: revealKey ? "eye.slash" : "eye")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.borderless)
            }

            HStack(spacing: 12) {
                Button(action: pasteKey) {
                    Label("Вставити ключ", systemImage: "doc.on.clipboard")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(.borderless)

                if !currentKey.isEmpty {
                    Spacer()
                    Button(role: .destructive, action: {
                        Haptics.light()
                        aiSettings.setAPIKey("", for: provider)
                        cancelConnectionTest()
                    }) {
                        Label("Очистити", systemImage: "trash")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                }
            }

            // Live API Connection Ping Test
            VStack(alignment: .leading, spacing: 6) {
                Button(action: runConnectionTest) {
                    HStack(spacing: 8) {
                        if testResult == .testing {
                            ProgressView()
                                .scaleEffect(0.85)
                        } else {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .foregroundColor(provider.accentColor)
                        }
                        Text(testResult == .testing ? "Перевіряю підключення..." : "Перевірити ключ і модель")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer()
                        if case .success(let ms) = testResult {
                            Text("\(ms) мс")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundColor(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.14))
                                .clipShape(Capsule())
                        }
                    }
                }
                .buttonStyle(.borderless)
                .disabled(testResult == .testing)

                switch testResult {
                case .success(let ms):
                    Label("Працює стабільно (\(ms) мс)", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.green)
                case .failure(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.orange)
                case .idle, .testing:
                    EmptyView()
                }
            }

            if let url = provider.consoleURL, let title = provider.consoleTitle {
                Link(destination: url) {
                    HStack {
                        Label("Відкрити \(title)", systemImage: "key.fill")
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Model Selection

    private var modelSection: some View {
        Section(
            header: Text("Модель (\(provider.displayName))"),
            footer: Text("Можна обрати готову модель або вручну ввести будь-який актуальний Model ID із підтримкою зображень (Vision).")
        ) {
            ForEach(provider.presets) { preset in
                Button(action: {
                    Haptics.selection()
                    aiSettings.setModelID(preset.id, for: provider)
                    cancelConnectionTest()
                }) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.displayName)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.primary)
                            Text(preset.subtitle)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if currentModel.trimmingCharacters(in: .whitespacesAndNewlines) == preset.id {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(provider.accentColor)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.easeOut(duration: 0.16), value: currentModel)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.98))
            }

            HStack(spacing: 8) {
                Text("Model ID")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                TextField(provider.defaultModelID, text: aiSettings.modelIDBinding(for: provider))
                    .font(.system(size: 14, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
            }

            if provider == .gemini {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Глибина мислення (Hydrogen / 3.8 / Neon)")
                        .font(.system(size: 14, weight: .medium))
                    Picker("Глибина мислення", selection: $aiSettings.geminiThinkingLevel) {
                        ForEach(GeminiThinkingLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(aiSettings.geminiThinkingLevel.description)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Prompt, Quality & Overlay Opacity

    private var promptAndAppearanceSection: some View {
        Section(
            header: Text("Промпт і плашка ШІ"),
            footer: Text("Якщо поле «Свій промпт» порожнє, використовується обраний профіль. Менша прозорість дозволяє бачити текст тесту крізь плашку.")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Профіль під тип тесту")
                    .font(.system(size: 14, weight: .medium))
                Picker("Профіль під тип тесту", selection: $aiSettings.promptProfile) {
                    ForEach(AIPromptProfile.allCases) { profile in
                        Text(profile.shortTitle).tag(profile)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(hasCustomPrompt)
                .opacity(hasCustomPrompt ? 0.5 : 1.0)
                Text(aiSettings.promptProfile.description)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 3) {
                Toggle("Максимально коротка відповідь", isOn: $aiSettings.conciseMode)
                    .disabled(hasCustomPrompt)
                    .opacity(hasCustomPrompt ? 0.5 : 1.0)
                if hasCustomPrompt {
                    Text("Профіль і стислість не використовуються, поки заповнено «Свій промпт».")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Свій промпт (необов'язково)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    if !aiSettings.customPrompt.isEmpty {
                        Button("Скинути") {
                            Haptics.light()
                            aiSettings.customPrompt = ""
                        }
                        .font(.system(size: 12, weight: .medium))
                        .buttonStyle(.borderless)
                    }
                }

                TextField(
                    "Напр.: Дай тільки літеру відповіді українською",
                    text: $aiSettings.customPrompt
                )
                .font(.system(size: 14))
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 8) {
                Text("Що бачить ШІ")
                    .font(.system(size: 14, weight: .medium))
                Picker("Що бачить ШІ", selection: $aiSettings.captureMode) {
                    ForEach(CaptureMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text(aiSettings.captureMode.description)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 8) {
                Text("Якість знімка")
                    .font(.system(size: 14, weight: .medium))
                Picker("Якість знімка", selection: $aiSettings.imageQuality) {
                    ForEach(ImageQualityOption.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Прозорість плашки ШІ")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text("\(Int(round(aiSettings.cardOpacity * 100)))%")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Slider(value: $aiSettings.cardOpacity, in: 0.45...1.0, step: 0.05)
                    .tint(provider.accentColor)

                // Compact live opacity preview
                HStack(spacing: 6) {
                    Image(systemName: provider.iconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(provider.accentColor)
                    Text("Приклад плашки: Правильна відповідь — Б")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(provider.accentColor.opacity(0.35), lineWidth: 0.8)
                )
                .opacity(aiSettings.cardOpacity)
            }
            .padding(.vertical, 2)

            Toggle(isOn: $aiSettings.compactPillMode) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Режим міні-пілюлі (непомітна відповідь)")
                        .font(.system(size: 14, weight: .medium))
                    Text("Відповідь одразу з'являється крихітною пілюлею в кутку екрана. Натисніть на неї, щоб розгорнути.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.chatMemoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Пам'ять чату (контекст питань)")
                        .font(.system(size: 14, weight: .medium))
                    Text("ШІ пам'ятає до 6 останніх питань і відповідей текстом (без важких скріншотів). Автоматично очищується через 2 год.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            if chatMemoryCount > 0 || memoryCleared {
                Button(action: {
                    onClearChatMemory()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        memoryCleared = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            memoryCleared = false
                        }
                    }
                }) {
                    HStack {
                        Label(
                            memoryCleared ? "Пам'ять чату очищено" : "Новий чат (очистити пам'ять: \(chatMemoryCount))",
                            systemImage: memoryCleared ? "checkmark.circle.fill" : "arrow.counterclockwise.circle"
                        )
                        .foregroundColor(memoryCleared ? .green : .accentColor)
                        Spacer()
                    }
                    .font(.system(size: 13.5, weight: .medium))
                }
            }
        }
    }

    // MARK: - Bookmarks / Platforms

    private var bookmarksSection: some View {
        Section(
            header: Text("Швидкі сайти (верхня панель)"),
            footer: Text("Додавайте потрібні платформи — якщо сайтів більше двох, верхня панель автоматично прокручується вбік.")
        ) {
            ForEach(aiSettings.bookmarks) { site in
                HStack(spacing: 10) {
                    Image(systemName: site.iconName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(site.accentColor)
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(site.title)
                            .font(.system(size: 14, weight: .semibold))
                        Text(site.urlString)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    if aiSettings.bookmarks.count > 1 {
                        Button(action: {
                            Haptics.light()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                aiSettings.removeBookmark(id: site.id)
                            }
                        }) {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(.red.opacity(0.8))
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            if !availableTemplates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Швидко додати платформу")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableTemplates) { template in
                                Button(action: {
                                    Haptics.selection()
                                    withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                        _ = aiSettings.addBookmark(template)
                                    }
                                }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 12, weight: .semibold))
                                        Text(template.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                    }
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(template.accentColor)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if showAddSiteForm {
                VStack(spacing: 8) {
                    TextField("Назва (напр. Тести)", text: $newSiteTitle)
                        .font(.system(size: 14))
                    TextField("Посилання (напр. classtime.com/code)", text: $newSiteURL)
                        .font(.system(size: 14))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)

                    HStack {
                        Button("Скасувати") {
                            showAddSiteForm = false
                            newSiteTitle = ""
                            newSiteURL = ""
                        }
                        .buttonStyle(.borderless)
                        .foregroundColor(.secondary)

                        Spacer()

                        Button("Зберегти сайт") {
                            guard let site = candidateNewBookmark, aiSettings.addBookmark(site) else { return }
                            Haptics.success()
                            showAddSiteForm = false
                            newSiteTitle = ""
                            newSiteURL = ""
                        }
                        .buttonStyle(.borderless)
                        .disabled(candidateNewBookmark == nil)
                    }
                    .font(.system(size: 14, weight: .semibold))
                }
                .padding(.vertical, 4)
            } else {
                HStack {
                    Button(action: {
                        Haptics.light()
                        showAddSiteForm = true
                    }) {
                        Label("Додати свій сайт", systemImage: "plus.circle.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .buttonStyle(.borderless)

                    Spacer()

                    if aiSettings.bookmarks != BookmarkSite.defaultBookmarks {
                        Button("Скинути") {
                            Haptics.light()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                aiSettings.resetBookmarks()
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    // MARK: - Browser, Zoom & Keep Awake

    private var browserAndDisplaySection: some View {
        Section(header: Text("Браузер і екран")) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Тема інтерфейсу", systemImage: "circle.lefthalf.filled")
                    .font(.system(size: 14, weight: .medium))
                Picker("Тема інтерфейсу", selection: $aiSettings.themePreference) {
                    ForEach(AppThemePreference.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 2)

            HStack {
                Label("Масштаб сторінок", systemImage: "textformat.size.larger")
                    .font(.system(size: 14, weight: .medium))
                Spacer()
                HStack(spacing: 6) {
                    Button(action: {
                        Haptics.selection()
                        aiSettings.adjustZoom(by: -10)
                    }) {
                        Text("A−")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 32, height: 28)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(aiSettings.pageZoomPercent <= 70)

                    Button(action: {
                        Haptics.selection()
                        aiSettings.pageZoomPercent = 100
                    }) {
                        Text("\(aiSettings.pageZoomPercent)%")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .frame(minWidth: 46, minHeight: 28)
                            .foregroundColor(.primary)
                    }
                    .buttonStyle(.borderless)

                    Button(action: {
                        Haptics.selection()
                        aiSettings.adjustZoom(by: 10)
                    }) {
                        Text("A+")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 32, height: 28)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(aiSettings.pageZoomPercent >= 150)
                }
            }

            Toggle(isOn: $aiSettings.keepScreenAwake) {
                Label("Не вимикати екран (анти-сон)", systemImage: "sun.max.fill")
                    .font(.system(size: 14, weight: .medium))
            }

            Toggle(isOn: $aiSettings.adBlockEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Блокувальник реклами й трекерів", systemImage: "hand.raised.fill")
                        .font(.system(size: 14, weight: .medium))
                    Text("Нативний фільтр WebKit без JS-ін'єкцій: прискорює сайти та економить батарею.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.desktopModeEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Версія сайтів для ПК", systemImage: "desktopcomputer")
                        .font(.system(size: 14, weight: .medium))
                    Text("Відкриває сторінки у повному десктопному режимі Safari.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Label("Захист активної вкладки", systemImage: "shield.lefthalf.filled")
                    .font(.system(size: 14, weight: .medium))
                Picker("Захист активної вкладки", selection: $aiSettings.bypassMode) {
                    ForEach(BypassProtectionMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text(aiSettings.bypassMode.description)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)

            if aiSettings.bypassMode != .off {
                Toggle(isOn: $aiSettings.unlockCopySelection) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Розблокувати копіювання і виділення")
                            .font(.system(size: 13.5, weight: .medium))
                        Text("Дозволяє виділяти й копіювати текст без змін у DOM сторінки. Після зміни оновіть сторінку.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }
            }

            Toggle(isOn: $aiSettings.immersiveTwoFingerTapEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Повний екран: тап 2 пальцями", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .medium))
                    Text("Ховає і верхнє, і нижнє меню (візуально як повний екран без входу в системний Fullscreen сайту).")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.stealthThreeFingerTapEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Стелс: тап трьома пальцями", systemImage: "hand.tap.fill")
                        .font(.system(size: 14, weight: .medium))
                    Text("Торкніться екрана 3 пальцями будь-де, щоб миттєво сховати або повернути ШІ й нотатки.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.stealthShakeEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Стелс: струшування iPhone", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 14, weight: .medium))
                    Text("Додатковий спосіб. Можна вимкнути, щоб не привертати увагу рухом телефона.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.stealthHideAIButton) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Маскувати кнопку ШІ в стелсі", systemImage: "eye.slash.fill")
                        .font(.system(size: 14, weight: .medium))
                    Text("У стелсі замінює кнопку ШІ на нейтральну адресу сайту внизу.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.stealthHideAllChrome) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("У стелсі ховати всі панелі", systemImage: "rectangle.expand.vertical")
                        .font(.system(size: 14, weight: .medium))
                    Text("Разом зі стелсом прибирає і верхню, і нижню панелі — лишається лише чиста сторінка. Вихід: 3 пальці або утримання по центру знизу.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.stealthClearAnswerEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Чистий вихід у Stealth", systemImage: "trash.circle")
                        .font(.system(size: 14, weight: .medium))
                    Text("При вході в Stealth одразу стирає останню відповідь із «Шепоту», щоб навіть при затисканні кута нічого не показувалось.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Непомітні жести (завжди активні):")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Text("• Кнопка ⤢ зверху або тап 2 пальцями — повний екран без меню\n• На чистій сторінці: тап знизу — запитати вибраний ШІ, свайп вліво/вправо — змінити ШІ, утримання — меню\n• У стелсі на чистій сторінці: подвійний тап знизу — запитати ШІ без меню; 3 пальці — миттєво сховати все")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)

            Button(role: .destructive, action: { showClearAlert = true }) {
                HStack {
                    Label("Очистити кеш і cookies", systemImage: "trash")
                    Spacer()
                    if cacheCleared {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
    }

    // MARK: - Immersive Fullscreen & Whisper Mode

    private var immersiveWhisperSection: some View {
        Section(
            header: Text("Налаштування режиму «На уроці»"),
            footer: Text("Усі ці параметри працюють у режимі «На уроці» (лише чиста сторінка й тонка полоска знизу). У режимі «Вдома» завжди відкритий повний інтерфейс.")
        ) {
            Button(action: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    if aiSettings.isExamPresetActive {
                        aiSettings.restoreNormalPreset()
                        Haptics.selection()
                    } else {
                        aiSettings.applyExamPreset()
                        Haptics.success()
                    }
                }
            }) {
                HStack(spacing: 10) {
                    Image(systemName: aiSettings.isExamPresetActive ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(aiSettings.isExamPresetActive ? .green : .accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(aiSettings.isExamPresetActive ? "Режим іспиту активний" : "Увімкнути «Режим іспиту» в 1 клік")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.primary)
                        Text(
                            aiSettings.isExamPresetActive
                                ? "Натисніть, щоб повернути стандартні налаштування."
                                : "Мікро-відповідь + вібро-код + авто-зникнення 3 с + анти-сон + стелс ховає панелі."
                        )
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 2)
            }

            Toggle(isOn: $aiSettings.autoSolveOnQuestionChange) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Авто-ШІ на нове питання (Hands-Free)", systemImage: "wand.and.stars")
                        .font(.system(size: 14, weight: .medium))
                    Text("У повному екрані сам помічає зміну питання на сторінці (ігнорує таймер) й автоматично запитує вибраний ШІ.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.whisperMicroAnswerEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Мікро-відповідь (лише літера / число)", systemImage: "textformat.abc")
                        .font(.system(size: 14, weight: .medium))
                    Text("У повному екрані ШІ відповідає в 1–6 символів (напр. «Б», «42» або «1В 2А 3Г»).")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            Toggle(isOn: $aiSettings.whisperHoldToPeek) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Тримай, щоб бачити (Hold-to-Peek)", systemImage: "hand.point.up.left.fill")
                        .font(.system(size: 14, weight: .medium))
                    Text("Відповідь не показується сама — лише тихий мікро-вібросигнал «готово». Видно тільки поки тримаєте палець у лівому нижньому кутку.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            if !aiSettings.whisperHoldToPeek {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Авто-зникнення «шепоту»", systemImage: "timer")
                            .font(.system(size: 14, weight: .medium))
                        Spacer()
                        Text(aiSettings.whisperAutoFadeSeconds == 0 ? "Вимк." : "\(aiSettings.whisperAutoFadeSeconds) с")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Picker("Авто-зникнення", selection: $aiSettings.whisperAutoFadeSeconds) {
                        Text("Вимк.").tag(0)
                        Text("3 с").tag(3)
                        Text("5 с").tag(5)
                        Text("8 с").tag(8)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
            }

            Toggle(isOn: $aiSettings.whisperHapticCodeEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Вібро-код відповіді (1–4 стуки)", systemImage: "waveform.path")
                        .font(.system(size: 14, weight: .medium))
                    Text("Беззвучно простукує в руку: 1 = А, 2 = Б, 3 = В, 4 = Г (5 = Д).")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            if aiSettings.whisperHapticCodeEnabled {
                Toggle(isOn: $aiSettings.whisperHapticOnlyMode) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Лише вібро (0 пікселів на екрані)")
                            .font(.system(size: 13.5, weight: .medium))
                        Text("Якщо ШІ визначив варіант А–Д (1–5), на екрані нічого не показується. Утримання лівого нижнього кутка все одно покаже текст.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }

                Button(action: {
                    Haptics.playAnswerCode(2)
                }) {
                    Label("Перевірити вібро-код (2 стуки = Б)", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 13.5, weight: .medium))
                }
            }

            Toggle(isOn: $aiSettings.whisperAudioEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Шепіт у навушник (AirPods / BT)", systemImage: "airpodspro")
                        .font(.system(size: 14, weight: .medium))
                    Text("Тихо надиктовує відповідь українською. Суворо тільки в навушники — у динамік iPhone ніколи не прозвучить.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }

            if aiSettings.whisperAudioEnabled {
                HStack(spacing: 6) {
                    Image(systemName: audioSpeaker.isHeadphonesConnected ? "checkmark.circle.fill" : "speaker.slash.fill")
                        .font(.system(size: 13))
                        .foregroundColor(audioSpeaker.isHeadphonesConnected ? .green : .orange)
                    Text(
                        audioSpeaker.isHeadphonesConnected
                            ? "Навушники підключено — готово"
                            : "Динамік заблоковано — підключіть навушники"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(audioSpeaker.isHeadphonesConnected ? .green : .secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Гучність у навушнику")
                            .font(.system(size: 13.5, weight: .medium))
                        Spacer()
                        Text("\(Int((aiSettings.whisperAudioVolume * 100).rounded()))%")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $aiSettings.whisperAudioVolume, in: 0.10...1.0, step: 0.05)
                }

                Button(action: {
                    audioSpeaker.refreshAudioRoute()
                    if !audioSpeaker.speak("Варіант Б", volume: aiSettings.whisperAudioVolume) {
                        Haptics.error()
                    }
                }) {
                    Label("Перевірити шепіт у навушник", systemImage: "headphones")
                        .font(.system(size: 13.5, weight: .medium))
                }
                .disabled(!audioSpeaker.isHeadphonesConnected)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Помітність «шепоту»")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text("\(Int((aiSettings.whisperOpacity * 100).rounded()))%")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $aiSettings.whisperOpacity, in: 0.10...0.55, step: 0.05)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Розмір шрифту «шепоту»")
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text(String(format: "%.1f pt", aiSettings.whisperFontSize))
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $aiSettings.whisperFontSize, in: 9.0...12.5, step: 0.5)
            }

            HStack {
                Text("Попередній вигляд:")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer()
                Text("Б — 42")
                    .font(.system(size: CGFloat(aiSettings.whisperFontSize), weight: .light))
                    .foregroundColor(Color.primary.opacity(aiSettings.whisperOpacity))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(uiColor: .systemBackground).opacity(min(0.06, aiSettings.whisperOpacity * 0.12)))
                    )
            }
            .padding(.vertical, 2)

            Toggle(isOn: $aiSettings.hideAISettingsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Прихований режим Налаштувань", systemImage: "lock.shield.fill")
                        .font(.system(size: 14, weight: .medium))
                    Text("По шестерні відкриються лише звичайні налаштування браузера. Щоб відкрити ШІ: 3 швидких тапи або утримання по «Версія додатка» внизу.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    /// Clean disguised browser-only settings shown when Hidden Settings Mode is locked.
    private var neutralBrowserSection: some View {
        Section(header: Text("Браузер і екран")) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Тема інтерфейсу", systemImage: "circle.lefthalf.filled")
                    .font(.system(size: 14, weight: .medium))
                Picker("Тема інтерфейсу", selection: $aiSettings.themePreference) {
                    ForEach(AppThemePreference.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 2)

            HStack {
                Label("Масштаб сторінок", systemImage: "textformat.size.larger")
                    .font(.system(size: 14, weight: .medium))
                Spacer()
                HStack(spacing: 6) {
                    Button(action: {
                        Haptics.selection()
                        aiSettings.adjustZoom(by: -10)
                    }) {
                        Text("A−")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 32, height: 28)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(aiSettings.pageZoomPercent <= 70)

                    Button(action: {
                        Haptics.selection()
                        aiSettings.pageZoomPercent = 100
                    }) {
                        Text("\(aiSettings.pageZoomPercent)%")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .frame(minWidth: 46, minHeight: 28)
                            .foregroundColor(.primary)
                    }
                    .buttonStyle(.borderless)

                    Button(action: {
                        Haptics.selection()
                        aiSettings.adjustZoom(by: 10)
                    }) {
                        Text("A+")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 32, height: 28)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(aiSettings.pageZoomPercent >= 150)
                }
            }

            Toggle(isOn: $aiSettings.keepScreenAwake) {
                Label("Не вимикати екран", systemImage: "sun.max.fill")
                    .font(.system(size: 14, weight: .medium))
            }

            Toggle(isOn: $aiSettings.adBlockEnabled) {
                Label("Блокувальник реклами", systemImage: "hand.raised.fill")
                    .font(.system(size: 14, weight: .medium))
            }

            Toggle(isOn: $aiSettings.desktopModeEnabled) {
                Label("Версія сайтів для ПК", systemImage: "desktopcomputer")
                    .font(.system(size: 14, weight: .medium))
            }

            Button(role: .destructive, action: { showClearAlert = true }) {
                HStack {
                    Label("Очистити кеш і cookies", systemImage: "trash")
                    Spacer()
                    if cacheCleared {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
    }

    private var versionSection: some View {
        Section {
            HStack {
                Text("Версія додатка")
                    .foregroundColor(.secondary)
                Spacer()
                let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "Luma"
                let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
                Text("\(appName) \(appVersion)")
                    .foregroundColor(.secondary)
            }
            .font(.system(size: 13))
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.6) {
                unlockHiddenSettingsIfNeeded()
            }
            .onTapGesture {
                handleVersionRowTap()
            }
        }
    }

    private func handleVersionRowTap() {
        guard aiSettings.hideAISettingsEnabled && !isAISettingsUnlocked else { return }
        let now = Date().timeIntervalSince1970
        if now - lastVersionTapAt > 1.2 {
            versionTapCount = 1
        } else {
            versionTapCount += 1
        }
        lastVersionTapAt = now
        if versionTapCount >= 3 {
            versionTapCount = 0
            unlockHiddenSettingsIfNeeded()
        }
    }

    private func unlockHiddenSettingsIfNeeded() {
        guard aiSettings.hideAISettingsEnabled && !isAISettingsUnlocked else { return }
        Haptics.selection()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            isAISettingsUnlocked = true
        }
    }

    // MARK: - Helpers

    private func providerChip(for item: AIProvider, onSelect: @escaping () -> Void) -> some View {
        let isSelected = item == provider
        let isReady = aiSettings.isConfigured(provider: item)

        return Button(action: {
            Haptics.selection()
            revealKey = false
            onSelect()
        }) {
            HStack(spacing: 6) {
                Image(systemName: item.iconName)
                    .font(.system(size: 12, weight: .semibold))
                Text(item.displayName)
                    .font(.system(size: 13, weight: .semibold))
                if isReady {
                    Circle()
                        .fill(isSelected ? Color.white : Color.green)
                        .frame(width: 6, height: 6)
                }
            }
            .foregroundColor(isSelected ? .white : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSelected ? item.accentColor : Color(uiColor: .secondarySystemFill))
            .clipShape(Capsule())
            .shadow(color: isSelected ? item.accentColor.opacity(0.32) : .clear, radius: 5, x: 0, y: 2)
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.94))
    }

    private func connectionStatusText(ready: Bool) -> String {
        if provider == .custom {
            return ready ? "Custom API налаштовано" : "Вкажіть URL і Model ID"
        }
        return ready ? "Ключ збережено" : "Ключ не вказано"
    }

    private func pasteKey() {
        if let pasted = UIPasteboard.general.string {
            aiSettings.setAPIKey(pasted.trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
            cancelConnectionTest()
            Haptics.light()
        }
    }

    private func cancelConnectionTest() {
        activeTestTask?.cancel()
        activeTestTask = nil
        activeTestID = UUID()
        testResult = .idle
    }

    private func runConnectionTest() {
        activeTestTask?.cancel()
        activeTestTask = nil
        let testID = UUID()
        activeTestID = testID
        Haptics.light()
        testResult = .testing

        let config = aiSettings.requestConfig(for: provider)
        activeTestTask = AIService.testConnection(config: config) { result in
            guard activeTestID == testID else { return }
            activeTestTask = nil
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                testResult = result
            }
            if case .success = result {
                Haptics.success()
            } else {
                Haptics.error()
            }
        }
    }
}
