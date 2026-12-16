import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var viewModel = WebViewModel()
    @StateObject private var aiSettings = AISettingsStore()

    @State private var showSettings = false
    @State private var isTopBarCollapsed = false
    @State private var isEditingURL = false
    @State private var urlInput = ""

    var body: some View {
        VStack(spacing: 0) {
            if !isTopBarCollapsed {
                TopBrowserBar(
                    viewModel: viewModel,
                    isEditingURL: $isEditingURL,
                    urlInput: $urlInput,
                    onCollapse: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            isEditingURL = false
                            isTopBarCollapsed = true
                        }
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            PageProgressBar(
                progress: viewModel.estimatedProgress,
                isVisible: viewModel.isPageLoading || (viewModel.estimatedProgress > 0 && viewModel.estimatedProgress < 1.0)
            )

            ZStack(alignment: .topLeading) {
                BypassWebView(
                    viewModel: viewModel,
                    initialURL: URL(string: QuickSite.naurok.urlString)!
                )

                FloatingAIOverlay(
                    isLoading: viewModel.isLoadingAI,
                    answer: viewModel.aiAnswer,
                    isError: viewModel.aiIsError,
                    modelName: aiSettings.activeRequestConfig.badgeText,
                    onCancel: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        viewModel.cancelAIRequest()
                    },
                    onRetry: { triggerAIAnalysis() },
                    onClose: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        viewModel.dismissAnswer()
                    }
                )
            }

            BottomActionBar(
                viewModel: viewModel,
                aiSettings: aiSettings,
                isTopBarCollapsed: isTopBarCollapsed,
                onExpandTopBar: {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        isTopBarCollapsed = false
                    }
                },
                onAnalyze: { triggerAIAnalysis() },
                onOpenSettings: {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showSettings = true
                }
            )
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .sheet(isPresented: $showSettings) {
            SettingsSheetView(
                aiSettings: aiSettings,
                onClearCache: { completion in
                    viewModel.clearWebsiteData(completion: completion)
                }
            )
        }
    }

    private func triggerAIAnalysis() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        isEditingURL = false
        viewModel.analyzeScreen(config: aiSettings.activeRequestConfig)
    }
}

// MARK: - Top Browser Bar

private struct TopBrowserBar: View {
    @ObservedObject var viewModel: WebViewModel
    @Binding var isEditingURL: Bool
    @Binding var urlInput: String
    let onCollapse: () -> Void

    @FocusState private var isAddressFieldFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                addressCapsule

                if isEditingURL {
                    Button("Скасувати") {
                        cancelEditing()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.accentColor)
                    .transition(.opacity)
                } else {
                    Button(action: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onCollapse()
                    }) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 34, height: 34)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Згорнути верхню панель")
                }
            }

            if !isEditingURL {
                quickSitesRow
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.35))
                .frame(height: 0.5),
            alignment: .bottom
        )
        .animation(.easeInOut(duration: 0.18), value: isEditingURL)
        .onChange(of: isAddressFieldFocused) { focused in
            if !focused && isEditingURL {
                isEditingURL = false
            }
        }
    }

    private var addressCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: viewModel.isSecureConnection ? "lock.fill" : "globe")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(viewModel.isSecureConnection ? .green : .secondary)

            if isEditingURL {
                TextField("Посилання або пошук...", text: $urlInput)
                    .font(.system(size: 14))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .submitLabel(.go)
                    .focused($isAddressFieldFocused)
                    .onSubmit {
                        submitURL()
                    }

                if !urlInput.isEmpty {
                    Button(action: { urlInput = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                }
            } else {
                Button(action: startEditing) {
                    Text(viewModel.displayAddress)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                Button(action: {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    viewModel.reloadOrStop()
                }) {
                    Image(systemName: viewModel.isPageLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                }
                .accessibilityLabel(viewModel.isPageLoading ? "Зупинити" : "Оновити")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color(uiColor: .secondarySystemFill))
        .clipShape(Capsule())
    }

    private var quickSitesRow: some View {
        HStack(spacing: 8) {
            ForEach(QuickSite.allCases) { site in
                let isSelected = viewModel.activeSite == site
                Button(action: {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    viewModel.load(site: site)
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: site.iconName)
                            .font(.system(size: 12, weight: .semibold))
                        Text(site.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundColor(isSelected ? .white : .primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(isSelected ? site.accentColor : Color(uiColor: .secondarySystemFill))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func startEditing() {
        urlInput = viewModel.currentURL?.absoluteString ?? ""
        isEditingURL = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isAddressFieldFocused = true
        }
    }

    private func cancelEditing() {
        isAddressFieldFocused = false
        isEditingURL = false
    }

    private func submitURL() {
        let target = urlInput
        isAddressFieldFocused = false
        isEditingURL = false
        viewModel.load(urlString: target)
    }
}

// MARK: - Progress Bar

private struct PageProgressBar: View {
    let progress: Double
    let isVisible: Bool

    var body: some View {
        GeometryReader { geometry in
            let clamped = min(max(progress, 0.05), 1.0)
            LinearGradient(
                colors: [Color.indigo, Color.purple],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: geometry.size.width * CGFloat(clamped), height: 2.5)
            .animation(.easeOut(duration: 0.2), value: clamped)
        }
        .frame(height: isVisible ? 2.5 : 0)
        .opacity(isVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: isVisible)
    }
}

// MARK: - Bottom Action Bar

private struct BottomActionBar: View {
    @ObservedObject var viewModel: WebViewModel
    @ObservedObject var aiSettings: AISettingsStore
    let isTopBarCollapsed: Bool
    let onExpandTopBar: () -> Void
    let onAnalyze: () -> Void
    let onOpenSettings: () -> Void

    private var activeProvider: AIProvider {
        aiSettings.selectedProvider
    }

    var body: some View {
        HStack(spacing: 4) {
            navButton(
                systemName: "chevron.left",
                enabled: viewModel.canGoBack,
                label: "Назад"
            ) {
                viewModel.goBack()
            }

            navButton(
                systemName: "chevron.right",
                enabled: viewModel.canGoForward,
                label: "Вперед"
            ) {
                viewModel.goForward()
            }

            if isTopBarCollapsed {
                navButton(
                    systemName: "chevron.down",
                    enabled: true,
                    label: "Показати панель адреси"
                ) {
                    onExpandTopBar()
                }
            }

            Spacer(minLength: 8)

            aiTriggerButton

            Spacer(minLength: 8)

            navButton(
                systemName: viewModel.isPageLoading ? "xmark" : "arrow.clockwise",
                enabled: true,
                label: viewModel.isPageLoading ? "Зупинити" : "Оновити"
            ) {
                viewModel.reloadOrStop()
            }

            Button(action: onOpenSettings) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 40, height: 38)

                    if !aiSettings.isActiveProviderConfigured {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .offset(x: -6, y: 6)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Налаштування")
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(.bar)
        .overlay(
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.35))
                .frame(height: 0.5),
            alignment: .top
        )
    }

    private func navButton(
        systemName: String,
        enabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(enabled ? .primary : .secondary.opacity(0.35))
                .frame(width: 40, height: 38)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var aiButtonGradient: [Color] {
        switch activeProvider {
        case .gemini: return [Color.indigo, Color.purple]
        case .openrouter: return [Color.blue, Color.indigo]
        case .groq: return [Color.orange, Color.red.opacity(0.85)]
        case .openai: return [Color.green, Color.teal]
        case .anthropic: return [Color(red: 0.85, green: 0.45, blue: 0.25), Color(red: 0.72, green: 0.34, blue: 0.20)]
        case .custom: return [Color.blue, Color.cyan]
        }
    }

    private var aiTriggerButton: some View {
        Button(action: onAnalyze) {
            HStack(spacing: 6) {
                if viewModel.isLoadingAI {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.85)
                } else {
                    Image(systemName: activeProvider.iconName)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(viewModel.isLoadingAI ? "Аналіз..." : "ШІ")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .frame(height: 38)
            .background(
                LinearGradient(
                    colors: aiButtonGradient,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(Capsule())
            .shadow(color: activeProvider.accentColor.opacity(0.3), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isLoadingAI)
        .opacity(viewModel.isLoadingAI ? 0.85 : 1.0)
        .contextMenu {
            ForEach(AIProvider.allCases) { provider in
                Button(action: {
                    aiSettings.selectedProvider = provider
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }) {
                    let configuredMark = aiSettings.isConfigured(provider: provider) ? " ✓" : ""
                    Label(
                        "\(provider.displayName)\(configuredMark)",
                        systemImage: provider == activeProvider ? "checkmark.circle.fill" : provider.iconName
                    )
                }
            }
            Divider()
            Button(action: onOpenSettings) {
                Label("Налаштування ШІ...", systemImage: "gearshape")
            }
        }
        .accessibilityLabel("Запитати ШІ (\(activeProvider.displayName))")
    }
}

// MARK: - Settings Sheet

private struct SettingsSheetView: View {
    @ObservedObject var aiSettings: AISettingsStore
    let onClearCache: (@escaping () -> Void) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var revealKey = false
    @State private var showClearAlert = false
    @State private var cacheCleared = false

    private var provider: AIProvider {
        aiSettings.selectedProvider
    }

    private var currentKey: String {
        aiSettings.apiKey(for: provider)
    }

    private var currentModel: String {
        aiSettings.rawModelID(for: provider)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(
                    header: Text("Провайдер ШІ"),
                    footer: Text("Підказка: утримуйте кнопку «ШІ» на нижній панелі, щоб швидко перемикати провайдерів без відкриття налаштувань.")
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AIProvider.allCases) { item in
                                providerChip(for: item)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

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

                    if provider == .custom {
                        HStack(spacing: 8) {
                            TextField("https://api.example.com/v1/chat/completions", text: $aiSettings.customEndpoint)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)

                            if !aiSettings.customEndpoint.isEmpty {
                                Button(action: { aiSettings.customEndpoint = "" }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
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

                        Button(action: { revealKey.toggle() }) {
                            Image(systemName: revealKey ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 12) {
                        Button(action: pasteKey) {
                            Label("Вставити ключ", systemImage: "doc.on.clipboard")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .buttonStyle(.borderless)

                        if !currentKey.isEmpty {
                            Spacer()
                            Button(role: .destructive, action: { aiSettings.setAPIKey("", for: provider) }) {
                                Label("Очистити", systemImage: "trash")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .buttonStyle(.borderless)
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

                Section(
                    header: Text("Модель (\(provider.displayName))"),
                    footer: Text("Можна обрати готову модель або вручну ввести будь-який актуальний Model ID із підтримкою зображень (Vision).")
                ) {
                    ForEach(provider.presets) { preset in
                        Button(action: {
                            aiSettings.setModelID(preset.id, for: provider)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
                                if currentModel == preset.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                }

                Section(
                    header: Text("Оптимізація відповідей"),
                    footer: Text("Менша якість прискорює відправку скріншота на мобільному інтернеті. «Чітко» краще підходить для дрібних формул.")
                ) {
                    Toggle("Максимально коротка відповідь", isOn: $aiSettings.conciseMode)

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
                }

                Section(header: Text("Браузер")) {
                    Button(role: .destructive, action: { showClearAlert = true }) {
                        HStack {
                            Label("Очистити кеш і cookies", systemImage: "trash")
                            Spacer()
                            if cacheCleared {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                    }
                }

                Section {
                    HStack {
                        Text("Версія додатка")
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("BypassBrowser \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4")")
                            .foregroundColor(.secondary)
                    }
                    .font(.system(size: 13))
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
                        cacheCleared = true
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            } message: {
                Text("Буде видалено кеш, cookies та збережені сесії входу на сайтах.")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func providerChip(for item: AIProvider) -> some View {
        let isSelected = item == provider
        let isReady = aiSettings.isConfigured(provider: item)

        return Button(action: {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            revealKey = false
            aiSettings.selectedProvider = item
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
        }
        .buttonStyle(.plain)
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
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
