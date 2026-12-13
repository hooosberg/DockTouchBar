import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// 咖啡杯按钮在右侧的功能模式。
enum CoffeeButtonMode: String, CaseIterable {
    /// 不显示（默认，保持基础版右区 5 键极简布局）。
    case off
    /// 歇一会儿：临时隐藏 Dock，把 Touch Bar 还给系统 10–60 秒。
    case takeBreak = "break"
    /// 保持唤醒（防休眠，替代 Caffeine）：长按约 1 秒防误触，支持仅接电源时生效并跨重启记忆。
    case keepAwake = "keepAwake"

    static func current(_ defaults: UserDefaults = .standard) -> CoffeeButtonMode {
        guard let raw = defaults.string(forKey: SettingsKey.coffeeMode),
              let mode = CoffeeButtonMode(rawValue: raw) else {
            return .off
        }
        return mode
    }
}

/// 保持唤醒（防休眠）管理器：基于 `IOPMAssertion` 阻止显示器与系统闲置休眠，
/// 搭配 `IOPSNotificationCreateRunLoopSource` 事件驱动监听电源插拔（零轮询、零空闲唤醒）。
final class KeepAwakeManager {
    enum State: Equatable {
        case off
        case active
        case pausedOnBattery
    }

    static let shared = KeepAwakeManager()

    var onStateChange: (() -> Void)?

    private(set) var state: State = .off {
        didSet {
            if oldValue != state { onStateChange?() }
        }
    }

    private var activeInMode = false
    private(set) var desiredEnabled = false
    private var acOnly = false
    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var powerSourceRunLoopSource: CFRunLoopSource?

    private init() {}

    deinit {
        stopMonitoringPowerSource()
        releaseAssertion()
    }

    /// 根据设置同步运行状态（启动时自动恢复上次开启的防休眠状态）。
    func configure(activeInMode: Bool, desiredEnabled: Bool, acOnly: Bool) {
        self.activeInMode = activeInMode
        self.desiredEnabled = desiredEnabled
        self.acOnly = acOnly
        sync()
    }

    func toggle(in defaults: UserDefaults = .standard) {
        let next = !defaults.bool(forKey: SettingsKey.keepAwakeEnabled)
        defaults.set(next, forKey: SettingsKey.keepAwakeEnabled)
        desiredEnabled = next
        sync()
    }

    func stopAll() {
        activeInMode = false
        stopMonitoringPowerSource()
        releaseAssertion()
        state = .off
    }

    private func sync() {
        guard activeInMode, desiredEnabled else {
            stopMonitoringPowerSource()
            releaseAssertion()
            state = .off
            return
        }
        if acOnly {
            startMonitoringPowerSource()
            if Self.isOnACPower() {
                acquireAssertionIfNeeded()
                state = hasAssertion ? .active : .off
            } else {
                releaseAssertion()
                state = .pausedOnBattery
            }
        } else {
            stopMonitoringPowerSource()
            acquireAssertionIfNeeded()
            state = hasAssertion ? .active : .off
        }
    }

    private func acquireAssertionIfNeeded() {
        guard !hasAssertion else { return }
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "DockTouchBar Keep Awake" as CFString,
            &id
        )
        if result == kIOReturnSuccess {
            assertionID = id
            hasAssertion = true
        }
    }

    private func releaseAssertion() {
        guard hasAssertion else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        hasAssertion = false
    }

    private func startMonitoringPowerSource() {
        guard powerSourceRunLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let mgr = Unmanaged<KeepAwakeManager>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { mgr.sync() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = source
    }

    private func stopMonitoringPowerSource() {
        guard let source = powerSourceRunLoopSource else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = nil
    }

    static func isOnACPower() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeRetainedValue() as String? else {
            return true
        }
        return type == "AC Power"
    }
}
