import SwiftUI

enum BookmarkColor: String, Codable, CaseIterable, Identifiable {
    case orange
    case green
    case blue
    case purple
    case pink
    case indigo
    case teal

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .orange: return Color(red: 0.96, green: 0.52, blue: 0.14)
        case .green: return Color(red: 0.16, green: 0.62, blue: 0.45)
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .indigo: return .indigo
        case .teal: return .teal
        }
    }
}

struct BookmarkSite: Codable, Identifiable, Equatable, Hashable {
    let id: String
    var title: String
    var urlString: String
    var iconName: String
    var color: BookmarkColor
    var hostSuffixes: [String]

    var accentColor: Color {
        color.color
    }

    func matches(url: URL?) -> Bool {
        guard let host = url?.host?.lowercased(), !host.isEmpty else { return false }
        if !hostSuffixes.isEmpty {
            return hostSuffixes.contains { suffix in
                let lower = suffix.lowercased()
                return host == lower || host.hasSuffix(".\(lower)")
            }
        }
        guard let bookmarkHost = URL(string: urlString)?.host?.lowercased() else { return false }
        let normalizedBookmark = bookmarkHost.hasPrefix("www.") ? String(bookmarkHost.dropFirst(4)) : bookmarkHost
        return host == normalizedBookmark || host.hasSuffix(".\(normalizedBookmark)")
    }

    static let naurok = BookmarkSite(
        id: "builtin_naurok",
        title: "На Урок",
        urlString: "https://naurok.com.ua/test/join",
        iconName: "graduationcap.fill",
        color: .orange,
        hostSuffixes: ["naurok.com.ua", "naurok.ua"]
    )

    static let vseosvita = BookmarkSite(
        id: "builtin_vseosvita",
        title: "Всеосвіта",
        urlString: "https://vseosvita.ua/go",
        iconName: "book.fill",
        color: .green,
        hostSuffixes: ["vseosvita.ua"]
    )

    static let defaultBookmarks: [BookmarkSite] = [
        .naurok,
        .vseosvita
    ]

    static let suggestedTemplates: [BookmarkSite] = [
        BookmarkSite(
            id: "template_classtime",
            title: "Classtime",
            urlString: "https://www.classtime.com/code/",
            iconName: "clock.fill",
            color: .blue,
            hostSuffixes: ["classtime.com"]
        ),
        BookmarkSite(
            id: "template_kahoot",
            title: "Kahoot!",
            urlString: "https://kahoot.it",
            iconName: "gamecontroller.fill",
            color: .purple,
            hostSuffixes: ["kahoot.it", "kahoot.com"]
        ),
        BookmarkSite(
            id: "template_quizizz",
            title: "Quizizz",
            urlString: "https://quizizz.com/join",
            iconName: "list.bullet.rectangle.fill",
            color: .pink,
            hostSuffixes: ["quizizz.com"]
        ),
        BookmarkSite(
            id: "template_gforms",
            title: "Google Forms",
            urlString: "https://docs.google.com/forms",
            iconName: "doc.text.fill",
            color: .indigo,
            hostSuffixes: ["docs.google.com", "forms.gle"]
        )
    ]

    static func normalizedURLKey(_ raw: String) -> String {
        var key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while key.hasSuffix("/") {
            key.removeLast()
        }
        return key
    }

    static func custom(title: String, urlString: String) -> BookmarkSite? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !trimmedURL.isEmpty, !trimmedURL.contains(" ") else {
            return nil
        }

        let normalizedURL = trimmedURL.contains("://") ? trimmedURL : "https://\(trimmedURL)"
        guard let url = URL(string: normalizedURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty,
              host.contains(".") || host == "localhost" else {
            return nil
        }

        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host

        return BookmarkSite(
            id: "custom_\(UUID().uuidString)",
            title: cleanTitle,
            urlString: normalizedURL,
            iconName: "globe",
            color: .teal,
            hostSuffixes: cleanHost.isEmpty ? [] : [cleanHost]
        )
    }
}

struct AIModelPreset: Identifiable, Hashable {
    let id: String
    let displayName: String
    let subtitle: String
}

enum AIProvider: String, CaseIterable, Identifiable {
    case gemini
    case deepseek
    case openrouter
    case groq
    case openai
    case anthropic
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini: return "Gemini"
        case .deepseek: return "DeepSeek"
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
        case .deepseek: return "drop.fill"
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
        case .deepseek: return Color(red: 0.24, green: 0.44, blue: 0.96)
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
        case .deepseek: return "sk-..."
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
        case .deepseek: return "DeepSeek Platform"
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
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")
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
        case .deepseek:
            return "API-ключ із DeepSeek Platform. DeepSeek V4.1 Flash (deepseek-flash) нативно підтримує скріншоти та режим мислення."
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
                    id: "gemini-4-hydrogen",
                    displayName: "Gemini 4 Hydrogen",
                    subtitle: "Найкращий баланс розуму й швидкості (Free + Paid)"
                ),
                AIModelPreset(
                    id: "gemini-3.5-flash-lite",
                    displayName: "Gemini 3.5 Flash-Lite",
                    subtitle: "Миттєва для швидких тестів (Free Tier)"
                ),
                AIModelPreset(
                    id: "gemini-3.8-flash",
                    displayName: "Gemini 3.8 Flash",
                    subtitle: "Розумна Flash-модель для багатокрокових задач"
                ),
                AIModelPreset(
                    id: "gemini-4-neon",
                    displayName: "Gemini 4 Neon",
                    subtitle: "Максимальна точність для найскладніших завдань"
                )
            ]
        case .deepseek:
            return [
                AIModelPreset(
                    id: "deepseek-flash",
                    displayName: "DeepSeek V4.1 Flash",
                    subtitle: "Нативний Vision (скріншоти) + мислення, швидка й економна"
                ),
                AIModelPreset(
                    id: "deepseek-v4-pro",
                    displayName: "DeepSeek V4 Pro",
                    subtitle: "Глибоке мислення для складних задач і математики"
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
        case .deepseek: return "https://api.deepseek.com/chat/completions"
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
    let captureMode: CaptureMode
    let concise: Bool
    let promptProfile: AIPromptProfile
    let thinkingLevel: GeminiThinkingLevel
    let customPrompt: String
    let detailedOverride: Bool
    var microAnswerOverride: Bool = false
    let chatMemoryEnabled: Bool

    var badgeText: String {
        let trimmedModel = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case .gemini:
            let lower = trimmedModel.lowercased()
            let normalized = lower.hasPrefix("models/") ? String(lower.dropFirst("models/".count)) : lower
            if normalized.contains("hydrogen") { return "Hydrogen" }
            if normalized.contains("neon") { return "Neon" }
            if normalized.contains("carbon") { return "Carbon" }
            if normalized == "gemini-3.8-flash" { return "Gemini 3.8" }
            if normalized == "gemini-3.6-flash" { return "Gemini 3.6" }
            if normalized == "gemini-3.5-flash-lite" { return "Gemini 3.5" }
            if normalized == "gemini-3.1-flash-lite" { return "Gemini 3.1" }
            return "Gemini"
        case .deepseek:
            let lower = trimmedModel.lowercased()
            if lower.contains("pro") { return "DeepSeek Pro" }
            if lower.contains("flash") { return "DeepSeek Flash" }
            return "DeepSeek"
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

    func withDetailedOverride(_ detailed: Bool) -> AIRequestConfig {
        AIRequestConfig(
            provider: provider,
            apiKey: apiKey,
            modelID: modelID,
            customEndpoint: customEndpoint,
            quality: quality,
            captureMode: captureMode,
            concise: concise,
            promptProfile: promptProfile,
            thinkingLevel: (detailed && thinkingLevel == .low) ? .medium : thinkingLevel,
            customPrompt: customPrompt,
            detailedOverride: detailed,
            chatMemoryEnabled: chatMemoryEnabled
        )
    }
}

struct AIChatTurn: Identifiable, Codable, Equatable {
    let id: UUID
    let entryID: UUID?
    let userSummary: String
    let assistantAnswer: String
    let timestamp: Date

    init(
        id: UUID = UUID(),
        entryID: UUID? = nil,
        userSummary: String,
        assistantAnswer: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.entryID = entryID
        self.userSummary = userSummary
        self.assistantAnswer = assistantAnswer
        self.timestamp = timestamp
    }
}

struct AIAnswerEntry: Identifiable, Equatable {
    let id: UUID
    let text: String
    let isError: Bool
    let modelBadge: String
    let modelID: String
    let provider: AIProvider
    let thinkingLevel: GeminiThinkingLevel
    let isDetailed: Bool
    let usedFallback: Bool
    let isConsensus: Bool
    let consensusAgreed: Bool?

    init(
        id: UUID = UUID(),
        text: String,
        isError: Bool,
        modelBadge: String,
        modelID: String = "",
        provider: AIProvider,
        thinkingLevel: GeminiThinkingLevel = .auto,
        isDetailed: Bool = false,
        usedFallback: Bool = false,
        isConsensus: Bool = false,
        consensusAgreed: Bool? = nil
    ) {
        self.id = id
        self.text = text
        self.isError = isError
        self.modelBadge = modelBadge
        self.modelID = modelID
        self.provider = provider
        self.thinkingLevel = thinkingLevel
        self.isDetailed = isDetailed
        self.usedFallback = usedFallback
        self.isConsensus = isConsensus
        self.consensusAgreed = consensusAgreed
    }
}

enum ClipboardSuggestion: Equatable {
    case webURL
    case joinCode

    var title: String {
        switch self {
        case .webURL: return "Скопійовано посилання"
        case .joinCode: return "Скопійовано код тесту"
        }
    }

    var actionTitle: String {
        switch self {
        case .webURL: return "Відкрити"
        case .joinCode: return "Вставити"
        }
    }

    var iconName: String {
        switch self {
        case .webURL: return "link"
        case .joinCode: return "number"
        }
    }
}

enum ConnectionTestResult: Equatable {
    case idle
    case testing
    case success(latencyMs: Int)
    case failure(String)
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

enum CaptureMode: String, CaseIterable, Identifiable {
    case screenAndText
    case screenOnly
    case fullPage
    case textOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenAndText: return "Гібрид"
        case .screenOnly: return "Екран"
        case .fullPage: return "Сторінка"
        case .textOnly: return "Текст"
        }
    }

    var menuTitle: String {
        switch self {
        case .screenAndText: return "Екран + текст"
        case .screenOnly: return "Лише екран"
        case .fullPage: return "Уся сторінка"
        case .textOnly: return "Лише текст (швидко)"
        }
    }

    var iconName: String {
        switch self {
        case .screenAndText: return "doc.viewfinder"
        case .screenOnly: return "iphone"
        case .fullPage: return "doc.richtext"
        case .textOnly: return "bolt.horizontal.fill"
        }
    }

    var description: String {
        switch self {
        case .screenAndText:
            return "Знімок екрана + повний текст усієї сторінки (бачить варіанти нижче прокрутки, миттєво й без зайвих подій)."
        case .screenOnly:
            return "Тільки те, що зараз видно на екрані. Зручно, коли на сторінці багато питань одразу."
        case .fullPage:
            return "Повний довгий знімок усієї сторінки + її текст. Бачить навіть картинки й формули нижче екрана."
        case .textOnly:
            return "Тільки текст сторінки без фото (~2 КБ). Ультрашвидка відповідь навіть при слабкому інтернеті."
        }
    }
}

struct AIFollowUpContext {
    let previousAnswer: String
    let userQuestion: String
}

enum BypassProtectionMode: String, CaseIterable, Identifiable {
    case stealth
    case eventsOnly
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stealth: return "Стелс"
        case .eventsOnly: return "Тихий"
        case .off: return "Вимк."
        }
    }

    var description: String {
        switch self {
        case .stealth:
            return "Невидимий обхід для «На Урок» і «Всеосвіти»: не підробляє Fullscreen і addEventListener, маскує геттери під [native code], блокує лише реальний вихід із додатка."
        case .eventsOnly:
            return "Максимальна непомітність: взагалі не змінює JS-прототипи, лише тихо глушить реальні події згортання/втрати фокусу."
        case .off:
            return "Повністю чистий браузер без JS-ін'єкцій. Вбудований ШІ все одно працює поверх тесту без виходу зі сторінки."
        }
    }
}

struct BrowserTab: Identifiable, Equatable {
    let id: UUID
    let initialURL: URL
    var url: URL?
    var title: String
    var isLoading: Bool = false

    init(id: UUID = UUID(), initialURL: URL, title: String? = nil) {
        self.id = id
        self.initialURL = initialURL
        self.url = initialURL
        let host = initialURL.host?.lowercased() ?? ""
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        self.title = title ?? (cleanHost.isEmpty ? "Нова вкладка" : cleanHost)
    }

    var shortLabel: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let host = url?.host, !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return "Вкладка"
    }
}

enum GeminiThinkingLevel: String, CaseIterable, Identifiable {
    case auto
    case low
    case medium
    case high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Авто"
        case .low: return "Швидко"
        case .medium: return "Баланс"
        case .high: return "Глибоко"
        }
    }

    var apiValue: String? {
        switch self {
        case .auto: return nil
        case .low: return "LOW"
        case .medium: return "MEDIUM"
        case .high: return "HIGH"
        }
    }

    var description: String {
        switch self {
        case .auto:
            return "Стандартний рівень моделі (для Hydrogen — високий, для 3.8 Flash — середній)."
        case .low:
            return "Мінімальний час міркувань (1–2 с). Ідеально для простих тестів із Hydrogen."
        case .medium:
            return "Збалансована швидкість і точність для більшості шкільних і студентських тестів."
        case .high:
            return "Максимальна глибина аналізу для складної математики, фізики та логічних задач."
        }
    }
}

enum AIPromptProfile: String, CaseIterable, Identifiable {
    case quickTest
    case mathLogic
    case matching
    case openAnswer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quickTest: return "Тест (А/Б/В)"
        case .mathLogic: return "Математика / задачі"
        case .matching: return "Відповідність (1-А)"
        case .openAnswer: return "Відкрита відповідь"
        }
    }

    var shortTitle: String {
        switch self {
        case .quickTest: return "Тест"
        case .mathLogic: return "Задачі"
        case .matching: return "Пари"
        case .openAnswer: return "Відкрите"
        }
    }

    var iconName: String {
        switch self {
        case .quickTest: return "checklist"
        case .mathLogic: return "function"
        case .matching: return "arrow.left.arrow.right"
        case .openAnswer: return "text.alignleft"
        }
    }

    var description: String {
        switch self {
        case .quickTest:
            return "Універсальний режим для тестів із вибором варіанта (А/Б/В/Г)."
        case .mathLogic:
            return "Перевіряє формули, одиниці вимірювання та обчислення перед фінальною відповіддю."
        case .matching:
            return "Чітко виводить пари відповідності (1 — А, 2 — Б...) або правильну послідовність."
        case .openAnswer:
            return "Формулює готову коротку відповідь українською (2–4 речення) для відкритих питань."
        }
    }
}

enum AppWorkMode: String, CaseIterable, Identifiable {
    case atHome
    case inClass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .atHome: return "Вдома"
        case .inClass: return "На уроці"
        }
    }

    var segmentedTitle: String {
        switch self {
        case .atHome: return "🏠 Вдома"
        case .inClass: return "🤫 На уроці"
        }
    }

    var iconName: String {
        switch self {
        case .atHome: return "house.fill"
        case .inClass: return "eye.slash.fill"
        }
    }

    var description: String {
        switch self {
        case .atHome:
            return "Усі меню, кнопки ШІ, статус «ШІ думає», повні картки відповідей та підказки відкриті й зручно видимі."
        case .inClass:
            return "Звичайний вигляд браузера без жодних кнопок ШІ (внизу лише нейтральна адреса: 1 тап — тихий ШІ, утримання — зміна ШІ; зверху свайп — зміна ШІ). Без плашки «ШІ думає», відповідь — «Шепіт», вібро-код або навушник."
        }
    }
}

enum AppThemePreference: String, CaseIterable, Identifiable {
    case system
    case dark
    case light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Авто"
        case .dark: return "Темна"
        case .light: return "Світла"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}
