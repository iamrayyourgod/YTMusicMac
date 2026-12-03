import AppKit
import SwiftUI

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case appearance = "外观"
    case general = "通用与快捷键"
    case enhancements = "播放增强"
    case lyrics = "桌面歌词"
    case network = "网络与代理"

    var id: String { rawValue }
}

/// Embedded in-app Preferences view (Apple Music / YesPlayMusic style — seamless with active theme).
struct InAppSettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settings: AppSettings
    let onApplyProxy: () -> Void
    let onClearCache: () -> Void
    let onSignOutAndClearAll: () -> Void
    let onRefetchLyrics: () -> Void
    let onClose: () -> Void

    @LocalState private var selectedCategory: SettingsCategory = .all
    @LocalState private var isTestingProxy = false
    @LocalState private var proxyTestMessage: String?
    @LocalState private var proxyTestSuccess: Bool?
    @LocalState private var launchAtLogin = false
    @LocalState private var loginItemError: String?
    @LocalState private var loginItemNeedsApproval = false

    private var palette: DynamicPalette {
        appState.activePalette
    }

    private var themeUI: ThemeUI {
        settings.appTheme.ui
    }

    private func shows(_ cat: SettingsCategory) -> Bool {
        selectedCategory == .all || selectedCategory == cat
    }

    var body: some View {
        ZStack {
            // Exact same luminous ambient canvas as the music pages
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
                        colors: [palette.primary.opacity(0.26), .clear],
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

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 20) {
                    // Header row
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("偏好设置")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(themeUI.primaryText)
                            Text("所有更改自动保存并即时生效")
                                .font(.system(size: 13))
                                .foregroundColor(themeUI.secondaryText)
                        }

                        Spacer()

                        Button(action: onClose) {
                            HStack(spacing: 5) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                Text("完成")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundColor(themeUI.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .liquidGlass(in: Capsule(), tint: themeUI.isLight ? Color.white.opacity(0.55) : nil, interactive: true)
                        }
                        .buttonStyle(.plain)
                        .help("关闭设置并返回音乐页 (Esc)")
                    }

                    // Category filter pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SettingsCategory.allCases) { cat in
                                let active = selectedCategory == cat
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        selectedCategory = cat
                                    }
                                } label: {
                                    Text(cat.rawValue)
                                        .font(.system(size: 13, weight: active ? .semibold : .medium))
                                        .foregroundColor(active ? .white : themeUI.secondaryText)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule()
                                                .fill(active ? palette.primary : themeUI.cardFill)
                                        )
                                        .overlay(
                                            Capsule()
                                                .stroke(active ? Color.clear : themeUI.cardBorder, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 1. Appearance & Visual Theme Picker
                    if shows(.appearance) {
                        SettingsCard(title: "主题风格与液态玻璃", icon: "paintpalette", accent: palette.primary, themeUI: themeUI) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("页面外观主题")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(themeUI.primaryText)

                                HStack(spacing: 12) {
                                    ForEach(AppTheme.allCases) { option in
                                        ThemeOptionTile(
                                            option: option,
                                            isSelected: settings.appTheme == option,
                                            accent: palette.primary,
                                            secondary: palette.secondary,
                                            themeUI: themeUI
                                        ) {
                                            withAnimation(.easeInOut(duration: 0.22)) {
                                                settings.appTheme = option
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, 4)

                            Divider().overlay(themeUI.dividerColor)

                            SettingsToggleRow(
                                title: "启用悬浮液态玻璃侧边栏、顶栏与底部播放坞",
                                subtitle: "隐藏原网页冗杂框架，采用 macOS 原生悬浮液态玻璃布局",
                                themeUI: themeUI,
                                isOn: $settings.yesPlayThemeEnabled
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "动态专辑封面氛围取色",
                                subtitle: "切歌时自动提取专辑主色调，联动渲染背景流光、主题高光与歌词页",
                                themeUI: themeUI,
                                isOn: $settings.dynamicArtworkColor
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "极简滚动条与卡片细节美化",
                                subtitle: "优化网页圆角封面、柔和阴影、悬停反馈与 macOS 细滚动条",
                                themeUI: themeUI,
                                isOn: $settings.polishDarkUI
                            )
                        }
                    }

                    // 2. General & Shortcuts
                    if shows(.general) {
                        SettingsCard(title: "通用与启动", icon: "gearshape", accent: palette.primary, themeUI: themeUI) {
                            SettingsToggleRow(
                                title: "关闭主窗口时隐藏并在后台继续播放",
                                subtitle: "点击 Dock 图标或按 ⌥⌘Y 可重新呼出主窗口",
                                themeUI: themeUI,
                                isOn: $settings.keepPlayingOnClose
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "迷你悬浮播放器始终置顶",
                                subtitle: "保持紧凑播放卡片浮在所有普通窗口上方",
                                themeUI: themeUI,
                                isOn: $settings.miniPlayerAlwaysOnTop
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "主窗口始终置顶",
                                subtitle: "将主窗口固定在其他应用窗口之前",
                                themeUI: themeUI,
                                isOn: $settings.mainWindowAlwaysOnTop
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "开机自动启动",
                                subtitle: "登录 macOS 时自动启动 YouTube Music",
                                themeUI: themeUI,
                                isOn: Binding(
                                    get: { launchAtLogin },
                                    set: { applyLaunchAtLogin($0) }
                                )
                            )

                            if loginItemNeedsApproval {
                                HStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                    Text("已登记，需在「系统设置 → 通用 → 登录项」中允许后生效。")
                                        .font(.system(size: 12))
                                        .foregroundColor(themeUI.secondaryText)
                                    Spacer()
                                    Button("打开系统设置") {
                                        LoginItemManager.openSystemSettings()
                                    }
                                    .controlSize(.small)
                                }
                                .padding(.top, 4)
                            }

                            if let error = loginItemError {
                                Text(error)
                                    .font(.system(size: 12))
                                    .foregroundColor(.orange)
                                    .padding(.top, 4)
                            }
                        }

                        SettingsCard(title: "全局快捷键", icon: "keyboard", accent: palette.primary, themeUI: themeUI) {
                            SettingsToggleRow(
                                title: "启用全局快捷键",
                                subtitle: "⌥⌘ 组合键无需辅助功能权限，系统媒体键与 AirPods 自动生效",
                                themeUI: themeUI,
                                isOn: $settings.globalHotkeysEnabled
                            )
                            Divider().overlay(themeUI.dividerColor)

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                shortcutBadge("播放 / 暂停", "⌥⌘P")
                                shortcutBadge("上一首 / 下一首", "⌥⌘← / ⌥⌘→")
                                shortcutBadge("桌面悬浮歌词", "⌥⌘L")
                                shortcutBadge("锁定 / 解锁歌词穿透", "⌥⌘K")
                                shortcutBadge("迷你悬浮播放器", "⌥⌘M")
                                shortcutBadge("显示 / 隐藏主窗口", "⌥⌘Y")
                                shortcutBadge("沉浸滚动歌词页", "⇧⌘I")
                                shortcutBadge("待播队列与 MV", "⇧⌘U")
                            }
                            .padding(.top, 4)
                        }
                    }

                    // 3. Enhancements
                    if shows(.enhancements) {
                        SettingsCard(title: "播放增强与账号缓存", icon: "sparkles", accent: palette.primary, themeUI: themeUI) {
                            SettingsToggleRow(
                                title: "自动拦截与跳过音频/视频广告",
                                subtitle: "请求级拦截广告域名并自动跳过贴片广告",
                                themeUI: themeUI,
                                isOn: $settings.skipAds
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "自动关闭「您还在收听吗？」防断播弹窗",
                                subtitle: "长时间后台听歌不会自动暂停",
                                themeUI: themeUI,
                                isOn: $settings.dismissStillListening
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "隐藏 Premium 升级提示与促销横幅",
                                subtitle: "保持音乐浏览页面干净无干扰",
                                themeUI: themeUI,
                                isOn: $settings.hideUpgradesAndPromo
                            )
                            Divider().overlay(themeUI.dividerColor)

                            HStack(spacing: 12) {
                                Button("清除网页缓存并刷新") {
                                    onClearCache()
                                }
                                .buttonStyle(.bordered)

                                Spacer()

                                Button("退出账号并清除所有站点数据", role: .destructive) {
                                    onSignOutAndClearAll()
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 4)
                        }
                    }

                    // 4. Desktop Lyrics
                    if shows(.lyrics) {
                        SettingsCard(title: "桌面悬浮歌词", icon: "quote.bubble", accent: palette.primary, themeUI: themeUI) {
                            SettingsToggleRow(
                                title: "显示桌面悬浮歌词",
                                subtitle: "在桌面最顶层显示透明同步歌词",
                                themeUI: themeUI,
                                isOn: $settings.showDesktopLyrics
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "锁定歌词防误触（鼠标穿透）",
                                subtitle: "锁定后点击穿透至下方窗口，按 ⌥⌘K 可随时解锁",
                                themeUI: themeUI,
                                isOn: $settings.lyricsLocked
                            )
                            Divider().overlay(themeUI.dividerColor)
                            SettingsToggleRow(
                                title: "显示双语翻译 / 下一句预览",
                                subtitle: "有双语歌词时自动展示译文，否则预览下一句",
                                themeUI: themeUI,
                                isOn: $settings.lyricsShowSecondaryLine
                            )
                            Divider().overlay(themeUI.dividerColor)

                            VStack(spacing: 12) {
                                HStack {
                                    Text("字号大小：\(Int(settings.lyricsFontSize)) pt")
                                        .font(.system(size: 13))
                                        .foregroundColor(themeUI.primaryText)
                                        .frame(width: 130, alignment: .leading)
                                    Slider(value: $settings.lyricsFontSize, in: 16...40, step: 1)
                                        .tint(palette.primary)
                                }

                                HStack {
                                    Text(String(format: "时间偏移：%+.1f 秒", settings.lyricsTimeOffset))
                                        .font(.system(size: 13))
                                        .foregroundColor(themeUI.primaryText)
                                        .frame(width: 130, alignment: .leading)
                                    Slider(value: $settings.lyricsTimeOffset, in: -5.0...5.0, step: 0.1)
                                        .tint(palette.primary)
                                    Button("重置") {
                                        settings.lyricsTimeOffset = 0
                                    }
                                    .controlSize(.small)
                                }

                                HStack {
                                    Text("当前歌词来源：\(appState.lyricsSourceLabel.isEmpty ? "自动匹配 (LRCLIB + YouTube Music)" : appState.lyricsSourceLabel)")
                                        .font(.system(size: 12))
                                        .foregroundColor(themeUI.secondaryText)
                                    Spacer()
                                    Button("重新搜索当前歌词") {
                                        onRefetchLyrics()
                                    }
                                    .controlSize(.small)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }

                    // 5. Network & Proxy
                    if shows(.network) {
                        SettingsCard(title: "网络与代理", icon: "network", accent: palette.primary, themeUI: themeUI) {
                            VStack(alignment: .leading, spacing: 14) {
                                Picker("代理方式", selection: $settings.proxyMode) {
                                    ForEach(ProxyMode.allCases) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()

                                if settings.proxyMode == .system {
                                    Text("自动使用 macOS「系统设置 → 网络 → 代理」配置，无需额外填写。")
                                        .font(.system(size: 12))
                                        .foregroundColor(themeUI.secondaryText)
                                } else {
                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                        ProxyInputField(label: "代理主机", placeholder: "127.0.0.1", themeUI: themeUI, text: $settings.proxyHost)
                                        ProxyInputField(label: "端口", placeholder: "7890 / 1082", themeUI: themeUI, text: $settings.proxyPort)
                                        ProxyInputField(label: "用户名（可选）", placeholder: "", themeUI: themeUI, text: $settings.proxyUsername)
                                        ProxySecureField(label: "密码（可选）", themeUI: themeUI, text: $settings.proxyPassword)
                                    }
                                }

                                HStack(spacing: 12) {
                                    Button("应用代理并刷新页面") {
                                        onApplyProxy()
                                        proxyTestMessage = "已应用当前代理配置并重新加载页面"
                                        proxyTestSuccess = true
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(palette.primary)

                                    Button(action: runProxyTest) {
                                        if isTestingProxy {
                                            HStack(spacing: 6) {
                                                ProgressView().controlSize(.small)
                                                Text("测试中…")
                                            }
                                        } else {
                                            Text("测试连接 YouTube Music")
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(isTestingProxy)
                                }

                                if let msg = proxyTestMessage {
                                    HStack(spacing: 6) {
                                        Image(systemName: proxyTestSuccess == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                            .foregroundColor(proxyTestSuccess == true ? .green : .orange)
                                        Text(msg)
                                            .font(.system(size: 12))
                                            .foregroundColor(themeUI.secondaryText)
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 740, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28)
                .padding(.top, 64)
                .padding(.bottom, 120)
            }
        }
        .preferredColorScheme(settings.appTheme.colorScheme)
        .onAppear(perform: refreshLoginItemState)
    }

    private func refreshLoginItemState() {
        launchAtLogin = LoginItemManager.isEnabled
        loginItemNeedsApproval = LoginItemManager.requiresApproval
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        if let error = LoginItemManager.setEnabled(enabled) {
            loginItemError = "设置失败：\(error)"
        } else {
            loginItemError = nil
        }
        refreshLoginItemState()
    }

    private func runProxyTest() {
        isTestingProxy = true
        proxyTestMessage = nil
        Task {
            let result = await ProxyHelper.testYouTubeMusicConnection(settings: settings)
            await MainActor.run {
                isTestingProxy = false
                proxyTestSuccess = result.success
                proxyTestMessage = result.message
            }
        }
    }

    private func shortcutBadge(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(themeUI.secondaryText)
            Spacer()
            Text(keys)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(themeUI.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(themeUI.inputFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(themeUI.hoverFill.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct ThemeOptionTile: View {
    let option: AppTheme
    let isSelected: Bool
    let accent: Color
    let secondary: Color
    let themeUI: ThemeUI
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    swatchPreview
                    HStack(spacing: 4) {
                        Circle().fill(accent).frame(width: 8, height: 8)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(option.isLight ? Color.white.opacity(0.92) : Color.white.opacity(0.24))
                            .frame(width: 46, height: 8)
                    }
                    .padding(8)
                }
                .frame(height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isSelected ? accent : themeUI.cardBorder, lineWidth: isSelected ? 2 : 1)
                )

                HStack(spacing: 5) {
                    Image(systemName: option.iconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isSelected ? accent : themeUI.secondaryText)
                    Text(option.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(themeUI.primaryText)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(accent)
                    }
                }

                Text(option.subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(themeUI.secondaryText)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? accent.opacity(themeUI.isLight ? 0.08 : 0.14) : themeUI.hoverFill.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(isSelected ? accent.opacity(0.45) : themeUI.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var swatchPreview: some View {
        switch option {
        case .lightGlass:
            LinearGradient(
                colors: [
                    Color(red: 0.98, green: 0.94, blue: 0.96),
                    Color(red: 0.95, green: 0.96, blue: 0.99),
                    Color(red: 0.93, green: 0.94, blue: 0.99)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .auroraDark:
            LinearGradient(
                colors: [
                    accent.opacity(0.55),
                    Color(red: 0.11, green: 0.12, blue: 0.21),
                    secondary.opacity(0.55)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .midnight:
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.15, blue: 0.21),
                    Color(red: 0.10, green: 0.11, blue: 0.15)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    let accent: Color
    let themeUI: ThemeUI
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accent)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(themeUI.primaryText)
            }

            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeUI.cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(themeUI.cardBorder, lineWidth: 1)
            )
        }
    }
}

private struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    let themeUI: ThemeUI
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(themeUI.primaryText)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(themeUI.secondaryText)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

private struct ProxyInputField: View {
    let label: String
    let placeholder: String
    let themeUI: ThemeUI
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(themeUI.secondaryText)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeUI.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(themeUI.inputFill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(themeUI.inputBorder, lineWidth: 1))
        }
    }
}

private struct ProxySecureField: View {
    let label: String
    let themeUI: ThemeUI
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(themeUI.secondaryText)
            SecureField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(themeUI.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(themeUI.inputFill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(themeUI.inputBorder, lineWidth: 1))
        }
    }
}
