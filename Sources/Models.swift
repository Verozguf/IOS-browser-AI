import SwiftUI

enum QuickSite: String, CaseIterable, Identifiable {
    case naurok
    case vseosvita

    var id: String { rawValue }

    var title: String {
        switch self {
        case .naurok: return "На Урок"
        case .vseosvita: return "Всеосвіта"
        }
    }

    var iconName: String {
        switch self {
        case .naurok: return "graduationcap.fill"
        case .vseosvita: return "book.fill"
        }
    }

    var urlString: String {
        switch self {
        case .naurok: return "https://naurok.com.ua/test/join"
        case .vseosvita: return "https://vseosvita.ua/go"
        }
    }

    var hostSuffixes: [String] {
        switch self {
        case .naurok: return ["naurok.com.ua", "naurok.ua"]
        case .vseosvita: return ["vseosvita.ua"]
        }
    }

    var accentColor: Color {
        switch self {
        case .naurok: return Color(red: 0.96, green: 0.52, blue: 0.14)
        case .vseosvita: return Color(red: 0.16, green: 0.62, blue: 0.45)
        }
    }

    static func matching(url: URL?) -> QuickSite? {
        guard let host = url?.host?.lowercased() else { return nil }
        return allCases.first { site in
            site.hostSuffixes.contains { suffix in
                host == suffix || host.hasSuffix(".\(suffix)")
            }
        }
    }
}

struct AIModelPreset: Identifiable, Hashable {
    let id: String
    let displayName: String
    let subtitle: String
}

enum AIProvider: String, CaseIterable, Identifiable {
    case gemini
    case openrouter
    case groq
    case openai
    case anthropic
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini: return "Gemini"
        case .openrouter: return "OpenRouter"
        case .groq: return "Groq"
        case .openai: return "OpenAI"
        case .anthropic: return "Claude"
        case .custom: return "Custom API"
        }
    }

    var shortButtonTitle: String {
        switch self {
        case .custom: return "Custom"
        default: return displayName
        }
    }

    var iconName: String {
        switch self {
        case .gemini: return "sparkles"
        case .openrouter: return "network"
        case .groq: return "bolt.fill"
        case .openai: return "bubble.left.and.bubble.right.fill"
        case .anthropic: return "brain.head.profile"
        case .custom: return "server.rack"
        }
    }

    var accentColor: Color {
        switch self {
        case .gemini: return .purple
        case .openrouter: return .indigo
        case .groq: return .orange
        case .openai: return .green
        case .anthropic: return Color(red: 0.82, green: 0.46, blue: 0.28)
        case .custom: return .blue
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .gemini: return "AIza..."
        case .openrouter: return "sk-or-v1-..."
        case .groq: return "gsk_..."
        case .openai: return "sk-..."
        case .anthropic: return "sk-ant-..."
        case .custom: return "API ключ (необов'язково для локальних)"
        }
    }

    var requiresAPIKey: Bool {
        self != .custom
    }

    var consoleTitle: String? {
        switch self {
        case .gemini: return "Google AI Studio"
        case .openrouter: return "OpenRouter Keys"
        case .groq: return "Groq Console"
        case .openai: return "OpenAI API Keys"
        case .anthropic: return "Anthropic Console"
        case .custom: return nil
        }
    }

    var consoleURL: URL? {
        switch self {
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")
        case .openrouter: return URL(string: "https://openrouter.ai/keys")
        case .groq: return URL(string: "https://console.groq.com/keys")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .anthropic: return URL(string: "https://console.anthropic.com/settings/keys")
        case .custom: return nil
        }
    }

    var keyFooterHint: String {
        switch self {
        case .gemini:
            return "Безкоштовний ключ у Google AI Studio. Ключ зберігається лише локально на вашому пристрої."
        case .openrouter:
            return "Один ключ для десятків моделей (GPT, Claude, Gemini, Gemma, Nemotron), включно з безкоштовними (:free)."
        case .groq:
            return "Надшвидкий API із безкоштовним тарифом. Переконайтеся, що обрана модель підтримує зображення (Vision)."
        case .openai:
            return "Потрібен API-ключ OpenAI з активним балансом."
        case .anthropic:
            return "Потрібен API-ключ Anthropic Console з активним балансом."
        case .custom:
            return "Будь-який OpenAI-сумісний сервер (/v1/chat/completions) із підтримкою Vision (наприклад, проксі або локальний Ollama)."
        }
    }

    var defaultModelID: String {
        presets.first?.id ?? "gpt-4o-mini"
    }

    var presets: [AIModelPreset] {
        switch self {
        case .gemini:
            return [
                AIModelPreset(
                    id: "gemini-3.5-flash-lite",
                    displayName: "Gemini 3.5 Flash-Lite",
                    subtitle: "Швидка, безкоштовний тариф (рекомендовано)"
                ),
                AIModelPreset(
                    id: "gemini-3.6-flash",
                    displayName: "Gemini 3.6 Flash",
                    subtitle: "Розумніша для складних задач (Free Tier)"
                ),
                AIModelPreset(
                    id: "gemini-3.1-flash-lite",
                    displayName: "Gemini 3.1 Flash-Lite",
                    subtitle: "Запасна легка модель (Free Tier)"
                )
            ]
        case .openrouter:
            return [
                AIModelPreset(
                    id: "nvidia/nemotron-3.5-super-vl:free",
                    displayName: "Nemotron 3.5 Super VL",
                    subtitle: "Потужна Vision-модель, безкоштовно (:free)"
                ),
                AIModelPreset(
                    id: "google/gemma-4-31b-it:free",
                    displayName: "Gemma 4 31B",
                    subtitle: "Мультимодальна модель Google (:free)"
                ),
                AIModelPreset(
                    id: "openrouter/free",
                    displayName: "OpenRouter Free Auto",
                    subtitle: "Авто-вибір доступної безкоштовної моделі"
                )
            ]
        case .groq:
            return [
                AIModelPreset(
                    id: "meta-llama/llama-4-maverick-17b-128e-instruct",
                    displayName: "Llama 4 Maverick",
                    subtitle: "Швидка мультимодальна Vision-модель"
                ),
                AIModelPreset(
                    id: "meta-llama/llama-4-scout-17b-16e-instruct",
                    displayName: "Llama 4 Scout",
                    subtitle: "Легка мультимодальна модель"
                )
            ]
        case .openai:
            return [
                AIModelPreset(
                    id: "gpt-5-mini",
                    displayName: "GPT-5 mini",
                    subtitle: "Швидка й точна мультимодальна модель"
                ),
                AIModelPreset(
                    id: "gpt-5-nano",
                    displayName: "GPT-5 nano",
                    subtitle: "Найшвидша та найдешевша модель"
                ),
                AIModelPreset(
                    id: "gpt-4.1-mini",
                    displayName: "GPT-4.1 mini",
                    subtitle: "Збалансована Vision-модель"
                ),
                AIModelPreset(
                    id: "gpt-4o-mini",
                    displayName: "GPT-4o mini",
                    subtitle: "Класична Vision-модель"
                )
            ]
        case .anthropic:
            return [
                AIModelPreset(
                    id: "claude-haiku-5-5",
                    displayName: "Claude Haiku 5.5",
                    subtitle: "Швидка й економна Vision-модель"
                ),
                AIModelPreset(
                    id: "claude-sonnet-5-5",
                    displayName: "Claude Sonnet 5.5",
                    subtitle: "Оптимальна точність для складних тестів"
                ),
                AIModelPreset(
                    id: "claude-opus-5-5",
                    displayName: "Claude Opus 5.5",
                    subtitle: "Максимальна якість аналізу"
                )
            ]
        case .custom:
            return []
        }
    }

    var endpointURLString: String? {
        switch self {
        case .gemini: return nil
        case .openrouter: return "https://openrouter.ai/api/v1/chat/completions"
        case .groq: return "https://api.groq.com/openai/v1/chat/completions"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .anthropic: return "https://api.anthropic.com/v1/messages"
        case .custom: return nil
        }
    }
}

struct AIRequestConfig {
    let provider: AIProvider
    let apiKey: String
    let modelID: String
    let customEndpoint: String
    let quality: ImageQualityOption
    let concise: Bool

    var badgeText: String {
        let trimmedModel = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case .gemini:
            if trimmedModel == "gemini-3.5-flash-lite" { return "Gemini 3.5" }
            if trimmedModel == "gemini-3.6-flash" { return "Gemini 3.6" }
            if trimmedModel == "gemini-3.1-flash-lite" { return "Gemini 3.1" }
            return "Gemini"
        case .openrouter:
            return "OpenRouter"
        case .groq:
            return "Groq"
        case .openai:
            return trimmedModel.isEmpty ? "OpenAI" : trimmedModel
        case .anthropic:
            if trimmedModel.contains("haiku") { return "Claude Haiku" }
            if trimmedModel.contains("sonnet") { return "Claude Sonnet" }
            if trimmedModel.contains("opus") { return "Claude Opus" }
            return "Claude"
        case .custom:
            return trimmedModel.isEmpty ? "Custom" : String(trimmedModel.prefix(16))
        }
    }
}

enum ImageQualityOption: String, CaseIterable, Identifiable {
    case fast
    case balanced
    case high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return "Швидко"
        case .balanced: return "Баланс"
        case .high: return "Чітко"
        }
    }

    var maxDimension: CGFloat {
        switch self {
        case .fast: return 1024
        case .balanced: return 1280
        case .high: return 1600
        }
    }

    var jpegCompression: CGFloat {
        switch self {
        case .fast: return 0.55
        case .balanced: return 0.68
        case .high: return 0.80
        }
    }
}
