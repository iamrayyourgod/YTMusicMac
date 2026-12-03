import AppKit
import Combine
import Foundation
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

private final class PopupWindowHolder: NSObject, NSWindowDelegate {
    let window: NSWindow
    let webView: WKWebView
    var onClose: ((PopupWindowHolder) -> Void)?

    init(window: NSWindow, webView: WKWebView) {
        self.window = window
        self.webView = webView
        super.init()
        self.window.delegate = self
    }

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }
}

@MainActor
final class WebViewController: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    static let homeURL = URL(string: "https://music.youtube.com")!
    static let safariUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15"

    let webView: WKWebView
    private let appState: AppState
    private let contentController: WKUserContentController
    private var contentRuleList: WKContentRuleList?
    private var popupHolders: [PopupWindowHolder] = []
    private var backgroundActivity: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var kvoObservations: [NSKeyValueObservation] = []

    init(appState: AppState) {
        self.appState = appState
        self.contentController = WKUserContentController()

        let dataStore = WKWebsiteDataStore.default()
        ProxyHelper.applyToWebKit(dataStore: dataStore, settings: appState.settings)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.userContentController = contentController
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.preferences.isElementFullscreenEnabled = true
        config.applicationNameForUserAgent = "Version/18.4 Safari/605.1.15"

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.underPageBackgroundColor = appState.settings.appTheme.ui.canvasNSColor

        self.webView = webView
        super.init()

        contentController.add(WeakScriptMessageHandler(target: self), name: "ytmBridge")
        installBridgeScript()

        webView.navigationDelegate = self
        webView.uiDelegate = self

        setupObservations()
        syncAdBlockContentRules()
        loadInitialHome()
    }

    private func installBridgeScript() {
        let jsonStr = encodeEnhancementJSON()
        let source = InjectedScripts.bridgeScript(initialConfigJSON: jsonStr)
        let script = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        contentController.addUserScript(script)
    }

    private func encodeEnhancementJSON() -> String {
        let dict = appState.settings.enhancementJSON(
            accentHex: appState.activePalette.accentHex,
            secondaryHex: appState.activePalette.secondaryHex
        )
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return ##"{"skipAds":true,"dismissStillListening":true,"polishDarkUI":true,"hideUpgradesAndPromo":true,"yesPlayTheme":true,"dynamicColor":true,"themeMode":"lightGlass","accentHex":"#F5384D","secondaryHex":"#6B5CE7"}"##
    }

    private func setupObservations() {
        kvoObservations.append(
            webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.appState.canGoBack = wv.canGoBack
                }
            }
        )
        kvoObservations.append(
            webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.appState.canGoForward = wv.canGoForward
                }
            }
        )
        kvoObservations.append(
            webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.appState.isLoadingPage = wv.isLoading
                }
            }
        )
        kvoObservations.append(
            webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.appState.isNavigating else { return }
                    self.appState.applyRoute(url: wv.url)
                }
            }
        )

        let settings = appState.settings
        settings.$appTheme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] theme in
                self?.webView.underPageBackgroundColor = theme.ui.canvasNSColor
            }
            .store(in: &cancellables)

        Publishers.MergeMany([
            settings.$appTheme.map { _ in () }.eraseToAnyPublisher(),
            settings.$skipAds.map { _ in () }.eraseToAnyPublisher(),
            settings.$dismissStillListening.map { _ in () }.eraseToAnyPublisher(),
            settings.$polishDarkUI.map { _ in () }.eraseToAnyPublisher(),
            settings.$hideUpgradesAndPromo.map { _ in () }.eraseToAnyPublisher(),
            settings.$yesPlayThemeEnabled.map { _ in () }.eraseToAnyPublisher(),
            settings.$dynamicArtworkColor.map { _ in () }.eraseToAnyPublisher(),
            appState.$palette.map { _ in () }.eraseToAnyPublisher()
        ])
        .dropFirst()
        .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
        .sink { [weak self] _ in
            guard let self else { return }
            self.pushSettingsToPage()
            self.syncAdBlockContentRules()
        }
        .store(in: &cancellables)
    }

    private func syncAdBlockContentRules() {
        let shouldBlock = appState.settings.skipAds
        if !shouldBlock {
            if let existing = contentRuleList {
                contentController.remove(existing)
            }
            return
        }

        if let existing = contentRuleList {
            contentController.add(existing)
            return
        }

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "ytm-adblock-v1",
            encodedContentRuleList: InjectedScripts.adBlockContentRulesJSON
        ) { [weak self] list, _ in
            guard let self, let list else { return }
            Task { @MainActor in
                self.contentRuleList = list
                if self.appState.settings.skipAds {
                    self.contentController.add(list)
                }
            }
        }
    }

    private func pushSettingsToPage() {
        let jsonStr = encodeEnhancementJSON()
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.applySettings(\(jsonStr));", completionHandler: nil)
    }

    private func updateBackgroundActivity(isPlaying: Bool) {
        if isPlaying {
            if backgroundActivity == nil {
                backgroundActivity = ProcessInfo.processInfo.beginActivity(
                    options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                    reason: "YouTube Music background audio playback"
                )
            }
        } else if let activity = backgroundActivity {
            ProcessInfo.processInfo.endActivity(activity)
            backgroundActivity = nil
        }
    }

    private var isOnYouTubeMusic: Bool {
        guard let host = webView.url?.host?.lowercased() else { return false }
        return host == "music.youtube.com"
    }

    private func jsStringLiteral(_ value: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
           let arr = String(data: data, encoding: .utf8),
           arr.count >= 2 {
            return String(arr.dropFirst().dropLast())
        }
        return "\"\""
    }

    // MARK: - Zero-Reload SPA Navigation & Proxy

    private func loadInitialHome() {
        appState.loadErrorMessage = nil
        webView.load(URLRequest(url: Self.homeURL))
    }

    func loadHome() {
        navigate(toPath: "/", browseId: "FEmusic_home")
    }

    private var navigationTimeoutTask: Task<Void, Never>?

    /// Prefetches a browseId's InnerTube JSON payload into the in-memory SWR cache on hover.
    func prefetch(browseId: String) {
        guard isOnYouTubeMusic, !browseId.isEmpty else { return }
        let js = "window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.prefetch(\(jsStringLiteral(browseId)));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Navigates seamlessly inside YouTube Music's SPA router so audio playback NEVER stops!
    func navigate(toPath path: String, browseId: String) {
        appState.loadErrorMessage = nil
        appState.isImmersiveLyricsOpen = false
        appState.isSettingsOpen = false
        closeQueuePageIfOpen()

        let normalized = path.hasPrefix("/") ? path : "/\(path)"

        // Immediate optimistic UI update so the sidebar highlight responds in 0ms
        appState.applyRoute(path: normalized, search: "", browseId: browseId)
        appState.isNavigating = true

        navigationTimeoutTask?.cancel()
        navigationTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.appState.isNavigating = false
        }

        if isOnYouTubeMusic {
            let js = "window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.navigate(\(jsStringLiteral(normalized)), \(jsStringLiteral(browseId)));"
            webView.evaluateJavaScript(js) { [weak self] result, error in
                let handled = (result as? Bool) == true && error == nil
                if !handled {
                    Task { @MainActor [weak self] in
                        if let url = URL(string: "https://music.youtube.com\(normalized)") {
                            self?.webView.load(URLRequest(url: url))
                        }
                    }
                }
            }
        } else if let url = URL(string: "https://music.youtube.com\(normalized)") {
            webView.load(URLRequest(url: url))
        }
    }

    /// Searches inside YouTube Music's SPA router so currently playing music keeps playing seamlessly!
    func search(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appState.isImmersiveLyricsOpen = false
        appState.isSettingsOpen = false
        appState.applyRoute(path: "/search", search: "", browseId: "")
        closeQueuePageIfOpen()

        if isOnYouTubeMusic {
            let js = "window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.search(\(jsStringLiteral(trimmed)));"
            webView.evaluateJavaScript(js) { [weak self] result, error in
                let handled = (result as? Bool) == true && error == nil
                if !handled {
                    Task { @MainActor [weak self] in
                        var comps = URLComponents(string: "https://music.youtube.com/search")
                        comps?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
                        if let url = comps?.url {
                            self?.webView.load(URLRequest(url: url))
                        }
                    }
                }
            }
        } else {
            var comps = URLComponents(string: "https://music.youtube.com/search")
            comps?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
            if let url = comps?.url {
                appState.loadErrorMessage = nil
                webView.load(URLRequest(url: url))
            }
        }
    }

    func signIn() {
        appState.isImmersiveLyricsOpen = false
        appState.isSettingsOpen = false
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.signIn();", completionHandler: nil)
    }

    func reload() {
        appState.loadErrorMessage = nil
        if webView.url == nil {
            loadInitialHome()
        } else {
            webView.reload()
        }
    }

    func goBack() {
        if isOnYouTubeMusic {
            webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.goBack();", completionHandler: nil)
        } else if webView.canGoBack {
            webView.goBack()
        }
    }

    func goForward() {
        if isOnYouTubeMusic {
            webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.goForward();", completionHandler: nil)
        } else if webView.canGoForward {
            webView.goForward()
        }
    }

    func applyProxyAndReload() {
        ProxyHelper.applyToWebKit(dataStore: webView.configuration.websiteDataStore, settings: appState.settings)
        reload()
    }

    func clearCacheAndReload() {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        webView.configuration.websiteDataStore.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor [weak self] in
                self?.loadInitialHome()
            }
        }
    }

    func clearAllDataAndSignOut() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        webView.configuration.websiteDataStore.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor [weak self] in
                self?.appState.isSignedIn = false
                self?.appState.userPlaylists = []
                self?.appState.updateAvatarIfNeeded(urlString: "")
                self?.loadInitialHome()
            }
        }
    }

    // MARK: - Playback Commands

    func playPause() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.playPause();", completionHandler: nil)
    }

    func nextTrack() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.next();", completionHandler: nil)
    }

    func previousTrack() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.previous();", completionHandler: nil)
    }

    func seek(to seconds: Double) {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.seek(\(seconds));", completionHandler: nil)
    }

    func setVolume(_ volume: Double) {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.setVolume(\(volume));", completionHandler: nil)
    }

    func toggleMute() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.toggleMute();", completionHandler: nil)
    }

    func toggleLike() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.toggleLike();", completionHandler: nil)
    }

    func toggleDislike() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.toggleDislike();", completionHandler: nil)
    }

    func toggleShuffle() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.toggleShuffle();", completionHandler: nil)
    }

    func cycleRepeat() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.cycleRepeat();", completionHandler: nil)
    }

    func toggleQueuePage() {
        appState.isImmersiveLyricsOpen = false
        appState.isSettingsOpen = false
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.toggleQueuePage();", completionHandler: nil)
    }

    func closeQueuePageIfOpen() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.closeQueuePageIfOpen();", completionHandler: nil)
    }

    func focusSearch() {
        webView.evaluateJavaScript("window.__YTM_DESKTOP__ && window.__YTM_DESKTOP__.focusSearch();", completionHandler: nil)
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "ytmBridge", let body = message.body as? [String: Any],
              let type = body["type"] as? String,
              let payload = body["payload"] as? [String: Any] else {
            return
        }

        handleBridgeMessage(type: type, payload: payload)
    }

    private func handleBridgeMessage(type: String, payload: [String: Any]) {
        switch type {
        case "state":
            var info = appState.track
            info.title = payload["title"] as? String ?? ""
            info.artist = payload["artist"] as? String ?? ""
            info.album = payload["album"] as? String ?? ""
            info.artworkURL = payload["artworkURL"] as? String ?? ""
            info.videoId = payload["videoId"] as? String ?? ""
            info.currentTime = payload["currentTime"] as? Double ?? info.currentTime
            info.duration = payload["duration"] as? Double ?? info.duration
            info.isPlaying = payload["isPlaying"] as? Bool ?? false
            info.likeStatus = LikeStatus(rawValue: payload["likeStatus"] as? String ?? "none") ?? .none
            info.repeatMode = RepeatMode(rawValue: payload["repeatMode"] as? String ?? "off") ?? .off
            info.isShuffled = payload["isShuffled"] as? Bool ?? false
            info.volume = payload["volume"] as? Double ?? info.volume
            info.isMuted = payload["isMuted"] as? Bool ?? false
            info.isAd = payload["isAd"] as? Bool ?? false

            let queueOpen = payload["isQueueOpen"] as? Bool ?? false
            if appState.isQueueDrawerOpen != queueOpen {
                appState.isQueueDrawerOpen = queueOpen
            }

            appState.track = info
            appState.updateArtworkIfNeeded(urlString: info.artworkURL)
            updateBackgroundActivity(isPlaying: info.isPlaying)

        case "navState":
            let loading = payload["loading"] as? Bool ?? false
            appState.isNavigating = loading
            if !loading {
                navigationTimeoutTask?.cancel()
            }

        case "route":
            let path = payload["path"] as? String ?? "/"
            let search = payload["search"] as? String ?? ""
            let browseId = payload["browseId"] as? String ?? ""
            if appState.isNavigating && browseId.isEmpty {
                break
            }
            appState.applyRoute(path: path, search: search, browseId: browseId)

        case "playlists":
            if let rawItems = payload["items"] as? [[String: Any]] {
                let parsed: [UserPlaylist] = rawItems.compactMap { dict in
                    guard let id = dict["id"] as? String,
                          let title = dict["title"] as? String,
                          let browseId = dict["browseId"] as? String,
                          let path = dict["path"] as? String else { return nil }
                    let subtitle = dict["subtitle"] as? String ?? ""
                    return UserPlaylist(id: id, title: title, subtitle: subtitle, browseId: browseId, path: path)
                }
                if appState.userPlaylists != parsed {
                    appState.userPlaylists = parsed
                }
            }

        case "account":
            appState.isSignedIn = payload["isSignedIn"] as? Bool ?? false
            appState.userAccountName = payload["name"] as? String ?? ""
            let avatarURL = payload["avatarURL"] as? String ?? ""
            appState.updateAvatarIfNeeded(urlString: avatarURL)

        case "inPageLyrics":
            if let text = payload["text"] as? String, !text.isEmpty {
                appState.inPageLyricsText = text
            }

        default:
            break
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        appState.loadErrorMessage = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        appState.loadErrorMessage = nil
        appState.applyRoute(url: webView.url)
        pushSettingsToPage()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }
        appState.loadErrorMessage = "无法加载 YouTube Music：\(error.localizedDescription)"
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        if navigationAction.targetFrame == nil {
            if isInternalAuthOrMusicHost(url.host) {
                webView.load(navigationAction.request)
            } else {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    private func isInternalAuthOrMusicHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        let allowed = [
            "music.youtube.com",
            "youtube.com",
            "accounts.google.com",
            "accounts.youtube.com",
            "myaccount.google.com",
            "consent.youtube.com",
            "consent.google.com",
            "gds.google.com",
            "ssl.gstatic.com"
        ]
        return allowed.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: - WKUIDelegate (Google Sign-In Popups)

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url, !isInternalAuthOrMusicHost(url.host) {
            NSWorkspace.shared.open(url)
            return nil
        }

        let popupWebView = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 680), configuration: configuration)
        popupWebView.customUserAgent = Self.safariUserAgent
        popupWebView.uiDelegate = self
        popupWebView.navigationDelegate = self

        let width = windowFeatures.width?.doubleValue ?? 500
        let height = windowFeatures.height?.doubleValue ?? 680
        let rect = NSRect(x: 0, y: 0, width: max(width, 440), height: max(height, 560))

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Google 账号登录"
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = popupWebView
        window.center()
        window.makeKeyAndOrderFront(nil)

        let holder = PopupWindowHolder(window: window, webView: popupWebView)
        holder.onClose = { [weak self] closedHolder in
            self?.popupHolders.removeAll { $0 === closedHolder }
        }
        popupHolders.append(holder)
        return popupWebView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let holder = popupHolders.first(where: { $0.webView === webView }) {
            holder.window.close()
            popupHolders.removeAll { $0 === holder }
        }
    }
}
