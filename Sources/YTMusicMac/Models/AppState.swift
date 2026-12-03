import AppKit
import Combine
import Foundation
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case lightGlass = "lightGlass"
    case auroraDark = "auroraDark"
    case midnight = "midnight"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .lightGlass: return "浅色琉璃"
        case .auroraDark: return "流光氛围"
        case .midnight: return "暮色深灰"
        }
    }

    var subtitle: String {
        switch self {
        case .lightGlass: return "Apple Music 浅色通透液态玻璃"
        case .auroraDark: return "动态专辑流光渐层氛围背景"
        case .midnight: return "柔和冷灰护眼深色背景"
        }
    }

    var iconName: String {
        switch self {
        case .lightGlass: return "sun.max.fill"
        case .auroraDark: return "sparkles"
        case .midnight: return "moon.stars.fill"
        }
    }

    var nextTheme: AppTheme {
        switch self {
        case .lightGlass: return .auroraDark
        case .auroraDark: return .midnight
        case .midnight: return .lightGlass
        }
    }

    var isLight: Bool { self == .lightGlass }

    var colorScheme: ColorScheme { isLight ? .light : .dark }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: isLight ? .aqua : .darkAqua)
    }

    var ui: ThemeUI { ThemeUI(theme: self) }
}

struct ThemeUI {
    let theme: AppTheme
    var isLight: Bool { theme.isLight }

    var canvasNSColor: NSColor {
        switch theme {
        case .lightGlass:
            return NSColor(red: 0.961, green: 0.965, blue: 0.980, alpha: 1.0) // #F5F6FA
        case .auroraDark:
            return NSColor(red: 0.086, green: 0.094, blue: 0.145, alpha: 1.0) // #161825
        case .midnight:
            return NSColor(red: 0.106, green: 0.110, blue: 0.145, alpha: 1.0) // #1B1C25
        }
    }

    var canvasColor: Color { Color(nsColor: canvasNSColor) }

    var primaryText: Color {
        isLight ? Color(red: 0.09, green: 0.095, blue: 0.13) : .white
    }

    var secondaryText: Color {
        isLight ? Color(red: 0.36, green: 0.38, blue: 0.45) : .white.opacity(0.66)
    }

    var tertiaryText: Color {
        isLight ? Color(red: 0.50, green: 0.52, blue: 0.60) : .white.opacity(0.48)
    }

    var iconColor: Color {
        isLight ? Color(red: 0.18, green: 0.19, blue: 0.25) : .white.opacity(0.84)
    }

    var disabledIconColor: Color {
        isLight ? Color.black.opacity(0.22) : Color.white.opacity(0.26)
    }

    var hoverFill: Color {
        isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.11)
    }

    var dividerColor: Color {
        isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10)
    }

    var cardFill: Color {
        isLight ? Color.white.opacity(0.76) : Color.white.opacity(0.06)
    }

    var cardBorder: Color {
        isLight ? Color.black.opacity(0.07) : Color.white.opacity(0.10)
    }

    var inputFill: Color {
        isLight ? Color.black.opacity(0.045) : Color.white.opacity(0.08)
    }

    var inputBorder: Color {
        isLight ? Color.black.opacity(0.11) : Color.white.opacity(0.13)
    }

    var scrubberTrack: Color {
        isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.18)
    }

    var shadowColor: Color {
        isLight ? Color(red: 0.10, green: 0.13, blue: 0.25).opacity(0.14) : Color.black.opacity(0.32)
    }
}

enum LikeStatus: String, Equatable {
    case none
    case like
    case dislike
}

enum RepeatMode: String, Equatable {
    case off
    case all
    case one
}

enum ProxyMode: String, CaseIterable, Identifiable {
    case system = "system"
    case http = "http"
    case socks5 = "socks5"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "跟随系统代理"
        case .http: return "自定义 HTTP 代理"
        case .socks5: return "自定义 SOCKS5 代理"
        }
    }
}

struct UserPlaylist: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let browseId: String
    let path: String
}

enum SidebarSelection: Equatable {
    case home
    case explore
    case library
    case history
    case playlist(String)
    case none
}

enum SidebarSection: String, Equatable {
    case home
    case explore
    case charts
    case moods
    case library
    case liked
    case playlists
    case history
    case search
    case customPlaylist
    case other

    static func canonicalBrowseId(path: String, search: String = "", browseId: String = "") -> String {
        let bid = browseId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !bid.isEmpty {
            return bid
        }

        let fullPath: String
        if !search.isEmpty {
            fullPath = path + search
        } else {
            fullPath = path
        }

        if let comps = URLComponents(string: "https://music.youtube.com\(fullPath.hasPrefix("/") ? fullPath : "/\(fullPath)")") {
            let p = comps.path.lowercased()
            if p == "/playlist",
               let listId = comps.queryItems?.first(where: { $0.name.lowercased() == "list" })?.value,
               !listId.isEmpty {
                return listId.uppercased().hasPrefix("VL") ? listId : "VL\(listId)"
            }
            if p.hasPrefix("/browse/") {
                let suffix = String(comps.path.dropFirst("/browse/".count))
                if !suffix.isEmpty { return suffix }
            }
            if p.isEmpty || p == "/" { return "FEmusic_home" }
            if p.hasPrefix("/explore") { return "FEmusic_explore" }
            if p.hasPrefix("/library") { return "FEmusic_library_landing" }
            if p.hasPrefix("/history") { return "FEmusic_history" }
        }
        return ""
    }

    static func from(path: String, search: String, browseId: String = "") -> SidebarSection {
        let bid = browseId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !bid.isEmpty {
            switch bid {
            case "FEmusic_home": return .home
            case "FEmusic_explore": return .explore
            case "FEmusic_charts": return .charts
            case "FEmusic_moods_and_genres": return .moods
            case "FEmusic_library_landing": return .library
            case "VLLM": return .liked
            case "FEmusic_liked_playlists": return .playlists
            case "FEmusic_history": return .history
            default:
                if bid.hasPrefix("VL") { return .customPlaylist }
            }
        }

        let combined = search.isEmpty ? path : "\(path)\(search)"
        let parts = combined.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let p = String(parts.first ?? "").lowercased()
        let s = parts.count > 1 ? "?\(parts[1].lowercased())" : search.lowercased()

        if p.isEmpty || p == "/" || p == "/browse/femusic_home" { return .home }
        if p.hasPrefix("/explore") || p == "/browse/femusic_explore" { return .explore }
        if p.hasPrefix("/charts") || p == "/browse/femusic_charts" { return .charts }
        if p.hasPrefix("/moods_and_genres") || p == "/browse/femusic_moods_and_genres" { return .moods }
        if p.hasPrefix("/history") || p == "/browse/femusic_history" { return .history }
        if p.hasPrefix("/search") { return .search }
        if p.hasPrefix("/playlist") {
            if s.contains("list=lm") { return .liked }
            return .customPlaylist
        }
        if p.hasPrefix("/browse/vllm") { return .liked }
        if p.hasPrefix("/browse/vl") { return .customPlaylist }
        if p.hasPrefix("/library/playlists") || p == "/browse/femusic_liked_playlists" { return .playlists }
        if p.hasPrefix("/library") || p == "/browse/femusic_library_landing" { return .library }
        return .other
    }

    static func from(url: URL?) -> SidebarSection {
        guard let url else { return .home }
        return from(path: url.path, search: url.query.map { "?\($0)" } ?? "")
    }
}

struct TrackInfo: Equatable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var artworkURL: String = ""
    var videoId: String = ""
    var currentTime: Double = 0
    var duration: Double = 0
    var isPlaying: Bool = false
    var likeStatus: LikeStatus = .none
    var repeatMode: RepeatMode = .off
    var isShuffled: Bool = false
    var volume: Double = 100
    var isMuted: Bool = false
    var isAd: Bool = false

    var hasTrack: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var trackKey: String {
        let vid = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !vid.isEmpty {
            return "\(vid)|\(title)|\(artist)"
        }
        return "\(title)|\(artist)"
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: Double
    let text: String
    var translation: String?
}

@MainActor
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    // Theme & Appearance
    @Published var appTheme: AppTheme {
        didSet { defaults.set(appTheme.rawValue, forKey: Keys.appTheme) }
    }
    @Published var yesPlayThemeEnabled: Bool {
        didSet { defaults.set(yesPlayThemeEnabled, forKey: Keys.yesPlayThemeEnabled) }
    }
    @Published var dynamicArtworkColor: Bool {
        didSet { defaults.set(dynamicArtworkColor, forKey: Keys.dynamicArtworkColor) }
    }
    @Published var sidebarCollapsed: Bool {
        didSet { defaults.set(sidebarCollapsed, forKey: Keys.sidebarCollapsed) }
    }

    // Playback & Window
    @Published var keepPlayingOnClose: Bool {
        didSet { defaults.set(keepPlayingOnClose, forKey: Keys.keepPlayingOnClose) }
    }
    @Published var miniPlayerAlwaysOnTop: Bool {
        didSet { defaults.set(miniPlayerAlwaysOnTop, forKey: Keys.miniPlayerAlwaysOnTop) }
    }
    @Published var mainWindowAlwaysOnTop: Bool {
        didSet { defaults.set(mainWindowAlwaysOnTop, forKey: Keys.mainWindowAlwaysOnTop) }
    }
    @Published var globalHotkeysEnabled: Bool {
        didSet { defaults.set(globalHotkeysEnabled, forKey: Keys.globalHotkeysEnabled) }
    }

    // Desktop Lyrics
    @Published var showDesktopLyrics: Bool {
        didSet { defaults.set(showDesktopLyrics, forKey: Keys.showDesktopLyrics) }
    }
    @Published var lyricsLocked: Bool {
        didSet { defaults.set(lyricsLocked, forKey: Keys.lyricsLocked) }
    }
    @Published var lyricsFontSize: Double {
        didSet { defaults.set(lyricsFontSize, forKey: Keys.lyricsFontSize) }
    }
    @Published var lyricsShowSecondaryLine: Bool {
        didSet { defaults.set(lyricsShowSecondaryLine, forKey: Keys.lyricsShowSecondaryLine) }
    }
    @Published var lyricsTimeOffset: Double {
        didSet { defaults.set(lyricsTimeOffset, forKey: Keys.lyricsTimeOffset) }
    }

    // Enhancements
    @Published var skipAds: Bool {
        didSet { defaults.set(skipAds, forKey: Keys.skipAds) }
    }
    @Published var dismissStillListening: Bool {
        didSet { defaults.set(dismissStillListening, forKey: Keys.dismissStillListening) }
    }
    @Published var polishDarkUI: Bool {
        didSet { defaults.set(polishDarkUI, forKey: Keys.polishDarkUI) }
    }
    @Published var hideUpgradesAndPromo: Bool {
        didSet { defaults.set(hideUpgradesAndPromo, forKey: Keys.hideUpgradesAndPromo) }
    }

    // Proxy
    @Published var proxyMode: ProxyMode {
        didSet { defaults.set(proxyMode.rawValue, forKey: Keys.proxyMode) }
    }
    @Published var proxyHost: String {
        didSet { defaults.set(proxyHost, forKey: Keys.proxyHost) }
    }
    @Published var proxyPort: String {
        didSet { defaults.set(proxyPort, forKey: Keys.proxyPort) }
    }
    @Published var proxyUsername: String {
        didSet { defaults.set(proxyUsername, forKey: Keys.proxyUsername) }
    }
    @Published var proxyPassword: String {
        didSet { defaults.set(proxyPassword, forKey: Keys.proxyPassword) }
    }

    private enum Keys {
        static let appTheme = "appTheme"
        static let yesPlayThemeEnabled = "yesPlayThemeEnabled"
        static let dynamicArtworkColor = "dynamicArtworkColor"
        static let sidebarCollapsed = "sidebarCollapsed"
        static let keepPlayingOnClose = "keepPlayingOnClose"
        static let miniPlayerAlwaysOnTop = "miniPlayerAlwaysOnTop"
        static let mainWindowAlwaysOnTop = "mainWindowAlwaysOnTop"
        static let globalHotkeysEnabled = "globalHotkeysEnabled"
        static let showDesktopLyrics = "showDesktopLyrics"
        static let lyricsLocked = "lyricsLocked"
        static let lyricsFontSize = "lyricsFontSize"
        static let lyricsShowSecondaryLine = "lyricsShowSecondaryLine"
        static let lyricsTimeOffset = "lyricsTimeOffset"
        static let skipAds = "skipAds"
        static let dismissStillListening = "dismissStillListening"
        static let polishDarkUI = "polishDarkUI"
        static let hideUpgradesAndPromo = "hideUpgradesAndPromo"
        static let proxyMode = "proxyMode"
        static let proxyHost = "proxyHost"
        static let proxyPort = "proxyPort"
        static let proxyUsername = "proxyUsername"
        static let proxyPassword = "proxyPassword"
    }

    init() {
        defaults.register(defaults: [
            Keys.appTheme: AppTheme.lightGlass.rawValue,
            Keys.yesPlayThemeEnabled: true,
            Keys.dynamicArtworkColor: true,
            Keys.sidebarCollapsed: false,
            Keys.keepPlayingOnClose: true,
            Keys.miniPlayerAlwaysOnTop: true,
            Keys.mainWindowAlwaysOnTop: false,
            Keys.globalHotkeysEnabled: true,
            Keys.showDesktopLyrics: false,
            Keys.lyricsLocked: false,
            Keys.lyricsFontSize: 24.0,
            Keys.lyricsShowSecondaryLine: true,
            Keys.lyricsTimeOffset: 0.0,
            Keys.skipAds: true,
            Keys.dismissStillListening: true,
            Keys.polishDarkUI: true,
            Keys.hideUpgradesAndPromo: true,
            Keys.proxyMode: ProxyMode.system.rawValue,
            Keys.proxyHost: "127.0.0.1",
            Keys.proxyPort: "7890",
            Keys.proxyUsername: "",
            Keys.proxyPassword: ""
        ])

        self.appTheme = AppTheme(rawValue: defaults.string(forKey: Keys.appTheme) ?? AppTheme.lightGlass.rawValue) ?? .lightGlass
        self.yesPlayThemeEnabled = defaults.bool(forKey: Keys.yesPlayThemeEnabled)
        self.dynamicArtworkColor = defaults.bool(forKey: Keys.dynamicArtworkColor)
        self.sidebarCollapsed = defaults.bool(forKey: Keys.sidebarCollapsed)
        self.keepPlayingOnClose = defaults.bool(forKey: Keys.keepPlayingOnClose)
        self.miniPlayerAlwaysOnTop = defaults.bool(forKey: Keys.miniPlayerAlwaysOnTop)
        self.mainWindowAlwaysOnTop = defaults.bool(forKey: Keys.mainWindowAlwaysOnTop)
        self.globalHotkeysEnabled = defaults.bool(forKey: Keys.globalHotkeysEnabled)
        self.showDesktopLyrics = defaults.bool(forKey: Keys.showDesktopLyrics)
        self.lyricsLocked = defaults.bool(forKey: Keys.lyricsLocked)
        self.lyricsFontSize = defaults.double(forKey: Keys.lyricsFontSize)
        self.lyricsShowSecondaryLine = defaults.bool(forKey: Keys.lyricsShowSecondaryLine)
        self.lyricsTimeOffset = defaults.double(forKey: Keys.lyricsTimeOffset)
        self.skipAds = defaults.bool(forKey: Keys.skipAds)
        self.dismissStillListening = defaults.bool(forKey: Keys.dismissStillListening)
        self.polishDarkUI = defaults.bool(forKey: Keys.polishDarkUI)
        self.hideUpgradesAndPromo = defaults.bool(forKey: Keys.hideUpgradesAndPromo)
        self.proxyMode = ProxyMode(rawValue: defaults.string(forKey: Keys.proxyMode) ?? "system") ?? .system
        self.proxyHost = defaults.string(forKey: Keys.proxyHost) ?? "127.0.0.1"
        self.proxyPort = defaults.string(forKey: Keys.proxyPort) ?? "7890"
        self.proxyUsername = defaults.string(forKey: Keys.proxyUsername) ?? ""
        self.proxyPassword = defaults.string(forKey: Keys.proxyPassword) ?? ""
    }

    var parsedProxyPort: UInt16? {
        guard let value = UInt16(proxyPort.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else {
            return nil
        }
        return value
    }

    var proxyFingerprint: String {
        "\(proxyMode.rawValue)|\(proxyHost)|\(proxyPort)|\(proxyUsername)|\(proxyPassword.hashValue)"
    }

    func enhancementJSON(accentHex: String, secondaryHex: String) -> [String: Any] {
        [
            "skipAds": skipAds,
            "dismissStillListening": dismissStillListening,
            "polishDarkUI": polishDarkUI,
            "hideUpgradesAndPromo": hideUpgradesAndPromo,
            "yesPlayTheme": yesPlayThemeEnabled,
            "dynamicColor": dynamicArtworkColor,
            "themeMode": appTheme.rawValue,
            "accentHex": accentHex,
            "secondaryHex": secondaryHex
        ]
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    let settings = AppSettings()

    @Published var track = TrackInfo()
    @Published var artworkImage: NSImage?
    @Published var palette: DynamicPalette = .defaultPalette
    @Published var isLoadingPage = true
    @Published var isNavigating = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var loadErrorMessage: String?
    @Published var isMiniPlayerVisible = false
    @Published var isImmersiveLyricsOpen = false
    @Published var isSettingsOpen = false
    @Published var isQueueDrawerOpen = false
    @Published var activeSection: SidebarSection = .home
    @Published var activeRoutePath: String = "/"
    @Published var activeBrowseId: String = "FEmusic_home"

    // Account & synced playlists from YouTube Music guide
    @Published var isSignedIn = false
    @Published var userAvatarImage: NSImage?
    @Published var userAccountName: String = ""
    @Published var userPlaylists: [UserPlaylist] = []

    // Lyrics
    @Published var syncedLyrics: [LyricLine] = []
    @Published var plainLyrics: [String] = []
    @Published var currentLyricIndex: Int? = nil
    @Published var lyricsSourceLabel: String = ""
    @Published var isFetchingLyrics = false
    @Published var inPageLyricsText: String = ""

    private var loadedArtworkURL: String = ""
    private var loadedAvatarURL: String = ""
    private var artworkTask: Task<Void, Never>?
    private var avatarTask: Task<Void, Never>?

    private init() {}

    var activePalette: DynamicPalette {
        settings.dynamicArtworkColor ? palette : .defaultPalette
    }

    /// Single source of truth for sidebar highlight — guarantees at most ONE item is ever selected.
    var selectedSidebarItem: SidebarSelection {
        guard !isImmersiveLyricsOpen && !isSettingsOpen else { return .none }
        let resolvedBid = SidebarSection.canonicalBrowseId(
            path: activeRoutePath,
            search: "",
            browseId: activeBrowseId
        )
        if !resolvedBid.isEmpty,
           let matched = userPlaylists.first(where: { $0.browseId.caseInsensitiveCompare(resolvedBid) == .orderedSame }) {
            return .playlist(matched.browseId)
        }
        switch activeSection {
        case .home:
            return .home
        case .explore, .charts, .moods:
            return .explore
        case .library, .playlists:
            return .library
        case .history:
            return .history
        default:
            return .none
        }
    }

    /// Atomically updates route path, canonical browseId, and section so stale playlist IDs never linger.
    func applyRoute(path: String, search: String = "", browseId: String = "") {
        let normalizedPath = path.isEmpty ? "/" : (path.hasPrefix("/") ? path : "/\(path)")
        let combined = search.isEmpty ? normalizedPath : "\(normalizedPath)\(search)"
        let canonical = SidebarSection.canonicalBrowseId(path: normalizedPath, search: search, browseId: browseId)
        activeRoutePath = combined
        activeBrowseId = canonical
        activeSection = SidebarSection.from(path: normalizedPath, search: search, browseId: canonical)
    }

    func applyRoute(url: URL?) {
        guard let url else {
            applyRoute(path: "/", search: "", browseId: "FEmusic_home")
            return
        }
        let search = url.query.map { "?\($0)" } ?? ""
        applyRoute(path: url.path, search: search, browseId: "")
    }

    func updateArtworkIfNeeded(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != loadedArtworkURL else { return }

        if trimmed.isEmpty {
            loadedArtworkURL = ""
            artworkTask?.cancel()
            artworkImage = nil
            palette = .defaultPalette
            return
        }
        loadedArtworkURL = trimmed

        let hiRes = trimmed
            .replacingOccurrences(of: "w60-h60", with: "w720-h720")
            .replacingOccurrences(of: "w120-h120", with: "w720-h720")
            .replacingOccurrences(of: "w226-h226", with: "w720-h720")
            .replacingOccurrences(of: "w544-h544", with: "w720-h720")
            .replacingOccurrences(of: "=s60-", with: "=s720-")
            .replacingOccurrences(of: "=s120-", with: "=s720-")

        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let self else { return }
            let session = ProxyHelper.sharedSession(for: self.settings)
            for candidate in [hiRes, trimmed] {
                guard let url = URL(string: candidate) else { continue }
                do {
                    let (data, response) = try await session.data(from: url)
                    if Task.isCancelled { return }
                    if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                       let image = NSImage(data: data) {
                        let extracted = ColorExtractor.extractPalette(from: image)
                        self.artworkImage = image
                        self.palette = extracted
                        return
                    }
                } catch {
                    continue
                }
            }
        }
    }

    func updateAvatarIfNeeded(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != loadedAvatarURL else { return }

        if trimmed.isEmpty {
            loadedAvatarURL = ""
            avatarTask?.cancel()
            userAvatarImage = nil
            return
        }
        loadedAvatarURL = trimmed

        avatarTask?.cancel()
        avatarTask = Task { [weak self] in
            guard let self else { return }
            guard let url = URL(string: trimmed) else { return }
            let session = ProxyHelper.sharedSession(for: self.settings)
            if let (data, response) = try? await session.data(from: url),
               !Task.isCancelled,
               let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let image = NSImage(data: data) {
                self.userAvatarImage = image
            }
        }
    }

    var currentPrimaryLyricText: String {
        if let idx = currentLyricIndex, syncedLyrics.indices.contains(idx) {
            return syncedLyrics[idx].text
        }
        if !plainLyrics.isEmpty {
            return plainLyrics.first ?? ""
        }
        if !track.hasTrack {
            return "YouTube Music · 等待播放"
        }
        if isFetchingLyrics {
            return "正在搜索歌词…"
        }
        return "\(track.title) — \(track.artist)"
    }

    var currentSecondaryLyricText: String? {
        if let idx = currentLyricIndex, syncedLyrics.indices.contains(idx) {
            if let trans = syncedLyrics[idx].translation, !trans.isEmpty {
                return trans
            }
            if syncedLyrics.indices.contains(idx + 1) {
                return syncedLyrics[idx + 1].text
            }
            return nil
        }
        if plainLyrics.count > 1 {
            return plainLyrics[1]
        }
        return nil
    }
}
