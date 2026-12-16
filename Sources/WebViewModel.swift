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

    func analyzeScreen(config: AIRequestConfig) {
        if config.provider.requiresAPIKey && config.apiKey.isEmpty {
            aiIsError = true
            aiAnswer = AIServiceError.missingAPIKey(config.provider).localizedDescription
            return
        }
        if config.provider == .custom && config.customEndpoint.isEmpty {
            aiIsError = true
            aiAnswer = AIServiceError.missingCustomEndpoint.localizedDescription
            return
        }
        if config.modelID.isEmpty {
            aiIsError = true
            aiAnswer = AIServiceError.missingModelID.localizedDescription
            return
        }

        guard let webView = webView else { return }

        currentTask?.cancel()
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        aiIsError = false

        let snapshotConfig = WKSnapshotConfiguration()
        snapshotConfig.afterScreenUpdates = false

        webView.takeSnapshot(with: snapshotConfig) { [weak self] image, _ in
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

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                let optimizedImage = Self.downscaleImage(image, maxDimension: config.quality.maxDimension)
                guard let imageData = optimizedImage.jpegData(compressionQuality: config.quality.jpegCompression) else {
                    DispatchQueue.main.async {
                        guard self.activeRequestID == requestID else { return }
                        self.isLoadingAI = false
                        self.aiIsError = true
                        self.aiAnswer = "Не вдалося підготувати зображення."
                    }
                    return
                }

                let base64Image = imageData.base64EncodedString()
                self.dispatchAIRequest(base64Image: base64Image, config: config, requestID: requestID)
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

    private func dispatchAIRequest(
        base64Image: String,
        config: AIRequestConfig,
        requestID: UUID
    ) {
        let request: URLRequest
        do {
            request = try AIService.buildRequest(base64Image: base64Image, config: config)
        } catch {
            DispatchQueue.main.async {
                guard self.activeRequestID == requestID else { return }
                self.isLoadingAI = false
                self.aiIsError = true
                self.aiAnswer = error.localizedDescription
            }
            return
        }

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
                    self.aiAnswer = AIServiceError.network(error).localizedDescription
                    return
                }

                guard let data = data else {
                    self.aiIsError = true
                    self.aiAnswer = AIServiceError.invalidResponse.localizedDescription
                    return
                }

                do {
                    let answerText = try AIService.parseResponse(data: data, provider: config.provider)
                    self.aiIsError = false
                    self.aiAnswer = answerText
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } catch {
                    self.aiIsError = true
                    self.aiAnswer = error.localizedDescription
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
