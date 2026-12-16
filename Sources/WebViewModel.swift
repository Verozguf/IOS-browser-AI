import SwiftUI
import WebKit
import UIKit

final class WebViewModel: ObservableObject {
    weak var webView: WKWebView?

    // MARK: - Browser State
    @Published var currentURL: URL? = URL(string: QuickSite.naurok.urlString)
    @Published var pageTitle: String = QuickSite.naurok.title
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isPageLoading = false
    @Published var estimatedProgress: Double = 0.0

    // MARK: - AI Assistant State
    @Published var aiAnswer: String?
    @Published var aiIsError = false
    @Published var isLoadingAI = false

    private var currentTask: URLSessionDataTask?
    private var activeRequestID = UUID()

    var activeSite: QuickSite? {
        QuickSite.matching(url: currentURL)
    }

    var displayAddress: String {
        guard let url = currentURL else { return "Введіть адресу" }
        if let host = url.host, !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return url.absoluteString
    }

    var isSecureConnection: Bool {
        currentURL?.scheme?.lowercased() == "https"
    }

    // MARK: - Navigation
    func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let targetURL: URL?
        if let direct = URL(string: trimmed), direct.scheme != nil, direct.host != nil {
            targetURL = direct
        } else if !trimmed.contains(" ") && trimmed.contains(".") {
            targetURL = URL(string: "https://\(trimmed)")
        } else if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            targetURL = URL(string: "https://www.google.com/search?q=\(encoded)")
        } else {
            targetURL = nil
        }

        guard let url = targetURL else { return }
        webView?.load(URLRequest(url: url))
    }

    func load(site: QuickSite) {
        load(urlString: site.urlString)
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reloadOrStop() {
        guard let webView = webView else { return }
        if webView.isLoading {
            webView.stopLoading()
        } else if webView.url != nil {
            webView.reload()
        } else if let url = currentURL {
            webView.load(URLRequest(url: url))
        }
    }

    func clearWebsiteData(completion: @escaping () -> Void) {
        let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: dataTypes, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    // MARK: - AI Analysis
    func cancelAIRequest() {
        currentTask?.cancel()
        currentTask = nil
        activeRequestID = UUID()
        isLoadingAI = false
    }

    func dismissAnswer() {
        aiAnswer = nil
        aiIsError = false
    }

    func analyzeScreen(
        apiKey: String,
        model: GeminiModelOption,
        quality: ImageQualityOption,
        concise: Bool
    ) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            aiIsError = true
            aiAnswer = "Спочатку введіть Gemini API ключ у налаштуваннях."
            return
        }
        guard let webView = webView else { return }

        currentTask?.cancel()
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        aiIsError = false

        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false

        webView.takeSnapshot(with: config) { [weak self] image, error in
            guard let self = self else { return }
            guard let image = image else {
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.isLoadingAI = false
                    self.aiIsError = true
                    self.aiAnswer = "Не вдалося зробити знімок екрана."
                }
                return
            }

            // Resize and encode off the main thread to keep UI fluid and minimize upload latency
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                let optimizedImage = Self.downscaleImage(image, maxDimension: quality.maxDimension)
                guard let imageData = optimizedImage.jpegData(compressionQuality: quality.jpegCompression) else {
                    DispatchQueue.main.async {
                        guard self.activeRequestID == requestID else { return }
                        self.isLoadingAI = false
                        self.aiIsError = true
                        self.aiAnswer = "Не вдалося підготувати зображення."
                    }
                    return
                }

                let base64Image = imageData.base64EncodedString()
                self.sendToGemini(
                    base64Image: base64Image,
                    apiKey: trimmedKey,
                    model: model,
                    concise: concise,
                    requestID: requestID
                )
            }
        }
    }

    private static func downscaleImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longestSide = max(pixelWidth, pixelHeight)

        guard longestSide > maxDimension, longestSide > 0 else {
            return image
        }

        let ratio = maxDimension / longestSide
        let targetSize = CGSize(
            width: floor(pixelWidth * ratio),
            height: floor(pixelHeight * ratio)
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private func sendToGemini(
        base64Image: String,
        apiKey: String,
        model: GeminiModelOption,
        concise: Bool,
        requestID: UUID
    ) {
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(model.rawValue):generateContent?key=\(apiKey)"
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async {
                guard self.activeRequestID == requestID else { return }
                self.isLoadingAI = false
                self.aiIsError = true
                self.aiAnswer = "Некоректний URL API."
            }
            return
        }

        let prompt = concise
            ? "На скріншоті тест або завдання. Дай тільки правильну відповідь максимально коротко, без зайвих пояснень."
            : "На скріншоті тест або завдання. Вкажи правильну відповідь та дуже коротке пояснення (1–2 речення)."

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64Image
                            ]
                        ]
                    ]
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let task = URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self, self.activeRequestID == requestID else { return }
                self.currentTask = nil
                self.isLoadingAI = false

                if let nsError = error as NSError?, nsError.code == NSURLErrorCancelled {
                    return
                }

                if let error = error {
                    self.aiIsError = true
                    self.aiAnswer = "Помилка мережі: \(error.localizedDescription)"
                    return
                }

                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.aiIsError = true
                    self.aiAnswer = "Помилка обробки відповіді API."
                    return
                }

                if let apiError = json["error"] as? [String: Any],
                   let message = apiError["message"] as? String {
                    self.aiIsError = true
                    self.aiAnswer = "Помилка API: \(message)"
                    return
                }

                if let candidates = json["candidates"] as? [[String: Any]],
                   let content = candidates.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    let answerText = parts
                        .filter { ($0["thought"] as? Bool) != true }
                        .compactMap { $0["text"] as? String }
                        .joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)

                    if !answerText.isEmpty {
                        self.aiIsError = false
                        self.aiAnswer = answerText
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } else {
                        self.aiIsError = true
                        self.aiAnswer = "Не вдалося отримати відповідь від ШІ."
                    }
                } else {
                    self.aiIsError = true
                    self.aiAnswer = "Не вдалося отримати відповідь від ШІ."
                }
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.activeRequestID == requestID else { return }
            self.currentTask = task
            task.resume()
        }
    }
}
