# YTMusicMac

原生 macOS YouTube Music 桌面客户端（Swift + AppKit + SwiftUI + WKWebView），针对 macOS 26/27 原生液态玻璃（Liquid Glass）视觉深度定制。

## 核心特性

- **原生液态玻璃界面 & 三套主题一键切换**
  - **浅色琉璃**（默认）：珠光浅色画布叠加动态专辑双色微光 + macOS 原生浅色液态玻璃侧边栏、顶栏与底部悬浮播放坞
  - **流光氛围**：深蓝紫暮色基底配合专辑主辅色多点流光渐层
  - **暮色深灰**：柔和冷灰护眼暗色主题
  - 动态提取专辑封面主辅色，实时联动主题高光、背景流光与沉浸歌词页
- **零刷新 SPA 切换与秒开预缓存**
  - 侧边栏包含「首页推荐」「探索发现」「音乐库」「播放历史」以及登录后自动同步的「我的歌单」
  - 切换页面与顶部搜索全部走 SPA 内部路由，播放中的音乐不会中断
  - 同时拦截 `XMLHttpRequest` 与 `fetch` 的浏览接口，启动自动预缓存主标签与封面缩略图
- **沉浸歌词页 & 桌面悬浮歌词**
  - 全窗沉浸播放与滚动歌词页，支持逐句点击跳转、±5 秒时间微调、重新搜索歌词
  - 桌面透明悬浮歌词（置顶、双语/下一句预览、字号调节、鼠标穿透防误触锁定）
  - 内置 LRCLIB 同步歌词搜索与 YouTube Music 页面歌词兜底
- **迷你悬浮播放器 & 系统原生媒体控制**
  - 原生 `NSGlassEffectView` 迷你悬浮播放卡片，支持置顶、跨桌面与位置记忆
  - 复用 macOS 系统原生「正在播放」控制中心卡片与媒体键 / AirPods 控制，不产生重复卡片
- **播放增强与网络代理**
  - 广告域名请求级拦截 + 自动跳过贴片广告
  - 自动关闭「您还在收听吗？」防断播弹窗，隐藏 Premium 促销横幅
  - 应用内嵌偏好设置（`⌘,`），支持跟随系统代理或自定义 HTTP / SOCKS5 代理、开机自启（`SMAppService`）与后台关闭继续播放
- **全局快捷键**（Carbon，无需辅助功能权限）
  - `⌥⌘P` 播放 / 暂停
  - `⌥⌘←` / `⌥⌘→` 上一首 / 下一首
  - `⌥⌘L` 显示 / 隐藏桌面悬浮歌词
  - `⌥⌘K` 锁定 / 解锁桌面歌词鼠标穿透
  - `⌥⌘M` 显示 / 隐藏迷你播放器
  - `⌥⌘Y` 显示 / 隐藏主窗口

## 环境要求

- macOS 14.0+（macOS 26+ 自动启用原生 Apple Liquid Glass `glassEffect` / `NSGlassEffectView`）
- Xcode Command Line Tools（支持 `swift build`）

## 构建与安装

```bash
# 仅构建 Release 包到 dist/YTMusic.app
./Scripts/build_app.sh

# 构建、签名并安装到 /Applications/YTMusic.app 自动启动
./Scripts/install.sh
```

## 项目结构

```text
Sources/YTMusicMac/
├── main.swift
├── AppDelegate.swift
├── Models/
│   └── AppState.swift              # 状态管理、主题配色体系、侧边栏路由与持久化设置
├── Engine/
│   ├── WebViewController.swift     # WKWebView 桥接、零刷新 SPA 导航、广告规则与账号同步
│   ├── InjectedScripts.swift       # XHR+Fetch 双通道预缓存、全站样式重绘、防断播与跳广告脚本
│   ├── ColorExtractor.swift        # 专辑封面主辅色提取
│   ├── LyricsManager.swift         # LRCLIB + LRC 双语解析与页面歌词兜底
│   ├── ProxyHelper.swift           # WebKit / URLSession 代理配置与连通性测试
│   ├── HotKeyManager.swift         # Carbon 免权限全局快捷键
│   └── LoginItemManager.swift      # SMAppService 开机自启
└── UI/
    ├── MainWindowController.swift      # 主窗口、液态玻璃侧边栏、顶栏与底部播放坞
    ├── ImmersiveLyricsView.swift       # 全窗沉浸播放与滚动歌词页
    ├── LyricsPanelController.swift     # 桌面透明悬浮歌词窗口
    ├── MiniPlayerController.swift      # 迷你液态玻璃悬浮播放器
    ├── SettingsWindowController.swift  # 应用内嵌偏好设置页
    ├── LiquidGlass.swift               # Apple Liquid Glass 兼容封装
    └── SwiftUICompat.swift             # CommandLineTools SwiftUI 兼容层
```
