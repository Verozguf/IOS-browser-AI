import SwiftUI
import WebKit
import UIKit

/// Isolated ObservableObject for page load progress so frequent KVO progress ticks
/// only redraw the 2.5pt progress bar instead of the entire browser hierarchy.
final class WebProgressModel: ObservableObject {
    @Published var progress: Double = 0.0
    @Published var isVisible = false

    private var hideWorkItem: DispatchWorkItem?

    func update(progress newProgress: Double, isLoading: Bool) {
        let clamped = min(max(newProgress, 0.0), 1.0)

        if isLoading {
            hideWorkItem?.cancel()
            hideWorkItem = nil
            if !isVisible {
                isVisible = true
            }
            if abs(progress - clamped) >= 0.02 || clamped >= 1.0 {
                progress = max(clamped, 0.08)
            }
        } else {
            if progress < 1.0 && isVisible {
                progress = 1.0
            }
            hideWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.isVisible = false
                self.progress = 0.0
            }
            hideWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: item)
        }
    }
}

final class WebViewModel: ObservableObject {
    weak var webView: WKWebView?
    let progressModel = WebProgressModel()

    // MARK: - Browser State
    @Published var currentURL: URL? = URL(string: BookmarkSite.naurok.urlString)
    @Published var pageTitle: String = BookmarkSite.naurok.title
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isPageLoading = false

    // MARK: - Clipboard Suggestion
    @Published var clipboardSuggestion: ClipboardSuggestion?
    private var lastCheckedPasteboardChangeCount: Int = -1

    // MARK: - AI Assistant & Session History State
    @Published var isLoadingAI = false
    @Published var loadingStatusText: String = "Аналіз..."
    @Published var loadingProvider: AIProvider = .gemini
    @Published var loadingModelBadge: String = "Gemini 3.5"

    @Published var isOverlayVisible = false
    @Published var answerHistory: [AIAnswerEntry] = []
    @Published var currentHistoryIndex: Int = 0
    @Published var errorEntry: AIAnswerEntry?

    private let maxHistoryCount = 15
    private var currentTask: URLSessionDataTask?
    private var activeRequestID = UUID()
    private var snapshotCache: [UUID: String] = [:]

    var currentEntry: AIAnswerEntry? {
        guard isOverlayVisible else { return nil }
        if let errorEntry = errorEntry {
            return errorEntry
        }
        guard !answerHistory.isEmpty,
              currentHistoryIndex >= 0,
              currentHistoryIndex < answerHistory.count else {
            return nil
        }
        return answerHistory[currentHistoryIndex]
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

    func activeBookmark(in bookmarks: [BookmarkSite]) -> BookmarkSite? {
        bookmarks.first { $0.matches(url: currentURL) }
    }

    // MARK: - Navigation
    func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let targetURL: URL?
        let lower = trimmed.lowercased()
        let hasExplicitScheme = lower.hasPrefix("http://") || lower.hasPrefix("https://")

        if hasExplicitScheme {
            targetURL = URL(string: trimmed)
                ?? trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
        } else if !trimmed.contains(" ") && trimmed.contains(".") {
            let prefixed = "https://\(trimmed)"
            targetURL = URL(string: prefixed)
                ?? prefixed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
        } else if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            targetURL = URL(string: "https://www.google.com/search?q=\(encoded)")
        } else {
            targetURL = nil
        }

        guard let url = targetURL else { return }
        clipboardSuggestion = nil
        webView?.load(URLRequest(url: url))
    }

    func load(site: BookmarkSite) {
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

    // MARK: - Smart Clipboard Detection (Silent — No Unwanted iOS Paste Prompt)
    private static let joinCodeHostSuffixes = [
        "naurok.com.ua",
        "naurok.ua",
        "vseosvita.ua",
        "classtime.com",
        "kahoot.it",
        "quizizz.com"
    ]

    private var isOnJoinCodePlatform: Bool {
        guard let host = currentURL?.host?.lowercased(), !host.isEmpty else { return false }
        return Self.joinCodeHostSuffixes.contains { suffix in
            host == suffix || host.hasSuffix(".\(suffix)")
        }
    }

    func ignoreCurrentClipboard() {
        lastCheckedPasteboardChangeCount = UIPasteboard.general.changeCount
        clipboardSuggestion = nil
    }

    func checkClipboardIfNeeded() {
        let pasteboard = UIPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastCheckedPasteboardChangeCount else { return }
        lastCheckedPasteboardChangeCount = changeCount

        guard pasteboard.hasStrings else {
            clipboardSuggestion = nil
            return
        }

        pasteboard.detectPatterns(for: [.probableWebURL, .number]) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self,
                      self.lastCheckedPasteboardChangeCount == changeCount,
                      !self.isLoadingAI else {
                    return
                }
                switch result {
                case .success(let patterns):
                    if patterns.contains(.probableWebURL) {
                        self.clipboardSuggestion = .webURL
                    } else if patterns.contains(.number), self.isOnJoinCodePlatform {
                        self.clipboardSuggestion = .joinCode
                    } else {
                        self.clipboardSuggestion = nil
                    }
                case .failure:
                    self.clipboardSuggestion = nil
                }
            }
        }
    }

    func dismissClipboardSuggestion() {
        clipboardSuggestion = nil
    }

    func applyClipboardSuggestion() {
        guard let suggestion = clipboardSuggestion else { return }
        clipboardSuggestion = nil

        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return
        }

        switch suggestion {
        case .webURL:
            load(urlString: raw)
        case .joinCode:
            let cleanedCode = raw.components(separatedBy: .whitespacesAndNewlines).joined()
            guard !cleanedCode.isEmpty else { return }

            if BookmarkSite.naurok.matches(url: currentURL),
               let encoded = cleanedCode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let joinURL = URL(string: "https://naurok.com.ua/test/join?gamecode=\(encoded)") {
                webView?.load(URLRequest(url: joinURL))
            } else {
                injectCodeIntoPageInput(cleanedCode)
            }
        }
    }

    private func injectCodeIntoPageInput(_ code: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: [code]),
              let jsonArray = String(data: data, encoding: .utf8) else {
            return
        }

        let js = """
        (function() {
            const code = \(jsonArray)[0];
            const inputs = Array.from(document.querySelectorAll('input:not([type="hidden"]):not([type="checkbox"]):not([type="radio"]):not([type="submit"])'));
            const target = inputs.find(el => {
                const hint = ((el.placeholder || '') + ' ' + (el.name || '') + ' ' + (el.id || '')).toLowerCase();
                return hint.includes('код') || hint.includes('code') || hint.includes('pin');
            }) || inputs[0];
            if (target) {
                target.focus();
                const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set;
                if (setter) { setter.call(target, code); } else { target.value = code; }
                target.dispatchEvent(new Event('input', { bubbles: true }));
                target.dispatchEvent(new Event('change', { bubbles: true }));
            }
        })();
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - History Navigation
    func navigateHistory(delta: Int) {
        guard !answerHistory.isEmpty else { return }
        let target = currentHistoryIndex + delta
        guard target >= 0 && target < answerHistory.count else { return }
        errorEntry = nil
        currentHistoryIndex = target
        Haptics.selection()
    }

    func showAnswerHistory() {
        guard !answerHistory.isEmpty else { return }
        errorEntry = nil
        isOverlayVisible = true
    }

    // MARK: - AI Analysis & Auto-Fallback
    func cancelAIRequest() {
        currentTask?.cancel()
        currentTask = nil
        activeRequestID = UUID()
        isLoadingAI = false
    }

    func dismissAnswer() {
        isOverlayVisible = false
        errorEntry = nil
    }

    func analyzeScreen(configs: [AIRequestConfig]) {
        guard let primary = configs.first else { return }
        guard validatePrimaryConfig(primary) else { return }
        guard let webView = webView else { return }

        currentTask?.cancel()
        clipboardSuggestion = nil
        errorEntry = nil
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        isOverlayVisible = false
        loadingProvider = primary.provider
        loadingModelBadge = primary.badgeText
        loadingStatusText = "Аналіз..."

        let snapshotConfig = WKSnapshotConfiguration()
        snapshotConfig.afterScreenUpdates = false

        webView.takeSnapshot(with: snapshotConfig) { [weak self] image, _ in
            guard let self = self else { return }
            guard let image = image else {
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.presentError("Не вдалося зробити знімок екрана.", config: primary)
                }
                return
            }

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                let optimizedImage = Self.downscaleImage(image, maxDimension: primary.quality.maxDimension)
                guard let imageData = optimizedImage.jpegData(compressionQuality: primary.quality.jpegCompression) else {
                    DispatchQueue.main.async {
                        guard self.activeRequestID == requestID else { return }
                        self.presentError("Не вдалося підготувати зображення.", config: primary)
                    }
                    return
                }

                let base64Image = imageData.base64EncodedString()
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.executeQueue(
                        base64Image: base64Image,
                        configs: configs,
                        index: 0,
                        requestID: requestID,
                        firstErrorMessage: nil
                    )
                }
            }
        }
    }

    func explainMore(for entryID: UUID?, configs: [AIRequestConfig]) {
        let detailedConfigs = configs.map { $0.withDetailedOverride(true) }
        guard let primary = detailedConfigs.first else { return }

        if let id = entryID, let cachedSnapshot = snapshotCache[id] {
            guard validatePrimaryConfig(primary) else { return }
            currentTask?.cancel()
            clipboardSuggestion = nil
            errorEntry = nil
            let requestID = UUID()
            activeRequestID = requestID
            isLoadingAI = true
            isOverlayVisible = false
            loadingProvider = primary.provider
            loadingModelBadge = primary.badgeText
            loadingStatusText = "Детальніше..."

            executeQueue(
                base64Image: cachedSnapshot,
                configs: detailedConfigs,
                index: 0,
                requestID: requestID,
                firstErrorMessage: nil
            )
        } else {
            analyzeScreen(configs: detailedConfigs)
        }
    }

    private func validatePrimaryConfig(_ config: AIRequestConfig) -> Bool {
        if config.provider.requiresAPIKey && config.apiKey.isEmpty {
            presentError(AIServiceError.missingAPIKey(config.provider).localizedDescription, config: config)
            return false
        }
        if config.provider == .custom && config.customEndpoint.isEmpty {
            presentError(AIServiceError.missingCustomEndpoint.localizedDescription, config: config)
            return false
        }
        if config.modelID.isEmpty {
            presentError(AIServiceError.missingModelID.localizedDescription, config: config)
            return false
        }
        return true
    }

    private func executeQueue(
        base64Image: String,
        configs: [AIRequestConfig],
        index: Int,
        requestID: UUID,
        firstErrorMessage: String?
    ) {
        guard index < configs.count else {
            if let primary = configs.first {
                presentError(firstErrorMessage ?? AIServiceError.emptyAnswer.localizedDescription, config: primary)
            }
            return
        }

        let config = configs[index]
        let isFallbackAttempt = index > 0

        loadingProvider = config.provider
        loadingModelBadge = config.badgeText
        if isFallbackAttempt {
            loadingStatusText = "Резерв: \(config.provider.shortButtonTitle)..."
        }

        let request: URLRequest
        do {
            request = try AIService.buildRequest(base64Image: base64Image, config: config)
        } catch {
            if index + 1 < configs.count {
                executeQueue(
                    base64Image: base64Image,
                    configs: configs,
                    index: index + 1,
                    requestID: requestID,
                    firstErrorMessage: firstErrorMessage ?? error.localizedDescription
                )
            } else {
                presentError(firstErrorMessage ?? error.localizedDescription, config: configs[0])
            }
            return
        }

        let task = AIService.session.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self, self.activeRequestID == requestID else { return }
                self.currentTask = nil

                if let nsError = error as NSError?, nsError.code == NSURLErrorCancelled {
                    self.isLoadingAI = false
                    return
                }

                let attemptError: String?
                if let error = error {
                    attemptError = AIServiceError.network(error).localizedDescription
                } else if let data = data {
                    do {
                        let answerText = try AIService.parseResponse(
                            data: data,
                            httpResponse: response as? HTTPURLResponse,
                            provider: config.provider
                        )
                        self.isLoadingAI = false
                        let badge = isFallbackAttempt ? "\(config.badgeText) (резерв)" : config.badgeText
                        self.appendEntry(
                            AIAnswerEntry(
                                text: answerText,
                                isError: false,
                                modelBadge: badge,
                                provider: config.provider,
                                isDetailed: config.detailedOverride,
                                usedFallback: isFallbackAttempt
                            ),
                            snapshotBase64: base64Image
                        )
                        Haptics.success()
                        return
                    } catch {
                        attemptError = error.localizedDescription
                    }
                } else {
                    attemptError = AIServiceError.invalidResponse.localizedDescription
                }

                if index + 1 < configs.count {
                    self.executeQueue(
                        base64Image: base64Image,
                        configs: configs,
                        index: index + 1,
                        requestID: requestID,
                        firstErrorMessage: firstErrorMessage ?? attemptError
                    )
                } else {
                    let baseMessage = firstErrorMessage ?? attemptError ?? AIServiceError.emptyAnswer.localizedDescription
                    let finalMessage = configs.count > 1
                        ? "\(baseMessage)\n(Резервні провайдери також не відповіли)"
                        : baseMessage
                    self.presentError(finalMessage, config: configs[0])
                }
            }
        }

        currentTask = task
        task.resume()
    }

    private func presentError(_ message: String, config: AIRequestConfig) {
        isLoadingAI = false
        errorEntry = AIAnswerEntry(
            text: message,
            isError: true,
            modelBadge: config.badgeText,
            provider: config.provider
        )
        isOverlayVisible = true
        Haptics.error()
    }

    private func appendEntry(_ entry: AIAnswerEntry, snapshotBase64: String) {
        errorEntry = nil
        answerHistory.append(entry)
        snapshotCache[entry.id] = snapshotBase64
        if answerHistory.count > maxHistoryCount {
            let overflow = answerHistory.count - maxHistoryCount
            for item in answerHistory.prefix(overflow) {
                snapshotCache.removeValue(forKey: item.id)
            }
            answerHistory.removeFirst(overflow)
        }
        currentHistoryIndex = answerHistory.count - 1
        isOverlayVisible = true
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
}
