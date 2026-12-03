import AppKit
import Combine
import SwiftUI

struct DesktopLyricsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settings: AppSettings
    let onPrev: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onRefetchLyrics: () -> Void
    let onClose: () -> Void

    @LocalState private var isHovered = false

    private var palette: DynamicPalette {
        appState.activePalette
    }

    var body: some View {
        VStack(spacing: 6) {
            // Native Liquid Glass hover toolbar (hidden when locked / click-through)
            if isHovered && !settings.lyricsLocked {
                HStack(spacing: 8) {
                    Text(appState.lyricsSourceLabel.isEmpty ? "桌面歌词" : appState.lyricsSourceLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.82))

                    Divider().frame(height: 12).overlay(Color.white.opacity(0.22))

                    LyricsBarBtn(icon: "backward.fill", help: "上一首", action: onPrev)
                    LyricsBarBtn(icon: appState.track.isPlaying ? "pause.fill" : "play.fill", help: "播放/暂停", action: onPlayPause)
                    LyricsBarBtn(icon: "forward.fill", help: "下一首", action: onNext)

                    Divider().frame(height: 12).overlay(Color.white.opacity(0.22))

                    LyricsBarBtn(icon: "textformat.size.smaller", help: "缩小字号") {
                        settings.lyricsFontSize = max(16, settings.lyricsFontSize - 2)
                    }
                    LyricsBarBtn(icon: "textformat.size.larger", help: "放大字号") {
                        settings.lyricsFontSize = min(40, settings.lyricsFontSize + 2)
                    }

                    LyricsBarBtn(icon: "minus", help: "歌词提前 0.5 秒") {
                        settings.lyricsTimeOffset = max(-5.0, settings.lyricsTimeOffset - 0.5)
                    }
                    Text(abs(settings.lyricsTimeOffset) >= 0.05 ? String(format: "%+.1fs", settings.lyricsTimeOffset) : "0.0s")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(abs(settings.lyricsTimeOffset) >= 0.05 ? palette.primary : .white.opacity(0.65))
                        .onTapGesture { settings.lyricsTimeOffset = 0 }
                        .help("点击重置偏移")
                    LyricsBarBtn(icon: "plus", help: "歌词延后 0.5 秒") {
                        settings.lyricsTimeOffset = min(5.0, settings.lyricsTimeOffset + 0.5)
                    }

                    Divider().frame(height: 12).overlay(Color.white.opacity(0.22))

                    LyricsBarBtn(icon: "text.magnifyingglass", help: "重新搜索歌词", action: onRefetchLyrics)

                    Divider().frame(height: 12).overlay(Color.white.opacity(0.22))

                    LyricsBarBtn(icon: "lock.fill", help: "锁定防误触（鼠标穿透，按 ⌥⌘K 或在顶部「视图」菜单解锁）") {
                        settings.lyricsLocked = true
                    }
                    LyricsBarBtn(icon: "xmark", help: "关闭桌面歌词", action: onClose)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .liquidGlass(in: Capsule(), interactive: true)
                .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                Spacer().frame(height: 30)
            }

            // Main lyric lines (crisp integer-pixel rendering for 1x & Retina displays)
            VStack(spacing: 5) {
                Text(appState.currentPrimaryLyricText)
                    .font(.system(size: settings.lyricsFontSize.rounded(), weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.95), radius: 2, x: 0, y: 1)
                    .id(appState.currentPrimaryLyricText)
                    .transition(.opacity)

                if settings.lyricsShowSecondaryLine, let secondary = appState.currentSecondaryLyricText, !secondary.isEmpty {
                    Text(secondary)
                        .font(.system(size: max(13, (settings.lyricsFontSize * 0.58).rounded()), weight: .medium))
                        .foregroundColor(.white.opacity(0.88))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.92), radius: 2, x: 0, y: 1)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background {
                if isHovered && !settings.lyricsLocked {
                    Color.clear
                        .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), clear: true)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: appState.currentPrimaryLyricText)

            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHovered = hovering
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct LyricsBarBtn: View {
    let icon: String
    let help: String
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(hovered ? 1.0 : 0.84))
                .frame(width: 20, height: 18)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovered = $0 }
    }
}

@MainActor
final class LyricsPanelController: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let appState: AppState
    private var cancellables = Set<AnyCancellable>()
    private let positionKey = "YTMusicLyricsPanelOrigin"

    init(
        appState: AppState,
        webController: WebViewController,
        lyricsManager: LyricsManager
    ) {
        self.appState = appState

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 186),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = !appState.settings.lyricsLocked
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = appState.settings.lyricsLocked
        panel.appearance = NSAppearance(named: .darkAqua)

        self.panel = panel
        super.init()

        let rootView = DesktopLyricsView(
            appState: appState,
            settings: appState.settings,
            onPrev: { [weak webController] in webController?.previousTrack() },
            onPlayPause: { [weak webController] in webController?.playPause() },
            onNext: { [weak webController] in webController?.nextTrack() },
            onRefetchLyrics: { [weak lyricsManager] in lyricsManager?.refetchCurrentTrack() },
            onClose: { [weak appState] in
                appState?.settings.showDesktopLyrics = false
            }
        )
        panel.contentView = NSHostingView(rootView: rootView)
        panel.delegate = self

        restorePosition()

        appState.settings.$showDesktopLyrics
            .receive(on: DispatchQueue.main)
            .sink { [weak self] show in
                guard let self else { return }
                if show {
                    if !ScreenBoundsHelper.isVisibleOnAnyScreen(self.panel.frame) {
                        self.restorePosition()
                    }
                    self.panel.orderFront(nil)
                } else {
                    self.panel.orderOut(nil)
                }
            }
            .store(in: &cancellables)

        appState.settings.$lyricsLocked
            .receive(on: DispatchQueue.main)
            .sink { [weak self] locked in
                self?.panel.ignoresMouseEvents = locked
                self?.panel.isMovableByWindowBackground = !locked
            }
            .store(in: &cancellables)

        if appState.settings.showDesktopLyrics {
            panel.orderFront(nil)
        }
    }

    private func restorePosition() {
        if let saved = UserDefaults.standard.string(forKey: positionKey) {
            let origin = NSPointFromString(saved)
            let candidate = NSRect(origin: origin, size: panel.frame.size)
            if ScreenBoundsHelper.isVisibleOnAnyScreen(candidate) {
                panel.setFrameOrigin(origin)
                return
            }
        }
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.midX - panel.frame.width / 2
            let y = visible.minY + 38
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    func toggle() {
        appState.settings.showDesktopLyrics.toggle()
    }

    func windowDidMove(_ notification: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: positionKey)
    }
}
