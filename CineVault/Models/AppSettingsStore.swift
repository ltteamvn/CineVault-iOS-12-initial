import Foundation
import WebKit

extension Notification.Name {
    static let cineVaultStateChanged = Notification.Name("cineVaultStateChanged")
    static let cineVaultProxyConfigChanged = Notification.Name("cineVaultProxyConfigChanged")
}

enum SearchEngineType: String, Codable, CaseIterable {
    case bing = "Bing"
    case duckduckgo = "DuckDuckGo"
    case google = "Google"

    func buildSearchURL(query: String) -> String {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        switch self {
        case .bing:
            return "https://www.bing.com/search?q=\(encoded)"
        case .duckduckgo:
            return "https://html.duckduckgo.com/html/?q=\(encoded)"
        case .google:
            return "https://www.google.com/search?q=\(encoded)"
        }
    }
}

final class AppSettingsStore {
    static let shared = AppSettingsStore()
    static let defaultOTP = "000000"

    private enum Keys {
        static let otpCode = "cv_otp_code_v1"
        static let autoLock = "cv_auto_lock_v1"
        static let biometricUnlock = "cv_biometric_unlock_v1"
        static let isProxyEnabled = "cv_proxy_enabled_v1"
        static let proxyProfiles = "cv_proxy_profiles_v1"
        static let selectedProxyID = "cv_selected_proxy_id_v1"
        static let favoriteSites = "cv_favorite_sites_v1"
        static let openTabs = "cv_open_tabs_v1"
        static let activeTabID = "cv_active_tab_id_v1"
        static let lastPlayback = "cv_last_playback_v1"
        static let shouldResumeOnLaunch = "cv_should_resume_on_launch_v1"
        static let orientationMode = "cv_orientation_mode_v1"
        static let customVolume = "cv_custom_volume_v1"
        static let dataStoreUUID = "cv_datastore_uuid_v1"
        static let searchEngine = "cv_search_engine_v1"
    }

    private let defaults = UserDefaults.standard

    var isUnlocked: Bool = false
    var otpCode: String
    var autoLockOnBackground: Bool {
        didSet { defaults.set(autoLockOnBackground, forKey: Keys.autoLock); notifyState() }
    }
    var isBiometricEnabled: Bool {
        didSet { defaults.set(isBiometricEnabled, forKey: Keys.biometricUnlock); notifyState() }
    }

    var isProxyEnabled: Bool {
        didSet {
            defaults.set(isProxyEnabled, forKey: Keys.isProxyEnabled)
            bumpDataStoreEpoch()
            notifyState()
        }
    }

    var proxyProfiles: [ProxyProfile] {
        didSet { saveJSON(proxyProfiles, key: Keys.proxyProfiles); notifyState() }
    }

    var selectedProxyID: UUID? {
        didSet {
            defaults.set(selectedProxyID?.uuidString, forKey: Keys.selectedProxyID)
            bumpDataStoreEpoch()
            notifyState()
        }
    }

    var favoriteSites: [FavoriteSite] {
        didSet { saveJSON(favoriteSites, key: Keys.favoriteSites); notifyState() }
    }

    var openTabs: [BrowserTab] {
        didSet { saveJSON(openTabs, key: Keys.openTabs); notifyState() }
    }

    var activeTabID: UUID? {
        didSet {
            defaults.set(activeTabID?.uuidString, forKey: Keys.activeTabID)
            defaults.set(activeTabID != nil, forKey: Keys.shouldResumeOnLaunch)
            notifyState()
        }
    }

    var lastPlayback: PlaybackSnapshot? {
        didSet { saveJSON(lastPlayback, key: Keys.lastPlayback); notifyState() }
    }

    var shouldResumePlayerAfterUnlock: Bool = false

    var orientationMode: OrientationMode {
        didSet {
            defaults.set(orientationMode.rawValue, forKey: Keys.orientationMode)
            OrientationManager.apply(orientationMode)
            notifyState()
        }
    }

    /// Always muted by default on cold launch ("âm lượng tùy chỉnh, mặc định sẽ tắt âm thanh")
    var isMuted: Bool = true
    var customVolume: Double {
        didSet { defaults.set(customVolume, forKey: Keys.customVolume) }
    }

    var dataStoreUUID: UUID
    var dataStoreEpoch: Int = 0
    var useLocalProxyRelay: Bool = true
    var searchEngine: SearchEngineType {
        didSet { defaults.set(searchEngine.rawValue, forKey: Keys.searchEngine); notifyState() }
    }

    private init() {
        let savedOTP = defaults.string(forKey: Keys.otpCode)
        self.otpCode = (savedOTP?.count == 6) ? savedOTP! : Self.defaultOTP
        self.autoLockOnBackground = defaults.bool(forKey: Keys.autoLock)
        self.isBiometricEnabled = defaults.bool(forKey: Keys.biometricUnlock)
        self.isProxyEnabled = defaults.object(forKey: Keys.isProxyEnabled) as? Bool ?? false

        if let loadedProfiles: [ProxyProfile] = Self.loadJSON(from: defaults, key: Keys.proxyProfiles), !loadedProfiles.isEmpty {
            self.proxyProfiles = loadedProfiles
        } else {
            self.proxyProfiles = [
                ProxyProfile(
                    name: "Proxy Tĩnh Mặc Định",
                    host: "",
                    port: 8080,
                    protocolType: .httpConnect,
                    username: "",
                    password: ""
                )
            ]
        }

        if let selStr = defaults.string(forKey: Keys.selectedProxyID), let uuid = UUID(uuidString: selStr) {
            self.selectedProxyID = uuid
        } else {
            self.selectedProxyID = self.proxyProfiles.first?.id
        }

        if let loadedFavs: [FavoriteSite] = Self.loadJSON(from: defaults, key: Keys.favoriteSites) {
            self.favoriteSites = loadedFavs
        } else {
            self.favoriteSites = Self.defaultShowcaseFavorites()
        }

        self.openTabs = Self.loadJSON(from: defaults, key: Keys.openTabs) ?? []

        if let activeStr = defaults.string(forKey: Keys.activeTabID),
           let activeUUID = UUID(uuidString: activeStr),
           self.openTabs.contains(where: { $0.id == activeUUID }) {
            self.activeTabID = activeUUID
            self.shouldResumePlayerAfterUnlock = defaults.bool(forKey: Keys.shouldResumeOnLaunch)
        } else {
            self.activeTabID = nil
            self.shouldResumePlayerAfterUnlock = false
        }

        self.lastPlayback = Self.loadJSON(from: defaults, key: Keys.lastPlayback)

        if let orientRaw = defaults.string(forKey: Keys.orientationMode),
           let mode = OrientationMode(rawValue: orientRaw) {
            self.orientationMode = mode
        } else {
            self.orientationMode = .auto
        }

        let storedVol = defaults.object(forKey: Keys.customVolume) as? Double ?? 0.65
        self.customVolume = min(max(storedVol, 0.0), 1.0)
        self.isMuted = true

        if let dsStr = defaults.string(forKey: Keys.dataStoreUUID), let dsUUID = UUID(uuidString: dsStr) {
            self.dataStoreUUID = dsUUID
        } else {
            let fresh = UUID()
            defaults.set(fresh.uuidString, forKey: Keys.dataStoreUUID)
            self.dataStoreUUID = fresh
        }

        if let seRaw = defaults.string(forKey: Keys.searchEngine),
           let se = SearchEngineType(rawValue: seRaw) {
            self.searchEngine = se
        } else {
            self.searchEngine = .bing
        }

        LocalProxyRelay.shared.configure(enabled: self.isProxyEnabled, profile: self.activeProxyProfile)
    }

    var activeProxyProfile: ProxyProfile? {
        if let id = selectedProxyID, let match = proxyProfiles.first(where: { $0.id == id }) {
            return match
        }
        return proxyProfiles.first
    }

    var activeTab: BrowserTab? {
        guard let id = activeTabID else { return nil }
        return openTabs.first(where: { $0.id == id })
    }

    func activeWebsiteDataStore() -> WKWebsiteDataStore {
        ProxyManager.makeWebsiteDataStore(
            storeUUID: dataStoreUUID,
            proxyEnabled: isProxyEnabled,
            profile: activeProxyProfile,
            useRelay: useLocalProxyRelay
        )
    }

    // MARK: - OTP
    func verifyOTP(_ input: String) -> Bool {
        if input == otpCode {
            isUnlocked = true
            notifyState()
            return true
        }
        return false
    }

    func updateOTP(current: String, new: String) -> Bool {
        guard current == otpCode, new.count == 6, new.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            return false
        }
        otpCode = new
        defaults.set(new, forKey: Keys.otpCode)
        notifyState()
        return true
    }

    func resetDefaultOTP() {
        otpCode = Self.defaultOTP
        defaults.set(Self.defaultOTP, forKey: Keys.otpCode)
        notifyState()
    }

    func lockApp() {
        flushPersistence()
        isUnlocked = false
        notifyState()
    }

    // MARK: - Proxy
    func saveProxyProfile(_ profile: ProxyProfile) {
        if let idx = proxyProfiles.firstIndex(where: { $0.id == profile.id }) {
            proxyProfiles[idx] = profile
        } else {
            proxyProfiles.append(profile)
        }
        selectedProxyID = profile.id
        bumpDataStoreEpoch()
        notifyState()
    }

    func deleteProxyProfile(_ id: UUID) {
        proxyProfiles.removeAll { $0.id == id }
        if selectedProxyID == id {
            selectedProxyID = proxyProfiles.first?.id
        }
        bumpDataStoreEpoch()
        notifyState()
    }

    func toggleProxyEnabled() {
        isProxyEnabled.toggle()
    }

    func switchRelayFallbackAndReload() {
        useLocalProxyRelay.toggle()
        bumpDataStoreEpoch()
    }

    private func bumpDataStoreEpoch() {
        let freshUUID = UUID()
        dataStoreUUID = freshUUID
        defaults.set(freshUUID.uuidString, forKey: Keys.dataStoreUUID)
        LocalProxyRelay.shared.configure(enabled: isProxyEnabled, profile: activeProxyProfile)
        dataStoreEpoch &+= 1
        NotificationCenter.default.post(name: .cineVaultProxyConfigChanged, object: nil)
    }

    // MARK: - Favorites
    func addOrUpdateFavorite(_ site: FavoriteSite) {
        if let idx = favoriteSites.firstIndex(where: { $0.id == site.id }) {
            favoriteSites[idx] = site
        } else {
            favoriteSites.append(site)
        }
    }

    func deleteFavorite(_ id: UUID) {
        favoriteSites.removeAll { $0.id == id }
    }

    // MARK: - Tabs & Resume
    func openShortcut(_ site: FavoriteSite) -> BrowserTab {
        if let existingIdx = openTabs.firstIndex(where: { $0.shortcutID == site.id }) {
            openTabs[existingIdx].lastActiveAt = Date()
            activeTabID = openTabs[existingIdx].id
            flushPersistence()
            return openTabs[existingIdx]
        }

        let targetURL = site.normalizedURL?.absoluteString ?? site.urlString
        let newTab = BrowserTab(
            shortcutID: site.id,
            title: site.title,
            currentURLString: targetURL,
            accentHex: site.accentHex,
            iconSymbol: site.iconSymbol
        )
        openTabs.insert(newTab, at: 0)
        activeTabID = newTab.id
        flushPersistence()
        return newTab
    }

    func openSearchOrDomain(_ queryOrDomain: String) -> BrowserTab {
        let trimmed = queryOrDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let isURL = lower.hasPrefix("http://") || lower.hasPrefix("https://") || (!trimmed.contains(" ") && trimmed.contains("."))

        let targetURL: String
        let initialTitle: String
        if isURL {
            targetURL = (lower.hasPrefix("http://") || lower.hasPrefix("https://")) ? trimmed : "https://\(trimmed)"
            initialTitle = URL(string: targetURL)?.host ?? trimmed
        } else {
            targetURL = searchEngine.buildSearchURL(query: trimmed)
            initialTitle = trimmed.isEmpty ? searchEngine.rawValue : "Tìm: \(trimmed)"
        }

        let newTab = BrowserTab(
            shortcutID: nil,
            title: initialTitle,
            currentURLString: targetURL,
            accentHex: "#0EA5E9",
            iconSymbol: isURL ? "globe.americas.fill" : "magnifyingglass"
        )
        openTabs.insert(newTab, at: 0)
        activeTabID = newTab.id
        flushPersistence()
        return newTab
    }

    func saveTabAsFavorite(tabID: UUID, customTitle: String) {
        guard let idx = openTabs.firstIndex(where: { $0.id == tabID }) else { return }
        let tab = openTabs[idx]
        let cleanTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? tab.title : cleanTitle

        let site = FavoriteSite(
            title: finalTitle,
            subtitle: "Đã lưu từ tìm kiếm",
            urlString: tab.currentURLString,
            iconSymbol: "star.circle.fill",
            accentHex: "#0EA5E9"
        )
        addOrUpdateFavorite(site)
        openTabs[idx].shortcutID = site.id
        openTabs[idx].title = finalTitle
        openTabs[idx].iconSymbol = "star.circle.fill"
        flushPersistence()
        notifyState()
    }

    func selectTab(_ id: UUID) {
        guard let idx = openTabs.firstIndex(where: { $0.id == id }) else { return }
        openTabs[idx].lastActiveAt = Date()
        activeTabID = id
        flushPersistence()
    }

    func resumeLastPlayback() -> BrowserTab? {
        if let active = activeTab {
            selectTab(active.id)
            return active
        }
        if let snap = lastPlayback {
            let tab = BrowserTab(
                shortcutID: nil,
                title: snap.shortcutTitle.isEmpty ? snap.pageTitle : snap.shortcutTitle,
                currentURLString: snap.urlString,
                lastVideoTime: snap.currentTime,
                videoDuration: snap.duration,
                lastVideoSrc: snap.videoSrc
            )
            openTabs.insert(tab, at: 0)
            activeTabID = tab.id
            flushPersistence()
            return tab
        }
        return nil
    }

    func closeTab(_ id: UUID) {
        openTabs.removeAll { $0.id == id }
        if activeTabID == id {
            activeTabID = openTabs.first?.id
        }
        flushPersistence()
    }

    func closeAllTabs() {
        openTabs.removeAll()
        activeTabID = nil
        shouldResumePlayerAfterUnlock = false
        OrientationManager.apply(.auto)
        flushPersistence()
    }

    func updateTabState(
        tabID: UUID,
        url: String?,
        pageTitle: String?,
        videoTime: Double? = nil,
        videoDuration: Double? = nil,
        videoSrc: String? = nil
    ) {
        guard let idx = openTabs.firstIndex(where: { $0.id == tabID }) else { return }

        if let url = url, !url.isEmpty, url != "about:blank" {
            let restored = url.hasPrefix("cvhttp") ? LegacyProxySchemeHandler.restoreOriginalScheme(URL(string: url) ?? URL(fileURLWithPath: "")).absoluteString : url
            openTabs[idx].currentURLString = restored
        }
        if openTabs[idx].shortcutID == nil,
           let pt = pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !pt.isEmpty {
            openTabs[idx].title = String(pt.prefix(40))
        }
        if let time = videoTime, time.isFinite, time >= 0 {
            openTabs[idx].lastVideoTime = time
        }
        if let dur = videoDuration, dur.isFinite, dur > 0 {
            openTabs[idx].videoDuration = dur
        }
        if let src = videoSrc, !src.isEmpty {
            openTabs[idx].lastVideoSrc = src
        }
        openTabs[idx].lastActiveAt = Date()

        let effectiveTab = openTabs[idx]
        if let time = videoTime, time >= 1.5 {
            lastPlayback = PlaybackSnapshot(
                urlString: effectiveTab.currentURLString,
                pageTitle: (pageTitle?.isEmpty == false ? pageTitle! : effectiveTab.title),
                shortcutTitle: effectiveTab.title,
                currentTime: time,
                duration: effectiveTab.videoDuration,
                videoSrc: effectiveTab.lastVideoSrc,
                updatedAt: Date()
            )
        }
    }

    func flushPersistence() {
        saveJSON(openTabs, key: Keys.openTabs)
        saveJSON(lastPlayback, key: Keys.lastPlayback)
        defaults.set(activeTabID?.uuidString, forKey: Keys.activeTabID)
        defaults.set(activeTabID != nil, forKey: Keys.shouldResumeOnLaunch)
        defaults.synchronize()
    }

    // MARK: - Clear History (iOS 12+ completion-based)
    func clearBrowsingHistory(includeTabsAndResume: Bool, completion: @escaping () -> Void) {
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        let activeStore = activeWebsiteDataStore()
        activeStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast) {
            WKWebsiteDataStore.default().removeData(ofTypes: allTypes, modifiedSince: .distantPast) {
                DispatchQueue.main.async {
                    URLCache.shared.removeAllCachedResponses()
                    let freshUUID = UUID()
                    self.dataStoreUUID = freshUUID
                    self.defaults.set(freshUUID.uuidString, forKey: Keys.dataStoreUUID)

                    if includeTabsAndResume {
                        self.openTabs.removeAll()
                        self.activeTabID = nil
                        self.lastPlayback = nil
                        self.shouldResumePlayerAfterUnlock = false
                    }
                    self.bumpDataStoreEpoch()
                    self.flushPersistence()
                    completion()
                }
            }
        }
    }

    private func notifyState() {
        NotificationCenter.default.post(name: .cineVaultStateChanged, object: nil)
    }

    private func saveJSON<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadJSON<T: Decodable>(from defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func defaultShowcaseFavorites() -> [FavoriteSite] {
        [
            FavoriteSite(
                title: "YouTube Cinema",
                subtitle: "4K Streaming • Global",
                urlString: "https://m.youtube.com",
                iconSymbol: "play.tv.fill",
                accentHex: "#EF4444"
            ),
            FavoriteSite(
                title: "Vimeo Staff Picks",
                subtitle: "Curated Short Films",
                urlString: "https://vimeo.com/watch",
                iconSymbol: "film.stack.fill",
                accentHex: "#0EA5E9"
            ),
            FavoriteSite(
                title: "Dailymotion Hub",
                subtitle: "Video Channels",
                urlString: "https://www.dailymotion.com",
                iconSymbol: "sparkles.tv.fill",
                accentHex: "#6366F1"
            ),
            FavoriteSite(
                title: "IP Check Portal",
                subtitle: "Kiểm tra IP Proxy",
                urlString: "https://whoer.net",
                iconSymbol: "shield.lefthalf.filled",
                accentHex: "#10B981"
            )
        ]
    }
}
