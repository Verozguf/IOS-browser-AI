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

    @Published var autoFallbackEnabled: Bool {
        didSet { defaults.set(autoFallbackEnabled, forKey: Keys.autoFallback) }
    }

    @Published var customPrompt: String {
        didSet { defaults.set(customPrompt, forKey: Keys.customPrompt) }
    }

    @Published var cardOpacity: Double {
        didSet { defaults.set(cardOpacity, forKey: Keys.cardOpacity) }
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

    @Published var stealthShakeEnabled: Bool {
        didSet { defaults.set(stealthShakeEnabled, forKey: Keys.stealthShakeEnabled) }
    }

    @Published var stealthHideAIButton: Bool {
        didSet { defaults.set(stealthHideAIButton, forKey: Keys.stealthHideAIButton) }
    }

    @Published var pageZoomPercent: Int {
        didSet { defaults.set(pageZoomPercent, forKey: Keys.pageZoomPercent) }
    }

    @Published var bookmarks: [BookmarkSite] {
        didSet { saveBookmarks() }
    }

    @Published private var apiKeys: [AIProvider: String] = [:]
    @Published private var modelIDs: [AIProvider: String] = [:]

    private enum Keys {
        static let selectedProvider = "ai_provider"
        static let customEndpoint = "ai_custom_endpoint"
        static let imageQuality = "ai_image_quality"
        static let captureMode = "ai_capture_mode"
        static let conciseMode = "ai_concise_mode"
        static let autoFallback = "ai_auto_fallback"
        static let customPrompt = "ai_custom_prompt"
        static let cardOpacity = "ai_card_opacity"
        static let keepScreenAwake = "app_keep_screen_awake"
        static let bypassMode = "browser_bypass_mode"
        static let unlockCopySelection = "browser_unlock_copy_selection"
        static let stealthShakeEnabled = "app_stealth_shake"
        static let stealthHideAIButton = "app_stealth_hide_ai_button"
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

        self.autoFallbackEnabled = defaults.object(forKey: Keys.autoFallback) != nil
            ? defaults.bool(forKey: Keys.autoFallback)
            : true

        self.customPrompt = defaults.string(forKey: Keys.customPrompt) ?? ""

        let savedOpacity = defaults.object(forKey: Keys.cardOpacity) != nil
            ? defaults.double(forKey: Keys.cardOpacity)
            : 0.95
        self.cardOpacity = min(max(savedOpacity, 0.45), 1.0)

        self.keepScreenAwake = defaults.object(forKey: Keys.keepScreenAwake) != nil
            ? defaults.bool(forKey: Keys.keepScreenAwake)
            : true

        let savedBypassMode = defaults.string(forKey: Keys.bypassMode)
            .flatMap(BypassProtectionMode.init(rawValue:)) ?? .stealth
        self.bypassMode = savedBypassMode

        self.unlockCopySelection = defaults.object(forKey: Keys.unlockCopySelection) != nil
            ? defaults.bool(forKey: Keys.unlockCopySelection)
            : true

        self.stealthShakeEnabled = defaults.object(forKey: Keys.stealthShakeEnabled) != nil
            ? defaults.bool(forKey: Keys.stealthShakeEnabled)
            : true

        self.stealthHideAIButton = defaults.object(forKey: Keys.stealthHideAIButton) != nil
            ? defaults.bool(forKey: Keys.stealthHideAIButton)
            : true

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

        var loadedKeys: [AIProvider: String] = [:]
        var loadedModels: [AIProvider: String] = [:]
        for provider in AIProvider.allCases {
            loadedKeys[provider] = defaults.string(forKey: Keys.apiKey(for: provider)) ?? ""
            var savedModel = defaults.string(forKey: Keys.modelID(for: provider)) ?? ""
            if provider == .gemini && savedModel == "gemini-2.5-flash" {
                savedModel = provider.defaultModelID
                defaults.set(savedModel, forKey: Keys.modelID(for: provider))
            }
            loadedModels[provider] = savedModel.isEmpty ? provider.defaultModelID : savedModel
        }
        self.apiKeys = loadedKeys
        self.modelIDs = loadedModels

        applyIdleTimerSetting()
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

    func requestConfig(for provider: AIProvider, detailed: Bool = false) -> AIRequestConfig {
        let resolvedModel = rawModelID(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        return AIRequestConfig(
            provider: provider,
            apiKey: apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            modelID: resolvedModel.isEmpty ? provider.defaultModelID : resolvedModel,
            customEndpoint: customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            quality: imageQuality,
            captureMode: captureMode,
            concise: conciseMode,
            customPrompt: customPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
            detailedOverride: detailed
        )
    }

    var activeRequestConfig: AIRequestConfig {
        requestConfig(for: selectedProvider)
    }

    func requestQueue(detailed: Bool = false) -> [AIRequestConfig] {
        let primary = requestConfig(for: selectedProvider, detailed: detailed)
        guard autoFallbackEnabled else { return [primary] }

        var queue = [primary]
        for candidate in AIProvider.allCases where candidate != selectedProvider && isConfigured(provider: candidate) {
            queue.append(requestConfig(for: candidate, detailed: detailed))
        }
        return queue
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
