import AppKit
import ApplicationServices

/// “窗口居中 / 最大化”按钮：对当前最前面 App 的窗口，第一下居中，再点一下最大化，再点又回到居中，来回切换。
/// 每次点之前先读窗口现在的位置和大小，判断它此刻是什么样子，再决定这一下做什么：
/// - 现在是居中的样子 → 最大化；
/// - 现在是最大化的样子 → 居中；
/// - 别的样子（用户自己拖过、换了个 App、换了个窗口……）→ 先居中。
/// 全部走公开的辅助功能接口（读/写窗口的位置和大小），没有私有 API。
///
/// “最大化”是铺满所在屏幕的可用区域（菜单栏和 Dock 还在），不是 macOS 的原生全屏：
/// 原生全屏会新开一个桌面、动画要将近一秒，还会和跨桌面切换互相干扰。
enum WindowPlacer {
    /// 这一下点下去会做什么，也就是按钮该显示哪个图标。
    enum Action {
        case center
        case maximize
    }

    private enum State {
        case centered
        case maximized
        case free
    }

    private static let queue = DispatchQueue(label: "com.maohuhu.docktouchbar.placer", qos: .userInitiated)
    /// 判断“现在就是居中 / 最大化的样子”时允许的误差（pt）。窗口边框、取整都会让数字差几个点。
    private static let tolerance: CGFloat = 8
    /// 我们自己摆过的窗口，最后实际是什么样。有的 App 有最小 / 最大尺寸，摆出来和算出来的不完全一样；
    /// 不记下来的话，这种窗口永远认不出自己是“居中的”，就会一直居中、最大化不了。只在 `queue` 上访问。
    private static var placed: [(window: AXUIElement, action: Action, frame: CGRect)] = []

    /// 点了按钮：按窗口现在的样子居中或最大化。`done` 在主线程回调，参数是“再点一下会做什么”。
    /// 高度：屏幕可用高度（去掉菜单栏和 Dock）的 `heightPercent`%。
    /// 宽度：`widthPercent` 为 0 时和高度一样（正方形），否则是屏幕可用宽度的 `widthPercent`%。
    static func toggleFrontmost(heightPercent: Int, widthPercent: Int, done: @escaping (Action) -> Void) {
        guard AXIsProcessTrusted() else {
            AppSwitcher.requestAccessibilityAccess()
            return
        }
        guard let pid = frontmostPID() else { return }
        let layout = ScreenLayout.captureOnMain()
        queue.async {
            // 刚切到前台的 App 窗口可能还没就绪，最多等 1 秒。
            let deadline = Date().addingTimeInterval(1)
            repeat {
                if let target = focusedTarget(pid: pid), let info = inspect(target.window, layout, heightPercent, widthPercent) {
                    let action = info.state == .centered && info.resizable ? Action.maximize : .center
                    perform(action, on: target.window, app: target.app, info: info, heightPercent, widthPercent)
                    let next = inspect(target.window, layout, heightPercent, widthPercent).map(action(after:)) ?? .center
                    DispatchQueue.main.async { done(next) }
                    return
                }
                Thread.sleep(forTimeInterval: 0.1)
            } while Date() < deadline
        }
    }

    /// 只看不动：最前面 App 的窗口现在是什么样，再点一下会做什么。用来让按钮的图标跟着窗口变。
    /// 没有权限、最前面是自己、找不到窗口时，不回调（图标保持原样）或按“居中”回调。
    static func nextAction(heightPercent: Int, widthPercent: Int, done: @escaping (Action) -> Void) {
        guard AXIsProcessTrusted() else {
            DispatchQueue.main.async { done(.center) }
            return
        }
        guard let pid = frontmostPID() else { return }
        let layout = ScreenLayout.captureOnMain()
        queue.async {
            let next = focusedTarget(pid: pid)
                .flatMap { inspect($0.window, layout, heightPercent, widthPercent) }
                .map(action(after:)) ?? .center
            DispatchQueue.main.async { done(next) }
        }
    }

    private static func frontmostPID() -> pid_t? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID else { return nil }
        return app.processIdentifier
    }

    private static func action(after info: Info) -> Action {
        info.state == .centered && info.resizable ? .maximize : .center
    }

    // MARK: - 屏幕布局快照（主线程读取，避免后台线程访问 NSScreen）

    private struct ScreenLayout {
        let screens: [(full: CGRect, visible: CGRect)]
        let fallback: CGRect?

        static func captureOnMain() -> ScreenLayout {
            if Thread.isMainThread { return capture() }
            return DispatchQueue.main.sync { capture() }
        }

        private static func capture() -> ScreenLayout {
            let all = NSScreen.screens
            let primaryHeight = all.first?.frame.height ?? 0
            let menuBar = all.first.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 0
            func mapScreen(_ screen: NSScreen) -> (full: CGRect, visible: CGRect) {
                let full = screenRect(screen.frame, primaryHeight)
                var area = screenRect(screen.visibleFrame, primaryHeight)
                // 每块屏幕有自己的菜单栏时，副屏的 visibleFrame 有时不扣掉它：按主屏菜单栏的高度补扣，窗口才不会顶到菜单栏下面被系统推挪。
                if area.minY < full.minY + menuBar {
                    area = CGRect(x: area.minX, y: full.minY + menuBar, width: area.width,
                                  height: area.maxY - (full.minY + menuBar))
                }
                return (full, area)
            }
            let mapped = all.map(mapScreen)
            let fallback = NSScreen.main.map { mapScreen($0).visible } ?? mapped.first?.visible
            return ScreenLayout(screens: mapped, fallback: fallback)
        }

        /// 窗口所在屏幕的可用区域（去掉菜单栏和 Dock），用辅助功能的坐标：主屏左上角为原点、向下为正。
        func visibleArea(containing window: CGRect) -> CGRect? {
            let center = CGPoint(x: window.midX, y: window.midY)
            return screens.first { $0.full.contains(center) }?.visible ?? fallback
        }
    }

    // MARK: - 判断窗口现在的样子

    private struct Info {
        let frame: CGRect
        let area: CGRect
        let resizable: Bool
        let state: State
    }

    /// 全屏（macOS 原生全屏）的窗口不动，返回 nil。
    private static func inspect(_ window: AXUIElement, _ layout: ScreenLayout, _ heightPercent: Int, _ widthPercent: Int) -> Info? {
        var fullScreen: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &fullScreen) == .success,
           (fullScreen as? Bool) == true { return nil }
        guard let current = frame(of: window), let area = layout.visibleArea(containing: current) else { return nil }

        var settable = DarwinBoolean(false)
        let resizable = AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &settable) == .success && settable.boolValue

        let state: State
        if near(current, area) {
            state = .maximized
        } else if near(current, centeredRect(in: area, heightPercent, widthPercent)) {
            state = .centered
        } else if let record = placed.first(where: { CFEqual($0.window, window) }), near(current, record.frame) {
            state = record.action == .center ? .centered : .maximized
        } else {
            state = .free
        }
        return Info(frame: current, area: area, resizable: resizable, state: state)
    }

    private static func near(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = WindowPlacer.tolerance) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    /// 居中后的样子：在 `area` 正中间。
    private static func centeredRect(in area: CGRect, _ heightPercent: Int, _ widthPercent: Int) -> CGRect {
        let height = min(area.height * CGFloat(heightPercent) / 100, area.height).rounded()
        let width = (widthPercent == 0 ? min(height, area.width) : min(area.width * CGFloat(widthPercent) / 100, area.width)).rounded()
        return CGRect(x: (area.midX - width / 2).rounded(), y: (area.midY - height / 2).rounded(), width: width, height: height)
    }

    private static func centeredOrigin(for size: CGSize, in area: CGRect) -> CGPoint {
        CGPoint(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded())
    }

    // MARK: - 摆窗口

    private static func perform(_ action: Action, on window: AXUIElement, app: AXUIElement, info: Info, _ heightPercent: Int, _ widthPercent: Int) {
        let area = info.area
        withoutEnhancedUI(app: app) {
            // 不能改大小的窗口（计算器、有的设置窗口）只挪位置：把它原来的大小摆到正中间。
            guard info.resizable else {
                if let current = frame(of: window) {
                    setPosition(window, centeredOrigin(for: current.size, in: area))
                    remember(window, .center, before: info.frame, area: area)
                }
                return
            }
            let target = action == .maximize ? area : centeredRect(in: area, heightPercent, widthPercent)

            // 放大时先挪位置再改大小：反过来的话，窗口先变大、右/底边可能伸出屏幕，系统会把尺寸压回去。
            // 缩小时先改大小再挪位置：反过来的话，最大化窗口先往右下挪会顶到屏边被系统推回。
            let shrinking = target.width <= info.frame.width && target.height <= info.frame.height
            func applyTarget() {
                if shrinking {
                    setSize(window, target.size)
                    setPosition(window, target.origin)
                } else {
                    setPosition(window, target.origin)
                    setSize(window, target.size)
                }
            }
            applyTarget()

            // 有的 App 有最小/最大尺寸或调整异步；确认是否已到位，若尺寸被屏边截断则补做一次位置+尺寸，
            // 尺寸稳定后再按实际大小居中。
            var lastSize = CGSize.zero
            var retriedSize = false
            for attempt in 0..<8 {
                if let current = frame(of: window), near(current, target, tolerance: 2) {
                    break
                }
                Thread.sleep(forTimeInterval: 0.05)
                guard let current = frame(of: window) else { continue }
                if near(current, target, tolerance: 2) { break }

                let sizeOff = abs(current.width - target.width) > 2 || abs(current.height - target.height) > 2
                if sizeOff && !retriedSize && attempt >= 1 {
                    retriedSize = true
                    applyTarget()
                    lastSize = current.size
                    continue
                }

                let centered = centeredOrigin(for: current.size, in: area)
                if abs(current.minX - centered.x) > 1 || abs(current.minY - centered.y) > 1 {
                    setPosition(window, centered)
                }
                if current.size == lastSize { break }
                lastSize = current.size
            }
            remember(window, action, before: info.frame, area: area)
        }
    }

    /// 临时关闭目标 App 的 `AXEnhancedUserInterface`：语音输入、读屏、效率工具等常会打开它，
    /// 打开时 macOS 会给辅助功能的挪动/改大小套上异步动画并按旧原点裁剪尺寸，导致 Chrome/Electron 等窗口
    /// 抖一下就卡在半大不小的尺寸，无法最大化。Chrome 写该属性时即使实际已生效也会返回 `notImplemented`，
    /// 所以不依赖返回值，移动/缩放结束后恢复原值即可。
    private static func withoutEnhancedUI(app: AXUIElement, _ body: () -> Void) {
        let attr = "AXEnhancedUserInterface" as CFString
        var value: CFTypeRef?
        let wasEnabled = AXUIElementCopyAttributeValue(app, attr, &value) == .success && (value as? Bool) == true
        if wasEnabled {
            AXUIElementSetAttributeValue(app, attr, kCFBooleanFalse)
        }
        defer {
            if wasEnabled {
                AXUIElementSetAttributeValue(app, attr, kCFBooleanTrue)
            }
        }
        body()
    }

    /// 记下这个窗口摆完之后实际的样子；如果最大化明显失败（既没铺满也没变大），不写入错误缓存以免把后续切换卡死。
    private static func remember(_ window: AXUIElement, _ action: Action, before: CGRect, area: CGRect) {
        placed.removeAll { CFEqual($0.window, window) }
        guard let actual = frame(of: window) else { return }
        if action == .maximize,
           !near(actual, area),
           actual.width <= before.width + tolerance && actual.height <= before.height + tolerance {
            return
        }
        placed.append((window, action, actual))
        if placed.count > 8 { placed.removeFirst() }
    }

    // MARK: - 辅助功能的读写

    private static func focusedTarget(pid: pid_t) -> (app: AXUIElement, window: AXUIElement)? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
               let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (element, value as! AXUIElement)
            }
        }
        return nil
    }

    private static func screenRect(_ rect: CGRect, _ primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var position = CGPoint.zero, size = CGSize.zero
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let p = value, AXValueGetValue(p as! AXValue, .cgPoint, &position),
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success,
              let s = value, AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private static func setSize(_ window: AXUIElement, _ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }

    private static func setPosition(_ window: AXUIElement, _ origin: CGPoint) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
    }
}
