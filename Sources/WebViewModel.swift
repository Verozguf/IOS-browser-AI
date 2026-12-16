import SwiftUI
import WebKit
import UIKit
import PDFKit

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
    private struct CapturedPayload {
        let base64Image: String?
        let pageText: String?
    }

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
    private var snapshotCache: [UUID: CapturedPayload] = [:]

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

    func analyzeScreen(configs: [AIRequestConfig], followUp: AIFollowUpContext? = nil) {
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
        if followUp != nil {
            loadingStatusText = "Уточнення..."
        } else {
            switch primary.captureMode {
            case .fullPage: loadingStatusText = "Знімок сторінки..."
            case .textOnly: loadingStatusText = "Читаю текст..."
            default: loadingStatusText = "Аналіз..."
            }
        }

        captureContent(
            from: webView,
            mode: primary.captureMode,
            quality: primary.quality
        ) { [weak self] image, alreadySized, pageText in
            guard let self = self else { return }
            guard self.activeRequestID == requestID else { return }

            let hasText = !(pageText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard image != nil || hasText else {
                self.presentError("Не вдалося отримати вміст сторінки.", config: primary)
                return
            }

            if followUp == nil && self.loadingStatusText != "Аналіз..." {
                self.loadingStatusText = "Аналіз..."
            }

            guard let image = image else {
                let payload = CapturedPayload(base64Image: nil, pageText: pageText)
                self.executeQueue(
                    payload: payload,
                    followUp: followUp,
                    configs: configs,
                    index: 0,
                    requestID: requestID,
                    firstErrorMessage: nil
                )
                return
            }

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                let optimizedImage = alreadySized
                    ? image
                    : Self.downscaleImage(image, maxDimension: primary.quality.maxDimension)
                guard let imageData = optimizedImage.jpegData(compressionQuality: primary.quality.jpegCompression) else {
                    DispatchQueue.main.async {
                        guard self.activeRequestID == requestID else { return }
                        self.presentError("Не вдалося підготувати зображення.", config: primary)
                    }
                    return
                }

                let payload = CapturedPayload(
                    base64Image: imageData.base64EncodedString(),
                    pageText: pageText
                )
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.executeQueue(
                        payload: payload,
                        followUp: followUp,
                        configs: configs,
                        index: 0,
                        requestID: requestID,
                        firstErrorMessage: nil
                    )
                }
            }
        }
    }

    func analyzeCroppedRegion(rect: CGRect, configs: [AIRequestConfig]) {
        guard let primary = configs.first else { return }
        guard validatePrimaryConfig(primary) else { return }
        guard let webView = webView else { return }

        let clampedRect = webView.bounds.intersection(rect)
        guard clampedRect.width >= 20, clampedRect.height >= 20 else {
            presentError("Виділена область занадто мала. Спробуйте ще раз.", config: primary)
            return
        }

        currentTask?.cancel()
        clipboardSuggestion = nil
        errorEntry = nil
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        isOverlayVisible = false
        loadingProvider = primary.provider
        loadingModelBadge = primary.badgeText
        loadingStatusText = "Аналіз області..."

        let snapshotConfig = WKSnapshotConfiguration()
        snapshotConfig.rect = clampedRect
        snapshotConfig.afterScreenUpdates = false

        webView.takeSnapshot(with: snapshotConfig) { [weak self] image, _ in
            guard let self = self else { return }
            guard self.activeRequestID == requestID else { return }
            guard let image = image else {
                self.presentError("Не вдалося зробити знімок виділеної області.", config: primary)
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

                let payload = CapturedPayload(
                    base64Image: imageData.base64EncodedString(),
                    pageText: nil
                )
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.executeQueue(
                        payload: payload,
                        followUp: nil,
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

        if let id = entryID, let cachedPayload = snapshotCache[id] {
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
                payload: cachedPayload,
                followUp: nil,
                configs: detailedConfigs,
                index: 0,
                requestID: requestID,
                firstErrorMessage: nil
            )
        } else {
            analyzeScreen(configs: detailedConfigs)
        }
    }

    func askFollowUp(for entry: AIAnswerEntry?, question: String, configs: [AIRequestConfig]) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let primary = configs.first else { return }
        let context = AIFollowUpContext(
            previousAnswer: entry?.text ?? "",
            userQuestion: trimmed
        )

        if let id = entry?.id, let cachedPayload = snapshotCache[id] {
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
            loadingStatusText = "Уточнення..."

            executeQueue(
                payload: cachedPayload,
                followUp: context,
                configs: configs,
                index: 0,
                requestID: requestID,
                firstErrorMessage: nil
            )
        } else {
            analyzeScreen(configs: configs, followUp: context)
        }
    }

    private func captureContent(
        from webView: WKWebView,
        mode: CaptureMode,
        quality: ImageQualityOption,
        completion: @escaping (UIImage?, Bool, String?) -> Void
    ) {
        let takeViewportSnapshot: (@escaping (UIImage?) -> Void) -> Void = { done in
            let snapshotConfig = WKSnapshotConfiguration()
            snapshotConfig.afterScreenUpdates = false
            webView.takeSnapshot(with: snapshotConfig) { image, _ in
                done(image)
            }
        }

        if mode == .textOnly {
            extractPageText(from: webView) { text in
                if let text = text, !text.isEmpty {
                    completion(nil, true, text)
                } else {
                    // Fallback to screenshot if the page has no extractable text (e.g. image-only test)
                    takeViewportSnapshot { image in
                        completion(image, false, nil)
                    }
                }
            }
            return
        }

        let group = DispatchGroup()
        var capturedImage: UIImage?
        var alreadySized = false
        var extractedText: String?

        // 1. Visual capture (visible viewport or full-page PDF render with safe fallback)
        group.enter()
        if mode == .fullPage {
            let zoom = max(webView.pageZoom, 0.5)
            let scrollY = max(0, webView.scrollView.contentOffset.y / zoom)
            let pdfConfig = WKPDFConfiguration()
            webView.createPDF(configuration: pdfConfig) { result in
                switch result {
                case .success(let pdfData):
                    DispatchQueue.global(qos: .userInitiated).async {
                        let rendered = Self.renderFullPagePDF(
                            data: pdfData,
                            scrollY: scrollY,
                            quality: quality
                        )
                        DispatchQueue.main.async {
                            if let rendered = rendered {
                                capturedImage = rendered
                                alreadySized = true
                                group.leave()
                            } else {
                                takeViewportSnapshot { image in
                                    capturedImage = image
                                    alreadySized = false
                                    group.leave()
                                }
                            }
                        }
                    }
                case .failure:
                    takeViewportSnapshot { image in
                        capturedImage = image
                        alreadySized = false
                        group.leave()
                    }
                }
            }
        } else {
            takeViewportSnapshot { image in
                capturedImage = image
                alreadySized = false
                group.leave()
            }
        }

        // 2. Full-page DOM text extraction (instant, zero flicker, sees nested scroll containers)
        if mode == .screenAndText || mode == .fullPage {
            group.enter()
            extractPageText(from: webView) { text in
                extractedText = text
                group.leave()
            }
        }

        group.notify(queue: .main) {
            completion(capturedImage, alreadySized, extractedText)
        }
    }

    private func extractPageText(from webView: WKWebView, completion: @escaping (String?) -> Void) {
        let js = """
        (function() {
            const raw = (document.body && document.body.innerText) ? document.body.innerText : '';
            return raw
                .replace(/\\r\\n/g, '\\n')
                .replace(/[ \\t]+/g, ' ')
                .replace(/\\n{3,}/g, '\\n\\n')
                .trim()
                .slice(0, 6000);
        })();
        """
        webView.evaluateJavaScript(js) { result, _ in
            if let text = result as? String, !text.isEmpty {
                completion(text)
            } else {
                completion(nil)
            }
        }
    }

    private static func renderFullPagePDF(
        data: Data,
        scrollY: CGFloat,
        quality: ImageQualityOption
    ) -> UIImage? {
        guard let document = PDFDocument(data: data),
              let page = document.page(at: 0) else {
            return nil
        }

        let pageBounds = page.bounds(for: .mediaBox)
        guard pageBounds.width > 10, pageBounds.height > 10 else {
            return nil
        }

        // Cap captured vertical span to ~3.8x screen width (~2–2.5 full iPhone screens)
        // anchored at the user's current scroll position so text remains crisp and readable.
        let maxCropHeight = pageBounds.width * 3.8
        let cropHeight = min(pageBounds.height, maxCropHeight)
        let topOffset = min(max(scrollY, 0), max(0, pageBounds.height - cropHeight))

        let maxPixelWidth = min(quality.maxDimension, 1100)
        let maxPixelHeight: CGFloat = 2800
        let widthScale = maxPixelWidth / pageBounds.width
        let heightScale = maxPixelHeight / cropHeight
        let scale = min(2.0, min(widthScale, heightScale))

        let targetSize = CGSize(
            width: max(1, floor(pageBounds.width * scale)),
            height: max(1, floor(cropHeight * scale))
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))

            let cgContext = ctx.cgContext
            cgContext.saveGState()
            // Convert UIKit top-down coordinates to PDF bottom-up coordinates
            cgContext.translateBy(x: 0, y: targetSize.height)
            cgContext.scaleBy(x: scale, y: -scale)
            let pdfBottomY = pageBounds.maxY - topOffset - cropHeight
            cgContext.translateBy(x: -pageBounds.minX, y: -pdfBottomY)
            page.draw(with: .mediaBox, to: cgContext)
            cgContext.restoreGState()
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
        payload: CapturedPayload,
        followUp: AIFollowUpContext?,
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
            request = try AIService.buildRequest(
                base64Image: payload.base64Image,
                pageText: payload.pageText,
                followUp: followUp,
                config: config
            )
        } catch {
            if index + 1 < configs.count {
                executeQueue(
                    payload: payload,
                    followUp: followUp,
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
                            payload: payload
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
                        payload: payload,
                        followUp: followUp,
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

    private func appendEntry(_ entry: AIAnswerEntry, payload: CapturedPayload) {
        errorEntry = nil
        answerHistory.append(entry)
        snapshotCache[entry.id] = payload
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
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
