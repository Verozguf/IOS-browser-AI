import Foundation
import WebKit

/// Native WebKit content blocker (`WKContentRuleList`) for third-party ads and trackers.
/// Operates entirely in WebKit's C++ network layer with zero JavaScript injection or DOM mutation,
/// keeping test sites fast, battery-friendly, and 100% clean for anti-cheat checks.
final class ContentBlockerManager {
    static let shared = ContentBlockerManager()

    private let ruleListIdentifier = "bypass_browser_adblock_v1"
    private var cachedRuleList: WKContentRuleList?
    private var isCompiling = false
    private var pendingCallbacks: [(WKContentRuleList?) -> Void] = []
    private let enabledControllers = NSHashTable<WKUserContentController>.weakObjects()

    private init() {}

    func apply(enabled: Bool, to controller: WKUserContentController) {
        if !enabled {
            enabledControllers.remove(controller)
            controller.removeAllContentRuleLists()
            return
        }

        enabledControllers.add(controller)

        if let cached = cachedRuleList {
            controller.removeAllContentRuleLists()
            controller.add(cached)
            return
        }

        loadOrCompileRuleList { [weak self, weak controller] ruleList in
            guard let self = self,
                  let controller = controller,
                  let ruleList = ruleList,
                  self.enabledControllers.contains(controller) else {
                return
            }
            controller.removeAllContentRuleLists()
            controller.add(ruleList)
        }
    }

    private func loadOrCompileRuleList(completion: @escaping (WKContentRuleList?) -> Void) {
        assert(Thread.isMainThread)
        if let cached = cachedRuleList {
            completion(cached)
            return
        }

        pendingCallbacks.append(completion)
        guard !isCompiling else { return }
        isCompiling = true

        guard let store = WKContentRuleListStore.default() else {
            finishCompilation(with: nil)
            return
        }

        store.lookUpContentRuleList(forIdentifier: ruleListIdentifier) { [weak self] existing, _ in
            guard let self = self else { return }
            if let existing = existing {
                DispatchQueue.main.async {
                    self.finishCompilation(with: existing)
                }
                return
            }

            store.compileContentRuleList(
                forIdentifier: self.ruleListIdentifier,
                encodedContentRuleList: Self.rulesJSON
            ) { [weak self] compiled, _ in
                DispatchQueue.main.async {
                    self?.finishCompilation(with: compiled)
                }
            }
        }
    }

    private func finishCompilation(with ruleList: WKContentRuleList?) {
        cachedRuleList = ruleList
        isCompiling = false
        let callbacks = pendingCallbacks
        pendingCallbacks.removeAll()
        callbacks.forEach { $0(ruleList) }
    }

    // Strictly third-party ad networks and analytics trackers only.
    // Never blocks first-party resources or educational platforms.
    private static let blockedThirdPartyDomains: [String] = [
        "doubleclick.net",
        "googlesyndication.com",
        "googleadservices.com",
        "googletagservices.com",
        "googletagmanager.com",
        "google-analytics.com",
        "pagead2.googlesyndication.com",
        "adservice.google.com",
        "connect.facebook.net",
        "static.hotjar.com",
        "script.hotjar.com",
        "mc.yandex.ru",
        "an.yandex.ru",
        "yastatic.net",
        "adfox.ru",
        "mgid.com",
        "taboola.com",
        "outbrain.com",
        "criteo.com",
        "criteo.net",
        "adroll.com",
        "adnxs.com",
        "pubmatic.com",
        "rubiconproject.com",
        "openx.net",
        "scorecardresearch.com",
        "quantserve.com",
        "clarity.ms",
        "propellerads.com",
        "popads.net",
        "exoclick.com",
        "adsterra.com"
    ]

    private static let rulesJSON: String = {
        let rules: [[String: Any]] = blockedThirdPartyDomains.map { domain in
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            return [
                "trigger": [
                    "url-filter": "^https?://([^/]+\\.)?\(escaped)/",
                    "load-type": ["third-party"]
                ],
                "action": [
                    "type": "block"
                ]
            ]
        }

        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }()
}
