import SwiftUI
import WebKit
import UIKit

struct BypassWebView: UIViewRepresentable {
    @ObservedObject var viewModel: WebViewModel
    let initialURL: URL
    let pageZoomPercent: Int
    let enhancedAntiCheat: Bool

    private static let bypassScript = """
    (function() {
        Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
        Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
        Object.defineProperty(document, 'webkitHidden', { get: () => false, configurable: true });
        Object.defineProperty(document, 'webkitVisibilityState', { get: () => 'visible', configurable: true });

        Object.defineProperty(document, 'fullscreenElement', { get: () => document.documentElement, configurable: true });
        Object.defineProperty(document, 'webkitFullscreenElement', { get: () => document.documentElement, configurable: true });

        const fakeFullscreen = () => Promise.resolve();
        Element.prototype.requestFullscreen = fakeFullscreen;
        Element.prototype.webkitRequestFullscreen = fakeFullscreen;

        const blockedEvents = [
            'visibilitychange',
            'webkitvisibilitychange',
            'blur',
            'pagehide',
            'fullscreenchange',
            'webkitfullscreenchange'
        ];
        const origAddEventListener = EventTarget.prototype.addEventListener;
        EventTarget.prototype.addEventListener = function(type, listener, options) {
            if (blockedEvents.includes(type)) {
                return;
            }
            return origAddEventListener.call(this, type, listener, options);
        };

        window.onblur = null;
        document.onvisibilitychange = null;
    })();
    """

    private static let enhancedBypassScript = """
    (function() {
        try {
            Document.prototype.hasFocus = function() { return true; };
            document.hasFocus = function() { return true; };
        } catch (e) {}

        const docBlockedEvents = ['mouseleave', 'mouseout', 'copy', 'cut', 'selectstart', 'contextmenu'];
        const prevAddEventListener = EventTarget.prototype.addEventListener;
        EventTarget.prototype.addEventListener = function(type, listener, options) {
            if (docBlockedEvents.includes(type) &&
                (this === window || this === document || this === document.documentElement || this === document.body)) {
                return;
            }
            return prevAddEventListener.call(this, type, listener, options);
        };

        const unlockSelectionAndClipboard = () => {
            try {
                document.oncopy = null;
                document.oncut = null;
                document.onpaste = null;
                document.onselectstart = null;
                document.oncontextmenu = null;
                if (document.body) {
                    document.body.oncopy = null;
                    document.body.oncut = null;
                    document.body.onpaste = null;
                    document.body.onselectstart = null;
                    document.body.oncontextmenu = null;
                }
                if (!document.getElementById('__bypass_unlock_select_style')) {
                    const style = document.createElement('style');
                    style.id = '__bypass_unlock_select_style';
                    style.textContent = '* { -webkit-user-select: auto !important; user-select: auto !important; -webkit-touch-callout: default !important; }';
                    (document.head || document.documentElement).appendChild(style);
                }
            } catch (e) {}
        };

        if (document.readyState === 'loading') {
            prevAddEventListener.call(document, 'DOMContentLoaded', unlockSelectionAndClipboard, { once: true });
        } else {
            unlockSelectionAndClipboard();
        }
    })();
    """

    private static func installUserScripts(on controller: WKUserContentController, enhanced: Bool) {
        controller.removeAllUserScripts()
        controller.addUserScript(
            WKUserScript(
                source: bypassScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        if enhanced {
            controller.addUserScript(
                WKUserScript(
                    source: enhancedBypassScript,
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: false
                )
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeUIView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        Self.installUserScripts(on: userContentController, enhanced: enhancedAntiCheat)
        context.coordinator.appliedEnhancedAntiCheat = enhancedAntiCheat

        let config = WKWebViewConfiguration()
        config.userContentController = userContentController
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.pageZoom = CGFloat(min(max(pageZoomPercent, 70), 150)) / 100.0

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(
            context.coordinator,
            action: #selector(Coordinator.handleRefresh(_:)),
            for: .valueChanged
        )
        webView.scrollView.refreshControl = refreshControl

        context.coordinator.attachObservers(to: webView)
        viewModel.webView = webView
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if viewModel.webView !== uiView {
            viewModel.webView = uiView
        }
        let desiredZoom = CGFloat(min(max(pageZoomPercent, 70), 150)) / 100.0
        if abs(uiView.pageZoom - desiredZoom) > 0.005 {
            uiView.pageZoom = desiredZoom
        }
        if context.coordinator.appliedEnhancedAntiCheat != enhancedAntiCheat {
            context.coordinator.appliedEnhancedAntiCheat = enhancedAntiCheat
            Self.installUserScripts(
                on: uiView.configuration.userContentController,
                enhanced: enhancedAntiCheat
            )
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let viewModel: WebViewModel
        private weak var observedWebView: WKWebView?
        private var observations: [NSKeyValueObservation] = []
        var appliedEnhancedAntiCheat = true

        init(viewModel: WebViewModel) {
            self.viewModel = viewModel
        }

        deinit {
            observations.forEach { $0.invalidate() }
            observations.removeAll()
        }

        func attachObservers(to webView: WKWebView) {
            observedWebView = webView
            observations.forEach { $0.invalidate() }
            observations = [
                webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self, let url = webView.url, self.viewModel.currentURL != url else { return }
                        self.viewModel.currentURL = url
                    }
                },
                webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        let title = webView.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if !title.isEmpty && self.viewModel.pageTitle != title {
                            self.viewModel.pageTitle = title
                        }
                    }
                },
                webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self, self.viewModel.canGoBack != webView.canGoBack else { return }
                        self.viewModel.canGoBack = webView.canGoBack
                    }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self, self.viewModel.canGoForward != webView.canGoForward else { return }
                        self.viewModel.canGoForward = webView.canGoForward
                    }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        if self.viewModel.isPageLoading != webView.isLoading {
                            self.viewModel.isPageLoading = webView.isLoading
                        }
                        self.viewModel.progressModel.update(
                            progress: webView.estimatedProgress,
                            isLoading: webView.isLoading
                        )
                        if !webView.isLoading {
                            webView.scrollView.refreshControl?.endRefreshing()
                        }
                    }
                },
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.viewModel.progressModel.update(
                            progress: webView.estimatedProgress,
                            isLoading: webView.isLoading
                        )
                    }
                }
            ]
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            observedWebView?.reload()
        }

        // Handle links with target="_blank" inside the same WKWebView
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            viewModel.progressModel.update(progress: 1.0, isLoading: false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            viewModel.progressModel.update(progress: 1.0, isLoading: false)
        }

        // MARK: - JavaScript Dialog Support
        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler()
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Скасувати", style: .cancel) { _ in
                completionHandler(false)
            })
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler(true)
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler(nil)
                return
            }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { textField in
                textField.text = defaultText
            }
            alert.addAction(UIAlertAction(title: "Скасувати", style: .cancel) { _ in
                completionHandler(nil)
            })
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            presenter.present(alert, animated: true)
        }

        private func topViewController() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            let keyWindow = activeScene?.windows.first { $0.isKeyWindow } ?? activeScene?.windows.first
            var top = keyWindow?.rootViewController
            while let presented = top?.presentedViewController {
                if presented.isBeingDismissed {
                    return nil
                }
                top = presented
            }
            guard let candidate = top, !candidate.isBeingDismissed, candidate.viewIfLoaded?.window != nil else {
                return nil
            }
            return candidate
        }
    }
}
