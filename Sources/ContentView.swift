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
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            isEditingURL = false
                            isTopBarCollapsed = true
                        }
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            PageProgressBar(
                progressModel: viewModel.progressModel,
                accentColor: aiSettings.selectedProvider.accentColor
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
                    providerIcon: aiSettings.selectedProvider.iconName,
                    accentColor: aiSettings.selectedProvider.accentColor,
                    onCancel: {
                        Haptics.light()
                        viewModel.cancelAIRequest()
                    },
                    onRetry: { triggerAIAnalysis() },
                    onClose: {
                        Haptics.light()
                        viewModel.dismissAnswer()
                    }
                )
            }

            BottomActionBar(
                viewModel: viewModel,
                aiSettings: aiSettings,
                isTopBarCollapsed: isTopBarCollapsed,
                onExpandTopBar: {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        isTopBarCollapsed = false
                    }
                },
                onAnalyze: { triggerAIAnalysis() },
                onOpenSettings: {
                    Haptics.light()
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
        Haptics.medium()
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
    @Namespace private var siteNamespace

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
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.94))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    Button(action: {
                        Haptics.light()
                        onCollapse()
                    }) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 34, height: 34)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
                    .accessibilityLabel("Згорнути верхню панель")
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }

            if !isEditingURL {
                quickSitesRow
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.32))
                .frame(height: 0.5),
            alignment: .bottom
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isEditingURL)
        .onChange(of: isAddressFieldFocused) { focused in
            if !focused && isEditingURL {
                isEditingURL = false
            }
        }
    }

    private var addressCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: viewModel.isSecureConnection ? "lock.fill" : "globe")
                .font(.system(size: 11.5, weight: .semibold))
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
                    Button(action: {
                        Haptics.light()
                        urlInput = ""
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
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
                    Haptics.light()
                    viewModel.reloadOrStop()
                }) {
                    Image(systemName: viewModel.isPageLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.84))
                .accessibilityLabel(viewModel.isPageLoading ? "Зупинити" : "Оновити")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color(uiColor: .secondarySystemFill))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(
                    isEditingURL ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.05),
                    lineWidth: isEditingURL ? 1.2 : 0.5
                )
        )
    }

    private var quickSitesRow: some View {
        HStack(spacing: 4) {
            ForEach(QuickSite.allCases) { site in
                let isSelected = viewModel.activeSite == site
                Button(action: {
                    Haptics.selection()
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
                    .background(
                        ZStack {
                            if isSelected {
                                Capsule()
                                    .fill(site.accentColor)
                                    .shadow(color: site.accentColor.opacity(0.32), radius: 5, x: 0, y: 2)
                                    .matchedGeometryEffect(id: "activeSitePill", in: siteNamespace)
                            }
                        }
                    )
                }
                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.96))
            }
        }
        .padding(3)
        .background(Color(uiColor: .secondarySystemFill))
        .clipShape(Capsule())
        .animation(.spring(response: 0.30, dampingFraction: 0.80), value: viewModel.activeSite)
    }

    private func startEditing() {
        Haptics.light()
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

// MARK: - Isolated Progress Bar

private struct PageProgressBar: View {
    @ObservedObject var progressModel: WebProgressModel
    let accentColor: Color

    var body: some View {
        GeometryReader { geometry in
            let clamped = min(max(progressModel.progress, 0.04), 1.0)
            LinearGradient(
                colors: [accentColor.opacity(0.75), accentColor],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: geometry.size.width * CGFloat(clamped), height: 2.5)
            .shadow(color: accentColor.opacity(0.45), radius: 3, x: 0, y: 0)
            .animation(.easeOut(duration: 0.22), value: clamped)
        }
        .frame(height: progressModel.isVisible ? 2.5 : 0)
        .opacity(progressModel.isVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.22), value: progressModel.isVisible)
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

    @State private var isHaloPulsing = false
    @State private var swipeOffset: CGFloat = 0
    @State private var isHorizontalSwipe = false
    @State private var didCrossThreshold = false
    @State private var swipeDirection: Edge = .trailing

    private let swipeCommitThreshold: CGFloat = 26

    private var activeProvider: AIProvider {
        aiSettings.selectedProvider
    }

    var body: some View {
        HStack(spacing: 2) {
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
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            // Center swipeable AI switcher + trigger zone
            VStack(spacing: 4) {
                aiTriggerButton
                    .offset(x: swipeOffset)

                providerDotsRow
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .highPriorityGesture(providerSwipeGesture)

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
                        .frame(width: 38, height: 38)

                    if !aiSettings.isActiveProviderConfigured {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .offset(x: -5, y: 6)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
            .accessibilityLabel("Налаштування")
        }
        .padding(.horizontal, 8)
        .padding(.top, 7)
        .padding(.bottom, 5)
        .background(.bar)
        .overlay(
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.32))
                .frame(height: 0.5),
            alignment: .top
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: isTopBarCollapsed)
        .onChange(of: viewModel.isLoadingAI) { loading in
            isHaloPulsing = loading
        }
    }

    private var providerSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard !viewModel.isLoadingAI else { return }

                if !isHorizontalSwipe {
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.15 else {
                        return
                    }
                    isHorizontalSwipe = true
                }

                // Commit swipeDirection during drag so the outgoing view already has the right removalEdge
                let newDirection: Edge = value.translation.width < 0 ? .trailing : .leading
                if swipeDirection != newDirection {
                    swipeDirection = newDirection
                }

                let damped = value.translation.width * 0.38
                swipeOffset = min(max(damped, -18), 18)

                let crossed = abs(value.translation.width) >= swipeCommitThreshold
                if crossed && !didCrossThreshold {
                    didCrossThreshold = true
                    Haptics.selection()
                } else if !crossed && abs(value.translation.width) < 16 {
                    didCrossThreshold = false
                }
            }
            .onEnded { value in
                defer {
                    isHorizontalSwipe = false
                    didCrossThreshold = false
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                        swipeOffset = 0
                    }
                }

                guard !viewModel.isLoadingAI, isHorizontalSwipe else { return }

                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width

                if dx <= -swipeCommitThreshold || predicted <= -60 {
                    if !didCrossThreshold { Haptics.selection() }
                    stepProvider(by: 1)
                } else if dx >= swipeCommitThreshold || predicted >= 60 {
                    if !didCrossThreshold { Haptics.selection() }
                    stepProvider(by: -1)
                }
            }
    }

    private func stepProvider(by delta: Int) {
        let all = AIProvider.allCases
        guard let index = all.firstIndex(of: activeProvider) else { return }
        let nextIndex = (index + delta + all.count) % all.count
        swipeDirection = delta > 0 ? .trailing : .leading
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            aiSettings.selectedProvider = all[nextIndex]
        }
    }

    private func navButton(
        systemName: String,
        enabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            Haptics.light()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(enabled ? .primary : .secondary.opacity(0.32))
                .frame(width: 36, height: 38)
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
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

    private var providerDotsRow: some View {
        HStack(spacing: 4) {
            ForEach(AIProvider.allCases) { item in
                let isSelected = item == activeProvider
                let isReady = aiSettings.isConfigured(provider: item)

                Capsule()
                    .fill(
                        isSelected
                            ? item.accentColor
                            : (isReady ? Color.secondary.opacity(0.6) : Color.secondary.opacity(0.24))
                    )
                    .frame(width: isSelected ? 12 : 4, height: 3.5)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.80), value: activeProvider)
    }

    private var aiTriggerButton: some View {
        let insertionEdge = swipeDirection
        let removalEdge: Edge = swipeDirection == .trailing ? .leading : .trailing

        return Button(action: onAnalyze) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(swipeOffset > 6 ? 0.95 : 0.45))

                ZStack {
                    HStack(spacing: 5) {
                        if viewModel.isLoadingAI {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.78)
                        } else {
                            Image(systemName: activeProvider.iconName)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text(viewModel.isLoadingAI ? "Аналіз..." : activeProvider.shortButtonTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .id(activeProvider)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: insertionEdge).combined(with: .opacity),
                            removal: .move(edge: removalEdge).combined(with: .opacity)
                        )
                    )
                }
                .frame(maxWidth: .infinity)
                .clipped()

                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(swipeOffset < -6 ? 0.95 : 0.45))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .frame(minWidth: 96, maxWidth: 156, minHeight: 36, maxHeight: 36)
            .background(
                LinearGradient(
                    colors: aiButtonGradient,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
            )
            .shadow(
                color: activeProvider.accentColor.opacity(isHaloPulsing ? 0.55 : 0.30),
                radius: isHaloPulsing ? 12 : 6,
                x: 0,
                y: 3
            )
            .animation(.easeInOut(duration: 0.26), value: activeProvider)
            .animation(
                isHaloPulsing ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .easeOut(duration: 0.2),
                value: isHaloPulsing
            )
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.93))
        .disabled(viewModel.isLoadingAI)
        .contentShape(Capsule())
        .contextMenu {
            ForEach(AIProvider.allCases) { provider in
                Button(action: {
                    Haptics.selection()
                    aiSettings.selectedProvider = provider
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
        .accessibilityLabel("Запитати ШІ (\(activeProvider.displayName)). Свайпніть вліво або вправо для зміни провайдера.")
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
                    footer: Text("Підказка: свайпайте вліво або вправо по кнопці ШІ на нижній панелі (або утримуйте її), щоб миттєво перемикати провайдерів.")
                ) {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(AIProvider.allCases) { item in
                                    providerChip(for: item) {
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
                        .onAppear {
                            proxy.scrollTo(provider, anchor: .center)
                        }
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
                            }) {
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
                            Haptics.selection()
                            aiSettings.setModelID(preset.id, for: provider)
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
                                        .foregroundColor(provider.accentColor)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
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
                                    .transition(.scale.combined(with: .opacity))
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
    }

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
            Haptics.light()
        }
    }
}
