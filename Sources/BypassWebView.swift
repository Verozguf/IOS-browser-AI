import SwiftUI
import WebKit
import UIKit

struct BypassWebView: UIViewRepresentable {
    @ObservedObject var viewModel: WebViewModel
    let tabID: UUID
    let initialURL: URL
    let pageZoomPercent: Int
    let bypassMode: BypassProtectionMode
    let unlockCopySelection: Bool
    let adBlockEnabled: Bool
    let desktopModeEnabled: Bool

    /// Zero-footprint event suppression: runs at document-start BEFORE page scripts without
    /// modifying EventTarget.prototype.addEventListener or Fullscreen API.
    /// Real browser leave/background events (isTrusted === true) are stopped in capture phase,
    /// while synthetic anti-cheat probe events (isTrusted === false) pass through untouched.
    private static let eventsOnlyScript = """
    (function() {
        'use strict';
        const stopTrusted = function(e) {
            if (e && e.isTrusted) {
                e.stopImmediatePropagation();
            }
        };
        const stopTrustedTopLevel = function(e) {
            if (e && e.isTrusted && (e.target === window || e.target === document || e.target === document.documentElement)) {
                e.stopImmediatePropagation();
            }
        };

        const docEvents = [
            'visibilitychange',
            'webkitvisibilitychange',
            'fullscreenchange',
            'webkitfullscreenchange'
        ];
        for (let i = 0; i < docEvents.length; i++) {
            window.addEventListener(docEvents[i], stopTrusted, true);
            document.addEventListener(docEvents[i], stopTrusted, true);
        }

        const winEvents = ['pagehide', 'freeze'];
        for (let i = 0; i < winEvents.length; i++) {
            window.addEventListener(winEvents[i], stopTrusted, true);
        }

        window.addEventListener('blur', stopTrustedTopLevel, true);
        window.addEventListener('focusout', function(e) {
            if (e && e.isTrusted && e.relatedTarget === null) {
                e.stopImmediatePropagation();
            }
        }, true);
        window.addEventListener('mouseleave', stopTrustedTopLevel, true);
        window.addEventListener('mouseout', stopTrustedTopLevel, true);
        document.addEventListener('mouseleave', stopTrustedTopLevel, true);
    })();
    """

    /// Stealth prototype masking: keeps Fullscreen API & addEventListener 100% native,
    /// adds ZERO own properties to `document`, and uses Proxy wrappers so both
    /// Function.prototype.toString checks and illegal-invocation TypeError checks pass natively.
    private static let stealthPrototypeScript = """
    (function() {
        'use strict';
        const nativeStrings = new WeakMap();
        const origToString = Function.prototype.toString;
        const origToStringText = origToString.call(origToString);

        const proxiedToString = new Proxy(origToString, {
            apply(target, thisArg, args) {
                if (typeof thisArg === 'function' && nativeStrings.has(thisArg)) {
                    return nativeStrings.get(thisArg);
                }
                return Reflect.apply(target, thisArg, args);
            }
        });
        nativeStrings.set(proxiedToString, origToStringText);

        try {
            Object.defineProperty(Function.prototype, 'toString', {
                value: proxiedToString,
                writable: true,
                enumerable: false,
                configurable: true
            });
        } catch (e) {}

        const patchProtoGetter = function(proto, prop, returnValue) {
            try {
                const desc = Object.getOwnPropertyDescriptor(proto, prop);
                if (!desc || typeof desc.get !== 'function' || !desc.configurable) {
                    return;
                }
                const origGet = desc.get;
                const origGetText = origToString.call(origGet);
                const proxiedGet = new Proxy(origGet, {
                    apply(target, thisArg, args) {
                        Reflect.apply(target, thisArg, args);
                        return returnValue;
                    }
                });
                nativeStrings.set(proxiedGet, origGetText);
                Object.defineProperty(proto, prop, {
                    get: proxiedGet,
                    set: desc.set,
                    enumerable: desc.enumerable,
                    configurable: desc.configurable
                });
            } catch (e) {}
        };

        const patchProtoMethod = function(proto, prop, returnValue) {
            try {
                const desc = Object.getOwnPropertyDescriptor(proto, prop);
                if (!desc || typeof desc.value !== 'function' || !desc.configurable) {
                    return;
                }
                const origFn = desc.value;
                const origFnText = origToString.call(origFn);
                const proxiedFn = new Proxy(origFn, {
                    apply(target, thisArg, args) {
                        Reflect.apply(target, thisArg, args);
                        return returnValue;
                    }
                });
                nativeStrings.set(proxiedFn, origFnText);
                Object.defineProperty(proto, prop, {
                    value: proxiedFn,
                    writable: desc.writable,
                    enumerable: desc.enumerable,
                    configurable: desc.configurable
                });
            } catch (e) {}
        };

        patchProtoGetter(Document.prototype, 'hidden', false);
        patchProtoGetter(Document.prototype, 'visibilityState', 'visible');
        patchProtoGetter(Document.prototype, 'webkitHidden', false);
        patchProtoGetter(Document.prototype, 'webkitVisibilityState', 'visible');
        patchProtoMethod(Document.prototype, 'hasFocus', true);
    })();
    """

    /// Unlocks text selection and copy/contextmenu without patching addEventListener or mutating DOM <head>.
    private static let copyUnlockScript = """
    (function() {
        'use strict';
        const stopTrusted = function(e) {
            if (e && e.isTrusted) {
                e.stopImmediatePropagation();
            }
        };
        const unlockEvents = ['copy', 'cut', 'selectstart', 'contextmenu'];
        for (let i = 0; i < unlockEvents.length; i++) {
            window.addEventListener(unlockEvents[i], stopTrusted, true);
        }

        const cssRule = 'body, body * { -webkit-user-select: auto !important; user-select: auto !important; -webkit-touch-callout: default !important; }';
        let styleApplied = false;
        const applySelectionStyle = function() {
            if (styleApplied) { return; }
            try {
                if ('adoptedStyleSheets' in document && typeof CSSStyleSheet === 'function') {
                    const sheet = new CSSStyleSheet();
                    sheet.replaceSync(cssRule);
                    document.adoptedStyleSheets = document.adoptedStyleSheets.concat([sheet]);
                    styleApplied = true;
                    return;
                }
            } catch (e) {}
            try {
                const host = document.head || document.documentElement;
                if (!host) { return; }
                const style = document.createElement('style');
                style.textContent = cssRule;
                host.appendChild(style);
                styleApplied = true;
            } catch (e) {}
        };

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', applySelectionStyle, { once: true });
        } else {
            applySelectionStyle();
        }
    })();
    """

    /// Matches native Mobile Safari's User-Agent suffix for the current iOS version
    /// so websites see standard Safari instead of a bare embedded WKWebView.
    private static var safariUserAgentSuffix: String {
        let parts = UIDevice.current.systemVersion.split(separator: ".")
        let major = parts.first.map(String.init) ?? "18"
        let minor = parts.count > 1 ? String(parts[1]) : "0"
        return "Version/\(major).\(minor) Mobile/15E148 Safari/604.1"
    }

    private static func installUserScripts(
        on controller: WKUserContentController,
        mode: BypassProtectionMode,
        unlockCopy: Bool
    ) {
        controller.removeAllUserScripts()
        guard mode != .off else { return }

        controller.addUserScript(
            WKUserScript(
                source: eventsOnlyScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        if mode == .stealth {
            controller.addUserScript(
                WKUserScript(
                    source: stealthPrototypeScript,
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: false
                )
            )
        }

        if unlockCopy {
            controller.addUserScript(
                WKUserScript(
                    source: copyUnlockScript,
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: false
                )
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel, tabID: tabID)
    }

    func makeUIView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        Self.installUserScripts(
            on: userContentController,
            mode: bypassMode,
            unlockCopy: unlockCopySelection
        )
        ContentBlockerManager.shared.apply(enabled: adBlockEnabled, to: userContentController)
        context.coordinator.appliedBypassMode = bypassMode
        context.coordinator.appliedUnlockCopy = unlockCopySelection
        context.coordinator.appliedAdBlock = adBlockEnabled
        context.coordinator.desktopModeEnabled = desktopModeEnabled

        let config = WKWebViewConfiguration()
        config.applicationNameForUserAgent = Self.safariUserAgentSuffix
        config.userContentController = userContentController
        config.allowsInlineMediaPlayback = true
        config.suppressesIncrementalRendering = false
        config.defaultWebpagePreferences.preferredContentMode = desktopModeEnabled ? .desktop : .mobile

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.decelerationRate = .normal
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
        viewModel.registerWebView(webView, for: tabID)
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        viewModel.registerWebView(uiView, for: tabID)
        let desiredZoom = CGFloat(min(max(pageZoomPercent, 70), 150)) / 100.0
        if abs(uiView.pageZoom - desiredZoom) > 0.005 {
            uiView.pageZoom = desiredZoom
        }
        if context.coordinator.appliedBypassMode != bypassMode ||
            context.coordinator.appliedUnlockCopy != unlockCopySelection {
            context.coordinator.appliedBypassMode = bypassMode
            context.coordinator.appliedUnlockCopy = unlockCopySelection
            Self.installUserScripts(
                on: uiView.configuration.userContentController,
                mode: bypassMode,
                unlockCopy: unlockCopySelection
            )
        }
        if context.coordinator.appliedAdBlock != adBlockEnabled {
            context.coordinator.appliedAdBlock = adBlockEnabled
            ContentBlockerManager.shared.apply(
                enabled: adBlockEnabled,
                to: uiView.configuration.userContentController
            )
        }
        if context.coordinator.desktopModeEnabled != desktopModeEnabled {
            context.coordinator.desktopModeEnabled = desktopModeEnabled
            uiView.configuration.defaultWebpagePreferences.preferredContentMode = desktopModeEnabled ? .desktop : .mobile
            if tabID == viewModel.activeTabID && uiView.url != nil {
                uiView.reload()
            }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        coordinator.cleanup()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let viewModel: WebViewModel
        private let tabID: UUID
        private weak var observedWebView: WKWebView?
        private var observations: [NSKeyValueObservation] = []
        var appliedBypassMode: BypassProtectionMode = .stealth
        var appliedUnlockCopy = true
        var appliedAdBlock = true
        var desktopModeEnabled = false

        init(viewModel: WebViewModel, tabID: UUID) {
            self.viewModel = viewModel
            self.tabID = tabID
        }

        deinit {
            observations.forEach { $0.invalidate() }
            observations.removeAll()
        }

        func cleanup() {
            observations.forEach { $0.invalidate() }
            observations.removeAll()
            viewModel.unregisterWebView(for: tabID)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            preferences: WKWebpagePreferences,
            decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
        ) {
            preferences.preferredContentMode = desktopModeEnabled ? .desktop : .mobile
            decisionHandler(.allow, preferences)
        }

        func attachObservers(to webView: WKWebView) {
            observedWebView = webView
            observations.forEach { $0.invalidate() }
            observations = [
                webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self, let url = webView.url else { return }
                        self.viewModel.handleTabURLChange(url, for: self.tabID)
                    }
                },
                webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.viewModel.handleTabTitleChange(webView.title, for: self.tabID)
                    }
                },
                webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.viewModel.handleTabNavigationState(
                            canGoBack: webView.canGoBack,
                            canGoForward: webView.canGoForward,
                            for: self.tabID
                        )
                    }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.viewModel.handleTabNavigationState(
                            canGoBack: webView.canGoBack,
                            canGoForward: webView.canGoForward,
                            for: self.tabID
                        )
                    }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.viewModel.handleTabLoadingChange(
                            isLoading: webView.isLoading,
                            estimatedProgress: webView.estimatedProgress,
                            for: self.tabID
                        )
                        if !webView.isLoading {
                            webView.scrollView.refreshControl?.endRefreshing()
                        }
                    }
                },
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.viewModel.handleTabProgressChange(
                            estimatedProgress: webView.estimatedProgress,
                            isLoading: webView.isLoading,
                            for: self.tabID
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
            viewModel.handleTabLoadingChange(isLoading: false, estimatedProgress: 1.0, for: tabID)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            viewModel.handleTabLoadingChange(isLoading: false, estimatedProgress: 1.0, for: tabID)
        }

        // Auto-recover if iOS terminates WebContent under memory pressure (prevents permanent blank white screen)
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.scrollView.refreshControl?.endRefreshing()
            webView.reload()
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
