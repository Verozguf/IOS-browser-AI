import SwiftUI
import UIKit

final class AISettingsStore: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var selectedProvider: AIProvider {
        didSet { defaults.set(selectedProvider.rawValue, forKey: Keys.selectedProvider) }
    }

    @Published var customEndpoint: String {
        didSet { defaults.set(customEndpoint, forKey: Keys.customEndpoint) }
    }

    @Published var imageQuality: ImageQualityOption {
        didSet { defaults.set(imageQuality.rawValue, forKey: Keys.imageQuality) }
    }

    @Published var captureMode: CaptureMode {
        didSet { defaults.set(captureMode.rawValue, forKey: Keys.captureMode) }
    }

    @Published var conciseMode: Bool {
        didSet { defaults.set(conciseMode, forKey: Keys.conciseMode) }
    }

    @Published var promptProfile: AIPromptProfile {
        didSet { defaults.set(promptProfile.rawValue, forKey: Keys.promptProfile) }
    }

    @Published var geminiThinkingLevel: GeminiThinkingLevel {
        didSet { defaults.set(geminiThinkingLevel.rawValue, forKey: Keys.geminiThinkingLevel) }
    }

    @Published var autoFallbackEnabled: Bool {
        didSet { defaults.set(autoFallbackEnabled, forKey: Keys.autoFallback) }
    }

    @Published var chatMemoryEnabled: Bool {
        didSet { defaults.set(chatMemoryEnabled, forKey: Keys.chatMemoryEnabled) }
    }

    @Published var customPrompt: String {
        didSet { defaults.set(customPrompt, forKey: Keys.customPrompt) }
    }

    @Published var cardOpacity: Double {
        didSet { defaults.set(cardOpacity, forKey: Keys.cardOpacity) }
    }

    @Published var compactPillMode: Bool {
        didSet { defaults.set(compactPillMode, forKey: Keys.compactPillMode) }
    }

    @Published var keepScreenAwake: Bool {
        didSet {
            defaults.set(keepScreenAwake, forKey: Keys.keepScreenAwake)
            applyIdleTimerSetting()
        }
    }

    @Published var bypassMode: BypassProtectionMode {
        didSet { defaults.set(bypassMode.rawValue, forKey: Keys.bypassMode) }
    }

    @Published var unlockCopySelection: Bool {
        didSet { defaults.set(unlockCopySelection, forKey: Keys.unlockCopySelection) }
    }

    @Published var adBlockEnabled: Bool {
        didSet { defaults.set(adBlockEnabled, forKey: Keys.adBlockEnabled) }
    }

    @Published var desktopModeEnabled: Bool {
        didSet { defaults.set(desktopModeEnabled, forKey: Keys.desktopModeEnabled) }
    }

    @Published var cheatSheetNotes: String {
        didSet { defaults.set(cheatSheetNotes, forKey: Keys.cheatSheetNotes) }
    }

    @Published var stealthShakeEnabled: Bool {
        didSet { defaults.set(stealthShakeEnabled, forKey: Keys.stealthShakeEnabled) }
    }

    @Published var stealthThreeFingerTapEnabled: Bool {
        didSet { defaults.set(stealthThreeFingerTapEnabled, forKey: Keys.stealthThreeFingerTapEnabled) }
    }

    @Published var stealthHideAIButton: Bool {
        didSet { defaults.set(stealthHideAIButton, forKey: Keys.stealthHideAIButton) }
    }

    @Published var stealthHideAllChrome: Bool {
        didSet { defaults.set(stealthHideAllChrome, forKey: Keys.stealthHideAllChrome) }
    }

    @Published var immersiveTwoFingerTapEnabled: Bool {
        didSet { defaults.set(immersiveTwoFingerTapEnabled, forKey: Keys.immersiveTwoFingerTapEnabled) }
    }

    @Published var whisperHoldToPeek: Bool {
        didSet { defaults.set(whisperHoldToPeek, forKey: Keys.whisperHoldToPeek) }
    }

    @Published var whisperHapticCodeEnabled: Bool {
        didSet { defaults.set(whisperHapticCodeEnabled, forKey: Keys.whisperHapticCodeEnabled) }
    }

    @Published var whisperHapticOnlyMode: Bool {
        didSet { defaults.set(whisperHapticOnlyMode, forKey: Keys.whisperHapticOnlyMode) }
    }

    @Published var whisperAutoFadeSeconds: Int {
        didSet { defaults.set(whisperAutoFadeSeconds, forKey: Keys.whisperAutoFadeSeconds) }
    }

    @Published var whisperMicroAnswerEnabled: Bool {
        didSet { defaults.set(whisperMicroAnswerEnabled, forKey: Keys.whisperMicroAnswerEnabled) }
    }

    @Published var whisperOpacity: Double {
        didSet { defaults.set(whisperOpacity, forKey: Keys.whisperOpacity) }
    }

    @Published var whisperFontSize: Double {
        didSet { defaults.set(whisperFontSize, forKey: Keys.whisperFontSize) }
    }

    @Published var autoSolveOnQuestionChange: Bool {
        didSet { defaults.set(autoSolveOnQuestionChange, forKey: Keys.autoSolveOnQuestionChange) }
    }

    @Published var whisperAudioEnabled: Bool {
        didSet { defaults.set(whisperAudioEnabled, forKey: Keys.whisperAudioEnabled) }
    }

    @Published var whisperAudioVolume: Double {
        didSet { defaults.set(whisperAudioVolume, forKey: Keys.whisperAudioVolume) }
    }

    @Published var hideAISettingsEnabled: Bool {
        didSet { defaults.set(hideAISettingsEnabled, forKey: Keys.hideAISettingsEnabled) }
    }

    @Published var workMode: AppWorkMode {
        didSet { defaults.set(workMode.rawValue, forKey: Keys.workMode) }
    }

    @Published var themePreference: AppThemePreference {
        didSet { defaults.set(themePreference.rawValue, forKey: Keys.themePreference) }
    }

    @Published var stealthClearAnswerEnabled: Bool {
        didSet { defaults.set(stealthClearAnswerEnabled, forKey: Keys.stealthClearAnswerEnabled) }
    }

    @Published var pageZoomPercent: Int {
        didSet { defaults.set(pageZoomPercent, forKey: Keys.pageZoomPercent) }
    }

    @Published var bookmarks: [BookmarkSite] {
        didSet { saveBookmarks() }
    }

    @Published var orderedProviders: [AIProvider] {
        didSet { saveProviderOrder() }
    }

    @Published private var apiKeys: [AIProvider: String] = [:]
    @Published private var modelIDs: [AIProvider: String] = [:]

    private enum Keys {
        static let selectedProvider = "ai_provider"
        static let workMode = "app_work_mode_v1"
        static let providerOrder = "ai_provider_order_v1"
        static let customEndpoint = "ai_custom_endpoint"
        static let imageQuality = "ai_image_quality"
        static let captureMode = "ai_capture_mode"
        static let conciseMode = "ai_concise_mode"
        static let promptProfile = "ai_prompt_profile"
        static let geminiThinkingLevel = "ai_gemini_thinking_level"
        static let autoFallback = "ai_auto_fallback"
        static let chatMemoryEnabled = "ai_chat_memory_enabled"
        static let customPrompt = "ai_custom_prompt"
        static let cardOpacity = "ai_card_opacity"
        static let compactPillMode = "ai_compact_pill_mode"
        static let keepScreenAwake = "app_keep_screen_awake"
        static let bypassMode = "browser_bypass_mode"
        static let unlockCopySelection = "browser_unlock_copy_selection"
        static let adBlockEnabled = "browser_adblock_enabled"
        static let desktopModeEnabled = "browser_desktop_mode"
        static let cheatSheetNotes = "app_cheat_sheet_notes"
        static let stealthShakeEnabled = "app_stealth_shake"
        static let stealthThreeFingerTapEnabled = "app_stealth_three_finger_tap"
        static let stealthHideAIButton = "app_stealth_hide_ai_button"
        static let stealthHideAllChrome = "app_stealth_hide_all_chrome"
        static let immersiveTwoFingerTapEnabled = "app_immersive_two_finger_tap"
        static let whisperHoldToPeek = "app_whisper_hold_to_peek"
        static let whisperHapticCodeEnabled = "app_whisper_haptic_code"
        static let whisperHapticOnlyMode = "app_whisper_haptic_only"
        static let whisperAutoFadeSeconds = "app_whisper_auto_fade_sec"
        static let whisperMicroAnswerEnabled = "app_whisper_micro_answer"
        static let whisperOpacity = "app_whisper_opacity"
        static let whisperFontSize = "app_whisper_font_size"
        static let autoSolveOnQuestionChange = "app_auto_solve_question"
        static let whisperAudioEnabled = "app_whisper_audio_enabled"
        static let whisperAudioVolume = "app_whisper_audio_volume"
        static let hideAISettingsEnabled = "app_hide_ai_settings"
        static let themePreference = "app_theme_preference_v1"
        static let stealthClearAnswerEnabled = "app_stealth_clear_answer_v1"
        static let pageZoomPercent = "browser_page_zoom"
        static let bookmarks = "browser_bookmarks_v1"

        static func apiKey(for provider: AIProvider) -> String {
            switch provider {
            case .gemini: return "gemini_api_key"
            default: return "ai_api_key_\(provider.rawValue)"
            }
        }

        static func modelID(for provider: AIProvider) -> String {
            switch provider {
            case .gemini: return "gemini_model"
            default: return "ai_model_\(provider.rawValue)"
            }
        }
    }

    init() {
        let savedProvider = defaults.string(forKey: Keys.selectedProvider)
            .flatMap(AIProvider.init(rawValue:)) ?? .gemini
        self.selectedProvider = savedProvider

        self.customEndpoint = defaults.string(forKey: Keys.customEndpoint) ?? ""

        let savedQuality = defaults.string(forKey: Keys.imageQuality)
            .flatMap(ImageQualityOption.init(rawValue:)) ?? .balanced
        self.imageQuality = savedQuality

        let savedCaptureMode = defaults.string(forKey: Keys.captureMode)
            .flatMap(CaptureMode.init(rawValue:)) ?? .screenAndText
        self.captureMode = savedCaptureMode

        self.conciseMode = defaults.object(forKey: Keys.conciseMode) != nil
            ? defaults.bool(forKey: Keys.conciseMode)
            : true

        let savedProfile = defaults.string(forKey: Keys.promptProfile)
            .flatMap(AIPromptProfile.init(rawValue:)) ?? .quickTest
        self.promptProfile = savedProfile

        let savedThinking = defaults.string(forKey: Keys.geminiThinkingLevel)
            .flatMap(GeminiThinkingLevel.init(rawValue:)) ?? .auto
        self.geminiThinkingLevel = savedThinking

        self.autoFallbackEnabled = defaults.object(forKey: Keys.autoFallback) != nil
            ? defaults.bool(forKey: Keys.autoFallback)
            : true

        self.chatMemoryEnabled = defaults.object(forKey: Keys.chatMemoryEnabled) != nil
            ? defaults.bool(forKey: Keys.chatMemoryEnabled)
            : true

        self.customPrompt = defaults.string(forKey: Keys.customPrompt) ?? ""

        let savedOpacity = defaults.object(forKey: Keys.cardOpacity) != nil
            ? defaults.double(forKey: Keys.cardOpacity)
            : 0.95
        self.cardOpacity = min(max(savedOpacity, 0.45), 1.0)
        self.compactPillMode = defaults.bool(forKey: Keys.compactPillMode)

        self.keepScreenAwake = defaults.object(forKey: Keys.keepScreenAwake) != nil
            ? defaults.bool(forKey: Keys.keepScreenAwake)
            : true

        let savedBypassMode = defaults.string(forKey: Keys.bypassMode)
            .flatMap(BypassProtectionMode.init(rawValue:)) ?? .stealth
        self.bypassMode = savedBypassMode

        self.unlockCopySelection = defaults.object(forKey: Keys.unlockCopySelection) != nil
            ? defaults.bool(forKey: Keys.unlockCopySelection)
            : true

        self.adBlockEnabled = defaults.object(forKey: Keys.adBlockEnabled) != nil
            ? defaults.bool(forKey: Keys.adBlockEnabled)
            : true

        self.desktopModeEnabled = defaults.bool(forKey: Keys.desktopModeEnabled)
        self.cheatSheetNotes = defaults.string(forKey: Keys.cheatSheetNotes) ?? ""

        self.stealthShakeEnabled = defaults.object(forKey: Keys.stealthShakeEnabled) != nil
            ? defaults.bool(forKey: Keys.stealthShakeEnabled)
            : true

        self.stealthThreeFingerTapEnabled = defaults.object(forKey: Keys.stealthThreeFingerTapEnabled) != nil
            ? defaults.bool(forKey: Keys.stealthThreeFingerTapEnabled)
            : true

        self.stealthHideAIButton = defaults.object(forKey: Keys.stealthHideAIButton) != nil
            ? defaults.bool(forKey: Keys.stealthHideAIButton)
            : true

        self.stealthHideAllChrome = defaults.object(forKey: Keys.stealthHideAllChrome) != nil
            ? defaults.bool(forKey: Keys.stealthHideAllChrome)
            : true

        self.immersiveTwoFingerTapEnabled = defaults.object(forKey: Keys.immersiveTwoFingerTapEnabled) != nil
            ? defaults.bool(forKey: Keys.immersiveTwoFingerTapEnabled)
            : true

        self.whisperHoldToPeek = defaults.bool(forKey: Keys.whisperHoldToPeek)
        self.whisperHapticCodeEnabled = defaults.bool(forKey: Keys.whisperHapticCodeEnabled)
        self.whisperHapticOnlyMode = defaults.bool(forKey: Keys.whisperHapticOnlyMode)

        let savedFade = defaults.object(forKey: Keys.whisperAutoFadeSeconds) != nil
            ? defaults.integer(forKey: Keys.whisperAutoFadeSeconds)
            : 5
        self.whisperAutoFadeSeconds = [0, 3, 5, 8].contains(savedFade) ? savedFade : 5

        self.whisperMicroAnswerEnabled = defaults.object(forKey: Keys.whisperMicroAnswerEnabled) != nil
            ? defaults.bool(forKey: Keys.whisperMicroAnswerEnabled)
            : true

        let savedWhisperOpacity = defaults.object(forKey: Keys.whisperOpacity) != nil
            ? defaults.double(forKey: Keys.whisperOpacity)
            : 0.25
        self.whisperOpacity = min(max(savedWhisperOpacity, 0.10), 0.55)

        let savedWhisperFont = defaults.object(forKey: Keys.whisperFontSize) != nil
            ? defaults.double(forKey: Keys.whisperFontSize)
            : 10.5
        self.whisperFontSize = min(max(savedWhisperFont, 9.0), 12.5)

        self.autoSolveOnQuestionChange = defaults.bool(forKey: Keys.autoSolveOnQuestionChange)
        self.whisperAudioEnabled = defaults.bool(forKey: Keys.whisperAudioEnabled)
        let savedAudioVolume = defaults.object(forKey: Keys.whisperAudioVolume) != nil
            ? defaults.double(forKey: Keys.whisperAudioVolume)
            : 0.35
        self.whisperAudioVolume = min(max(savedAudioVolume, 0.10), 1.0)
        self.hideAISettingsEnabled = defaults.bool(forKey: Keys.hideAISettingsEnabled)
        let savedWorkMode = defaults.string(forKey: Keys.workMode)
            .flatMap(AppWorkMode.init(rawValue:)) ?? .atHome
        self.workMode = savedWorkMode

        let savedTheme = defaults.string(forKey: Keys.themePreference)
            .flatMap(AppThemePreference.init(rawValue:)) ?? .system
        self.themePreference = savedTheme

        self.stealthClearAnswerEnabled = defaults.bool(forKey: Keys.stealthClearAnswerEnabled)

        let savedZoom = defaults.object(forKey: Keys.pageZoomPercent) != nil
            ? defaults.integer(forKey: Keys.pageZoomPercent)
            : 100
        self.pageZoomPercent = min(max(savedZoom, 70), 150)

        if let data = defaults.data(forKey: Keys.bookmarks),
           let decoded = try? JSONDecoder().decode([BookmarkSite].self, from: data),
           !decoded.isEmpty {
            self.bookmarks = decoded
        } else {
            self.bookmarks = BookmarkSite.defaultBookmarks
        }

        let rawOrder = defaults.stringArray(forKey: Keys.providerOrder) ?? []
        var sanitizedOrder: [AIProvider] = []
        for raw in rawOrder {
            if let item = AIProvider(rawValue: raw), !sanitizedOrder.contains(item) {
                sanitizedOrder.append(item)
            }
        }
        for item in AIProvider.allCases where !sanitizedOrder.contains(item) {
            sanitizedOrder.append(item)
        }
        self.orderedProviders = sanitizedOrder

        var loadedKeys: [AIProvider: String] = [:]
        var loadedModels: [AIProvider: String] = [:]
        for provider in AIProvider.allCases {
            loadedKeys[provider] = defaults.string(forKey: Keys.apiKey(for: provider)) ?? ""
            var savedModel = defaults.string(forKey: Keys.modelID(for: provider)) ?? ""
            if provider == .gemini && savedModel == "gemini-2.5-flash" {
                savedModel = provider.defaultModelID
                defaults.set(savedModel, forKey: Keys.modelID(for: provider))
            }
            if provider == .deepseek && (savedModel == "deepseek-chat" || savedModel == "deepseek-reasoner") {
                savedModel = provider.defaultModelID
                defaults.set(savedModel, forKey: Keys.modelID(for: provider))
            }
            loadedModels[provider] = savedModel.isEmpty ? provider.defaultModelID : savedModel
        }
        self.apiKeys = loadedKeys
        self.modelIDs = loadedModels

        applyIdleTimerSetting()
    }

    var isDefaultProviderOrder: Bool {
        orderedProviders == AIProvider.allCases
    }

    @discardableResult
    func moveProvider(_ provider: AIProvider, by delta: Int) -> Bool {
        guard let currentIndex = orderedProviders.firstIndex(of: provider) else { return false }
        let targetIndex = currentIndex + delta
        guard targetIndex >= 0 && targetIndex < orderedProviders.count else { return false }
        var updated = orderedProviders
        updated.swapAt(currentIndex, targetIndex)
        orderedProviders = updated
        return true
    }

    func resetProviderOrder() {
        orderedProviders = AIProvider.allCases
    }

    private func saveProviderOrder() {
        defaults.set(orderedProviders.map(\.rawValue), forKey: Keys.providerOrder)
    }

    func applyIdleTimerSetting() {
        let shouldDisable = keepScreenAwake
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = shouldDisable
        }
    }

    // MARK: - Provider Keys & Models

    func apiKey(for provider: AIProvider) -> String {
        apiKeys[provider] ?? ""
    }

    func setAPIKey(_ value: String, for provider: AIProvider) {
        apiKeys[provider] = value
        defaults.set(value, forKey: Keys.apiKey(for: provider))
    }

    func apiKeyBinding(for provider: AIProvider) -> Binding<String> {
        Binding(
            get: { self.apiKey(for: provider) },
            set: { self.setAPIKey($0, for: provider) }
        )
    }

    func rawModelID(for provider: AIProvider) -> String {
        modelIDs[provider] ?? ""
    }

    func setModelID(_ value: String, for provider: AIProvider) {
        modelIDs[provider] = value
        defaults.set(value, forKey: Keys.modelID(for: provider))
    }

    func modelIDBinding(for provider: AIProvider) -> Binding<String> {
        Binding(
            get: { self.rawModelID(for: provider) },
            set: { self.setModelID($0, for: provider) }
        )
    }

    func isConfigured(provider: AIProvider) -> Bool {
        switch provider {
        case .custom:
            let hasURL = !customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasModel = !rawModelID(for: .custom).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return hasURL && hasModel
        default:
            return !apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var isActiveProviderConfigured: Bool {
        isConfigured(provider: selectedProvider)
    }

    var configuredFallbackCount: Int {
        AIProvider.allCases.filter { $0 != selectedProvider && isConfigured(provider: $0) }.count
    }

    func requestConfig(
        for provider: AIProvider,
        detailed: Bool = false,
        microAnswer: Bool = false,
        modelOverride: String? = nil,
        thinkingOverride: GeminiThinkingLevel? = nil
    ) -> AIRequestConfig {
        let resolvedModel = (modelOverride ?? rawModelID(for: provider)).trimmingCharacters(in: .whitespacesAndNewlines)
        return AIRequestConfig(
            provider: provider,
            apiKey: apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            modelID: resolvedModel.isEmpty ? provider.defaultModelID : resolvedModel,
            customEndpoint: customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            quality: imageQuality,
            captureMode: captureMode,
            concise: conciseMode,
            promptProfile: promptProfile,
            thinkingLevel: thinkingOverride ?? geminiThinkingLevel,
            customPrompt: customPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
            detailedOverride: detailed,
            microAnswerOverride: microAnswer,
            chatMemoryEnabled: chatMemoryEnabled
        )
    }

    var activeRequestConfig: AIRequestConfig {
        requestConfig(for: selectedProvider)
    }

    func requestQueue(detailed: Bool = false, microAnswer: Bool = false) -> [AIRequestConfig] {
        let primary = requestConfig(for: selectedProvider, detailed: detailed, microAnswer: microAnswer)
        guard autoFallbackEnabled else { return [primary] }

        var queue = [primary]

        // 1. Intra-Gemini fallback ladder on the same API key (bypasses single-model 503 high-demand spikes)
        if selectedProvider == .gemini && isConfigured(provider: .gemini) {
            let primaryLower = primary.modelID.lowercased()
            let ladder: [(modelID: String, thinking: GeminiThinkingLevel)]
            if primaryLower.contains("flash-lite") {
                ladder = [
                    ("gemini-3.6-flash", .low),
                    ("gemini-3.8-flash", .low)
                ]
            } else if primaryLower.contains("3.8-flash") {
                ladder = [
                    ("gemini-3.6-flash", .low),
                    ("gemini-3.5-flash-lite", .auto)
                ]
            } else if primaryLower.contains("3.6-flash") {
                ladder = [
                    ("gemini-3.8-flash", .low),
                    ("gemini-3.5-flash-lite", .auto)
                ]
            } else if primaryLower.contains("hydrogen") {
                ladder = [
                    ("gemini-3.8-flash", .medium),
                    ("gemini-3.6-flash", .low),
                    ("gemini-3.5-flash-lite", .auto)
                ]
            } else {
                // Neon, Carbon, or custom Gemini model
                ladder = [
                    ("gemini-4-hydrogen", .medium),
                    ("gemini-3.8-flash", .medium),
                    ("gemini-3.5-flash-lite", .auto)
                ]
            }

            for step in ladder where step.modelID.lowercased() != primaryLower {
                queue.append(
                    requestConfig(
                        for: .gemini,
                        detailed: detailed,
                        microAnswer: microAnswer,
                        modelOverride: step.modelID,
                        thinkingOverride: step.thinking
                    )
                )
            }
        }

        // 2. Cross-provider fallbacks in user's custom priority order
        for candidate in orderedProviders where candidate != selectedProvider && isConfigured(provider: candidate) {
            queue.append(requestConfig(for: candidate, detailed: detailed, microAnswer: microAnswer))
        }
        return queue
    }

    /// Selects the strongest alternative AI model/provider to double-check an existing answer.
    func verificationTarget(for entry: AIAnswerEntry?) -> (label: String, configs: [AIRequestConfig])? {
        guard let entry = entry, !entry.isError, !entry.isConsensus else { return nil }

        let entryModelLower = entry.modelID.lowercased()
        let isAlreadyHydrogen = entry.provider == .gemini &&
            (entryModelLower.contains("hydrogen") || entry.modelBadge.lowercased().contains("hydrogen"))
        let isAlreadyNeonOrCarbon = entry.provider == .gemini &&
            (entryModelLower.contains("neon") || entryModelLower.contains("carbon"))

        // 1. Prefer Gemini 4 Hydrogen (high thinking) if Gemini is configured and wasn't already used at high
        if isConfigured(provider: .gemini), !isAlreadyHydrogen, !isAlreadyNeonOrCarbon {
            let hydrogenConfig = requestConfig(
                for: .gemini,
                detailed: false,
                modelOverride: "gemini-4-hydrogen",
                thinkingOverride: .high
            )
            return ("Hydrogen", [hydrogenConfig])
        }

        // 2. Otherwise pick another configured provider in user's preferred order
        if let alternate = orderedProviders.first(where: { $0 != entry.provider && isConfigured(provider: $0) }) {
            let altConfig = requestConfig(for: alternate, detailed: false)
            return (alternate.shortButtonTitle, [altConfig])
        }

        // 3. If answered by Hydrogen at low/medium thinking, allow 1-tap deep re-check at high
        if isAlreadyHydrogen, entry.thinkingLevel == .low || entry.thinkingLevel == .medium {
            let deepHydrogen = requestConfig(
                for: .gemini,
                detailed: false,
                modelOverride: "gemini-4-hydrogen",
                thinkingOverride: .high
            )
            return ("Глибоко", [deepHydrogen])
        }

        return nil
    }

    /// Picks two distinct AI configs to run in parallel for 2x Consensus verification.
    func consensusPair() -> (primary: AIRequestConfig, secondary: AIRequestConfig)? {
        let primary = requestConfig(for: selectedProvider, detailed: false)
        guard isConfigured(provider: selectedProvider) else { return nil }

        // 1. Prefer a second distinct configured provider in user's preferred order
        if let secondProvider = orderedProviders.first(where: { $0 != selectedProvider && isConfigured(provider: $0) }) {
            if secondProvider == .gemini {
                let hydrogen = requestConfig(
                    for: .gemini,
                    detailed: false,
                    modelOverride: "gemini-4-hydrogen",
                    thinkingOverride: .high
                )
                return (primary, hydrogen)
            }
            let secondary = requestConfig(for: secondProvider, detailed: false)
            return (primary, secondary)
        }

        // 2. If only Gemini is configured, pair active model with Gemini 4 Hydrogen or Gemini 3.8 Flash
        if selectedProvider == .gemini {
            let primaryLower = primary.modelID.lowercased()
            if primaryLower.contains("hydrogen") {
                let flash38 = requestConfig(
                    for: .gemini,
                    detailed: false,
                    modelOverride: "gemini-3.8-flash",
                    thinkingOverride: .medium
                )
                return (primary, flash38)
            } else {
                let hydrogen = requestConfig(
                    for: .gemini,
                    detailed: false,
                    modelOverride: "gemini-4-hydrogen",
                    thinkingOverride: .high
                )
                return (primary, hydrogen)
            }
        }

        // 3. Single non-Gemini provider with a second preset model
        if let alternatePreset = selectedProvider.presets.first(where: { $0.id != primary.modelID }) {
            let secondary = requestConfig(for: selectedProvider, detailed: false, modelOverride: alternatePreset.id)
            return (primary, secondary)
        }

        return nil
    }

    // MARK: - 1-Tap Fast / Precision Mode

    var isPrecisionMode: Bool {
        let modelLower = activeRequestConfig.modelID.lowercased()
        switch selectedProvider {
        case .gemini:
            return modelLower.contains("hydrogen") ||
                modelLower.contains("neon") ||
                modelLower.contains("carbon") ||
                modelLower.contains("3.8-flash") ||
                modelLower.contains("pro")
        case .deepseek:
            return modelLower.contains("pro")
        case .openai:
            return !modelLower.contains("nano")
        case .anthropic:
            return modelLower.contains("sonnet") || modelLower.contains("opus")
        case .groq:
            return modelLower.contains("maverick")
        case .openrouter:
            return modelLower.contains("nemotron")
        case .custom:
            return imageQuality == .high
        }
    }

    @discardableResult
    func togglePrecisionMode() -> String {
        let switchToPrecision = !isPrecisionMode
        switch selectedProvider {
        case .gemini:
            if switchToPrecision {
                setModelID("gemini-4-hydrogen", for: .gemini)
                geminiThinkingLevel = .high
                imageQuality = .balanced
            } else {
                setModelID("gemini-3.5-flash-lite", for: .gemini)
                geminiThinkingLevel = .low
                imageQuality = .fast
            }
        case .deepseek:
            setModelID(switchToPrecision ? "deepseek-v4-pro" : "deepseek-flash", for: .deepseek)
            imageQuality = switchToPrecision ? .balanced : .fast
        case .openai:
            setModelID(switchToPrecision ? "gpt-5-mini" : "gpt-5-nano", for: .openai)
            imageQuality = switchToPrecision ? .balanced : .fast
        case .anthropic:
            setModelID(switchToPrecision ? "claude-sonnet-5-5" : "claude-haiku-5-5", for: .anthropic)
            imageQuality = switchToPrecision ? .balanced : .fast
        case .groq:
            setModelID(
                switchToPrecision
                    ? "meta-llama/llama-4-maverick-17b-128e-instruct"
                    : "meta-llama/llama-4-scout-17b-16e-instruct",
                for: .groq
            )
            imageQuality = switchToPrecision ? .balanced : .fast
        case .openrouter:
            setModelID(
                switchToPrecision
                    ? "nvidia/nemotron-3.5-super-vl:free"
                    : "google/gemma-4-31b-it:free",
                for: .openrouter
            )
            imageQuality = switchToPrecision ? .balanced : .fast
        case .custom:
            imageQuality = switchToPrecision ? .high : .fast
        }

        let badge = activeRequestConfig.badgeText
        return switchToPrecision ? "Точно · \(badge)" : "Швидко · \(badge)"
    }

    // MARK: - 1-Tap Exam Mode Preset

    var isExamPresetActive: Bool {
        whisperMicroAnswerEnabled &&
            whisperHapticCodeEnabled &&
            whisperAutoFadeSeconds == 3 &&
            stealthHideAllChrome &&
            keepScreenAwake &&
            bypassMode == .stealth
    }

    func applyExamPreset() {
        workMode = .inClass
        bypassMode = .stealth
        keepScreenAwake = true
        stealthHideAIButton = true
        stealthHideAllChrome = true
        compactPillMode = true
        whisperMicroAnswerEnabled = true
        whisperHapticCodeEnabled = true
        whisperHoldToPeek = false
        whisperAutoFadeSeconds = 3
        whisperOpacity = min(whisperOpacity, 0.20)
        whisperFontSize = min(whisperFontSize, 10.0)
    }

    func restoreNormalPreset() {
        workMode = .atHome
        whisperHapticCodeEnabled = false
        whisperHapticOnlyMode = false
        whisperHoldToPeek = false
        autoSolveOnQuestionChange = false
        whisperAudioEnabled = false
        whisperAutoFadeSeconds = 5
        whisperOpacity = 0.25
        whisperFontSize = 10.5
    }

    // MARK: - Bookmarks & Zoom

    @discardableResult
    func addBookmark(_ site: BookmarkSite) -> Bool {
        let newKey = BookmarkSite.normalizedURLKey(site.urlString)
        guard !bookmarks.contains(where: { BookmarkSite.normalizedURLKey($0.urlString) == newKey }) else {
            return false
        }
        bookmarks.append(site)
        return true
    }

    func removeBookmark(id: String) {
        guard bookmarks.count > 1 else { return }
        bookmarks.removeAll { $0.id == id }
    }

    func resetBookmarks() {
        bookmarks = BookmarkSite.defaultBookmarks
    }

    func adjustZoom(by delta: Int) {
        pageZoomPercent = min(max(pageZoomPercent + delta, 70), 150)
    }

    private func saveBookmarks() {
        if let encoded = try? JSONEncoder().encode(bookmarks) {
            defaults.set(encoded, forKey: Keys.bookmarks)
        }
    }
}
