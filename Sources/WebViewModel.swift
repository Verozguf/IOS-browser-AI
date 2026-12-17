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
        let directQuestion: String?
        let sourceLabel: String?

        init(
            base64Image: String?,
            pageText: String?,
            directQuestion: String? = nil,
            sourceLabel: String? = nil
        ) {
            self.base64Image = base64Image
            self.pageText = pageText
            self.directQuestion = directQuestion
            self.sourceLabel = sourceLabel
        }
    }

    private final class WeakWebViewBox {
        weak var webView: WKWebView?
        init(_ webView: WKWebView) {
            self.webView = webView
        }
    }

    static let maxTabs = 4

    private var webViewBoxes: [UUID: WeakWebViewBox] = [:]
    let progressModel = WebProgressModel()

    var webView: WKWebView? {
        webViewBoxes[activeTabID]?.webView
    }

    // MARK: - Multi-Tab & Browser State
    @Published var tabs: [BrowserTab]
    @Published var activeTabID: UUID
    @Published var currentURL: URL?
    @Published var pageTitle: String
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isPageLoading = false
    @Published var findMatchCount: Int = 0

    // MARK: - Clipboard Suggestion
    @Published var clipboardSuggestion: ClipboardSuggestion?
    private var lastCheckedPasteboardChangeCount: Int = -1

    // MARK: - AI Assistant & Session History State
    @Published var isLoadingAI = false
    @Published var loadingStatusText: String = "Аналіз..."
    @Published var loadingProvider: AIProvider = .gemini
    @Published var loadingModelBadge: String = "Hydrogen"

    @Published var isOverlayVisible = false
    @Published var answerHistory: [AIAnswerEntry] = []
    @Published var currentHistoryIndex: Int = 0
    @Published var errorEntry: AIAnswerEntry?
    @Published var streamingEntry: AIAnswerEntry?
    @Published private(set) var chatMemoryTurns: [AIChatTurn] = []

    private let maxHistoryCount = 15
    private let maxChatMemoryTurns = 8
    private let chatMemoryTTL: TimeInterval = 2 * 60 * 60
    private let chatMemoryStorageKey = "ai_chat_memory_turns_v1"
    private var currentTask: URLSessionDataTask?
    private var secondaryTask: URLSessionDataTask?
    private var activeRequestID = UUID()
    private var snapshotCache: [UUID: CapturedPayload] = [:]
    private var findDebounceWorkItem: DispatchWorkItem?

    init() {
        let initialSite: BookmarkSite
        if let data = UserDefaults.standard.data(forKey: "browser_bookmarks_v1"),
           let decoded = try? JSONDecoder().decode([BookmarkSite].self, from: data),
           let first = decoded.first {
            initialSite = first
        } else {
            initialSite = .naurok
        }

        let startURL = URL(string: initialSite.urlString) ?? URL(string: "https://naurok.com.ua/test/join")!
        let firstTab = BrowserTab(initialURL: startURL, title: initialSite.title)
        self.tabs = [firstTab]
        self.activeTabID = firstTab.id
        self.currentURL = startURL
        self.pageTitle = firstTab.title
        self.chatMemoryTurns = Self.loadValidChatMemory(
            key: chatMemoryStorageKey,
            ttl: chatMemoryTTL,
            maxCount: maxChatMemoryTurns
        )
    }

    var canAddTab: Bool {
        tabs.count < Self.maxTabs
    }

    func registerWebView(_ webView: WKWebView, for tabID: UUID) {
        if webViewBoxes[tabID]?.webView === webView { return }
        webViewBoxes[tabID] = WeakWebViewBox(webView)
    }

    func unregisterWebView(for tabID: UUID) {
        webViewBoxes.removeValue(forKey: tabID)
    }

    @discardableResult
    func addTab(url: URL? = nil, title: String? = nil) -> BrowserTab? {
        guard tabs.count < Self.maxTabs else { return nil }
        let targetURL = url ?? URL(string: "https://www.google.com")!
        let tabTitle = title ?? (url == nil ? "Google" : nil)
        let newTab = BrowserTab(initialURL: targetURL, title: tabTitle)
        tabs.append(newTab)
        selectTab(newTab.id)
        return newTab
    }

    func selectTab(_ tabID: UUID) {
        guard let tab = tabs.first(where: { $0.id == tabID }) else { return }
        activeTabID = tabID
        clipboardSuggestion = nil

        if let activeWV = webViewBoxes[tabID]?.webView {
            currentURL = activeWV.url ?? tab.url ?? tab.initialURL
            let liveTitle = activeWV.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            pageTitle = liveTitle.isEmpty ? tab.title : liveTitle
            canGoBack = activeWV.canGoBack
            canGoForward = activeWV.canGoForward
            isPageLoading = activeWV.isLoading
            progressModel.update(progress: activeWV.estimatedProgress, isLoading: activeWV.isLoading)
        } else {
            currentURL = tab.url ?? tab.initialURL
            pageTitle = tab.title
            canGoBack = false
            canGoForward = false
            isPageLoading = tab.isLoading
            progressModel.update(progress: tab.isLoading ? 0.15 : 0.0, isLoading: tab.isLoading)
        }
    }

    func closeTab(_ tabID: UUID) {
        guard tabs.count > 1,
              let idx = tabs.firstIndex(where: { $0.id == tabID }) else {
            return
        }
        webViewBoxes[tabID]?.webView?.stopLoading()
        webViewBoxes.removeValue(forKey: tabID)
        tabs.remove(at: idx)

        if activeTabID == tabID {
            let nextIndex = min(idx, tabs.count - 1)
            selectTab(tabs[nextIndex].id)
        }
    }

    func handleTabURLChange(_ url: URL, for tabID: UUID) {
        if let idx = tabs.firstIndex(where: { $0.id == tabID }), tabs[idx].url != url {
            let oldHost = tabs[idx].url?.host?.lowercased()
            let newHost = url.host?.lowercased()
            tabs[idx].url = url
            if let host = newHost, !host.isEmpty, oldHost != newHost {
                let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                tabs[idx].title = cleanHost
                if tabID == activeTabID {
                    pageTitle = cleanHost
                }
            }
        }
        if tabID == activeTabID && currentURL != url {
            currentURL = url
        }
    }

    func handleTabTitleChange(_ rawTitle: String?, for tabID: UUID) {
        let title = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return }
        if let idx = tabs.firstIndex(where: { $0.id == tabID }), tabs[idx].title != title {
            tabs[idx].title = title
        }
        if tabID == activeTabID && pageTitle != title {
            pageTitle = title
        }
    }

    func handleTabNavigationState(canGoBack: Bool, canGoForward: Bool, for tabID: UUID) {
        guard tabID == activeTabID else { return }
        if self.canGoBack != canGoBack {
            self.canGoBack = canGoBack
        }
        if self.canGoForward != canGoForward {
            self.canGoForward = canGoForward
        }
    }

    func handleTabLoadingChange(isLoading: Bool, estimatedProgress: Double, for tabID: UUID) {
        if let idx = tabs.firstIndex(where: { $0.id == tabID }), tabs[idx].isLoading != isLoading {
            tabs[idx].isLoading = isLoading
        }
        guard tabID == activeTabID else { return }
        if isPageLoading != isLoading {
            isPageLoading = isLoading
        }
        progressModel.update(progress: estimatedProgress, isLoading: isLoading)
    }

    func handleTabProgressChange(estimatedProgress: Double, isLoading: Bool, for tabID: UUID) {
        guard tabID == activeTabID else { return }
        progressModel.update(progress: estimatedProgress, isLoading: isLoading)
    }

    var currentEntry: AIAnswerEntry? {
        if let streamingEntry = streamingEntry {
            return streamingEntry
        }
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

        pasteboard.detectPatterns(for: [\.probableWebURL, \.number]) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self,
                      self.lastCheckedPasteboardChangeCount == changeCount,
                      !self.isLoadingAI else {
                    return
                }
                switch result {
                case .success(let patterns):
                    if patterns.contains(\.probableWebURL) {
                        self.clipboardSuggestion = .webURL
                    } else if patterns.contains(\.number), self.isOnJoinCodePlatform {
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
    private func cancelActiveTasks() {
        currentTask?.cancel()
        currentTask = nil
        secondaryTask?.cancel()
        secondaryTask = nil
        streamingEntry = nil
    }

    /// Read-only page text fingerprint used by Hands-Free Auto-AI to detect when the test
    /// advances to a new question. Strips countdown timer digits so ticking clocks never misfire.
    func readPageTextFingerprint(completion: @escaping (String?) -> Void) {
        guard let webView = webView, !isPageLoading else {
            completion(nil)
            return
        }
        let js = """
        (function() {
            try {
                var body = document.body;
                if (!body) { return ''; }
                return (body.innerText || '').replace(/\\s+/g, ' ').trim().slice(0, 650);
            } catch (e) { return ''; }
        })();
        """
        webView.evaluateJavaScript(js) { result, _ in
            guard let raw = result as? String else {
                completion(nil)
                return
            }
            var normalized = raw
            // Remove live countdown timers (e.g. "04:59", "12:34:56", "45 сек", "2 хв")
            let timerPatterns = [
                #"\b\d{1,2}:\d{2}(?::\d{2})?\b"#,
                #"(?i)\b\d+\s*(?:сек\.?|с\.?|хв\.?|мин\.?|sec\.?|min\.?)\b"#,
                #"\b\d+\s*/\s*\d+\b"#
            ]
            for pattern in timerPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern) {
                    let range = NSRange(normalized.startIndex..., in: normalized)
                    normalized = regex.stringByReplacingMatches(in: normalized, range: range, withTemplate: "")
                }
            }
            let cleaned = normalized
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            completion(cleaned.count >= 25 ? cleaned : nil)
        }
    }

    func cancelAIRequest() {
        cancelActiveTasks()
        activeRequestID = UUID()
        isLoadingAI = false
    }

    func dismissAnswer() {
        isOverlayVisible = false
        errorEntry = nil
        streamingEntry = nil
    }

    var suppressCompletionHaptic = false

    func analyzeScreen(configs: [AIRequestConfig], followUp: AIFollowUpContext? = nil) {
        guard let primary = configs.first else { return }
        guard validatePrimaryConfig(primary) else { return }
        guard let webView = webView else { return }

        cancelActiveTasks()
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

            let history = self.validChatHistory(enabled: primary.chatMemoryEnabled)
            guard let image = image else {
                let payload = CapturedPayload(base64Image: nil, pageText: pageText)
                self.executeQueue(
                    payload: payload,
                    followUp: followUp,
                    chatHistory: history,
                    recordToMemory: primary.chatMemoryEnabled,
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
                        chatHistory: history,
                        recordToMemory: primary.chatMemoryEnabled,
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

        cancelActiveTasks()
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

            let history = self.validChatHistory(enabled: primary.chatMemoryEnabled)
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
                    pageText: nil,
                    sourceLabel: "Виділена область екрана"
                )
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.executeQueue(
                        payload: payload,
                        followUp: nil,
                        chatHistory: history,
                        recordToMemory: primary.chatMemoryEnabled,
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
            cancelActiveTasks()
            clipboardSuggestion = nil
            errorEntry = nil
            let requestID = UUID()
            activeRequestID = requestID
            isLoadingAI = true
            isOverlayVisible = false
            loadingProvider = primary.provider
            loadingModelBadge = primary.badgeText
            loadingStatusText = "Детальніше..."

            let history = validChatHistory(enabled: primary.chatMemoryEnabled, excludingEntryID: id)
            executeQueue(
                payload: cachedPayload,
                followUp: nil,
                chatHistory: history,
                recordToMemory: false,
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
            cancelActiveTasks()
            clipboardSuggestion = nil
            errorEntry = nil
            let requestID = UUID()
            activeRequestID = requestID
            isLoadingAI = true
            isOverlayVisible = false
            loadingProvider = primary.provider
            loadingModelBadge = primary.badgeText
            loadingStatusText = "Уточнення..."

            let history = validChatHistory(enabled: primary.chatMemoryEnabled, excludingEntryID: id)
            executeQueue(
                payload: cachedPayload,
                followUp: context,
                chatHistory: history,
                recordToMemory: primary.chatMemoryEnabled,
                configs: configs,
                index: 0,
                requestID: requestID,
                firstErrorMessage: nil
            )
        } else {
            analyzeScreen(configs: configs, followUp: context)
        }
    }

    func verifyEntry(for entryID: UUID?, configs: [AIRequestConfig]) {
        guard let primary = configs.first else { return }

        if let id = entryID, let cachedPayload = snapshotCache[id] {
            guard validatePrimaryConfig(primary) else { return }
            cancelActiveTasks()
            clipboardSuggestion = nil
            errorEntry = nil
            let requestID = UUID()
            activeRequestID = requestID
            isLoadingAI = true
            isOverlayVisible = false
            loadingProvider = primary.provider
            loadingModelBadge = primary.badgeText
            loadingStatusText = "Перевірка (\(primary.badgeText))..."

            // Keep verification independent by omitting prior answer from history
            executeQueue(
                payload: cachedPayload,
                followUp: nil,
                chatHistory: [],
                recordToMemory: false,
                configs: configs,
                index: 0,
                requestID: requestID,
                firstErrorMessage: nil
            )
        } else {
            analyzeScreen(configs: configs)
        }
    }

    func analyzeExternalImage(_ image: UIImage, configs: [AIRequestConfig]) {
        guard let primary = configs.first else { return }
        guard validatePrimaryConfig(primary) else { return }

        cancelActiveTasks()
        clipboardSuggestion = nil
        errorEntry = nil
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        isOverlayVisible = false
        loadingProvider = primary.provider
        loadingModelBadge = primary.badgeText
        loadingStatusText = "Аналіз фото..."

        let history = validChatHistory(enabled: primary.chatMemoryEnabled)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let optimizedImage = Self.downscaleImage(image, maxDimension: primary.quality.maxDimension)
            guard let imageData = optimizedImage.jpegData(compressionQuality: primary.quality.jpegCompression) else {
                DispatchQueue.main.async {
                    guard self.activeRequestID == requestID else { return }
                    self.presentError("Не вдалося обробити фото.", config: primary)
                }
                return
            }

            let payload = CapturedPayload(
                base64Image: imageData.base64EncodedString(),
                pageText: nil,
                sourceLabel: "Фото із зошита/галереї"
            )
            DispatchQueue.main.async {
                guard self.activeRequestID == requestID else { return }
                self.executeQueue(
                    payload: payload,
                    followUp: nil,
                    chatHistory: history,
                    recordToMemory: primary.chatMemoryEnabled,
                    configs: configs,
                    index: 0,
                    requestID: requestID,
                    firstErrorMessage: nil
                )
            }
        }
    }

    func askDirectQuestion(_ question: String, configs: [AIRequestConfig]) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let primary = configs.first else { return }
        guard validatePrimaryConfig(primary) else { return }

        cancelActiveTasks()
        clipboardSuggestion = nil
        errorEntry = nil
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        isOverlayVisible = false
        loadingProvider = primary.provider
        loadingModelBadge = primary.badgeText
        loadingStatusText = "Шукаю відповідь..."

        let payload = CapturedPayload(
            base64Image: nil,
            pageText: nil,
            directQuestion: trimmed
        )
        let history = validChatHistory(enabled: primary.chatMemoryEnabled)
        executeQueue(
            payload: payload,
            followUp: nil,
            chatHistory: history,
            recordToMemory: primary.chatMemoryEnabled,
            configs: configs,
            index: 0,
            requestID: requestID,
            firstErrorMessage: nil
        )
    }

    func analyzeConsensus(primary: AIRequestConfig, secondary: AIRequestConfig) {
        guard validatePrimaryConfig(primary) else { return }
        guard validatePrimaryConfig(secondary) else { return }
        guard let webView = webView else { return }

        cancelActiveTasks()
        clipboardSuggestion = nil
        errorEntry = nil
        let requestID = UUID()
        activeRequestID = requestID
        isLoadingAI = true
        isOverlayVisible = false
        loadingProvider = primary.provider
        loadingModelBadge = "2× ШІ"
        loadingStatusText = "\(primary.badgeText) + \(secondary.badgeText)..."

        captureContent(
            from: webView,
            mode: primary.captureMode,
            quality: primary.quality
        ) { [weak self] image, alreadySized, pageText in
            guard let self = self, self.activeRequestID == requestID else { return }

            let hasText = !(pageText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard image != nil || hasText else {
                self.presentError("Не вдалося отримати вміст сторінки.", config: primary)
                return
            }

            guard let image = image else {
                let payload = CapturedPayload(base64Image: nil, pageText: pageText)
                self.executeConsensus(
                    payload: payload,
                    primary: primary,
                    secondary: secondary,
                    requestID: requestID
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
                    self.executeConsensus(
                        payload: payload,
                        primary: primary,
                        secondary: secondary,
                        requestID: requestID
                    )
                }
            }
        }
    }

    private func executeConsensus(
        payload: CapturedPayload,
        primary: AIRequestConfig,
        secondary: AIRequestConfig,
        requestID: UUID
    ) {
        let history = validChatHistory(enabled: primary.chatMemoryEnabled)
        var resultA: Result<String, Error>?
        var resultB: Result<String, Error>?

        let finalizeIfReady = { [weak self] in
            guard let self = self,
                  self.activeRequestID == requestID,
                  let resA = resultA,
                  let resB = resultB else {
                return
            }

            self.isLoadingAI = false

            switch (resA, resB) {
            case (.success(let ansA), .success(let ansB)):
                let agreed = Self.consensusAnswersMatch(ansA, ansB)
                let header = agreed
                    ? "✅ Відповіді збіглися (2/2)"
                    : "⚖️ Відповіді двох моделей:"
                let combined = """
                \(header)

                ▸ \(primary.badgeText):
                \(ansA)

                ▸ \(secondary.badgeText):
                \(ansB)
                """
                let badge = agreed ? "Збіг 2/2" : "\(primary.badgeText) + \(secondary.badgeText)"
                let entry = AIAnswerEntry(
                    text: combined,
                    isError: false,
                    modelBadge: badge,
                    modelID: primary.modelID,
                    provider: primary.provider,
                    thinkingLevel: primary.thinkingLevel,
                    isDetailed: false,
                    usedFallback: false,
                    isConsensus: true,
                    consensusAgreed: agreed
                )
                self.appendEntry(entry, payload: payload)
                if primary.chatMemoryEnabled {
                    self.recordChatTurn(
                        entryID: entry.id,
                        payload: payload,
                        followUp: nil,
                        answerText: agreed ? ansA : combined
                    )
                }
                if agreed {
                    Haptics.success()
                } else {
                    Haptics.selection()
                }

            case (.success(let ansA), .failure(let errB)):
                let text = """
                ▸ \(primary.badgeText):
                \(ansA)

                (\(secondary.badgeText) не відповів: \(errB.localizedDescription))
                """
                let entry = AIAnswerEntry(
                    text: text,
                    isError: false,
                    modelBadge: "\(primary.badgeText) (1/2)",
                    modelID: primary.modelID,
                    provider: primary.provider,
                    thinkingLevel: primary.thinkingLevel,
                    isConsensus: true,
                    consensusAgreed: nil
                )
                self.appendEntry(entry, payload: payload)
                if primary.chatMemoryEnabled {
                    self.recordChatTurn(
                        entryID: entry.id,
                        payload: payload,
                        followUp: nil,
                        answerText: ansA
                    )
                }
                Haptics.success()

            case (.failure(let errA), .success(let ansB)):
                let text = """
                ▸ \(secondary.badgeText):
                \(ansB)

                (\(primary.badgeText) не відповів: \(errA.localizedDescription))
                """
                let entry = AIAnswerEntry(
                    text: text,
                    isError: false,
                    modelBadge: "\(secondary.badgeText) (1/2)",
                    modelID: secondary.modelID,
                    provider: secondary.provider,
                    thinkingLevel: secondary.thinkingLevel,
                    isConsensus: true,
                    consensusAgreed: nil
                )
                self.appendEntry(entry, payload: payload)
                if primary.chatMemoryEnabled {
                    self.recordChatTurn(
                        entryID: entry.id,
                        payload: payload,
                        followUp: nil,
                        answerText: ansB
                    )
                }
                Haptics.success()

            case (.failure(let errA), .failure(let errB)):
                let message = "\(primary.badgeText): \(errA.localizedDescription)\n\(secondary.badgeText): \(errB.localizedDescription)"
                self.presentError(message, config: primary)
            }
        }

        let startSingle: (AIRequestConfig, Bool) -> Void = { [weak self] config, isFirst in
            guard let self = self else { return }
            let request: URLRequest
            do {
                request = try AIService.buildRequest(
                    base64Image: payload.base64Image,
                    pageText: payload.pageText,
                    followUp: nil,
                    directQuestion: payload.directQuestion,
                    chatHistory: history,
                    config: config
                )
            } catch {
                if isFirst { resultA = .failure(error) } else { resultB = .failure(error) }
                finalizeIfReady()
                return
            }

            let task = AIService.session.dataTask(with: request) { [weak self] data, response, error in
                DispatchQueue.main.async {
                    guard let self = self, self.activeRequestID == requestID else { return }
                    if isFirst {
                        self.currentTask = nil
                    } else {
                        self.secondaryTask = nil
                    }

                    let outcome: Result<String, Error>
                    if let error = error {
                        outcome = .failure(AIServiceError.network(error))
                    } else if let data = data {
                        do {
                            let answer = try AIService.parseResponse(
                                data: data,
                                httpResponse: response as? HTTPURLResponse,
                                provider: config.provider
                            )
                            outcome = .success(answer)
                        } catch {
                            outcome = .failure(error)
                        }
                    } else {
                        outcome = .failure(AIServiceError.invalidResponse)
                    }

                    if isFirst {
                        resultA = outcome
                        if resultB == nil {
                            self.loadingStatusText = "1/2 готово (\(config.badgeText))..."
                        }
                    } else {
                        resultB = outcome
                        if resultA == nil {
                            self.loadingStatusText = "1/2 готово (\(config.badgeText))..."
                        }
                    }
                    finalizeIfReady()
                }
            }

            if isFirst {
                self.currentTask = task
            } else {
                self.secondaryTask = task
            }
            task.resume()
        }

        startSingle(primary, true)
        startSingle(secondary, false)
    }

    private static func normalizeForConsensus(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "_", with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!;:")))
            .lowercased()
        let parts = stripped.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    private static func consensusAnswersMatch(_ first: String, _ second: String) -> Bool {
        let a = normalizeForConsensus(first)
        let b = normalizeForConsensus(second)
        guard !a.isEmpty && !b.isEmpty else { return false }
        if a == b { return true }

        // Only treat prefix match as agreed when one answer is a standalone option letter (e.g. "б" vs "б) київ")
        let optionLetters: Set<Character> = ["а", "б", "в", "г", "д", "е", "a", "b", "c", "d", "e"]
        let shorter = a.count <= b.count ? a : b
        let longer = a.count <= b.count ? b : a
        let cleanShort = shorter.trimmingCharacters(in: CharacterSet(charactersIn: ")]."))
        if cleanShort.count == 1,
           let letter = cleanShort.first,
           optionLetters.contains(letter),
           longer.first == letter,
           longer.count >= 2 {
            let secondChar = longer[longer.index(after: longer.startIndex)]
            if secondChar == ")" || secondChar == "." || secondChar == " " || secondChar == "-" || secondChar == "—" {
                return true
            }
        }
        return false
    }

    // MARK: - Zero-DOM-Mutation Find on Page

    func findInPage(query: String, backwards: Bool = false, jumpToMatch: Bool = true) {
        findDebounceWorkItem?.cancel()
        findDebounceWorkItem = nil

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearFindInPage()
            return
        }

        let work = DispatchWorkItem { [weak self] in
            self?.runFindInPage(trimmed: trimmed, backwards: backwards, jumpToMatch: jumpToMatch)
        }

        if jumpToMatch {
            work.perform()
        } else {
            findDebounceWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }
    }

    private func runFindInPage(trimmed: String, backwards: Bool, jumpToMatch: Bool) {
        guard let webView = webView,
              let data = try? JSONSerialization.data(withJSONObject: [trimmed]),
              let jsonArray = String(data: data, encoding: .utf8) else {
            return
        }

        let backwardsFlag = backwards ? "true" : "false"
        let jumpFlag = jumpToMatch ? "true" : "false"
        let js = """
        (function() {
            const q = \(jsonArray)[0];
            if (!q) { return 0; }
            const bodyText = (document.body && document.body.innerText) ? document.body.innerText.toLowerCase() : '';
            const needle = q.toLowerCase();
            let count = 0;
            let pos = 0;
            while (needle.length > 0) {
                const idx = bodyText.indexOf(needle, pos);
                if (idx === -1) { break; }
                count++;
                pos = idx + needle.length;
                if (count >= 999) { break; }
            }
            if (\(jumpFlag) && count > 0 && typeof window.find === 'function') {
                window.find(q, false, \(backwardsFlag), true, false, false, false);
            }
            return count;
        })();
        """

        webView.evaluateJavaScript(js) { [weak self] result, _ in
            DispatchQueue.main.async {
                if let count = result as? Int {
                    self?.findMatchCount = count
                } else if let num = result as? NSNumber {
                    self?.findMatchCount = num.intValue
                } else {
                    self?.findMatchCount = 0
                }
            }
        }
    }

    func clearFindInPage() {
        findDebounceWorkItem?.cancel()
        findDebounceWorkItem = nil
        findMatchCount = 0
        webView?.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges();", completionHandler: nil)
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

    func clearChatMemory() {
        chatMemoryTurns = []
        UserDefaults.standard.removeObject(forKey: chatMemoryStorageKey)
        Haptics.light()
    }

    private func validChatHistory(enabled: Bool, excludingEntryID: UUID? = nil) -> [AIChatTurn] {
        let now = Date()
        let fresh = chatMemoryTurns.filter { now.timeIntervalSince($0.timestamp) <= chatMemoryTTL }
        if fresh.count != chatMemoryTurns.count {
            chatMemoryTurns = fresh
            saveChatMemory()
        }
        guard enabled else { return [] }
        if let excluded = excludingEntryID {
            return fresh.filter { $0.entryID != excluded }
        }
        return fresh
    }

    private func recordChatTurn(
        entryID: UUID,
        payload: CapturedPayload,
        followUp: AIFollowUpContext?,
        answerText: String
    ) {
        let userSummary: String
        if let followUp = followUp {
            userSummary = "Уточнення: \(Self.trimmedExcerpt(followUp.userQuestion, maxLength: 500))"
        } else if let direct = payload.directQuestion?.trimmingCharacters(in: .whitespacesAndNewlines), !direct.isEmpty {
            userSummary = Self.trimmedExcerpt(direct, maxLength: 600)
        } else if let text = payload.pageText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            userSummary = "Завдання зі сторінки: \(Self.trimmedExcerpt(text, maxLength: 700))"
        } else {
            userSummary = payload.sourceLabel ?? "Завдання зі скріншота"
        }

        let cleanAnswer = Self.trimmedExcerpt(answerText, maxLength: 900)
        guard !userSummary.isEmpty, !cleanAnswer.isEmpty else { return }

        let now = Date()
        var updated = chatMemoryTurns.filter { now.timeIntervalSince($0.timestamp) <= chatMemoryTTL }
        updated.append(
            AIChatTurn(
                entryID: entryID,
                userSummary: userSummary,
                assistantAnswer: cleanAnswer,
                timestamp: now
            )
        )
        if updated.count > maxChatMemoryTurns {
            updated.removeFirst(updated.count - maxChatMemoryTurns)
        }
        chatMemoryTurns = updated
        saveChatMemory()
    }

    private func saveChatMemory() {
        if chatMemoryTurns.isEmpty {
            UserDefaults.standard.removeObject(forKey: chatMemoryStorageKey)
            return
        }
        if let encoded = try? JSONEncoder().encode(chatMemoryTurns) {
            UserDefaults.standard.set(encoded, forKey: chatMemoryStorageKey)
        }
    }

    private static func loadValidChatMemory(key: String, ttl: TimeInterval, maxCount: Int) -> [AIChatTurn] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([AIChatTurn].self, from: data) else {
            return []
        }
        let now = Date()
        let fresh = decoded.filter { now.timeIntervalSince($0.timestamp) <= ttl }
        let trimmed = Array(fresh.suffix(maxCount))
        if trimmed.count != decoded.count {
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: key)
            } else if let encoded = try? JSONEncoder().encode(trimmed) {
                UserDefaults.standard.set(encoded, forKey: key)
            }
        }
        return trimmed
    }

    private static func trimmedExcerpt(_ raw: String, maxLength: Int) -> String {
        let collapsed = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength)) + "…"
    }

    private static func isTemporaryOverloadError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("high demand") ||
            lower.contains("503") ||
            lower.contains("overloaded") ||
            lower.contains("unavailable") ||
            lower.contains("capacity") ||
            lower.contains("try again later")
    }

    private static func isAuthenticationError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("401") ||
            lower.contains("api key not valid") ||
            lower.contains("invalid api key") ||
            lower.contains("api_key_invalid") ||
            lower.contains("unauthorized") ||
            lower.contains("невірний api ключ")
    }

    private func executeQueue(
        payload: CapturedPayload,
        followUp: AIFollowUpContext?,
        chatHistory: [AIChatTurn],
        recordToMemory: Bool,
        configs: [AIRequestConfig],
        index: Int,
        primaryRetryAttempt: Int = 0,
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
        let badge = isFallbackAttempt ? "\(config.badgeText) (резерв)" : config.badgeText
        let streamEntryID = UUID()

        streamingEntry = nil
        loadingProvider = config.provider
        loadingModelBadge = config.badgeText
        if isFallbackAttempt {
            loadingStatusText = "Резерв: \(config.badgeText)..."
        } else if primaryRetryAttempt > 0 {
            loadingStatusText = "Повтор (\(config.badgeText))..."
        }

        let request: URLRequest
        do {
            request = try AIService.buildRequest(
                base64Image: payload.base64Image,
                pageText: payload.pageText,
                followUp: followUp,
                directQuestion: payload.directQuestion,
                chatHistory: chatHistory,
                stream: true,
                config: config
            )
        } catch {
            if index + 1 < configs.count {
                executeQueue(
                    payload: payload,
                    followUp: followUp,
                    chatHistory: chatHistory,
                    recordToMemory: recordToMemory,
                    configs: configs,
                    index: index + 1,
                    primaryRetryAttempt: 0,
                    requestID: requestID,
                    firstErrorMessage: firstErrorMessage ?? error.localizedDescription
                )
            } else {
                presentError(firstErrorMessage ?? error.localizedDescription, config: configs[0])
            }
            return
        }

        let task = AIStreamClient.shared.start(
            request: request,
            provider: config.provider,
            onThinking: { [weak self] in
                guard let self = self,
                      self.activeRequestID == requestID,
                      self.streamingEntry == nil else {
                    return
                }
                self.loadingStatusText = "Думає..."
            },
            onDelta: { [weak self] partialText in
                guard let self = self, self.activeRequestID == requestID else { return }
                self.streamingEntry = AIAnswerEntry(
                    id: streamEntryID,
                    text: partialText,
                    isError: false,
                    modelBadge: badge,
                    modelID: config.modelID,
                    provider: config.provider,
                    thinkingLevel: config.thinkingLevel,
                    isDetailed: config.detailedOverride,
                    usedFallback: isFallbackAttempt
                )
            },
            onComplete: { [weak self] result in
                guard let self = self, self.activeRequestID == requestID else { return }
                self.currentTask = nil

                switch result {
                case .success(let answerText):
                    self.streamingEntry = nil
                    self.isLoadingAI = false
                    let entry = AIAnswerEntry(
                        id: streamEntryID,
                        text: answerText,
                        isError: false,
                        modelBadge: badge,
                        modelID: config.modelID,
                        provider: config.provider,
                        thinkingLevel: config.thinkingLevel,
                        isDetailed: config.detailedOverride,
                        usedFallback: isFallbackAttempt
                    )
                    self.appendEntry(entry, payload: payload)
                    if recordToMemory {
                        self.recordChatTurn(
                            entryID: entry.id,
                            payload: payload,
                            followUp: followUp,
                            answerText: answerText
                        )
                    }
                    if !self.suppressCompletionHaptic {
                        Haptics.success()
                    }

                case .failure(let error):
                    let nsError = error as NSError
                    if nsError.code == NSURLErrorCancelled {
                        self.streamingEntry = nil
                        self.isLoadingAI = false
                        return
                    }

                    self.streamingEntry = nil
                    let attemptError = error.localizedDescription

                    // 1 quick retry with short jitter on primary 503 high-demand spike before falling back
                    if index == 0 && primaryRetryAttempt == 0 && Self.isTemporaryOverloadError(attemptError) {
                        self.loadingStatusText = "Перевантаження · повтор..."
                        let delay = 0.75 + Double.random(in: 0.0...0.25)
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                            guard let self = self, self.activeRequestID == requestID else { return }
                            self.executeQueue(
                                payload: payload,
                                followUp: followUp,
                                chatHistory: chatHistory,
                                recordToMemory: recordToMemory,
                                configs: configs,
                                index: 0,
                                primaryRetryAttempt: 1,
                                requestID: requestID,
                                firstErrorMessage: firstErrorMessage ?? attemptError
                            )
                        }
                        return
                    }

                    // If API key itself is invalid, skip remaining models of the same provider
                    var nextIndex = index + 1
                    if Self.isAuthenticationError(attemptError) {
                        while nextIndex < configs.count && configs[nextIndex].provider == config.provider {
                            nextIndex += 1
                        }
                    }

                    if nextIndex < configs.count {
                        self.executeQueue(
                            payload: payload,
                            followUp: followUp,
                            chatHistory: chatHistory,
                            recordToMemory: recordToMemory,
                            configs: configs,
                            index: nextIndex,
                            primaryRetryAttempt: 0,
                            requestID: requestID,
                            firstErrorMessage: firstErrorMessage ?? attemptError
                        )
                    } else {
                        let baseMessage = firstErrorMessage ?? attemptError
                        let finalMessage = configs.count > 1
                            ? "\(baseMessage)\n(Резервні моделі/провайдери також не відповіли)"
                            : baseMessage
                        self.presentError(finalMessage, config: configs[0])
                    }
                }
            }
        )

        currentTask = task
    }

    private func presentError(_ message: String, config: AIRequestConfig) {
        streamingEntry = nil
        isLoadingAI = false
        errorEntry = AIAnswerEntry(
            text: message,
            isError: true,
            modelBadge: config.badgeText,
            modelID: config.modelID,
            provider: config.provider,
            thinkingLevel: config.thinkingLevel
        )
        isOverlayVisible = true
        Haptics.error()
    }

    private func appendEntry(_ entry: AIAnswerEntry, payload: CapturedPayload) {
        streamingEntry = nil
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

        guard longestSide > 0 else { return image }
        let needsResize = longestSide > maxDimension
        let needsOrientationFix = image.imageOrientation != .up
        guard needsResize || needsOrientationFix else {
            return image
        }

        let ratio = needsResize ? (maxDimension / longestSide) : 1.0
        let targetSize = CGSize(
            width: max(1, floor(pixelWidth * ratio)),
            height: max(1, floor(pixelHeight * ratio))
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
