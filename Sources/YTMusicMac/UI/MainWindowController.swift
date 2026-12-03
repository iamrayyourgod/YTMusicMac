import AppKit
import Combine
import SwiftUI
import WebKit

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableNSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.zoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}

struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct MainContentView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settings: AppSettings
    let webView: WKWebView
    let onBack: () -> Void
    let onForward: () -> Void
    let onReload: () -> Void
    let onNavigate: (String, String) -> Void
    let onPrefetch: (String) -> Void
    let onSearch: (String) -> Void
    let onSignIn: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onPrevious: () -> Void
    let onSeek: (Double) -> Void
    let onSetVolume: (Double) -> Void
    let onToggleMute: () -> Void
    let onToggleLike: () -> Void
    let onToggleDislike: () -> Void
    let onToggleShuffle: () -> Void
    let onCycleRepeat: () -> Void
    let onToggleQueue: () -> Void
    let onToggleMiniPlayer: () -> Void
    let onToggleDesktopLyrics: () -> Void
    let onRefetchLyrics: () -> Void
    let onApplyProxy: () -> Void
    let onClearCache: () -> Void
    let onSignOutAndClearAll: () -> Void
    let onToggleSettings: () -> Void

    @LocalState private var searchText: String = ""
    @LocalState private var isDraggingSeek = false
    @LocalState private var dragProgress: Double = 0
    @LocalState private var isProgressHovered = false
    @LocalState private var localVolume: Double = 100
    @LocalState private var isEditingVolume = false
    @LocalState private var isArtworkHovered = false

    private var palette: DynamicPalette {
        appState.activePalette
    }

    private var themeUI: ThemeUI {
        settings.appTheme.ui
    }

    private var displayedProgress: Double {
        isDraggingSeek ? dragProgress : appState.track.progress
    }

    var body: some View {
        ZStack {
            // Luminous adaptive backdrop extending edge-to-edge behind macOS traffic lights
            ZStack {
                themeUI.canvasColor
                if settings.appTheme == .lightGlass {
                    RadialGradient(
                        colors: [palette.primary.opacity(0.14), .clear],
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: 560
                    )
                    RadialGradient(
                        colors: [palette.secondary.opacity(0.14), .clear],
                        center: .topTrailing,
                        startRadius: 20,
                        endRadius: 560
                    )
                } else if settings.appTheme == .auroraDark {
                    RadialGradient(
                        colors: [palette.primary.opacity(0.28), .clear],
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: 620
                    )
                    RadialGradient(
                        colors: [palette.secondary.opacity(0.24), .clear],
                        center: .topTrailing,
                        startRadius: 20,
                        endRadius: 620
                    )
                }
            }
            .ignoresSafeArea()

            HStack(spacing: 0) {
                // Left column: Clean macOS traffic-light header above Floating Liquid Glass Sidebar
                if settings.yesPlayThemeEnabled && !settings.sidebarCollapsed {
                    VStack(spacing: 0) {
                        // Pure minimal draggable header beside macOS traffic lights (no brand logo/trademark)
                        WindowDragArea()
                            .frame(height: 36)

                        floatingSidebarView
                            .padding(.leading, 10)
                            .padding(.bottom, 10)
                            .padding(.top, 2)
                    }
                    .frame(width: 224)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                // Full-bleed luminous WebView stage (seamless theme canvas across every single page)
                ZStack {
                    themeUI.canvasColor
                    WebViewHost(webView: webView)

                    if appState.isSettingsOpen {
                        InAppSettingsView(
                            appState: appState,
                            settings: settings,
                            onApplyProxy: onApplyProxy,
                            onClearCache: onClearCache,
                            onSignOutAndClearAll: onSignOutAndClearAll,
                            onRefetchLyrics: onRefetchLyrics,
                            onClose: {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    appState.isSettingsOpen = false
                                }
                            }
                        )
                        .transition(.opacity)
                    } else if let errorMsg = appState.loadErrorMessage {
                        errorOverlayView(errorMsg)
                    }

                    // Floating Liquid Glass Top Toolbar & Floating Liquid Glass Bottom Player Dock
                    VStack(spacing: 0) {
                        if appState.isNavigating || appState.isLoadingPage {
                            SpotifyLoadingBar(accent: palette.primary)
                                .frame(height: 2)
                                .transition(.opacity)
                        }
                        floatingTopBarView
                        Spacer(minLength: 0)
                        if settings.yesPlayThemeEnabled {
                            floatingBottomPlayerDock
                                .padding(.horizontal, 16)
                                .padding(.bottom, 14)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: settings.sidebarCollapsed)
            .animation(.easeInOut(duration: 0.24), value: settings.yesPlayThemeEnabled)

            // Full-Window Immersive Lyrics & Now Playing Overlay
            if appState.isImmersiveLyricsOpen {
                ImmersiveLyricsView(
                    appState: appState,
                    settings: settings,
                    onPlayPause: onPlayPause,
                    onNext: onNext,
                    onPrevious: onPrevious,
                    onSeek: onSeek,
                    onSetVolume: onSetVolume,
                    onToggleMute: onToggleMute,
                    onToggleLike: onToggleLike,
                    onToggleDislike: onToggleDislike,
                    onToggleShuffle: onToggleShuffle,
                    onCycleRepeat: onCycleRepeat,
                    onToggleMiniPlayer: onToggleMiniPlayer,
                    onToggleDesktopLyrics: onToggleDesktopLyrics,
                    onRefetchLyrics: onRefetchLyrics,
                    onDismiss: {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                            appState.isImmersiveLyricsOpen = false
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(20)
            }
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.38, dampingFraction: 0.88), value: appState.isImmersiveLyricsOpen)
        .preferredColorScheme(settings.appTheme.colorScheme)
    }

    // MARK: - Floating Liquid Glass Sidebar (macOS 26/27 Tahoe style)

    private var floatingSidebarView: some View {
        let selectedItem = appState.selectedSidebarItem

        return VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    SidebarGroup(title: "浏览", themeUI: themeUI) {
                        SidebarNavItem(
                            title: "首页推荐",
                            icon: "house.fill",
                            isActive: selectedItem == .home,
                            accent: palette.primary,
                            themeUI: themeUI,
                            onHoverPrefetch: { onPrefetch("FEmusic_home") }
                        ) { onNavigate("/", "FEmusic_home") }

                        SidebarNavItem(
                            title: "探索发现",
                            icon: "safari.fill",
                            isActive: selectedItem == .explore,
                            accent: palette.primary,
                            themeUI: themeUI,
                            onHoverPrefetch: { onPrefetch("FEmusic_explore") }
                        ) { onNavigate("/explore", "FEmusic_explore") }

                        SidebarNavItem(
                            title: "音乐库",
                            icon: "square.stack.fill",
                            isActive: selectedItem == .library,
                            accent: palette.primary,
                            themeUI: themeUI,
                            onHoverPrefetch: { onPrefetch("FEmusic_library_landing") }
                        ) { onNavigate("/library", "FEmusic_library_landing") }

                        SidebarNavItem(
                            title: "播放历史",
                            icon: "clock.arrow.circlepath",
                            isActive: selectedItem == .history,
                            accent: palette.primary,
                            themeUI: themeUI,
                            onHoverPrefetch: { onPrefetch("FEmusic_history") }
                        ) { onNavigate("/history", "FEmusic_history") }
                    }

                    if !appState.userPlaylists.isEmpty {
                        SidebarGroup(title: "我的歌单", themeUI: themeUI) {
                            ForEach(appState.userPlaylists) { pl in
                                SidebarNavItem(
                                    title: pl.title,
                                    icon: pl.browseId == "VLLM" ? "heart.fill" : "music.note.list",
                                    isActive: selectedItem == .playlist(pl.browseId),
                                    accent: palette.primary,
                                    themeUI: themeUI,
                                    onHoverPrefetch: { onPrefetch(pl.browseId) }
                                ) { onNavigate(pl.path, pl.browseId) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }

            Spacer(minLength: 4)

            // Account / Login footer
            Divider().overlay(themeUI.dividerColor)

            HStack(spacing: 10) {
                if appState.isSignedIn {
                    if let avatar = appState.userAvatarImage {
                        Image(nsImage: avatar)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 28, height: 28)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(themeUI.cardBorder, lineWidth: 1))
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(themeUI.iconColor)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(appState.userAccountName.isEmpty ? "Google 已登录" : appState.userAccountName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(themeUI.primaryText)
                            .lineLimit(1)
                        Text("云端歌单已同步")
                            .font(.system(size: 11))
                            .foregroundColor(themeUI.secondaryText)
                    }
                    Spacer(minLength: 0)
                } else {
                    Button(action: onSignIn) {
                        HStack(spacing: 7) {
                            Image(systemName: "person.badge.key.fill")
                                .font(.system(size: 13))
                            Text("登录 Google 账号")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(palette.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("登录以同步收藏歌单与推荐算法")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .liquidGlass(
            in: RoundedRectangle(cornerRadius: 18, style: .continuous),
            tint: themeUI.isLight
                ? Color.white.opacity(0.35)
                : (settings.dynamicArtworkColor ? palette.primary.opacity(0.08) : nil)
        )
        .shadow(color: themeUI.shadowColor, radius: 14, y: 4)
    }

    // MARK: - Floating Liquid Glass Top Toolbar (Hovering over full-bleed content, drag areas strictly in empty gaps)

    private var floatingTopBarView: some View {
        LiquidGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                if !settings.yesPlayThemeEnabled || settings.sidebarCollapsed {
                    Spacer().frame(width: 72)
                }

                // Left Navigation Glass Capsule
                HStack(spacing: 2) {
                    if settings.yesPlayThemeEnabled {
                        TitleBarIconButton(
                            systemName: "sidebar.left",
                            help: settings.sidebarCollapsed ? "展开侧边栏 (⌥⌘S)" : "收起侧边栏 (⌥⌘S)",
                            isActive: !settings.sidebarCollapsed,
                            accent: palette.primary,
                            themeUI: themeUI
                        ) {
                            settings.sidebarCollapsed.toggle()
                        }
                    }

                    TitleBarIconButton(systemName: "chevron.left", help: "返回上一页", disabled: !appState.canGoBack, accent: palette.primary, themeUI: themeUI, action: onBack)
                    TitleBarIconButton(systemName: "chevron.right", help: "前进", disabled: !appState.canGoForward, accent: palette.primary, themeUI: themeUI, action: onForward)

                    if !settings.yesPlayThemeEnabled {
                        TitleBarIconButton(systemName: "house", help: "主页", accent: palette.primary, themeUI: themeUI) {
                            onNavigate("/", "FEmusic_home")
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .liquidGlass(in: Capsule(), tint: themeUI.isLight ? Color.white.opacity(0.45) : nil, interactive: true)

                WindowDragArea()
                    .frame(minWidth: 8, maxWidth: .infinity, maxHeight: .infinity)

                // Centered Liquid Glass Search Capsule
                if settings.yesPlayThemeEnabled {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(themeUI.secondaryText)

                        TextField("搜索歌曲、歌手、专辑或歌单…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundColor(themeUI.primaryText)
                            .onSubmit {
                                onSearch(searchText)
                            }

                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(themeUI.secondaryText)
                            }
                            .buttonStyle(.plain)
                        } else if appState.isLoadingPage {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.75)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 340)
                    .liquidGlass(in: Capsule(), tint: themeUI.isLight ? Color.white.opacity(0.50) : nil, interactive: true)
                } else if appState.track.hasTrack {
                    HStack(spacing: 6) {
                        Image(systemName: appState.track.isPlaying ? "waveform" : "music.note")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(palette.primary)
                        Text(appState.track.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(themeUI.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .liquidGlass(in: Capsule(), tint: themeUI.isLight ? Color.white.opacity(0.45) : nil)
                    .allowsHitTesting(false)
                }

                WindowDragArea()
                    .frame(minWidth: 8, maxWidth: .infinity, maxHeight: .infinity)

                // Right Desktop Controls Glass Capsule (with 1-click Theme Switcher!)
                HStack(spacing: 2) {
                    TitleBarIconButton(
                        systemName: settings.appTheme.iconName,
                        help: "当前主题：\(settings.appTheme.displayName)（点击切换至\(settings.appTheme.nextTheme.displayName)）",
                        isActive: false,
                        accent: palette.primary,
                        themeUI: themeUI
                    ) {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            settings.appTheme = settings.appTheme.nextTheme
                        }
                    }
                    TitleBarIconButton(
                        systemName: "pip",
                        help: "迷你悬浮播放器 (⌥⌘M)",
                        isActive: appState.isMiniPlayerVisible,
                        accent: palette.primary,
                        themeUI: themeUI,
                        action: onToggleMiniPlayer
                    )
                    TitleBarIconButton(
                        systemName: "quote.bubble",
                        help: "桌面悬浮歌词 (⌥⌘L)",
                        isActive: settings.showDesktopLyrics,
                        accent: palette.primary,
                        themeUI: themeUI,
                        action: onToggleDesktopLyrics
                    )
                    TitleBarIconButton(
                        systemName: settings.mainWindowAlwaysOnTop ? "pin.fill" : "pin",
                        help: "主窗口置顶",
                        isActive: settings.mainWindowAlwaysOnTop,
                        accent: palette.primary,
                        themeUI: themeUI
                    ) {
                        settings.mainWindowAlwaysOnTop.toggle()
                    }
                    TitleBarIconButton(
                        systemName: "gearshape",
                        help: "偏好设置 (⌘,)",
                        isActive: appState.isSettingsOpen,
                        accent: palette.primary,
                        themeUI: themeUI,
                        action: onToggleSettings
                    )
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .liquidGlass(in: Capsule(), tint: themeUI.isLight ? Color.white.opacity(0.45) : nil, interactive: true)
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 54)
    }

    // MARK: - Floating Liquid Glass Bottom Player Dock (Apple Music macOS Tahoe style)

    private var floatingBottomPlayerDock: some View {
        VStack(spacing: 0) {
            // Interactive progress scrubber seamlessly integrated along top edge of the glass dock
            GeometryReader { geo in
                let barH: CGFloat = (isProgressHovered || isDraggingSeek) ? 5 : 2.5
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(themeUI.scrubberTrack)
                        .frame(height: barH)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [palette.primary, themeUI.isLight ? palette.secondary : .white.opacity(0.92)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(0, geo.size.width * displayedProgress), height: barH)

                    if isProgressHovered || isDraggingSeek {
                        Circle()
                            .fill(themeUI.isLight ? palette.primary : Color.white)
                            .frame(width: 11, height: 11)
                            .shadow(color: palette.primary.opacity(0.6), radius: 5)
                            .offset(x: max(0, min(geo.size.width - 11, geo.size.width * displayedProgress - 5.5)))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDraggingSeek = true
                            dragProgress = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                        }
                        .onEnded { value in
                            let ratio = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            isDraggingSeek = false
                            if appState.track.duration > 0 {
                                onSeek(ratio * appState.track.duration)
                            }
                        }
                )
            }
            .frame(height: 11)
            .padding(.horizontal, 20)
            .padding(.top, 5)
            .onHover { isProgressHovered = $0 }

            HStack(spacing: 14) {
                // Left: Artwork (click -> Immersive Lyrics) + Song Meta + Heart
                HStack(spacing: 12) {
                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                            appState.isImmersiveLyricsOpen.toggle()
                        }
                    } label: {
                        ZStack {
                            if let art = appState.artworkImage {
                                Image(nsImage: art)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                LinearGradient(
                                    colors: [palette.primary.opacity(0.88), palette.secondary.opacity(0.76)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                Image(systemName: "music.note")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.95))
                            }

                            if isArtworkHovered {
                                Color.black.opacity(0.42)
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                            }
                        }
                        .frame(width: 46, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(themeUI.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: palette.primary.opacity(0.26), radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                    .help("展开沉浸播放与滚动歌词 (⇧⌘I)")
                    .onHover { isArtworkHovered = $0 }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.track.hasTrack ? appState.track.title : "YouTube Music")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(themeUI.primaryText)
                            .lineLimit(1)

                        Text(appState.track.hasTrack ? (appState.track.artist.isEmpty ? "未知艺术家" : appState.track.artist) : "点击任意歌曲开始播放")
                            .font(.system(size: 12))
                            .foregroundColor(themeUI.secondaryText)
                            .lineLimit(1)
                    }

                    if appState.track.hasTrack {
                        Button(action: onToggleLike) {
                            Image(systemName: appState.track.likeStatus == .like ? "heart.fill" : "heart")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(appState.track.likeStatus == .like ? palette.primary : themeUI.secondaryText)
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                        .help("喜欢这首歌 (⇧⌘L)")
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)

                // Center: Transport Controls + Timestamps
                VStack(spacing: 2) {
                    HStack(spacing: 14) {
                        DockIconButton(
                            icon: "shuffle",
                            isActive: appState.track.isShuffled,
                            accent: palette.primary,
                            themeUI: themeUI,
                            help: "随机播放",
                            action: onToggleShuffle
                        )

                        Button(action: onPrevious) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 16))
                                .foregroundColor(themeUI.primaryText)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .help("上一首 (⌥⌘←)")

                        Button(action: onPlayPause) {
                            Image(systemName: appState.track.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(themeUI.isLight ? .white : .black)
                                .frame(width: 38, height: 38)
                                .background(themeUI.isLight ? palette.primary : Color.white)
                                .clipShape(Circle())
                                .shadow(color: palette.primary.opacity(0.36), radius: 8, y: 2)
                        }
                        .buttonStyle(.plain)
                        .help("播放 / 暂停 (⌥⌘P)")

                        Button(action: onNext) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 16))
                                .foregroundColor(themeUI.primaryText)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .help("下一首 (⌥⌘→)")

                        DockIconButton(
                            icon: appState.track.repeatMode == .one ? "repeat.1" : "repeat",
                            isActive: appState.track.repeatMode != .off,
                            accent: palette.primary,
                            themeUI: themeUI,
                            help: "切换循环模式",
                            action: onCycleRepeat
                        )
                    }

                    Text("\(TrackInfo.formatTime(isDraggingSeek ? dragProgress * appState.track.duration : appState.track.currentTime))  /  \(TrackInfo.formatTime(appState.track.duration))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(themeUI.tertiaryText)
                }
                .frame(width: 236)

                // Right: Immersive Lyrics, Queue/MV, Desktop Lyrics, Volume
                HStack(spacing: 7) {
                    Spacer(minLength: 0)

                    DockIconButton(
                        icon: "music.mic",
                        isActive: appState.isImmersiveLyricsOpen,
                        accent: palette.primary,
                        themeUI: themeUI,
                        help: "沉浸滚动歌词页 (⇧⌘I)"
                    ) {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                            appState.isImmersiveLyricsOpen.toggle()
                        }
                    }

                    DockIconButton(
                        icon: "list.bullet",
                        isActive: appState.isQueueDrawerOpen,
                        accent: palette.primary,
                        themeUI: themeUI,
                        help: "待播队列与 MV 视频 (⇧⌘U)",
                        action: onToggleQueue
                    )

                    DockIconButton(
                        icon: "captions.bubble",
                        isActive: settings.showDesktopLyrics,
                        accent: palette.primary,
                        themeUI: themeUI,
                        help: "桌面悬浮歌词 (⌥⌘L)",
                        action: onToggleDesktopLyrics
                    )

                    Button(action: onToggleMute) {
                        Image(systemName: appState.track.isMuted || appState.track.volume == 0 ? "speaker.slash.fill" : (appState.track.volume < 50 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"))
                            .font(.system(size: 12.5))
                            .foregroundColor(themeUI.iconColor)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("静音 (⇧⌘M)")

                    Slider(
                        value: Binding(
                            get: { isEditingVolume ? localVolume : (appState.track.isMuted ? 0 : appState.track.volume) },
                            set: { val in
                                localVolume = val
                                onSetVolume(val)
                            }
                        ),
                        in: 0...100,
                        onEditingChanged: { isEditingVolume = $0 }
                    )
                    .tint(palette.primary)
                    .frame(width: 82)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .liquidGlass(
            in: RoundedRectangle(cornerRadius: 24, style: .continuous),
            tint: themeUI.isLight
                ? Color.white.opacity(0.55)
                : (settings.dynamicArtworkColor ? palette.primary.opacity(0.10) : nil),
            interactive: true
        )
        .shadow(color: themeUI.shadowColor, radius: 22, y: 10)
    }

    private func errorOverlayView(_ errorMsg: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(palette.primary)

            Text("无法连接到 YouTube Music")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(themeUI.primaryText)

            Text(errorMsg)
                .font(.system(size: 13))
                .foregroundColor(themeUI.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 12) {
                Button(action: onReload) {
                    Label("重新加载", systemImage: "arrow.clockwise")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)

                Button(action: onToggleSettings) {
                    Label("检查代理设置", systemImage: "network")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(32)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), tint: themeUI.isLight ? Color.white.opacity(0.65) : nil)
        .shadow(color: themeUI.shadowColor, radius: 26)
    }
}

private struct SidebarGroup<Content: View>: View {
    let title: String
    let themeUI: ThemeUI
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(themeUI.tertiaryText)
                .padding(.horizontal, 10)
                .padding(.bottom, 3)
            content
        }
    }
}

private struct SpotifyLoadingBar: View {
    let accent: Color
    @LocalState private var phase: CGFloat = -0.35

    var body: some View {
        GeometryReader { geo in
            let segWidth = max(120, geo.size.width * 0.34)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, accent, .white.opacity(0.9), accent, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: segWidth, height: 2)
                .offset(x: phase * (geo.size.width + segWidth) - segWidth)
                .onAppear {
                    withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                        phase = 1.0
                    }
                }
        }
        .clipped()
    }
}

private struct SidebarNavItem: View {
    let title: String
    let icon: String
    let isActive: Bool
    let accent: Color
    let themeUI: ThemeUI
    var onHoverPrefetch: (() -> Void)? = nil
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isActive ? accent : (hovered ? themeUI.primaryText : themeUI.iconColor))
                    .frame(width: 18)

                Text(title)
                    .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                    .foregroundColor(isActive ? (themeUI.isLight ? accent : .white) : (hovered ? themeUI.primaryText : themeUI.primaryText.opacity(0.86)))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? accent.opacity(themeUI.isLight ? 0.14 : 0.22) : (hovered ? themeUI.hoverFill : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isActive ? accent.opacity(themeUI.isLight ? 0.28 : 0.38) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { entering in
            hovered = entering
            if entering {
                onHoverPrefetch?()
            }
        }
    }
}

private struct DockIconButton: View {
    let icon: String
    let isActive: Bool
    let accent: Color
    let themeUI: ThemeUI
    let help: String
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(isActive ? accent : (hovered ? themeUI.primaryText : themeUI.iconColor))
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(isActive ? accent.opacity(themeUI.isLight ? 0.14 : 0.20) : (hovered ? themeUI.hoverFill : Color.clear))
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovered = $0 }
    }
}

private struct TitleBarIconButton: View {
    let systemName: String
    let help: String
    var disabled: Bool = false
    var isActive: Bool = false
    var accent: Color = Color(red: 1.0, green: 0.26, blue: 0.28)
    let themeUI: ThemeUI
    let action: () -> Void

    @LocalState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(
                    disabled ? themeUI.disabledIconColor :
                    isActive ? accent :
                    (isHovered ? themeUI.primaryText : themeUI.iconColor)
                )
                .frame(width: 28, height: 26)
                .background(
                    Circle()
                        .fill(isActive ? accent.opacity(themeUI.isLight ? 0.14 : 0.20) : (isHovered && !disabled ? themeUI.hoverFill : Color.clear))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .onHover { isHovered = $0 }
    }
}

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let appState: AppState
    private let webController: WebViewController
    private var cancellables = Set<AnyCancellable>()
    private var keyMonitor: Any?

    init(
        appState: AppState,
        webController: WebViewController,
        lyricsManager: LyricsManager,
        onToggleMiniPlayer: @escaping () -> Void,
        onToggleLyrics: @escaping () -> Void
    ) {
        self.appState = appState
        self.webController = webController

        let rect = NSRect(x: 0, y: 0, width: 1280, height: 830)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "YouTube Music"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.appearance = appState.settings.appTheme.nsAppearance
        window.backgroundColor = appState.settings.appTheme.ui.canvasNSColor
        window.isOpaque = true
        window.minSize = NSSize(width: 900, height: 600)
        window.setFrameAutosaveName("YTMusicMainWindowFrame")

        let rootView = MainContentView(
            appState: appState,
            settings: appState.settings,
            webView: webController.webView,
            onBack: { [weak webController] in webController?.goBack() },
            onForward: { [weak webController] in webController?.goForward() },
            onReload: { [weak webController] in webController?.reload() },
            onNavigate: { [weak webController] path, browseId in webController?.navigate(toPath: path, browseId: browseId) },
            onPrefetch: { [weak webController] browseId in webController?.prefetch(browseId: browseId) },
            onSearch: { [weak webController, weak window] query in
                webController?.search(query: query)
                if let wv = webController?.webView {
                    window?.makeFirstResponder(wv)
                }
            },
            onSignIn: { [weak webController] in webController?.signIn() },
            onPlayPause: { [weak webController] in webController?.playPause() },
            onNext: { [weak webController] in webController?.nextTrack() },
            onPrevious: { [weak webController] in webController?.previousTrack() },
            onSeek: { [weak webController] sec in webController?.seek(to: sec) },
            onSetVolume: { [weak webController] vol in webController?.setVolume(vol) },
            onToggleMute: { [weak webController] in webController?.toggleMute() },
            onToggleLike: { [weak webController] in webController?.toggleLike() },
            onToggleDislike: { [weak webController] in webController?.toggleDislike() },
            onToggleShuffle: { [weak webController] in webController?.toggleShuffle() },
            onCycleRepeat: { [weak webController] in webController?.cycleRepeat() },
            onToggleQueue: { [weak webController] in webController?.toggleQueuePage() },
            onToggleMiniPlayer: onToggleMiniPlayer,
            onToggleDesktopLyrics: onToggleLyrics,
            onRefetchLyrics: { [weak lyricsManager] in lyricsManager?.refetchCurrentTrack() },
            onApplyProxy: { [weak webController] in webController?.applyProxyAndReload() },
            onClearCache: { [weak webController] in webController?.clearCacheAndReload() },
            onSignOutAndClearAll: { [weak webController] in webController?.clearAllDataAndSignOut() },
            onToggleSettings: { [weak appState] in
                guard let appState else { return }
                appState.isImmersiveLyricsOpen = false
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.isSettingsOpen.toggle()
                }
            }
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.safeAreaRegions = []
        window.contentView = hostingView
        if !window.setFrameUsingName("YTMusicMainWindowFrame") {
            window.center()
        }

        self.window = window
        super.init()

        window.delegate = self

        appState.settings.$mainWindowAlwaysOnTop
            .receive(on: DispatchQueue.main)
            .sink { [weak self] onTop in
                self?.window.level = onTop ? .floating : .normal
            }
            .store(in: &cancellables)

        appState.settings.$appTheme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] theme in
                self?.window.appearance = theme.nsAppearance
                self?.window.backgroundColor = theme.ui.canvasNSColor
            }
            .store(in: &cancellables)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                if self.appState.isImmersiveLyricsOpen {
                    self.appState.isImmersiveLyricsOpen = false
                    return nil
                }
                if self.appState.isSettingsOpen {
                    self.appState.isSettingsOpen = false
                    return nil
                }
            }
            return event
        }
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    func showAndFocus() {
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func toggleVisibility() {
        if window.isVisible && NSApp.isActive {
            window.orderOut(nil)
        } else {
            showAndFocus()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if appState.settings.keepPlayingOnClose {
            window.orderOut(nil)
            return false
        }
        NSApp.terminate(nil)
        return true
    }
}
