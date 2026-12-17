import Foundation

enum AIServiceError: LocalizedError {
    case missingAPIKey(AIProvider)
    case missingCustomEndpoint
    case missingModelID
    case invalidURL
    case network(Error)
    case httpError(Int)
    case invalidResponse
    case apiError(String)
    case emptyAnswer

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "Спочатку введіть API ключ для \(provider.displayName) у налаштуваннях."
        case .missingCustomEndpoint:
            return "Вкажіть URL сервера для Custom API у налаштуваннях."
        case .missingModelID:
            return "Вкажіть назву моделі (Model ID) у налаштуваннях."
        case .invalidURL:
            return "Некоректний URL API."
        case .network(let error):
            return "Помилка мережі: \(error.localizedDescription)"
        case .httpError(let code):
            switch code {
            case 401: return "Помилка 401: невірний API ключ."
            case 403: return "Помилка 403: доступ заборонено або модель недоступна."
            case 404: return "Помилка 404: модель або URL API не знайдено."
            case 429: return "Помилка 429: перевищено ліміт запитів. Спробуйте пізніше або змініть модель."
            default: return "Помилка сервера (HTTP \(code))."
            }
        case .invalidResponse:
            return "Помилка обробки відповіді API."
        case .apiError(let message):
            return "Помилка API: \(message)"
        case .emptyAnswer:
            return "Не вдалося отримати відповідь від ШІ."
        }
    }
}

enum AIService {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 75
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func buildRequest(
        base64Image: String?,
        pageText: String? = nil,
        followUp: AIFollowUpContext? = nil,
        directQuestion: String? = nil,
        chatHistory: [AIChatTurn] = [],
        stream: Bool = false,
        config: AIRequestConfig,
        pingTextOverride: String? = nil
    ) throws -> URLRequest {
        let model = config.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw AIServiceError.missingModelID }

        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.provider.requiresAPIKey && key.isEmpty {
            throw AIServiceError.missingAPIKey(config.provider)
        }

        let isPing = pingTextOverride != nil
        let useStream = stream && !isPing
        let hasImage = base64Image != nil
        let activeHistory: [AIChatTurn]
        if !isPing && config.chatMemoryEnabled && !chatHistory.isEmpty {
            activeHistory = Array(
                chatHistory
                    .filter {
                        !$0.userSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                        !$0.assistantAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    }
                    .suffix(6)
            )
        } else {
            activeHistory = []
        }

        var prompt: String

        if let override = pingTextOverride {
            prompt = override
        } else if let followUp = followUp {
            let sourceNote: String
            if hasImage {
                sourceNote = "Повернись до того ж завдання на скріншоті."
            } else if let direct = directQuestion, !direct.isEmpty {
                sourceNote = "Повернись до попереднього запитання користувача: «\(direct)»."
            } else {
                sourceNote = "Повернись до того ж завдання з тексту сторінки."
            }
            prompt = """
            \(sourceNote)
            Твоя попередня відповідь була:
            \(followUp.previousAnswer)

            Уточнення користувача: \(followUp.userQuestion)
            Відповідай українською, чітко та по суті.
            """
        } else if let direct = directQuestion?.trimmingCharacters(in: .whitespacesAndNewlines), !direct.isEmpty {
            if config.detailedOverride {
                prompt = "Дай чітке покрокове пояснення та відповідь українською.\n\nЗапитання: \(direct)"
            } else if config.concise {
                prompt = "Відповідай українською максимально коротко, точно і по суті.\n\nЗапитання: \(direct)"
            } else {
                prompt = "Відповідай українською чітко, точно і зрозуміло (2–4 речення).\n\nЗапитання: \(direct)"
            }
        } else if config.detailedOverride {
            let intro = hasImage ? "На скріншоті тест або завдання." : "Нижче наведено текст тесту або завдання."
            prompt = "\(intro) Дай чітке покрокове пояснення розв'язку та виділи фінальну правильну відповідь. Відповідай українською."
        } else if config.microAnswerOverride {
            prompt = Self.microPromptText(for: config.promptProfile, hasImage: hasImage)
        } else if !config.customPrompt.isEmpty {
            prompt = config.customPrompt
        } else {
            prompt = Self.promptText(
                for: config.promptProfile,
                hasImage: hasImage,
                concise: config.concise
            )
        }

        if !isPing,
           directQuestion == nil,
           let extracted = pageText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !extracted.isEmpty {
            let header = hasImage
                ? "Повний текст сторінки (може містити продовження питання або варіанти відповідей, що нижче екрана):"
                : "Текст сторінки:"
            prompt += "\n\n\(header)\n---\n\(extracted)\n---"
        }

        switch config.provider {
        case .gemini:
            return try buildGeminiRequest(
                base64Image: base64Image,
                prompt: prompt,
                chatHistory: activeHistory,
                model: model,
                apiKey: key,
                thinkingLevel: config.thinkingLevel,
                stream: useStream,
                isPing: isPing
            )
        case .anthropic:
            return try buildAnthropicRequest(
                base64Image: base64Image,
                prompt: prompt,
                chatHistory: activeHistory,
                model: model,
                apiKey: key,
                stream: useStream,
                isPing: isPing
            )
        case .deepseek, .openrouter, .groq, .openai, .custom:
            return try buildOpenAICompatibleRequest(
                provider: config.provider,
                customEndpoint: config.customEndpoint,
                base64Image: base64Image,
                prompt: prompt,
                chatHistory: activeHistory,
                model: model,
                apiKey: key,
                stream: useStream
            )
        }
    }

    private static func promptText(
        for profile: AIPromptProfile,
        hasImage: Bool,
        concise: Bool
    ) -> String {
        let intro = hasImage ? "На скріншоті тест або завдання." : "Нижче наведено текст тесту або завдання."
        switch profile {
        case .quickTest:
            if concise {
                return "\(intro) Дай тільки правильну відповідь максимально коротко, без зайвих пояснень."
            } else {
                return "\(intro) Вкажи правильну відповідь та дуже коротке пояснення (1–2 речення)."
            }
        case .mathLogic:
            if concise {
                return "\(intro) Це задача з математики, фізики, хімії або логіки. Ретельно перевір усі формули, одиниці вимірювання та обчислення, і виведи лише точну правильну відповідь (якщо є варіанти — вкажи правильний варіант і значення). Відповідай українською."
            } else {
                return "\(intro) Це задача з математики, фізики, хімії або логіки. Ретельно перевір обчислення, коротко покажи головну формулу/кроки (2–3 рядки) і виділи фінальну правильну відповідь. Відповідай українською."
            }
        case .matching:
            return "\(intro) Це завдання на встановлення відповідності або послідовності. Дай відповідь чітким списком пар у форматі «1 — А, 2 — Б, 3 — В...» (або правильну послідовність) без зайвого тексту. Відповідай українською."
        case .openAnswer:
            return "\(intro) Це відкрите питання або коротке завдання. Сформулюй грамотну, лаконічну готову відповідь українською мовою (2–4 речення), яку можна одразу записати."
        }
    }

    private static func microPromptText(
        for profile: AIPromptProfile,
        hasImage: Bool
    ) -> String {
        let intro = hasImage ? "На скріншоті тест або завдання." : "Нижче наведено текст тесту або завдання."
        switch profile {
        case .quickTest:
            return "\(intro) Виведи ТІЛЬКИ 1–6 символів правильної відповіді: літеру варіанта (А, Б, В, Г) або точне число/слово. Жодних пояснень і зайвих слів."
        case .mathLogic:
            return "\(intro) Ретельно обчисли подумки й виведи ТІЛЬКИ фінальну правильну відповідь (літеру варіанта або число). Без кроків і пояснень."
        case .matching:
            return "\(intro) Виведи ТІЛЬКИ пари в ультракороткому форматі «1А 2Б 3В 4Г» без пояснень."
        case .openAnswer:
            return "\(intro) Дай максимально стислу готову відповідь в 1 коротке речення українською."
        }
    }

    @discardableResult
    static func testConnection(
        config: AIRequestConfig,
        completion: @escaping (ConnectionTestResult) -> Void
    ) -> URLSessionDataTask? {
        let request: URLRequest
        do {
            request = try buildRequest(
                base64Image: nil,
                config: config,
                pingTextOverride: "Reply with OK"
            )
        } catch {
            DispatchQueue.main.async {
                completion(.failure(error.localizedDescription))
            }
            return nil
        }

        let startedAt = CFAbsoluteTimeGetCurrent()
        let task = session.dataTask(with: request) { data, response, error in
            let elapsedMs = max(1, Int((CFAbsoluteTimeGetCurrent() - startedAt) * 1000))
            DispatchQueue.main.async {
                if let nsError = error as NSError?, nsError.code == NSURLErrorCancelled {
                    return
                }
                if let error = error {
                    completion(.failure(AIServiceError.network(error).localizedDescription))
                    return
                }
                guard let data = data else {
                    completion(.failure(AIServiceError.invalidResponse.localizedDescription))
                    return
                }
                do {
                    _ = try parseResponse(
                        data: data,
                        httpResponse: response as? HTTPURLResponse,
                        provider: config.provider
                    )
                    completion(.success(latencyMs: elapsedMs))
                } catch {
                    completion(.failure(error.localizedDescription))
                }
            }
        }
        task.resume()
        return task
    }

    static func parseResponse(
        data: Data,
        httpResponse: HTTPURLResponse?,
        provider: AIProvider
    ) throws -> String {
        let statusCode = httpResponse?.statusCode ?? 200

        let rawObject = try? JSONSerialization.jsonObject(with: data)
        let json: [String: Any]
        if let dict = rawObject as? [String: Any] {
            json = dict
        } else if let array = rawObject as? [[String: Any]], let first = array.first {
            json = first
        } else {
            if !(200...299).contains(statusCode) {
                throw AIServiceError.httpError(statusCode)
            }
            throw AIServiceError.invalidResponse
        }

        if let errorMessage = extractAPIError(from: json, statusCode: statusCode) {
            throw AIServiceError.apiError(errorMessage)
        }

        if !(200...299).contains(statusCode) {
            throw AIServiceError.httpError(statusCode)
        }

        let rawText: String?
        switch provider {
        case .gemini:
            rawText = parseGeminiText(from: json)
        case .anthropic:
            rawText = parseAnthropicText(from: json)
        case .deepseek, .openrouter, .groq, .openai, .custom:
            rawText = parseOpenAICompatibleText(from: json)
        }

        guard let cleaned = rawText.map(cleanReasoningTags)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cleaned.isEmpty else {
            throw AIServiceError.emptyAnswer
        }
        return cleaned
    }

    // MARK: - Request Builders

    private static func supportsThinkingLevel(model: String) -> Bool {
        let lower = model.lowercased()
        if lower.hasPrefix("gemini-4-") {
            return !lower.contains("tts") && !lower.contains("image")
        }
        if lower.hasPrefix("gemini-3.8-") || lower.hasPrefix("gemini-3.7-") || lower.hasPrefix("gemini-3.6-") {
            return !lower.contains("lite") && !lower.contains("tts")
        }
        return false
    }

    private static func buildGeminiRequest(
        base64Image: String?,
        prompt: String,
        chatHistory: [AIChatTurn],
        model: String,
        apiKey: String,
        thinkingLevel: GeminiThinkingLevel,
        stream: Bool,
        isPing: Bool
    ) throws -> URLRequest {
        let normalizedModel = model.hasPrefix("models/") ? String(model.dropFirst("models/".count)) : model
        let encodedModel = normalizedModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? normalizedModel
        let endpointSuffix = stream ? "streamGenerateContent?alt=sse" : "generateContent"
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):\(endpointSuffix)"
        guard let url = URL(string: urlString) else {
            throw AIServiceError.invalidURL
        }

        var parts: [[String: Any]] = [["text": prompt]]
        if let base64Image = base64Image {
            parts.append([
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": base64Image
                ]
            ])
        }

        var contents: [[String: Any]] = []
        for turn in chatHistory {
            contents.append([
                "role": "user",
                "parts": [["text": turn.userSummary]]
            ])
            contents.append([
                "role": "model",
                "parts": [["text": turn.assistantAnswer]]
            ])
        }
        contents.append([
            "role": "user",
            "parts": parts
        ])

        var body: [String: Any] = [
            "contents": contents
        ]

        if !isPing,
           supportsThinkingLevel(model: normalizedModel),
           let levelValue = thinkingLevel.apiValue {
            body["generationConfig"] = [
                "thinkingConfig": [
                    "thinkingLevel": levelValue
                ]
            ]
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func buildOpenAICompatibleRequest(
        provider: AIProvider,
        customEndpoint: String,
        base64Image: String?,
        prompt: String,
        chatHistory: [AIChatTurn],
        model: String,
        apiKey: String,
        stream: Bool
    ) throws -> URLRequest {
        let endpointString: String
        if provider == .custom {
            let normalized = normalizeCustomEndpoint(customEndpoint)
            guard !normalized.isEmpty else {
                throw AIServiceError.missingCustomEndpoint
            }
            endpointString = normalized
        } else if let fixed = provider.endpointURLString {
            endpointString = fixed
        } else {
            throw AIServiceError.invalidURL
        }

        guard let url = URL(string: endpointString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            throw AIServiceError.invalidURL
        }

        let messageContent: Any
        if let base64Image = base64Image {
            messageContent = [
                ["type": "text", "text": prompt],
                [
                    "type": "image_url",
                    "image_url": [
                        "url": "data:image/jpeg;base64,\(base64Image)"
                    ]
                ]
            ]
        } else {
            messageContent = prompt
        }

        var messages: [[String: Any]] = []
        for turn in chatHistory {
            messages.append(["role": "user", "content": turn.userSummary])
            messages.append(["role": "assistant", "content": turn.assistantAnswer])
        }
        messages.append([
            "role": "user",
            "content": messageContent
        ])

        var body: [String: Any] = [
            "model": model,
            "messages": messages
        ]
        if stream {
            body["stream"] = true
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openrouter {
            request.setValue("https://luma-browser.local", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("Luma", forHTTPHeaderField: "X-Title")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func buildAnthropicRequest(
        base64Image: String?,
        prompt: String,
        chatHistory: [AIChatTurn],
        model: String,
        apiKey: String,
        stream: Bool,
        isPing: Bool
    ) throws -> URLRequest {
        guard let urlString = AIProvider.anthropic.endpointURLString,
              let url = URL(string: urlString) else {
            throw AIServiceError.invalidURL
        }

        var contentBlocks: [[String: Any]] = []
        if let base64Image = base64Image {
            contentBlocks.append([
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": "image/jpeg",
                    "data": base64Image
                ]
            ])
        }
        contentBlocks.append(["type": "text", "text": prompt])

        var messages: [[String: Any]] = []
        for turn in chatHistory {
            messages.append(["role": "user", "content": turn.userSummary])
            messages.append(["role": "assistant", "content": turn.assistantAnswer])
        }
        messages.append([
            "role": "user",
            "content": contentBlocks
        ])

        var body: [String: Any] = [
            "model": model,
            "max_tokens": isPing ? 64 : 1024,
            "messages": messages
        ]
        if stream {
            body["stream"] = true
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // MARK: - Response Parsers

    private static func extractAPIError(from json: [String: Any], statusCode: Int) -> String? {
        if let errorObj = json["error"] as? [String: Any],
           let message = errorObj["message"] as? String,
           !message.isEmpty {
            return message
        }
        if let errorString = json["error"] as? String, !errorString.isEmpty {
            return errorString
        }

        let hasValidPayload = json["choices"] != nil || json["candidates"] != nil || json["content"] != nil
        if (200...299).contains(statusCode) && hasValidPayload {
            return nil
        }

        if let detail = json["detail"] as? String, !detail.isEmpty {
            return detail
        }
        if let message = json["message"] as? String, !message.isEmpty {
            return message
        }
        return nil
    }

    private static func parseGeminiText(from json: [String: Any]) -> String? {
        guard let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return nil
        }

        let joined = parts
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    private static func parseOpenAICompatibleText(from json: [String: Any]) -> String? {
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            return nil
        }

        if let text = message["content"] as? String {
            return text
        }

        if let contentParts = message["content"] as? [[String: Any]] {
            let joined = contentParts
                .filter { ($0["type"] as? String) == "text" || $0["type"] == nil }
                .compactMap { $0["text"] as? String }
                .joined(separator: "\n")
            return joined.isEmpty ? nil : joined
        }

        return nil
    }

    private static func parseAnthropicText(from json: [String: Any]) -> String? {
        guard let contentBlocks = json["content"] as? [[String: Any]] else {
            return nil
        }

        let joined = contentBlocks
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    // MARK: - Helpers

    private static func normalizeCustomEndpoint(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if !trimmed.contains("://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }

        if trimmed.hasSuffix("/chat/completions") {
            return trimmed
        }
        if trimmed.hasSuffix("/v1") {
            return "\(trimmed)/chat/completions"
        }
        if let url = URL(string: trimmed), url.path.isEmpty || url.path == "/" {
            return "\(trimmed)/v1/chat/completions"
        }
        return trimmed
    }

    fileprivate static func cleanReasoningTags(_ text: String) -> String {
        let pattern = "(?is)<think>.*?</think>"
        var cleaned = text
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
        }
        if let openRange = cleaned.range(of: "<think>", options: .caseInsensitive) {
            let before = String(cleaned[..<openRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !before.isEmpty {
                cleaned = before
            } else {
                cleaned.removeSubrange(openRange)
            }
        }
        return cleaned
    }

    fileprivate static func cleanStreamingVisibleText(_ raw: String) -> (visible: String, insideThink: Bool) {
        let pattern = "(?is)<think>.*?</think>"
        var cleaned = raw
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
        }
        var insideThink = false
        if let openRange = cleaned.range(of: "<think>", options: .caseInsensitive) {
            cleaned = String(cleaned[..<openRange.lowerBound])
            insideThink = true
        }
        while let first = cleaned.first, first == "\n" || first == "\r" || first == " " {
            cleaned.removeFirst()
        }
        return (cleaned, insideThink)
    }
}

/// Shared URLSessionDataDelegate-based SSE streaming client for iOS 15+.
/// Buffers raw bytes until `\n` boundaries so multibyte UTF-8 Cyrillic characters
/// are never split across TCP packets, and falls back to plain JSON parsing if a
/// custom proxy responds without SSE framing.
final class AIStreamClient: NSObject, URLSessionDataDelegate {
    static let shared = AIStreamClient()

    private final class StreamContext {
        let provider: AIProvider
        let onThinking: () -> Void
        let onDelta: (String) -> Void
        let onComplete: (Result<String, Error>) -> Void

        var httpResponse: HTTPURLResponse?
        var isEventStream = false
        var rawBuffer = Data()
        var lineBuffer = Data()
        var accumulatedRawText = ""
        var hasReceivedSSEEvent = false
        var streamErrorMessage: String?
        var didNotifyThinking = false
        var lastEmittedText = ""
        var lastEmitTime: CFAbsoluteTime = 0

        init(
            provider: AIProvider,
            onThinking: @escaping () -> Void,
            onDelta: @escaping (String) -> Void,
            onComplete: @escaping (Result<String, Error>) -> Void
        ) {
            self.provider = provider
            self.onThinking = onThinking
            self.onDelta = onDelta
            self.onComplete = onComplete
        }
    }

    private let lock = NSLock()
    private var contexts: [Int: StreamContext] = [:]
    private let delegateQueue: OperationQueue
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 75
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
    }()

    private override init() {
        let queue = OperationQueue()
        queue.name = "com.bypassbrowser.aistream"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        self.delegateQueue = queue
        super.init()
    }

    @discardableResult
    func start(
        request: URLRequest,
        provider: AIProvider,
        onThinking: @escaping () -> Void,
        onDelta: @escaping (String) -> Void,
        onComplete: @escaping (Result<String, Error>) -> Void
    ) -> URLSessionDataTask {
        let task = session.dataTask(with: request)
        let context = StreamContext(
            provider: provider,
            onThinking: onThinking,
            onDelta: onDelta,
            onComplete: onComplete
        )
        lock.lock()
        contexts[task.taskIdentifier] = context
        lock.unlock()
        task.resume()
        return task
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let context = context(for: dataTask.taskIdentifier),
           let http = response as? HTTPURLResponse {
            context.httpResponse = http
            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            context.isEventStream = (200...299).contains(http.statusCode) && contentType.contains("text/event-stream")
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let context = context(for: dataTask.taskIdentifier) else { return }

        let statusCode = context.httpResponse?.statusCode ?? 200
        if !(200...299).contains(statusCode) {
            if context.rawBuffer.count < 262_144 {
                context.rawBuffer.append(data)
            }
            return
        }

        if !context.isEventStream && !context.hasReceivedSSEEvent && context.rawBuffer.count < 262_144 {
            context.rawBuffer.append(data)
        }

        context.lineBuffer.append(data)
        drainCompleteLines(in: context, forceFlush: false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let context = removeContext(for: task.taskIdentifier) else { return }

        if let error = error {
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled {
                DispatchQueue.main.async {
                    context.onComplete(.failure(error))
                }
                return
            }
            DispatchQueue.main.async {
                context.onComplete(.failure(AIServiceError.network(error)))
            }
            return
        }

        let statusCode = context.httpResponse?.statusCode ?? 200
        if !(200...299).contains(statusCode) {
            let result: Result<String, Error>
            do {
                _ = try AIService.parseResponse(
                    data: context.rawBuffer,
                    httpResponse: context.httpResponse,
                    provider: context.provider
                )
                result = .failure(AIServiceError.httpError(statusCode))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                context.onComplete(result)
            }
            return
        }

        drainCompleteLines(in: context, forceFlush: true)

        if let errMsg = context.streamErrorMessage, !errMsg.isEmpty {
            DispatchQueue.main.async {
                context.onComplete(.failure(AIServiceError.apiError(errMsg)))
            }
            return
        }

        if context.hasReceivedSSEEvent {
            let finalText = AIService.cleanReasoningTags(context.accumulatedRawText)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !finalText.isEmpty {
                DispatchQueue.main.async {
                    context.onComplete(.success(finalText))
                }
                return
            }
        }

        // Seamless fallback for non-SSE JSON responses (e.g. custom proxies)
        if !context.rawBuffer.isEmpty {
            let result: Result<String, Error>
            do {
                let text = try AIService.parseResponse(
                    data: context.rawBuffer,
                    httpResponse: context.httpResponse,
                    provider: context.provider
                )
                result = .success(text)
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                context.onComplete(result)
            }
            return
        }

        DispatchQueue.main.async {
            context.onComplete(.failure(AIServiceError.emptyAnswer))
        }
    }

    // MARK: - SSE Line Parser

    private func context(for taskID: Int) -> StreamContext? {
        lock.lock()
        defer { lock.unlock() }
        return contexts[taskID]
    }

    private func removeContext(for taskID: Int) -> StreamContext? {
        lock.lock()
        defer { lock.unlock() }
        return contexts.removeValue(forKey: taskID)
    }

    private func drainCompleteLines(in context: StreamContext, forceFlush: Bool) {
        let newlineByte: UInt8 = 0x0A
        while let newlineIndex = context.lineBuffer.firstIndex(of: newlineByte) {
            let lineData = context.lineBuffer.subdata(in: context.lineBuffer.startIndex..<newlineIndex)
            let nextIndex = context.lineBuffer.index(after: newlineIndex)
            context.lineBuffer.removeSubrange(context.lineBuffer.startIndex..<nextIndex)
            processLineData(lineData, in: context)
        }
        if forceFlush && !context.lineBuffer.isEmpty {
            let remaining = context.lineBuffer
            context.lineBuffer.removeAll(keepingCapacity: false)
            processLineData(remaining, in: context)
        }
    }

    private func processLineData(_ data: Data, in context: StreamContext) {
        guard var line = String(data: data, encoding: .utf8) else { return }
        if line.hasSuffix("\r") {
            line.removeLast()
        }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("data:") else { return }

        context.hasReceivedSSEEvent = true
        let payload = String(trimmed.dropFirst("data:".count)).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]" else { return }

        guard let jsonData = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return
        }

        if let errorObj = json["error"] as? [String: Any],
           let message = errorObj["message"] as? String,
           !message.isEmpty {
            context.streamErrorMessage = message
            return
        }

        let (deltaText, isThinkingChunk) = extractDelta(from: json, provider: context.provider)

        if isThinkingChunk && context.lastEmittedText.isEmpty && !context.didNotifyThinking {
            context.didNotifyThinking = true
            DispatchQueue.main.async {
                context.onThinking()
            }
        }

        guard let chunk = deltaText, !chunk.isEmpty else { return }
        context.accumulatedRawText += chunk

        let (visible, insideThink) = AIService.cleanStreamingVisibleText(context.accumulatedRawText)
        if insideThink && visible.isEmpty && !context.didNotifyThinking {
            context.didNotifyThinking = true
            DispatchQueue.main.async {
                context.onThinking()
            }
            return
        }

        guard !visible.isEmpty, visible != context.lastEmittedText else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if context.lastEmittedText.isEmpty || (now - context.lastEmitTime) >= 0.055 {
            context.lastEmittedText = visible
            context.lastEmitTime = now
            DispatchQueue.main.async {
                context.onDelta(visible)
            }
        }
    }

    private func extractDelta(from json: [String: Any], provider: AIProvider) -> (text: String?, isThinking: Bool) {
        switch provider {
        case .gemini:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let content = candidates.first?["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]] else {
                return (nil, false)
            }
            let hasThought = parts.contains { ($0["thought"] as? Bool) == true }
            let visible = parts
                .filter { ($0["thought"] as? Bool) != true }
                .compactMap { $0["text"] as? String }
                .joined()
            return (visible.isEmpty ? nil : visible, hasThought && visible.isEmpty)

        case .anthropic:
            let eventType = json["type"] as? String
            if eventType == "content_block_delta",
               let delta = json["delta"] as? [String: Any] {
                let deltaType = delta["type"] as? String
                if deltaType == "text_delta" {
                    return (delta["text"] as? String, false)
                }
                if deltaType == "thinking_delta" {
                    return (nil, true)
                }
            }
            return (nil, false)

        case .deepseek, .openrouter, .groq, .openai, .custom:
            guard let choices = json["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any] else {
                return (nil, false)
            }
            if let text = delta["content"] as? String, !text.isEmpty {
                return (text, false)
            }
            if let reasoning = (delta["reasoning_content"] ?? delta["reasoning"]) as? String, !reasoning.isEmpty {
                return (nil, true)
            }
            return (nil, false)
        }
    }
}
