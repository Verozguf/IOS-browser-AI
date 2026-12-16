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
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 45
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func buildRequest(
        base64Image: String?,
        pageText: String? = nil,
        followUp: AIFollowUpContext? = nil,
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
        let hasImage = base64Image != nil
        var prompt: String

        if let override = pingTextOverride {
            prompt = override
        } else if let followUp = followUp {
            let sourceNote = hasImage ? "Повернись до того ж завдання на скріншоті." : "Повернись до того ж завдання з тексту сторінки."
            prompt = """
            \(sourceNote)
            Твоя попередня відповідь була:
            \(followUp.previousAnswer)

            Уточнення користувача: \(followUp.userQuestion)
            Відповідай українською, чітко та по суті.
            """
        } else if config.detailedOverride {
            let intro = hasImage ? "На скріншоті тест або завдання." : "Нижче наведено текст тесту або завдання."
            prompt = "\(intro) Дай чітке покрокове пояснення розв'язку та виділи фінальну правильну відповідь. Відповідай українською."
        } else if !config.customPrompt.isEmpty {
            prompt = config.customPrompt
        } else if config.concise {
            let intro = hasImage ? "На скріншоті тест або завдання." : "Нижче наведено текст тесту або завдання."
            prompt = "\(intro) Дай тільки правильну відповідь максимально коротко, без зайвих пояснень."
        } else {
            let intro = hasImage ? "На скріншоті тест або завдання." : "Нижче наведено текст тесту або завдання."
            prompt = "\(intro) Вкажи правильну відповідь та дуже коротке пояснення (1–2 речення)."
        }

        if !isPing,
           let extracted = pageText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !extracted.isEmpty {
            let header = hasImage
                ? "Повний текст сторінки (може містити продовження питання або варіанти відповідей, що нижче екрана):"
                : "Текст сторінки:"
            prompt += "\n\n\(header)\n---\n\(extracted)\n---"
        }

        switch config.provider {
        case .gemini:
            return try buildGeminiRequest(base64Image: base64Image, prompt: prompt, model: model, apiKey: key)
        case .anthropic:
            return try buildAnthropicRequest(base64Image: base64Image, prompt: prompt, model: model, apiKey: key, isPing: isPing)
        case .openrouter, .groq, .openai, .custom:
            return try buildOpenAICompatibleRequest(
                provider: config.provider,
                customEndpoint: config.customEndpoint,
                base64Image: base64Image,
                prompt: prompt,
                model: model,
                apiKey: key
            )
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

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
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
        case .openrouter, .groq, .openai, .custom:
            rawText = parseOpenAICompatibleText(from: json)
        }

        guard let cleaned = rawText.map(cleanReasoningTags)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cleaned.isEmpty else {
            throw AIServiceError.emptyAnswer
        }
        return cleaned
    }

    // MARK: - Request Builders

    private static func buildGeminiRequest(
        base64Image: String?,
        prompt: String,
        model: String,
        apiKey: String
    ) throws -> URLRequest {
        let normalizedModel = model.hasPrefix("models/") ? String(model.dropFirst("models/".count)) : model
        let encodedModel = normalizedModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? normalizedModel
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent"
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

        let body: [String: Any] = [
            "contents": [
                ["parts": parts]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func buildOpenAICompatibleRequest(
        provider: AIProvider,
        customEndpoint: String,
        base64Image: String?,
        prompt: String,
        model: String,
        apiKey: String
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

        let body: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "user",
                    "content": messageContent
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openrouter {
            request.setValue("https://github.com/Verozguf/IOS-browser-AI", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("BypassBrowser", forHTTPHeaderField: "X-Title")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func buildAnthropicRequest(
        base64Image: String?,
        prompt: String,
        model: String,
        apiKey: String,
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

        let body: [String: Any] = [
            "model": model,
            "max_tokens": isPing ? 64 : 1024,
            "messages": [
                [
                    "role": "user",
                    "content": contentBlocks
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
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

    private static func cleanReasoningTags(_ text: String) -> String {
        let pattern = "(?s)<think>.*?</think>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
    }
}
