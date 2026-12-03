import AppKit
import Combine
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appState = AppState.shared
    private var webController: WebViewController!
    private var lyricsManager: LyricsManager!
    private var mainWindowController: MainWindowController!
    private var miniPlayerController: MiniPlayerController!
    private var lyricsPanelController: LyricsPanelController!
    private var hotKeyManager: HotKeyManager!
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)

        webController = WebViewController(appState: appState)
        lyricsManager = LyricsManager(appState: appState)

        lyricsPanelController = LyricsPanelController(
            appState: appState,
            webController: webController,
            lyricsManager: lyricsManager
        )

        mainWindowController = MainWindowController(
            appState: appState,
            webController: webController,
            lyricsManager: lyricsManager,
            onToggleMiniPlayer: { [weak self] in self?.miniPlayerController.toggle() },
            onToggleLyrics: { [weak self] in self?.lyricsPanelController.toggle() }
        )

        miniPlayerController = MiniPlayerController(
            appState: appState,
            webController: webController,
            onToggleLyrics: { [weak self] in self?.lyricsPanelController.toggle() },
            onOpenMain: { [weak self] in self?.mainWindowController.showAndFocus() }
        )

        hotKeyManager = HotKeyManager { [weak self] action in
            self?.handleGlobalHotKey(action)
        }
        hotKeyManager.setEnabled(appState.settings.globalHotkeysEnabled)

        appState.settings.$globalHotkeysEnabled
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.hotKeyManager.setEnabled(enabled)
            }
            .store(in: &cancellables)

        buildApplicationMenu()
        mainWindowController.showAndFocus()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindowController.showAndFocus()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return !appState.settings.keepPlayingOnClose
    }

    private func handleGlobalHotKey(_ action: GlobalHotKeyAction) {
        switch action {
        case .playPause:
            webController.playPause()
        case .nextTrack:
            webController.nextTrack()
        case .previousTrack:
            webController.previousTrack()
        case .toggleLyrics:
            lyricsPanelController.toggle()
        case .toggleLyricsLock:
            appState.settings.lyricsLocked.toggle()
        case .toggleMiniPlayer:
            miniPlayerController.toggle()
        case .toggleMainWindow:
            mainWindowController.toggleVisibility()
        }
    }

    private func buildApplicationMenu() {
        let mainMenu = NSMenu()

        // 1. App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "YTMusic")
        appMenu.addItem(withTitle: "关于 YouTube Music 桌面版", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())

        let prefsItem = NSMenuItem(title: "偏好设置…", action: #selector(openSettings), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(prefsItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 YTMusic", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 YTMusic", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. Edit Menu (essential for copy/paste/undo/select-all in WebView & Search inputs)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 3. Playback Menu (avoid duplicating Carbon global hotkey bindings to prevent double-trigger)
        let playMenuItem = NSMenuItem()
        let playMenu = NSMenu(title: "播放")
        let playPause = NSMenuItem(title: "播放 / 暂停  (⌥⌘P)", action: #selector(cmdPlayPause), keyEquivalent: "")
        playPause.target = self
        playMenu.addItem(playPause)

        let nextItem = NSMenuItem(title: "下一首  (⌥⌘→)", action: #selector(cmdNext), keyEquivalent: "")
        nextItem.target = self
        playMenu.addItem(nextItem)

        let prevItem = NSMenuItem(title: "上一首  (⌥⌘←)", action: #selector(cmdPrev), keyEquivalent: "")
        prevItem.target = self
        playMenu.addItem(prevItem)

        playMenu.addItem(.separator())
        let likeItem = NSMenuItem(title: "喜欢当前歌曲", action: #selector(cmdLike), keyEquivalent: "l")
        likeItem.keyEquivalentModifierMask = [.command, .shift]
        likeItem.target = self
        playMenu.addItem(likeItem)

        let muteItem = NSMenuItem(title: "静音 / 取消静音", action: #selector(cmdMute), keyEquivalent: "m")
        muteItem.keyEquivalentModifierMask = [.command, .shift]
        muteItem.target = self
        playMenu.addItem(muteItem)
        playMenuItem.submenu = playMenu
        mainMenu.addItem(playMenuItem)

        // 4. View Menu
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        let reloadItem = NSMenuItem(title: "重新加载页面", action: #selector(cmdReload), keyEquivalent: "r")
        reloadItem.target = self
        viewMenu.addItem(reloadItem)

        let homeItem = NSMenuItem(title: "返回主页", action: #selector(cmdHome), keyEquivalent: "H")
        homeItem.keyEquivalentModifierMask = [.command, .shift]
        homeItem.target = self
        viewMenu.addItem(homeItem)

        viewMenu.addItem(.separator())

        let sidebarItem = NSMenuItem(title: "显示 / 隐藏侧边栏", action: #selector(cmdToggleSidebar), keyEquivalent: "s")
        sidebarItem.keyEquivalentModifierMask = [.command, .option]
        sidebarItem.target = self
        viewMenu.addItem(sidebarItem)

        let immersiveItem = NSMenuItem(title: "沉浸滚动歌词页", action: #selector(cmdToggleImmersive), keyEquivalent: "i")
        immersiveItem.keyEquivalentModifierMask = [.command, .shift]
        immersiveItem.target = self
        viewMenu.addItem(immersiveItem)

        let queueItem = NSMenuItem(title: "待播队列与 MV", action: #selector(cmdToggleQueue), keyEquivalent: "u")
        queueItem.keyEquivalentModifierMask = [.command, .shift]
        queueItem.target = self
        viewMenu.addItem(queueItem)

        viewMenu.addItem(.separator())

        let miniItem = NSMenuItem(title: "迷你悬浮播放器  (⌥⌘M)", action: #selector(cmdToggleMini), keyEquivalent: "")
        miniItem.target = self
        viewMenu.addItem(miniItem)

        let lyricsItem = NSMenuItem(title: "桌面悬浮歌词  (⌥⌘L)", action: #selector(cmdToggleLyrics), keyEquivalent: "")
        lyricsItem.target = self
        viewMenu.addItem(lyricsItem)

        let lockLyricsItem = NSMenuItem(title: "锁定 / 解锁歌词穿透  (⌥⌘K)", action: #selector(cmdToggleLyricsLock), keyEquivalent: "")
        lockLyricsItem.target = self
        viewMenu.addItem(lockLyricsItem)

        viewMenu.addItem(.separator())
        let fullScreenItem = NSMenuItem(title: "进入全屏幕", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreenItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreenItem)
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 5. Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(.separator())
        let showMain = NSMenuItem(title: "显示主窗口", action: #selector(cmdShowMain), keyEquivalent: "1")
        showMain.target = self
        windowMenu.addItem(showMain)
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    @objc private func openSettings() {
        mainWindowController.showAndFocus()
        appState.isImmersiveLyricsOpen = false
        appState.isSettingsOpen.toggle()
    }
    @objc private func cmdPlayPause() { webController.playPause() }
    @objc private func cmdNext() { webController.nextTrack() }
    @objc private func cmdPrev() { webController.previousTrack() }
    @objc private func cmdLike() { webController.toggleLike() }
    @objc private func cmdMute() { webController.toggleMute() }
    @objc private func cmdReload() { webController.reload() }
    @objc private func cmdHome() { webController.loadHome() }
    @objc private func cmdToggleSidebar() { appState.settings.sidebarCollapsed.toggle() }
    @objc private func cmdToggleImmersive() {
        mainWindowController.showAndFocus()
        appState.isImmersiveLyricsOpen.toggle()
    }
    @objc private func cmdToggleQueue() {
        mainWindowController.showAndFocus()
        webController.toggleQueuePage()
    }
    @objc private func cmdToggleMini() { miniPlayerController.toggle() }
    @objc private func cmdToggleLyrics() { lyricsPanelController.toggle() }
    @objc private func cmdToggleLyricsLock() { appState.settings.lyricsLocked.toggle() }
    @objc private func cmdShowMain() { mainWindowController.showAndFocus() }
}
