import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) {
        self.target = target
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class TabWebInstance: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let tabID: UUID
    let epoch: Int
    let webView: WKWebView

    var isLoading: Bool = true { didSet { onStateChange?() } }
    var estimatedProgress: Double = 0.0 { didSet { onStateChange?() } }
    var canGoBack: Bool = false { didSet { onStateChange?() } }
    var errorMessage: String? { didSet { onStateChange?() } }

    var onStateChange: (() -> Void)?
    var onSeekRestored: ((Double) -> Void)?

    private let store = AppSettingsStore.shared
    private var observations: [NSKeyValueObservation] = []
    private var legacySchemeHandler: LegacyProxySchemeHandler?
    private static var retriedFallbackTabs: Set<UUID> = []

    init(tab: BrowserTab, epoch: Int) {
        self.tabID = tab.id
        self.epoch = epoch

        let config = WKWebViewConfiguration()
        config.websiteDataStore = store.activeWebsiteDataStore()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true

        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
        } else {
            config.preferences.javaScriptEnabled = true
        }

        // On iOS 12–16, register custom scheme handler when in-app proxy is enabled
        let useLegacyScheme = ProxyManager.usesLegacySchemeProxy && store.isProxyEnabled && (store.activeProxyProfile?.isValid ?? false)
        var legacyHandlerRef: LegacyProxySchemeHandler?
        if useLegacyScheme {
            let handler = LegacyProxySchemeHandler(
                profile: store.activeProxyProfile,
                enabled: store.isProxyEnabled,
                useRelay: store.useLocalProxyRelay
            )
            config.setURLSchemeHandler(handler, forURLScheme: LegacyProxySchemeHandler.httpScheme)
            config.setURLSchemeHandler(handler, forURLScheme: LegacyProxySchemeHandler.httpsScheme)
            legacyHandlerRef = handler
        }

        let controller = WKUserContentController()
        let startJS = WebScriptEngine.documentStartScript(
            initialMuted: store.isMuted,
            initialVolume: store.customVolume
        )
        let endJS = WebScriptEngine.documentEndScript(
            initialMuted: store.isMuted,
            initialVolume: store.customVolume,
            resumeTime: tab.lastVideoTime
        )

        controller.addUserScript(WKUserScript(source: startJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        controller.addUserScript(WKUserScript(source: endJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        config.userContentController = controller

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.isOpaque = false
        wv.backgroundColor = .cvBackground
        wv.scrollView.backgroundColor = .cvBackground
        wv.allowsBackForwardNavigationGestures = true
        if #available(iOS 11.0, *) {
            wv.scrollView.contentInsetAdjustmentBehavior = .never
        }
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1"

        self.webView = wv
        self.legacySchemeHandler = legacyHandlerRef
        super.init()

        controller.add(WeakScriptMessageHandler(target: self), name: "cineVaultBridge")
        wv.navigationDelegate = self
        wv.uiDelegate = self

        setupKVO()

        let trimmedURL = tab.currentURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedStr: String
        if trimmedURL.lowercased().hasPrefix("http://") || trimmedURL.lowercased().hasPrefix("https://") {
            normalizedStr = trimmedURL
        } else if trimmedURL.contains(".") {
            normalizedStr = "https://\(trimmedURL)"
        } else {
            normalizedStr = "https://\(trimmedURL).com"
        }

        if let rawURL = URL(string: normalizedStr) {
            let finalURL = useLegacyScheme ? LegacyProxySchemeHandler.rewriteToCustomScheme(rawURL) : rawURL
            wv.load(URLRequest(url: finalURL))
        }
    }

    deinit {
        observations.removeAll()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "cineVaultBridge")
    }

    private func setupKVO() {
        observations = [
            webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.isLoading = wv.isLoading }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.estimatedProgress = wv.estimatedProgress }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.canGoBack = wv.canGoBack }
            }
        ]
    }

    func syncAudio(muted: Bool, volume: Double) {
        let js = WebScriptEngine.updateAudioJS(muted: muted, volume: volume)
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func flushProgressNow() {
        webView.evaluateJavaScript("if (window.__cineVaultFlushProgress) { window.__cineVaultFlushProgress(); }", completionHandler: nil)
    }

    func tearDown() {
        webView.evaluateJavaScript("document.querySelectorAll('video,audio').forEach(function(e){try{e.pause();e.muted=true;}catch(err){}});", completionHandler: nil)
        webView.stopLoading()
    }

    // MARK: - WKNavigationDelegate
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Self.retriedFallbackTabs.remove(tabID)
        isLoading = false
        syncAudio(muted: store.isMuted, volume: store.customVolume)
        store.updateTabState(
            tabID: tabID,
            url: webView.url?.absoluteString,
            pageTitle: webView.title
        )
        if let tab = store.openTabs.first(where: { $0.id == tabID }), tab.lastVideoTime >= 2 {
            webView.evaluateJavaScript(WebScriptEngine.seekToJS(seconds: tab.lastVideoTime), completionHandler: nil)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if shouldIgnoreNavigationError(nsErr) {
            isLoading = false
            return
        }
        handleNetworkFailure(nsErr)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if shouldIgnoreNavigationError(nsErr) {
            isLoading = false
            return
        }
        handleNetworkFailure(nsErr)
    }

    private func shouldIgnoreNavigationError(_ nsErr: NSError) -> Bool {
        if nsErr.code == NSURLErrorCancelled { return true }
        // WebKitErrorDomain 204 = "Plug-in handled load" (AVPlayer/media took over stream)
        // WebKitErrorDomain 102 = "Frame load interrupted by policy change"
        if nsErr.domain == "WebKitErrorDomain" && (nsErr.code == 204 || nsErr.code == 102) {
            return true
        }
        return false
    }

    private func handleNetworkFailure(_ nsErr: NSError) {
        if nsErr.code == 310,
           store.isProxyEnabled,
           !Self.retriedFallbackTabs.contains(tabID) {
            Self.retriedFallbackTabs.insert(tabID)
            store.switchRelayFallbackAndReload()
            return
        }
        Self.retriedFallbackTabs.remove(tabID)
        isLoading = false
        let diag = LocalProxyRelay.shared.lastDiagnostic
        let mode = store.useLocalProxyRelay ? "Relay" : "Direct"
        errorMessage = "\(nsErr.localizedDescription)\n[\(mode) • iOS \(UIDevice.current.systemVersion) • \(diag)]"
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if ProxyManager.usesLegacySchemeProxy,
           store.isProxyEnabled,
           (store.activeProxyProfile?.isValid ?? false),
           (navigationAction.targetFrame?.isMainFrame ?? true),
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https") {
            let rewritten = LegacyProxySchemeHandler.rewriteToCustomScheme(url)
            decisionHandler(.cancel)
            webView.load(URLRequest(url: rewritten))
            return
        }
        decisionHandler(.allow)
    }

    func loadURLString(_ urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            normalized = trimmed
        } else if !trimmed.contains(" "), trimmed.contains(".") {
            normalized = "https://\(trimmed)"
        } else {
            let q = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            normalized = "https://www.google.com/search?q=\(q)"
        }
        guard let rawURL = URL(string: normalized) else { return }
        let useLegacy = ProxyManager.usesLegacySchemeProxy && store.isProxyEnabled && (store.activeProxyProfile?.isValid ?? false)
        let finalURL = useLegacy ? LegacyProxySchemeHandler.rewriteToCustomScheme(rawURL) : rawURL
        webView.load(URLRequest(url: finalURL))
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        if space.isProxy(),
           store.isProxyEnabled,
           let profile = store.activeProxyProfile,
           !profile.username.isEmpty {
            let cred = URLCredential(user: profile.username, password: profile.password, persistence: .forSession)
            completionHandler(.useCredential, cred)
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    // MARK: - WKScriptMessageHandler
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "cineVaultBridge",
              let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else {
            return
        }

        switch type {
        case "playbackProgress":
            let url = dict["url"] as? String
            let title = dict["title"] as? String
            let cur = dict["currentTime"] as? Double
            let dur = dict["duration"] as? Double
            let src = dict["videoSrc"] as? String
            store.updateTabState(
                tabID: tabID,
                url: url,
                pageTitle: title,
                videoTime: cur,
                videoDuration: dur,
                videoSrc: src
            )
        case "seekRestored":
            if let t = dict["currentTime"] as? Double, t >= 2 {
                onSeekRestored?(t)
            }
        case "navigateRequest":
            if let urlStr = dict["url"] as? String, let url = URL(string: urlStr) {
                webView.load(URLRequest(url: url))
            }
        default:
            break
        }
    }
}

final class WebViewPool {
    static let shared = WebViewPool()
    private var instances: [UUID: TabWebInstance] = [:]

    private init() {}

    func instance(for tab: BrowserTab) -> TabWebInstance {
        let epoch = AppSettingsStore.shared.dataStoreEpoch
        if let existing = instances[tab.id], existing.epoch == epoch {
            return existing
        }
        if let old = instances[tab.id] {
            old.tearDown()
        }
        let created = TabWebInstance(tab: tab, epoch: epoch)
        instances[tab.id] = created
        return created
    }

    func removeInstance(for tabID: UUID) {
        instances[tabID]?.tearDown()
        instances.removeValue(forKey: tabID)
    }

    func removeAll() {
        for instance in instances.values {
            instance.tearDown()
        }
        instances.removeAll()
    }

    func syncAudioAcrossAll(muted: Bool, volume: Double) {
        for instance in instances.values {
            instance.syncAudio(muted: muted, volume: volume)
        }
    }

    func flushAllProgress() {
        for instance in instances.values {
            instance.flushProgressNow()
        }
    }
}
