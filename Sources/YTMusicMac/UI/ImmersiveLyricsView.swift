import AppKit
import SwiftUI

struct ImmersiveLyricsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settings: AppSettings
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
    let onToggleMiniPlayer: () -> Void
    let onToggleDesktopLyrics: () -> Void
    let onRefetchLyrics: () -> Void
    let onDismiss: () -> Void

    @LocalState private var isDraggingSeek = false
    @LocalState private var dragProgress: Double = 0
    @LocalState private var isProgressHovered = false
    @LocalState private var localVolume: Double = 100
    @LocalState private var isEditingVolume = false

    private var displayedProgress: Double {
        isDraggingSeek ? dragProgress : appState.track.progress
    }

    private var palette: DynamicPalette {
        appState.activePalette
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: minimal, unobstructed, strictly pinned inside visible window top edge
            LiquidGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Spacer().frame(width: 78)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(appState.track.isPlaying ? palette.primary : Color.white.opacity(0.5))
                            .frame(width: 7, height: 7)
                        Text(appState.lyricsSourceLabel.isEmpty ? "沉浸歌词" : appState.lyricsSourceLabel)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.88))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .liquidGlass(in: Capsule())

                    // Window drag handle ONLY in unobstructed empty center gap
                    WindowDragArea()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Distinct lyric timing offset control (- / offset / +)
                    HStack(spacing: 6) {
                        ImmersivePillBtn(icon: "minus", help: "歌词提前 0.5 秒") {
                            settings.lyricsTimeOffset = max(-5.0, settings.lyricsTimeOffset - 0.5)
                        }

                        Text(abs(settings.lyricsTimeOffset) >= 0.05 ? String(format: "%+.1fs", settings.lyricsTimeOffset) : "同步")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(abs(settings.lyricsTimeOffset) >= 0.05 ? palette.primary : .white.opacity(0.75))
                            .frame(minWidth: 34)
                            .onTapGesture { settings.lyricsTimeOffset = 0 }
                            .help("点击重置歌词时间偏移")

                        ImmersivePillBtn(icon: "plus", help: "歌词延后 0.5 秒") {
                            settings.lyricsTimeOffset = min(5.0, settings.lyricsTimeOffset + 0.5)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .liquidGlass(in: Capsule(), interactive: true)

                    // Distinct re-search lyrics button
                    Button(action: onRefetchLyrics) {
                        HStack(spacing: 4) {
                            Image(systemName: "text.magnifyingglass")
                                .font(.system(size: 12, weight: .semibold))
                            Text("搜词")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .liquidGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("重新匹配当前歌曲歌词")

                    HStack(spacing: 4) {
                        ImmersiveCircleBtn(
                            icon: "quote.bubble",
                            active: settings.showDesktopLyrics,
                            accent: palette.primary,
                            help: "桌面悬浮歌词 (⌥⌘L)",
                            action: onToggleDesktopLyrics
                        )
                        ImmersiveCircleBtn(
                            icon: "pip",
                            active: appState.isMiniPlayerVisible,
                            accent: palette.primary,
                            help: "迷你播放器 (⌥⌘M)",
                            action: onToggleMiniPlayer
                        )
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .liquidGlass(in: Capsule(), interactive: true)

                    Button(action: onDismiss) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .bold))
                            Text("收起")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .liquidGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("收起沉浸歌词页 (Esc)")
                }
                .padding(.trailing, 18)
            }
            .frame(height: 52)
            .padding(.top, 4)

            // Main split stage: Artwork & Controls (Left) + Razor-Sharp Scrolling Synced Lyrics (Right)
            GeometryReader { geo in
                    let artworkSide = floor(min(max(min(geo.size.width * 0.28, geo.size.height * 0.46), 210), 330))

                    HStack(spacing: max(32, floor(geo.size.width * 0.05))) {
                        // Left Column: Hero Artwork & Controls
                        VStack(spacing: 20) {
                            Spacer(minLength: 8)

                            ZStack {
                                if let art = appState.artworkImage {
                                    Image(nsImage: art)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFill()
                                } else {
                                    LinearGradient(
                                        colors: [palette.primary.opacity(0.9), palette.secondary.opacity(0.7)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    Image(systemName: "music.note")
                                        .font(.system(size: 64, weight: .light))
                                        .foregroundColor(.white.opacity(0.9))
                                }
                            }
                            .frame(width: artworkSide, height: artworkSide)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(Color.white.opacity(0.24), lineWidth: 1)
                            )
                            .shadow(color: palette.primary.opacity(appState.track.isPlaying ? 0.34 : 0.14), radius: 30, y: 14)
                            .shadow(color: .black.opacity(0.42), radius: 20, y: 12)
                            .onTapGesture(perform: onDismiss)
                            .help("点击封面也可返回主页")

                            // Title + Artist + Controls Card (whole-integer sizes for 1x & 2x crispness!)
                            VStack(spacing: 14) {
                                HStack(alignment: .center, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(appState.track.hasTrack ? appState.track.title : "等待播放音乐")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(.white)
                                            .lineLimit(2)

                                        let subtitle = [appState.track.artist, appState.track.album]
                                            .filter { !$0.isEmpty }
                                            .joined(separator: "  ·  ")
                                        Text(subtitle.isEmpty ? "在主界面任选一首歌曲开始聆听" : subtitle)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundColor(.white.opacity(0.78))
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 4)

                                    HStack(spacing: 6) {
                                        Button(action: onToggleLike) {
                                            Image(systemName: appState.track.likeStatus == .like ? "heart.fill" : "heart")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundColor(appState.track.likeStatus == .like ? palette.primary : .white.opacity(0.88))
                                                .frame(width: 32, height: 32)
                                        }
                                        .buttonStyle(.plain)
                                        .liquidGlass(in: Circle(), interactive: true)
                                        .help("喜欢这首歌")

                                        Button(action: onToggleDislike) {
                                            Image(systemName: appState.track.likeStatus == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(appState.track.likeStatus == .dislike ? .white : .white.opacity(0.75))
                                                .frame(width: 32, height: 32)
                                        }
                                        .buttonStyle(.plain)
                                        .liquidGlass(in: Circle(), interactive: true)
                                        .help("不喜欢")
                                    }
                                }

                                // Interactive progress bar
                                VStack(spacing: 5) {
                                    GeometryReader { barGeo in
                                        let h: CGFloat = (isProgressHovered || isDraggingSeek) ? 6 : 4
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.white.opacity(0.24))
                                                .frame(height: h)

                                            Capsule()
                                                .fill(Color.white)
                                                .frame(width: max(0, floor(barGeo.size.width * displayedProgress)), height: h)

                                            if isProgressHovered || isDraggingSeek {
                                                Circle()
                                                    .fill(Color.white)
                                                    .frame(width: 12, height: 12)
                                                    .shadow(color: .black.opacity(0.35), radius: 3)
                                                    .offset(x: max(0, min(barGeo.size.width - 12, floor(barGeo.size.width * displayedProgress - 6))))
                                            }
                                        }
                                        .frame(maxHeight: .infinity)
                                        .contentShape(Rectangle())
                                        .gesture(
                                            DragGesture(minimumDistance: 0)
                                                .onChanged { value in
                                                    isDraggingSeek = true
                                                    dragProgress = min(max(value.location.x / max(barGeo.size.width, 1), 0), 1)
                                                }
                                                .onEnded { value in
                                                    let ratio = min(max(value.location.x / max(barGeo.size.width, 1), 0), 1)
                                                    isDraggingSeek = false
                                                    if appState.track.duration > 0 {
                                                        onSeek(ratio * appState.track.duration)
                                                    }
                                                }
                                        )
                                    }
                                    .frame(height: 16)
                                    .onHover { isProgressHovered = $0 }

                                    HStack {
                                        Text(TrackInfo.formatTime(isDraggingSeek ? dragProgress * appState.track.duration : appState.track.currentTime))
                                        Spacer()
                                        Text(TrackInfo.formatTime(appState.track.duration))
                                    }
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.72))
                                }

                                // Primary transport controls
                                HStack(spacing: 0) {
                                    Button(action: onToggleShuffle) {
                                        Image(systemName: "shuffle")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(appState.track.isShuffled ? palette.primary : .white.opacity(0.78))
                                            .frame(width: 36, height: 36)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button(action: onPrevious) {
                                        Image(systemName: "backward.fill")
                                            .font(.system(size: 22))
                                            .foregroundColor(.white)
                                            .frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer().frame(width: 14)

                                    Button(action: onPlayPause) {
                                        Image(systemName: appState.track.isPlaying ? "pause.fill" : "play.fill")
                                            .font(.system(size: 22, weight: .bold))
                                            .foregroundColor(.black)
                                            .frame(width: 54, height: 54)
                                            .background(Color.white)
                                            .clipShape(Circle())
                                            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer().frame(width: 14)

                                    Button(action: onNext) {
                                        Image(systemName: "forward.fill")
                                            .font(.system(size: 22))
                                            .foregroundColor(.white)
                                            .frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button(action: onCycleRepeat) {
                                        Image(systemName: appState.track.repeatMode == .one ? "repeat.1" : "repeat")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(appState.track.repeatMode != .off ? palette.primary : .white.opacity(0.78))
                                            .frame(width: 36, height: 36)
                                    }
                                    .buttonStyle(.plain)
                                }

                                // Volume control
                                HStack(spacing: 10) {
                                    Button(action: onToggleMute) {
                                        Image(systemName: appState.track.isMuted || appState.track.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                            .font(.system(size: 13))
                                            .foregroundColor(.white.opacity(0.82))
                                            .frame(width: 20)
                                    }
                                    .buttonStyle(.plain)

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
                                    .tint(.white)
                                }
                            }
                            .padding(18)
                            .frame(width: max(artworkSide + 12, 296))
                            .liquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                            Spacer(minLength: 16)
                        }
                        .frame(width: max(artworkSide + 28, 324))

                        // Right Column: Crystal-Clear Scrolling Synced Lyrics (NO blur, NO fractional scale, NO offscreen mask!)
                        lyricsStageView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, max(36, floor(geo.size.width * 0.06)))
                    .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Background strictly constrained inside `.background` so scaledToFill NEVER expands layout size!
            GeometryReader { bgGeo in
                ZStack {
                    Color(red: 0.08, green: 0.08, blue: 0.11)

                    if let art = appState.artworkImage {
                        Image(nsImage: art)
                            .resizable()
                            .scaledToFill()
                            .frame(width: bgGeo.size.width, height: bgGeo.size.height)
                            .scaleEffect(1.25)
                            .blur(radius: 64)
                            .saturation(1.5)
                            .opacity(0.55)
                            .clipped()
                            .animation(.easeInOut(duration: 0.8), value: appState.track.artworkURL)
                    }

                    RadialGradient(
                        colors: [palette.primary.opacity(0.32), Color.clear],
                        center: .topLeading,
                        startRadius: 30,
                        endRadius: 680
                    )
                    .animation(.easeInOut(duration: 0.7), value: palette)

                    RadialGradient(
                        colors: [palette.secondary.opacity(0.28), Color.clear],
                        center: .bottomTrailing,
                        startRadius: 30,
                        endRadius: 700
                    )
                    .animation(.easeInOut(duration: 0.7), value: palette)

                    Color.black.opacity(0.26)
                }
                .frame(width: bgGeo.size.width, height: bgGeo.size.height)
                .clipped()
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var lyricsStageView: some View {
        if !appState.syncedLyrics.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        Spacer().frame(height: 110)

                        ForEach(Array(appState.syncedLyrics.enumerated()), id: \.element.id) { index, line in
                            SyncedLyricRow(
                                line: line,
                                isActive: appState.currentLyricIndex == index,
                                isPast: (appState.currentLyricIndex ?? -1) > index,
                                accent: palette.primary,
                                onTap: {
                                    onSeek(line.time)
                                }
                            )
                            .id(index)
                        }

                        Spacer().frame(height: 200)
                    }
                    .padding(.horizontal, 12)
                }
                .onChange(of: appState.currentLyricIndex) { _, newIdx in
                    guard let idx = newIdx else { return }
                    withAnimation(.easeInOut(duration: 0.36)) {
                        proxy.scrollTo(idx, anchor: .center)
                    }
                }
                .onAppear {
                    if let idx = appState.currentLyricIndex {
                        proxy.scrollTo(idx, anchor: .center)
                    }
                }
            }
        } else if !appState.plainLyrics.isEmpty {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Spacer().frame(height: 44)
                    ForEach(Array(appState.plainLyrics.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer().frame(height: 80)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
            }
        } else {
            VStack(spacing: 14) {
                if appState.isFetchingLyrics {
                    ProgressView()
                        .controlSize(.regular)
                    Text("正在匹配同步歌词…")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white.opacity(0.84))
                } else {
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 42, weight: .light))
                        .foregroundColor(.white.opacity(0.55))
                    Text(appState.track.hasTrack ? "暂未找到此歌曲的同步歌词" : "选择一首歌曲，享受沉浸歌词")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white.opacity(0.88))
                    if appState.track.hasTrack {
                        Button(action: onRefetchLyrics) {
                            Label("重新搜索歌词", systemImage: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.white)
                        .liquidGlass(in: Capsule(), interactive: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct SyncedLyricRow: View {
    let line: LyricLine
    let isActive: Bool
    let isPast: Bool
    let accent: Color
    let onTap: () -> Void

    @LocalState private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    // Integer-pixel crisp typography (NO blur, NO fractional scaleEffect!)
                    Text(line.text)
                        .font(.system(size: isActive ? 28 : 21, weight: isActive ? .bold : .medium))
                        .foregroundColor(isActive ? .white : .white.opacity(isHovered ? 0.90 : (isPast ? 0.44 : 0.56)))
                        .fixedSize(horizontal: false, vertical: true)

                    if let trans = line.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: isActive ? 16 : 14, weight: .regular))
                            .foregroundColor(.white.opacity(isActive ? 0.88 : (isHovered ? 0.72 : 0.42)))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                if isHovered && !isActive {
                    Text(TrackInfo.formatTime(line.time))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.86))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isActive ? accent.opacity(0.14) : (isHovered ? Color.white.opacity(0.10) : Color.clear))
            )
            .animation(.easeOut(duration: 0.18), value: isActive)
            .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct ImmersivePillBtn: View {
    let icon: String
    let help: String
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white.opacity(hovered ? 1.0 : 0.85))
                .frame(width: 24, height: 22)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovered = $0 }
    }
}

private struct ImmersiveCircleBtn: View {
    let icon: String
    let active: Bool
    let accent: Color
    let help: String
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(active ? accent : .white.opacity(hovered ? 1.0 : 0.88))
                .frame(width: 28, height: 26)
                .background(active ? accent.opacity(0.22) : (hovered ? Color.white.opacity(0.16) : Color.clear))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovered = $0 }
    }
}
