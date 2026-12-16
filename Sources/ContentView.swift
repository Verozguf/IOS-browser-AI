import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var viewModel = WebViewModel()

    @AppStorage("gemini_api_key") private var apiKey = ""
    @AppStorage("gemini_model") private var selectedModelRaw = GeminiModelOption.flash35Lite.rawValue
    @AppStorage("ai_image_quality") private var selectedQualityRaw = ImageQualityOption.balanced.rawValue
    @AppStorage("ai_concise_mode") private var conciseMode = true

    @State private var showSettings = false
    @State private var isTopBarCollapsed = false
    @State private var isEditingURL = false
    @State private var urlInput = ""

    private var selectedModel: GeminiModelOption {
        GeminiModelOption(rawValue: selectedModelRaw) ?? .flash35Lite
    }

    private var selectedQuality: ImageQualityOption {
        ImageQualityOption(rawValue: selectedQualityRaw) ?? .balanced
    }

    private var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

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

            ZStack(alignment: .bottom) {
                BypassWebView(
                    viewModel: viewModel,
                    initialURL: URL(string: QuickSite.naurok.urlString)!
                )

                VStack(spacing: 10) {
                    if viewModel.isLoadingAI {
                        AILoadingPill(
                            modelName: selectedModel.shortName,
                            onCancel: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                viewModel.cancelAIRequest()
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let answer = viewModel.aiAnswer {
                        AIAnswerCard(
                            text: answer,
                            isError: viewModel.aiIsError,
                            modelName: selectedModel.shortName,
                            onRetry: { triggerAIAnalysis() },
                            onClose: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    viewModel.dismissAnswer()
                                }
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: viewModel.isLoadingAI)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: viewModel.aiAnswer)
            }

            BottomActionBar(
                viewModel: viewModel,
                isTopBarCollapsed: isTopBarCollapsed,
                hasAPIKey: hasAPIKey,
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
                apiKey: $apiKey,
                selectedModelRaw: $selectedModelRaw,
                selectedQualityRaw: $selectedQualityRaw,
                conciseMode: $conciseMode,
                onClearCache: { completion in
                    viewModel.clearWebsiteData(completion: completion)
                }
            )
        }
    }

    private func triggerAIAnalysis() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        isEditingURL = false
        viewModel.analyzeScreen(
            apiKey: apiKey,
            model: selectedModel,
            quality: selectedQuality,
            concise: conciseMode
        )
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
    let isTopBarCollapsed: Bool
    let hasAPIKey: Bool
    let onExpandTopBar: () -> Void
    let onAnalyze: () -> Void
    let onOpenSettings: () -> Void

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

                    if !hasAPIKey {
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

    private var aiTriggerButton: some View {
        Button(action: onAnalyze) {
            HStack(spacing: 6) {
                if viewModel.isLoadingAI {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.85)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(viewModel.isLoadingAI ? "Аналіз..." : "ШІ")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .frame(height: 38)
            .background(
                LinearGradient(
                    colors: [Color.indigo, Color.purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(Capsule())
            .shadow(color: Color.purple.opacity(0.3), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isLoadingAI)
        .opacity(viewModel.isLoadingAI ? 0.85 : 1.0)
        .accessibilityLabel("Запитати ШІ")
    }
}

// MARK: - AI Floating Overlays

private struct AILoadingPill: View {
    let modelName: String
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .scaleEffect(0.9)

            VStack(alignment: .leading, spacing: 1) {
                Text("Аналізую екран...")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)
                Text(modelName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 8)

            Button(action: onCancel) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скасувати запит")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 6)
    }
}

private struct AIAnswerCard: View {
    let text: String
    let isError: Bool
    let modelName: String
    let onRetry: () -> Void
    let onClose: () -> Void

    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(isError ? .orange : .purple)

                Text(isError ? "Помилка" : "Відповідь ШІ")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)

                Text(modelName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Capsule())

                Spacer()

                if !isError {
                    cardIconButton(
                        systemName: didCopy ? "checkmark" : "doc.on.doc",
                        tint: didCopy ? .green : .secondary,
                        label: "Копіювати відповідь"
                    ) {
                        UIPasteboard.general.string = text
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.easeInOut(duration: 0.15)) {
                            didCopy = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                didCopy = false
                            }
                        }
                    }
                }

                cardIconButton(
                    systemName: "arrow.clockwise",
                    tint: .secondary,
                    label: "Повторити запит"
                ) {
                    onRetry()
                }

                cardIconButton(
                    systemName: "xmark",
                    tint: .secondary,
                    label: "Закрити"
                ) {
                    onClose()
                }
            }

            Divider()

            ScrollView {
                Text(text)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 200)
        }
        .padding(14)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    isError ? Color.orange.opacity(0.35) : Color.purple.opacity(0.25),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(0.18), radius: 16, x: 0, y: 8)
    }

    private func cardIconButton(
        systemName: String,
        tint: Color,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 28, height: 28)
                .background(Color(uiColor: .secondarySystemFill))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Settings Sheet

private struct SettingsSheetView: View {
    @Binding var apiKey: String
    @Binding var selectedModelRaw: String
    @Binding var selectedQualityRaw: String
    @Binding var conciseMode: Bool
    let onClearCache: (@escaping () -> Void) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var revealKey = false
    @State private var showClearAlert = false
    @State private var cacheCleared = false

    private var hasKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationView {
            Form {
                Section(
                    header: Text("Gemini API ключ"),
                    footer: Text("Ключ зберігається лише локально на вашому пристрої. Безкоштовний ключ можна створити в Google AI Studio.")
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: hasKey ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(hasKey ? .green : .orange)
                        Text(hasKey ? "Ключ збережено" : "Ключ не вказано")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(hasKey ? .primary : .orange)
                    }

                    HStack(spacing: 8) {
                        Group {
                            if revealKey {
                                TextField("Вставте API ключ", text: $apiKey)
                            } else {
                                SecureField("Вставте API ключ", text: $apiKey)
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
                            Label("Вставити", systemImage: "doc.on.clipboard")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .buttonStyle(.borderless)

                        if !apiKey.isEmpty {
                            Spacer()
                            Button(role: .destructive, action: { apiKey = "" }) {
                                Label("Очистити", systemImage: "trash")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    if let studioURL = URL(string: "https://aistudio.google.com/apikey") {
                        Link(destination: studioURL) {
                            HStack {
                                Label("Відкрити Google AI Studio", systemImage: "key.fill")
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section(header: Text("Модель ШІ")) {
                    ForEach(GeminiModelOption.allCases) { option in
                        Button(action: {
                            selectedModelRaw = option.rawValue
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.displayName)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(.primary)
                                    Text(option.subtitle)
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if selectedModelRaw == option.rawValue {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section(
                    header: Text("Оптимізація відповідей"),
                    footer: Text("Менша якість прискорює відправку скріншота на мобільному інтернеті. «Чітко» краще підходить для дрібних формул.")
                ) {
                    Toggle("Максимально коротка відповідь", isOn: $conciseMode)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Якість знімка")
                            .font(.system(size: 14, weight: .medium))
                        Picker("Якість знімка", selection: $selectedQualityRaw) {
                            ForEach(ImageQualityOption.allCases) { quality in
                                Text(quality.title).tag(quality.rawValue)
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
                        Text("BypassBrowser 1.2")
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

    private func pasteKey() {
        if let pasted = UIPasteboard.general.string {
            apiKey = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
