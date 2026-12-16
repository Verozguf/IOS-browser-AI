import SwiftUI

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

    @Published var conciseMode: Bool {
        didSet { defaults.set(conciseMode, forKey: Keys.conciseMode) }
    }

    @Published private var apiKeys: [AIProvider: String] = [:]
    @Published private var modelIDs: [AIProvider: String] = [:]

    private enum Keys {
        static let selectedProvider = "ai_provider"
        static let customEndpoint = "ai_custom_endpoint"
        static let imageQuality = "ai_image_quality"
        static let conciseMode = "ai_concise_mode"

        static func apiKey(for provider: AIProvider) -> String {
            switch provider {
            case .gemini: return "gemini_api_key" // Preserves key from earlier versions
            default: return "ai_api_key_\(provider.rawValue)"
            }
        }

        static func modelID(for provider: AIProvider) -> String {
            switch provider {
            case .gemini: return "gemini_model" // Preserves model from earlier versions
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

        if defaults.object(forKey: Keys.conciseMode) != nil {
            self.conciseMode = defaults.bool(forKey: Keys.conciseMode)
        } else {
            self.conciseMode = true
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
    }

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

    func modelID(for provider: AIProvider) -> String {
        let value = modelIDs[provider] ?? ""
        return value.isEmpty ? provider.defaultModelID : value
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

    var activeRequestConfig: AIRequestConfig {
        let provider = selectedProvider
        let resolvedModel = rawModelID(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        return AIRequestConfig(
            provider: provider,
            apiKey: apiKey(for: provider).trimmingCharacters(in: .whitespacesAndNewlines),
            modelID: resolvedModel.isEmpty ? provider.defaultModelID : resolvedModel,
            customEndpoint: customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            quality: imageQuality,
            concise: conciseMode
        )
    }
}
