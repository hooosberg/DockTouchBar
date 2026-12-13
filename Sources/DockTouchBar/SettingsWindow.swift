import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

/// 设置窗口，三页：设置（所有选项）、使用说明、关于（介绍、更新、作者链接）。
/// 每次打开都重新创建内容，这样切换语言后再打开就是新语言。
final class SettingsWindowController {
    private var window: NSWindow?
    private var defaultsObserver: NSObjectProtocol?
    /// 诊断按钮要做的事，由 AppDelegate 提供。
    var onDiagnose: () -> Void = {}

    func show(page: SettingsPage = .settings, checkUpdates: Bool = false) {
        let window = self.window ?? makeWindow()
        self.window = window
        updateTitle()
        if defaultsObserver == nil {
            // 窗口开着时切换了语言，标题也要跟着换。
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.updateTitle()
            }
        }
        window.contentViewController = NSHostingController(rootView: SettingsView(initialPage: page, onDiagnose: onDiagnose))
        window.center()
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if checkUpdates {
            UpdateManager.shared.checkForUpdates(silent: false)
        }
    }

    private func updateTitle() {
        window?.title = L10n.tr("\(AppInfo.name) 设置", "\(AppInfo.name) Settings")
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 700),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }
}

enum SettingsPage { case settings, pairing, usage, about }

private final class SettingsViewState: ObservableObject {
    @Published var page: SettingsPage
    init(initialPage: SettingsPage) {
        self.page = initialPage
    }
}

private struct SettingsView: View {
    typealias Page = SettingsPage
    let initialPage: SettingsPage
    let onDiagnose: () -> Void
    @StateObject private var state: SettingsViewState

    init(initialPage: SettingsPage, onDiagnose: @escaping () -> Void) {
        self.initialPage = initialPage
        self.onDiagnose = onDiagnose
        _state = StateObject(wrappedValue: SettingsViewState(initialPage: initialPage))
    }

    /// 使用说明里的一项：左边是图标（系统符号或者像素画），右边是标题和说明。
    private struct Usage: Identifiable {
        enum Icon {
            case symbol(String)
            case pixels([CGImage?], scale: CGFloat)
        }
        let id = UUID()
        let icon: Icon
        let title: String
        let detail: String
    }

    /// 读取语言键，改了语言后整个窗口立刻重绘。
    @AppStorage(SettingsKey.language) private var language = AppLanguage.system.rawValue
    @ObservedObject private var updater = UpdateManager.shared

    private var gestures: [Usage] {
        [
            Usage(icon: .symbol("hand.tap"), title: L10n.tr("单击", "Tap"),
                  detail: L10n.tr("切换到这个 App，没打开的会启动。窗口在别的桌面时自动切过去（需要辅助功能权限）。",
                                  "Switch to the app, or launch it if it isn't running. If its windows are on another desktop, jump there (needs Accessibility permission).")),
            Usage(icon: .symbol("minus.rectangle"), title: L10n.tr("双击", "Double-tap"),
                  detail: L10n.tr("最小化当前窗口，等同左上角黄色按钮。需要辅助功能权限；再点图标可恢复。",
                                  "Minimize the current window, like its yellow button. Needs Accessibility permission; tap the icon again to restore it.")),
            Usage(icon: .symbol("power"), title: L10n.tr("长按", "Long-press"),
                  detail: L10n.tr("退出这个 App（等同 ⌘Q）。按住时右边缘出现像素画的倒计时，小角色沿进度条跑到头就退出；中途松手算单击。时长和提示的季节风格（春夏秋冬）可在设置里调整。",
                                  "Quit the app (same as ⌘Q). A pixel-art countdown appears at the edge and a tiny character runs along the progress bar; when it gets to the end, the app quits. Release early to treat it as a tap. The duration and the season (spring, summer, autumn, winter) are set in Settings.")),
            Usage(icon: .symbol("bolt.fill"), title: L10n.tr("按住 ⌥ 再长按", "⌥ + long-press"),
                  detail: L10n.tr("强制退出：用来结束卡死、正常退出没反应的 App。直接结束进程，没保存的内容会丢；访达不会被强制退出。",
                                  "Force quit, for an app that is frozen or won't quit normally. It ends the process right away, so unsaved work is lost. Finder is never force quit.")),
            Usage(icon: .symbol("arrow.left.and.right"), title: L10n.tr("左右滑动", "Swipe"),
                  detail: L10n.tr("图标放不下时滚动。", "Scroll when the icons don't all fit.")),
        ]
    }

    private var agents: [Usage] {
        [
            Usage(icon: .symbol("sparkles"), title: L10n.tr("AI 智能体状态", "AI agent status"),
                  detail: L10n.tr("智能体（Claude Code、Codex 等）工作时，它所在 App 的图标变成带字符雨的像素屏幕，做完显示 OK，点一下图标收掉。在“配对智能体”页复制提示词，粘贴给智能体即可接入；不需要时可在设置里关闭。",
                                  "While an agent (Claude Code, Codex…) works, the icon of the app it runs in turns into a pixel screen with falling digits, then shows OK when it's done; tap the icon to dismiss it. To connect an agent, copy the prompt on the “Pair agents” page and paste it to the agent. You can turn this off in Settings.")),
        ]
    }

    private var tips: [Usage] {
        [
            Usage(icon: .symbol("dock.rectangle"), title: L10n.tr("隐藏程序坞图标", "Hide the Dock icon"),
                  detail: L10n.tr("设置 → 通用 → 在程序坞中隐藏图标：程序坞里不再显示它，只在菜单栏常驻。想打开菜单时点菜单栏图标，或再次从“应用程序”打开它。",
                                  "Settings → General → Hide icon in Dock: it no longer shows in the Dock and stays in the menu bar. Click the menu bar icon, or open the app again from Applications, to bring up its menu.")),
        ]
    }

    private var buttons: [Usage] {
        [
            Usage(icon: .pixels([PixelIcon.brightnessDown, PixelIcon.brightnessUp], scale: 1),
                  title: L10n.tr("屏幕亮度（单键控制）", "Display brightness (single key)"),
                  detail: L10n.tr("单击调亮一格，按住不放弹出左侧季节像素提示后自动连续调暗，松手即停；太阳图标随当前亮度在小、中、大三档之间同步切换（最低保持小太阳）。无需任何权限。",
                                  "Tap to brighten one step; press and hold to show the left seasonal pixel hint and dim continuously until released. The pixel sun updates across small, medium, and large levels (minimum stays small). No permissions required.")),
            Usage(icon: .pixels([PixelIcon.volumeMuted, PixelIcon.volumeUp], scale: 1),
                  title: L10n.tr("系统音量（单键控制）", "System volume (single key)"),
                  detail: L10n.tr("单击调高一格（静音时自动恢复音量），按住不放弹出左侧季节像素提示后自动连续调低直至静音，松手即停；图标随当前默认输出设备在静音斜线与 1/2/3 道声波间实时同步（外接显示器、耳机切换后自动跟随）。",
                                  "Tap to raise one step (automatically unmutes); press and hold to show the left seasonal pixel hint and lower continuously down to mute. Follows the active default output device and syncs across slashed mute and 1/2/3 wave icons.")),
            Usage(icon: .pixels([PixelIcon.center, PixelIcon.maximize], scale: 1),
                  title: L10n.tr("窗口居中 / 最大化", "Center / maximize"),
                  detail: L10n.tr("把最前面 App 的窗口居中；已经居中时再点一下最大化（铺满可用区域，不是原生全屏），再点回到居中。你自己拖过或换了 App，就先居中。需要辅助功能权限。",
                                  "Center the frontmost app's window. When it is already centered, the next tap maximizes it (fills the usable area, not native full screen), and the next one centers it again. If you moved the window or switched apps, it centers first. Needs Accessibility permission.")),
            Usage(icon: .pixels([PixelIcon.coffee.first], scale: 1.5),
                  title: L10n.tr("咖啡杯（可选）", "Coffee cup (optional)"),
                  detail: L10n.tr("默认关闭以保持右侧极简；在设置里可开启为「歇一会儿」（临时把 Touch Bar 还给系统）或「保持唤醒」（开启时咖啡杯持续冒热气、关闭或电池暂停时静止无热气；按住 1 秒并带左侧季节像素倒计时切换，支持仅接电源时生效并跨重启记忆）。",
                                  "Off by default to keep the right bar minimal. In Settings, choose “Take a break” (temporarily yield Touch Bar to the system) or “Keep awake” (steaming coffee when active, still cup when off or paused on battery; hold 1s with the left seasonal countdown to toggle, with optional AC-only mode across restarts).")),
            Usage(icon: .symbol("person.crop.rectangle"),
                  title: L10n.tr("左侧个人角标（可选）", "Left personal badge (optional)"),
                  detail: L10n.tr("默认关闭；可在设置里输入中英文昵称或选择头像（自动转为 16×16 8-bit 像素画），复用当前季节像素渐变背景并同步压暗约 55%，与右侧功能键一起把视觉焦点留给中间 App 列表；点击角标直接打开设置。",
                                  "Off by default; enter a CJK/Latin name or pick an image (auto-converted to a 16×16 8-bit sprite). Reuses the active seasonal pixel gradient and dims to ~55% opacity alongside the right controls so center app icons stay brightest. Tap to open Settings.")),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $state.page) {
                Text(L10n.tr("设置", "Settings")).tag(Page.settings)
                Text(L10n.tr("配对智能体", "Pair agents")).tag(Page.pairing)
                Text(L10n.tr("使用说明", "How to use")).tag(Page.usage)
                Text(L10n.tr("关于", "About")).tag(Page.about)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .id(language)
            .frame(width: 420)
            .padding(.vertical, 14)

            switch state.page {
            case .settings: SettingsForm(onDiagnose: onDiagnose)
            case .pairing: PairingPage()
            case .usage: usagePage
            case .about: aboutPage
            }
        }
        .frame(width: 500, height: 700)
        .onAppear { state.page = initialPage }
    }

    // MARK: - 关于

    private var aboutPage: some View {
        VStack(spacing: 5) {
            Spacer(minLength: 16)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
            Text(AppInfo.name).font(.title.weight(.bold)).padding(.top, 4)
            Text(L10n.tr("版本 \(AppInfo.version)（\(AppInfo.build)）", "Version \(AppInfo.version) (\(AppInfo.build))"))
                .font(.callout).foregroundStyle(.secondary)

            // 自动检测与安装更新
            updateCard

            Text(L10n.tr("简洁 · 优雅 · 高效", "Simple · Elegant · Efficient"))
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.top, 6)
            Text(L10n.tr("把 Dock 放到 Touch Bar 上", "Your Dock on the Touch Bar"))
                .font(.callout).foregroundStyle(.secondary)

            Spacer(minLength: 16)
            Divider().padding(.horizontal, 40)
            Spacer(minLength: 14)

            Text(L10n.tr("作者：\(AppInfo.author)", "By \(AppInfo.author)")).font(.headline)
            HStack(spacing: 18) {
                Link(destination: AppInfo.productPageURL) {
                    Label(L10n.tr("产品页", "Product page"), systemImage: "globe")
                }
                Link(destination: AppInfo.moreAppsURL) {
                    Label(L10n.tr("更多 Mac 工具", "More Mac apps"), systemImage: "square.grid.2x2")
                }
                Link(destination: AppInfo.githubProfileURL) {
                    Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            .padding(.top, 3)
            HStack(spacing: 8) {
                Text(L10n.tr("同作者搭档：", "Companion Mac apps:"))
                    .foregroundStyle(.secondary)
                Link(L10n.tr("LeanTake 录屏", "LeanTake"), destination: AppInfo.leanTakeURL)
                Text("·").foregroundStyle(.tertiary)
                Link(L10n.tr("NeedleVox 离线语音", "NeedleVox"), destination: AppInfo.needleVoxURL)
            }
            .font(.caption)
            .padding(.top, 2)
            Text(L10n.tr("如果它对你有帮助，欢迎在 GitHub 上点一个 Star 支持一下。",
                         "If it helps you, a Star on GitHub would mean a lot."))
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Link(destination: AppInfo.repositoryURL) {
                Label(L10n.tr("在 GitHub 上点 Star", "Star on GitHub"), systemImage: "star.fill")
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
            }
            .padding(.top, 3)

            Spacer(minLength: 10)
            Divider().padding(.horizontal, 40)
            Text(L10n.tr("致谢", "Thanks")).font(.subheadline.weight(.semibold)).padding(.top, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(AppInfo.contributors) { person in
                        VStack(alignment: .leading, spacing: 1) {
                            Link("@\(person.handle)", destination: person.url).font(.caption.weight(.semibold))
                            Text(L10n.isChinese ? person.zh : person.en).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
            }
            .frame(height: 96)

            Spacer(minLength: 14)
            Text(L10n.tr("© 2026 \(AppInfo.author) · MIT 开源协议",
                         "© 2026 \(AppInfo.author) · MIT License"))
                .font(.caption).foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 16)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            updater.checkForUpdates(silent: true)
        }
    }

    @ViewBuilder
    private var updateCard: some View {
        switch updater.state {
        case .idle:
            Button {
                updater.checkForUpdates(silent: false)
            } label: {
                Label(L10n.tr("检查更新", "Check for Updates"), systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 2)

        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L10n.tr("正在检查新版本…", "Checking for updates…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 3)

        case .upToDate:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.caption)
                Text(L10n.tr("已是最新版本", "Up to date"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    updater.checkForUpdates(silent: false)
                } label: {
                    Text(L10n.tr("重新检查", "Check Again"))
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            .padding(.top, 3)

        case .available(let info):
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.orange)
                    Text(L10n.tr("发现新版本 v\(info.version)", "New version v\(info.version) available!"))
                        .font(.callout.weight(.semibold))
                }

                if !info.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(info.notes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                }

                HStack(spacing: 12) {
                    Button {
                        updater.startInstall()
                    } label: {
                        Label(L10n.tr("自动安装更新并重启", "Update & Restart"), systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Link(destination: info.releaseURL) {
                        Text(L10n.tr("发行说明", "Release Notes"))
                            .font(.caption)
                    }
                }
                .padding(.top, 2)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.accentColor.opacity(0.2), lineWidth: 1)
            )
            .padding(.top, 4)

        case .downloading(let progress):
            VStack(spacing: 5) {
                HStack {
                    Text(L10n.tr("正在下载新版本…", "Downloading update…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                Button(L10n.tr("取消", "Cancel")) {
                    updater.cancel()
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(width: 240)
            .padding(.top, 4)

        case .verifying:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L10n.tr("正在校验苹果安全代码签名…", "Verifying Apple code signature…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L10n.tr("正在安装更新并重新启动…", "Installing and restarting…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

        case .failed(let message):
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 8) {
                    Button(L10n.tr("重试", "Retry")) {
                        updater.checkForUpdates(silent: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Link(destination: AppInfo.repositoryURL) {
                        Text(L10n.tr("前往 GitHub 下载", "Download from GitHub"))
                            .font(.caption2)
                    }
                }
            }
            .padding(.top, 3)
        }
    }

    // MARK: - 使用说明

    private var usagePage: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            section(L10n.tr("在图标上", "On the icons"), gestures)
            section(L10n.tr("右侧按钮与角标", "Buttons & badge"), buttons)
            section(L10n.tr("AI 智能体", "AI agents"), agents)
            section(L10n.tr("其他", "More"), tips)
            Text(L10n.tr("需要的权限只有“辅助功能”，在“设置”页的“权限”里能看到状态、点一下去开启。开关开着但设置里仍显示“未开启”：在 系统设置 → 隐私与安全性 → 辅助功能 里删掉 DockTouchBar，再重新添加并打开。",
                         "The only permission needed is Accessibility; its status is shown under “Permissions” on the Settings page, and one click takes you to turn it on. If it's switched on but Settings still says it's off: remove DockTouchBar in System Settings → Privacy & Security → Accessibility, then add it again and turn it on."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func section(_ title: String, _ items: [Usage]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            ForEach(items) { usage in
                HStack(alignment: .top, spacing: 10) {
                    icon(usage.icon)
                        .frame(width: 34, alignment: .center)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(usage.title).font(.callout.weight(.semibold))
                        Text(usage.detail)
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func icon(_ icon: Usage.Icon) -> some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
        case .pixels(let images, let scale):
            // 像素画是白色的，按“模板”画：颜色跟着文字走，浅色、深色外观下都看得清。每格 4 个像素。
            VStack(spacing: 4) {
                ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                    if let image {
                        Image(decorative: image, scale: 1)
                            .renderingMode(.template)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: CGFloat(image.width) / 4 * scale, height: CGFloat(image.height) / 4 * scale)
                    }
                }
            }
        }
    }
}

// MARK: - 设置页

private final class SettingsFormState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var hasAccess = AppSwitcher.hasAccessibilityAccess

    func refresh() {
        let access = AppSwitcher.hasAccessibilityAccess
        if access != hasAccess { hasAccess = access }
        let login = SMAppService.mainApp.status == .enabled
        if login != launchAtLogin { launchAtLogin = login }
    }

    func setLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = L10n.tr("无法修改登录项", "Couldn't change the login item")
            alert.informativeText = "\(error.localizedDescription)\n\n"
                + L10n.tr("先把 App 放进「应用程序」文件夹再试。", "Move the app to the Applications folder and try again.")
            alert.runModal()
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        launchAtLogin = service.status == .enabled
    }
}

private struct SettingsForm: View {
    let onDiagnose: () -> Void

    @AppStorage(SettingsKey.enabled) private var enabled = true
    @AppStorage(SettingsKey.showPinned) private var showPinned = true
    @AppStorage(SettingsKey.iconAlignment) private var alignmentRaw = ""
    @AppStorage(SettingsKey.centerIcons) private var centerIcons = true
    @AppStorage(SettingsKey.yieldRecheck) private var yieldRecheck = 5
    @AppStorage(SettingsKey.tileWidth) private var tileWidth = 40
    @AppStorage(SettingsKey.iconSpacing) private var spacing = 4
    @AppStorage(SettingsKey.showBrightnessButtons) private var showBrightnessButtons = true
    @AppStorage(SettingsKey.showVolumeButtons) private var showVolumeButtons = true
    @AppStorage(SettingsKey.coffeeMode) private var coffeeModeRaw = CoffeeButtonMode.off.rawValue
    @AppStorage(SettingsKey.keepAwakeEnabled) private var keepAwakeEnabled = false
    @AppStorage(SettingsKey.keepAwakeACOnly) private var keepAwakeACOnly = false
    @AppStorage(SettingsKey.showCenterButton) private var showCenterButton = true
    @AppStorage(SettingsKey.centerHeight) private var centerHeight = 80
    @AppStorage(SettingsKey.centerWidth) private var centerWidth = 0
    @AppStorage(SettingsKey.hideSeconds) private var hideSeconds = 20
    @AppStorage(SettingsKey.showBadge) private var showBadge = false
    @AppStorage(SettingsKey.badgeName) private var badgeName = ""
    @AppStorage(SettingsKey.badgeAvatarVersion) private var badgeAvatarVersion = 0
    @AppStorage(SettingsKey.doubleTapMinimize) private var doubleTap = true
    @AppStorage(SettingsKey.longPressSeconds) private var longPress = 3
    @AppStorage(QuitHintTheme.defaultsKey) private var theme = QuitHintTheme.spring.rawValue
    @AppStorage(SettingsKey.yieldCapture) private var yieldCapture = true
    @AppStorage(SettingsKey.yieldFunctionRow) private var yieldFn = true
    @AppStorage(SettingsKey.language) private var language = AppLanguage.system.rawValue
    @AppStorage(SettingsKey.agentStatus) private var agentStatus = true
    @AppStorage(SettingsKey.hideDockIcon) private var hideDockIcon = false
    @StateObject private var state = SettingsFormState()

    var body: some View {
        Form {
            Section(L10n.tr("语言", "Language")) {
                Picker(L10n.tr("界面语言", "Interface language"), selection: $language) {
                    ForEach(AppLanguage.allCases, id: \.rawValue) { Text($0.nativeName).tag($0.rawValue) }
                }
            }

            Section(L10n.tr("显示", "Display")) {
                Toggle(L10n.tr("在 Touch Bar 上显示 Dock", "Show Dock on Touch Bar"), isOn: $enabled)
                    .disabled(!TouchBarBridge.isAvailable)
                Toggle(L10n.tr("只显示正在运行的 App", "Only show running apps"),
                       isOn: Binding(get: { !showPinned }, set: { showPinned = !$0 }))
                Picker(L10n.tr("图标位置", "Icon position"), selection: Binding(
                    get: { IconAlignment(rawValue: alignmentRaw) ?? (centerIcons ? .center : .left) },
                    set: { IconAlignment.set($0) })) {
                    Text(L10n.tr("靠左", "Left")).tag(IconAlignment.left)
                    Text(L10n.tr("居中", "Center")).tag(IconAlignment.center)
                    Text(L10n.tr("靠右", "Right")).tag(IconAlignment.right)
                }
                Picker(L10n.tr("按钮宽度", "Button width"), selection: $tileWidth) {
                    ForEach(SettingsOptions.tileWidth, id: \.self) { width in
                        Text(tileWidthLabel(width)).tag(width)
                    }
                }
                Picker(L10n.tr("图标间距", "Icon spacing"), selection: $spacing) {
                    ForEach(SettingsOptions.spacing, id: \.self) { Text("\($0)pt").tag($0) }
                }
                Text(L10n.tr("按钮宽度决定每个图标可点击的热区大小，加宽后图标保持原尺寸并带极淡底衬；图标间距则是按钮之间不可点击的防误触缝隙。",
                             "Button width sets the tappable area around each icon (wider options add a subtle pill backdrop while keeping the icon size); icon spacing sets the non-tappable gap between buttons."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.tr("右侧功能区", "Right-side buttons")) {
                Toggle(L10n.tr("屏幕亮度（单击调亮 / 长按连续调暗）", "Display brightness (tap to brighten, hold to dim continuously)"), isOn: $showBrightnessButtons)
                Toggle(L10n.tr("系统音量（单击调高 / 长按连续调低）", "System volume (tap to raise, hold to lower continuously)"), isOn: $showVolumeButtons)
                Toggle(L10n.tr("窗口居中 / 最大化", "Center / maximize window"), isOn: $showCenterButton)
                Picker(L10n.tr("咖啡杯按钮", "Coffee cup button"), selection: $coffeeModeRaw) {
                    Text(L10n.tr("不显示（推荐极简）", "Off (minimal default)")).tag(CoffeeButtonMode.off.rawValue)
                    Text(L10n.tr("歇一会儿（临时让位系统条）", "Take a break (yield to system)")).tag(CoffeeButtonMode.takeBreak.rawValue)
                    Text(L10n.tr("保持唤醒（防休眠）", "Keep awake (prevent sleep)")).tag(CoffeeButtonMode.keepAwake.rawValue)
                }
                if coffeeModeRaw == CoffeeButtonMode.takeBreak.rawValue {
                    Picker(L10n.tr("点咖啡杯后临时隐藏", "Hide after tapping the coffee cup"), selection: $hideSeconds) {
                        ForEach(SettingsOptions.hide, id: \.self) { Text(L10n.tr("\($0) 秒", "\($0) s")).tag($0) }
                    }
                }
                if coffeeModeRaw == CoffeeButtonMode.keepAwake.rawValue {
                    Toggle(L10n.tr("保持唤醒已开启（在 Touch Bar 按住 1 秒切换）", "Keep awake active (hold 1s on Touch Bar to toggle)"),
                           isOn: $keepAwakeEnabled)
                    Toggle(L10n.tr("仅接电源时生效（切到电池自动暂停）", "Only while on AC power (pauses on battery)"),
                           isOn: $keepAwakeACOnly)
                }
                Text(L10n.tr("中间 App 列表保持最亮作为视觉主体，左右两侧功能键与角标同步压暗（约 55% 透明度）；可按需增减右侧控件。",
                             "Center app icons stay brightest while left badge and right controls are dimmed (~55% opacity); customize which buttons appear here."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.tr("左侧个人角标", "Left personal badge")) {
                Toggle(L10n.tr("显示左侧个人角标", "Show left personal badge"), isOn: $showBadge)
                if showBadge {
                    TextField(L10n.tr("显示名字", "Display name"), text: $badgeName)
                    HStack(spacing: 10) {
                        let _ = badgeAvatarVersion
                        if let avatar = BadgeAvatarStorage.loadImage() {
                            Image(nsImage: avatar)
                                .interpolation(.none)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 24, height: 24)
                        } else {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.secondary.opacity(0.18))
                                .frame(width: 24, height: 24)
                                .overlay(Image(systemName: "person.fill").font(.caption).foregroundStyle(.secondary))
                        }
                        Button(L10n.tr("选择头像…", "Choose avatar…")) {
                            pickAvatarImage()
                        }
                        if BadgeAvatarStorage.loadImage() != nil {
                            Button(L10n.tr("清除头像", "Clear")) {
                                BadgeAvatarStorage.clear()
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                Text(L10n.tr("默认关闭以保持基础版极简；开启后自动复用当前季节像素画渐变风格并同步压暗（支持中英文名称与 16×16 8-bit 头像转换），点击角标可直接打开设置。",
                             "Off by default to keep the Touch Bar minimal; renders your name (CJK & Latin) and 16×16 8-bit converted avatar in the active seasonal pixel style, dimmed to match right controls. Tap the badge to open Settings."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.tr("窗口居中 / 最大化", "Center / maximize")) {
                Picker(L10n.tr("居中窗口的高度", "Centered window height"), selection: $centerHeight) {
                    ForEach(SettingsOptions.height, id: \.self) {
                        Text(L10n.tr("屏幕高度的 \($0)%", "\($0)% of screen height")).tag($0)
                    }
                }
                Picker(L10n.tr("居中窗口的宽度", "Centered window width"), selection: $centerWidth) {
                    ForEach(SettingsOptions.width, id: \.self) {
                        Text($0 == 0 ? L10n.tr("与高度相同（正方形）", "Same as height (square)")
                                     : L10n.tr("屏幕宽度的 \($0)%", "\($0)% of screen width")).tag($0)
                    }
                }
            }

            Section(L10n.tr("AI 编程助手", "AI coding agents")) {
                Toggle(L10n.tr("在图标上显示工作状态", "Show working status on icons"), isOn: $agentStatus)
                Text(L10n.tr("智能体怎么接进来、接了哪些，在“配对智能体”页。助手工作时，所在 App 的图标变成像素屏幕加字符雨，做完显示 OK，点一下图标消失。",
                             "How agents connect, and which ones are, is on the “Pair agents” page. While an agent works, the icon of the app it runs in turns into a pixel screen with falling digits, then shows OK when it's done; a tap on the icon dismisses it."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.tr("手势", "Gestures")) {
                Toggle(L10n.tr("双击图标：最小化当前窗口", "Double-tap an icon: minimize the window"), isOn: $doubleTap)
                Picker(L10n.tr("长按图标：退出 App", "Long-press an icon: quit the app"), selection: $longPress) {
                    ForEach(SettingsOptions.longPress, id: \.self) {
                        Text($0 == 0 ? L10n.tr("不启用", "Off") : L10n.tr("按住 \($0) 秒", "Hold \($0) s")).tag($0)
                    }
                }
                Picker(L10n.tr("长按提示风格", "Long-press style"), selection: $theme) {
                    ForEach(QuitHintTheme.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
            }

            Section(L10n.tr("系统 Touch Bar 避让", "Yield to system Touch Bar controls")) {
                Toggle(L10n.tr("截图 / 录屏时自动避让", "Yield during screenshots / recording"), isOn: $yieldCapture)
                Toggle(L10n.tr("按住 Fn 时自动避让", "Yield while Fn is held"), isOn: $yieldFn)
                Picker(L10n.tr("避让后自动核对并恢复", "Re-check and restore after yielding"), selection: $yieldRecheck) {
                    ForEach(SettingsOptions.recheck, id: \.self) {
                        Text($0 == 0 ? L10n.tr("关闭", "Off") : L10n.tr("每 \($0) 秒", "Every \($0) s")).tag($0)
                    }
                }
                Text(L10n.tr("开启时 Dock 临时隐藏，结束后自动恢复。万一松开 Fn 或结束截图的事件丢了，Dock 会在这个时间内自己回来；Fn 还按着时不会提前恢复。",
                             "When on, the Dock hides temporarily and returns afterward. If the release of Fn or the end of a capture is missed, the Dock comes back on its own within this time; it never returns early while Fn is still held."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.tr("通用", "General")) {
                Toggle(L10n.tr("登录时自动启动", "Launch at login"), isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }))
                Toggle(L10n.tr("在程序坞中隐藏图标", "Hide icon in Dock"), isOn: $hideDockIcon)
            }

            Section(L10n.tr("权限", "Permissions")) {
                HStack {
                    Image(systemName: state.hasAccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(state.hasAccess ? Color.green : Color.orange)
                    Text(state.hasAccess ? L10n.tr("辅助功能：已开启", "Accessibility: on")
                                         : L10n.tr("辅助功能：未开启", "Accessibility: off"))
                    Spacer()
                    Button(state.hasAccess ? L10n.tr("打开系统设置", "Open System Settings")
                                           : L10n.tr("去开启…", "Turn on…")) {
                        AppSwitcher.requestAccessibilityAccess()
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text(L10n.tr("用来：跨桌面切换窗口、窗口居中和最大化、长按关闭访达窗口、双击最小化、监听 Fn 避让。没有它其他功能照常，只是这几项不可用。除此之外不需要其他任何权限。",
                             "Used to: switch to windows on other desktops, center and maximize windows, close Finder's windows on long-press, minimize on double-tap, and detect Fn for yielding. Without it everything else works. No other permission is needed."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L10n.tr("问题排查", "Troubleshooting")) {
                Button(L10n.tr("诊断：为什么看不到 Dock？…", "Diagnose: why can't I see the Dock?…"), action: onDiagnose)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            state.refresh()
        }
        // 用户去系统设置打开权限、再切回来时刷新一次，否则这里一直显示“未开启”。
        // 不挂定时器：窗口关掉后视图还活着（窗口是 isReleasedWhenClosed = false），
        // 定时器会一直空转；而切回前台必然触发这条通知，已经够了。
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refresh()
        }
    }

    private func tileWidthLabel(_ width: Int) -> String {
        switch width {
        case 36: return L10n.tr("超紧凑（36pt）", "Extra compact (36pt)")
        case 40: return L10n.tr("紧凑（40pt）", "Compact (40pt)")
        case 48: return L10n.tr("稍宽（48pt）", "Slightly wide (48pt)")
        case 56: return L10n.tr("适中（56pt）", "Medium (56pt)")
        case 70: return L10n.tr("较宽（70pt）", "Relaxed (70pt)")
        case 84: return L10n.tr("宽大（84pt）", "Wide (84pt)")
        case 100: return L10n.tr("超宽（100pt）", "Extra wide (100pt)")
        default: return "\(width)pt"
        }
    }

    private func pickAvatarImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            _ = BadgeAvatarStorage.save(from: url)
        }
    }
}


// MARK: - 配对智能体页

/// 三块：说明、给智能体的提示词（复制）、配对列表（只有已经配对的智能体；取消配对也是复制提示词交给它）。
struct PairingPage: View {
    @State private var copied = false
    @State private var copiedUnpair: String?
    /// 取消配对（passive）后要让列表重新读一遍登记。
    @State private var listRevision = 0

    var body: some View {
        Form {
            Section(L10n.tr("说明", "How it works")) {
                Text(L10n.tr("""
                    让任何有自主能力的智能体（Claude Code、Codex、WorkBuddy、Antigravity、豆包、千问……）自己接进来：
                    1. 复制下面的提示词，粘贴给它。
                    2. 它会自己查它的软件怎么挂 hook（没有 hook 就写进它的长期指令），改配置前先备份，并告诉你每一步做了什么。
                    3. 它验证通过后会出现在下面的列表里，之后它工作时，所在 App 的图标就会有动画。
                    如果它的软件要你审核或信任新增的 hook，按它说的点一下就行。不想用了，在列表里复制“取消配对提示词”交给它。
                    """,
                    """
                    Let any capable agent (Claude Code, Codex, WorkBuddy, Antigravity, Doubao, Qwen…) connect itself:
                    1. Copy the prompt below and paste it to the agent.
                    2. It looks up how its app does hooks (or, without hooks, writes to its long-term instructions), backs up its config first, and tells you every step.
                    3. Once it passes verification it appears in the list below; from then on, the icon of its app animates while it works.
                    If its app asks you to review or trust a new hook, just click as it says. To stop, copy the unpair prompt from the list and hand it to the agent.
                    """))
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section(L10n.tr("提示词", "Prompt")) {
                ScrollView {
                    Text(AgentPairingPrompt.text())
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(height: 150)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Spacer()
                    Button(copied ? L10n.tr("已复制 ✓", "Copied ✓") : L10n.tr("复制提示词", "Copy prompt")) {
                        copy(AgentPairingPrompt.text())
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }

            Section(L10n.tr("配对列表", "Paired agents")) {
                // 每 3 秒重读一次登记和最近事件，智能体登记、发来事件或撤销后这里自己更新。
                TimelineView(.periodic(from: .now, by: 3)) { _ in
                    list
                }
                HStack {
                    Spacer()
                    Button(L10n.tr("清除动画状态", "Clear animation states")) { AgentMonitor.shared.resetAll() }
                        .buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var list: some View {
        let _ = listRevision
        let activity = AgentRegistry.lastActivity()
        let paired = AgentRegistry.load()
        ForEach(paired) { agent in
            let seen = activity[agent.id]
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Label(agent.name, systemImage: seen != nil ? "checkmark.circle.fill" : "clock")
                        .foregroundStyle(seen != nil ? Color.green : Color.orange)
                    if !agent.method.isEmpty { Text(agent.method).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    if let host = seen?.bundleID {
                        Button(L10n.tr("试一下", "Try it")) { AgentMonitor.shared.simulate(bundleID: host) }
                    }
                    if agent.method == "passive" {
                        // 没改过任何配置，没什么要让它还原的：直接删登记，App 也不再看它。
                        Button(L10n.tr("取消配对", "Unpair")) {
                            AgentRegistry.remove(id: agent.id)
                            listRevision += 1
                        }
                    } else {
                        Button(copiedUnpair == agent.id ? L10n.tr("已复制 ✓", "Copied ✓") : L10n.tr("复制取消配对提示词", "Copy unpair prompt")) {
                            copy(AgentPairingPrompt.unpairText(agent))
                            copiedUnpair = agent.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedUnpair = nil }
                        }
                    }
                }
                Text(status(seen)).font(.caption).foregroundStyle(.secondary)
            }
        }
        if paired.isEmpty {
            Text(L10n.tr("还没有配对的智能体", "No paired agents yet")).foregroundStyle(.secondary)
        }
    }

    private func status(_ seen: AgentActivity?) -> String {
        guard let seen else { return L10n.tr("待验证：还没收到它发来的事件", "Pending: no events received yet") }
        // “几分钟前”按 App 里选的语言显示，不跟系统语言（英文界面不能冒出“分钟前”）。
        let formatter = RelativeDateTimeFormatter()
        if L10n.language != .system { formatter.locale = Locale(identifier: L10n.language.rawValue) }
        let ago = formatter.localizedString(for: seen.date, relativeTo: Date())
        var app = ""
        if let id = seen.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            app = " · " + FileManager.default.displayName(atPath: url.path)
        } else if seen.bundleID == nil {
            app = " · " + L10n.tr("没找到所在 App，图标不会有动画", "host app not found — no icon animation")
        }
        return L10n.tr("已验证：\(ago) 收到事件\(app)", "Verified: event received \(ago)\(app)")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
