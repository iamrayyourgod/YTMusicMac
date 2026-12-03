import AppKit
import Combine
import SwiftUI

struct MiniPlayerView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settings: AppSettings
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onPrevious: () -> Void
    let onSeek: (Double) -> Void
    let onToggleLike: () -> Void
    let onToggleDislike: () -> Void
    let onToggleLyrics: () -> Void
    let onOpenMain: () -> Void
    let onClose: () -> Void

    @LocalState private var isDraggingSeek = false
    @LocalState private var dragProgress: Double = 0
    @LocalState private var isHovered = false

    private var palette: DynamicPalette {
        appState.activePalette
    }

    private var displayedProgress: Double {
        isDraggingSeek ? dragProgress : appState.track.progress
    }

    var body: some View {
        ZStack {
            // Pure Apple Liquid Glass is hosted by NSGlassEffectView underneath;
            // only add a delicate translucent aura from album art (zero dark veil!)
            if settings.dynamicArtworkColor {
                RadialGradient(
                    colors: [palette.primary.opacity(0.18), Color.clear],
                    center: .leading,
                    startRadius: 10,
                    endRadius: 240
                )
                .animation(.easeInOut(duration: 0.6), value: palette)
            }

            HStack(spacing: 14) {
                // Album artwork
                ZStack {
                    if let art = appState.artworkImage {
                        Image(nsImage: art)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [palette.primary.opacity(0.9), palette.secondary.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundColor(.white.opacity(0.9))
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.24), lineWidth: 1)
                )
                .shadow(color: palette.primary.opacity(0.28), radius: 12, y: 4)
                .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
                .onTapGesture(perform: onOpenMain)
                .help("点击打开主窗口")

                VStack(alignment: .leading, spacing: 5) {
                    // Header row: title + utility actions
                    HStack(alignment: .top, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appState.track.hasTrack ? appState.track.title : "YouTube Music")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(appState.track.hasTrack ? (appState.track.artist.isEmpty ? "未知艺术家" : appState.track.artist) : "未在播放")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: 4) {
                            MiniIconBtn(
                                systemName: settings.miniPlayerAlwaysOnTop ? "pin.fill" : "pin",
                                active: settings.miniPlayerAlwaysOnTop,
                                accent: palette.primary,
                                help: "窗口置顶",
                                action: { settings.miniPlayerAlwaysOnTop.toggle() }
                            )
                            MiniIconBtn(
                                systemName: "quote.bubble",
                                active: settings.showDesktopLyrics,
                                accent: palette.primary,
                                help: "桌面歌词",
                                action: onToggleLyrics
                            )
                            MiniIconBtn(
                                systemName: "arrow.up.left.and.arrow.down.right",
                                accent: palette.primary,
                                help: "返回主窗口",
                                action: onOpenMain
                            )
                            MiniIconBtn(
                                systemName: "xmark",
                                accent: palette.primary,
                                help: "关闭迷你播放器",
                                action: onClose
                            )
                        }
                    }

                    if !appState.syncedLyrics.isEmpty {
                        Text(appState.currentPrimaryLyricText)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(1)
                            .id(appState.currentPrimaryLyricText)
                            .transition(.opacity)
                            .animation(.easeInOut(duration: 0.2), value: appState.currentPrimaryLyricText)
                    }

                    // Progress bar
                    VStack(spacing: 2) {
                        GeometryReader { geo in
                            let h: CGFloat = (isHovered || isDraggingSeek) ? 5 : 3.5
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.22))
                                    .frame(height: h)

                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [palette.primary, .white.opacity(0.92)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(0, geo.size.width * displayedProgress), height: h)
                            }
                            .frame(maxHeight: .infinity)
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

                        HStack {
                            Text(TrackInfo.formatTime(isDraggingSeek ? dragProgress * appState.track.duration : appState.track.currentTime))
                            Spacer()
                            Text(TrackInfo.formatTime(appState.track.duration))
                        }
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.62))
                    }

                    // Playback controls
                    HStack(spacing: 0) {
                        Button(action: onToggleDislike) {
                            Image(systemName: appState.track.likeStatus == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                .font(.system(size: 12))
                                .foregroundColor(appState.track.likeStatus == .dislike ? .white : .white.opacity(0.65))
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button(action: onPrevious) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.95))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)

                        Spacer().frame(width: 8)

                        Button(action: onPlayPause) {
                            Image(systemName: appState.track.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.black)
                                .frame(width: 34, height: 34)
                                .background(Color.white)
                                .clipShape(Circle())
                                .shadow(color: palette.primary.opacity(0.32), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)

                        Spacer().frame(width: 8)

                        Button(action: onNext) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.95))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button(action: onToggleLike) {
                            Image(systemName: appState.track.likeStatus == .like ? "heart.fill" : "heart")
                                .font(.system(size: 12.5))
                                .foregroundColor(appState.track.likeStatus == .like ? palette.primary : .white.opacity(0.65))
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 386, height: 134)
        .onHover { isHovered = $0 }
        .preferredColorScheme(.dark)
    }
}

private struct MiniIconBtn: View {
    let systemName: String
    var active: Bool = false
    var accent: Color = Color(red: 1.0, green: 0.28, blue: 0.30)
    let help: String
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(active ? accent : .white.opacity(hovered ? 1.0 : 0.72))
                .frame(width: 21, height: 21)
                .background(hovered ? Color.white.opacity(0.16) : Color.clear)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovered = $0 }
    }
}

struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

enum ScreenBoundsHelper {
    /// Returns true if at least a reasonable portion of the rect is visible on any connected display.
    static func isVisibleOnAnyScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { screen in
            let intersection = screen.visibleFrame.intersection(frame)
            return intersection.width >= 60 && intersection.height >= 40
        }
    }
}

@MainActor
final class MiniPlayerController: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let appState: AppState
    private var cancellables = Set<AnyCancellable>()
    private let positionKey = "YTMusicMiniPlayerOrigin"

    init(
        appState: AppState,
        webController: WebViewController,
        onToggleLyrics: @escaping () -> Void,
        onOpenMain: @escaping () -> Void
    ) {
        self.appState = appState

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 386, height: 134),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = appState.settings.miniPlayerAlwaysOnTop ? .floating : .normal
        panel.appearance = NSAppearance(named: .darkAqua)

        self.panel = panel
        super.init()

        let rootView = MiniPlayerView(
            appState: appState,
            settings: appState.settings,
            onPlayPause: { [weak webController] in webController?.playPause() },
            onNext: { [weak webController] in webController?.nextTrack() },
            onPrevious: { [weak webController] in webController?.previousTrack() },
            onSeek: { [weak webController] sec in webController?.seek(to: sec) },
            onToggleLike: { [weak webController] in webController?.toggleLike() },
            onToggleDislike: { [weak webController] in webController?.toggleDislike() },
            onToggleLyrics: onToggleLyrics,
            onOpenMain: onOpenMain,
            onClose: { [weak self] in
                self?.hide()
            }
        )
        // True native macOS 26/27 AppKit NSGlassEffectView for behind-window Liquid Glass refraction!
        panel.contentView = LiquidGlassPanelHost.makeRootView(
            rootView: rootView,
            cornerRadius: 22,
            clear: false,
            interactive: true
        )
        panel.delegate = self

        restorePosition()

        appState.settings.$miniPlayerAlwaysOnTop
            .receive(on: DispatchQueue.main)
            .sink { [weak self] onTop in
                self?.panel.level = onTop ? .floating : .normal
            }
            .store(in: &cancellables)
    }

    private func restorePosition() {
        if let saved = UserDefaults.standard.string(forKey: positionKey) {
            let point = NSPointFromString(saved)
            let candidate = NSRect(origin: point, size: panel.frame.size)
            if ScreenBoundsHelper.isVisibleOnAnyScreen(candidate) {
                panel.setFrameOrigin(point)
                return
            }
        }
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.maxX - panel.frame.width - 24
            let y = visible.maxY - panel.frame.height - 24
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    func show() {
        if !ScreenBoundsHelper.isVisibleOnAnyScreen(panel.frame) {
            restorePosition()
        }
        panel.orderFront(nil)
        appState.isMiniPlayerVisible = true
    }

    func hide() {
        panel.orderOut(nil)
        appState.isMiniPlayerVisible = false
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func windowDidMove(_ notification: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: positionKey)
    }
}
