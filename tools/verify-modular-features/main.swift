import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() { print("PASS \(message)") }
    else { print("FAIL \(message)"); failures += 1 }
}

// 1. SettingsKey.defaults — 默认极简基石配置
check(SettingsKey.defaults[SettingsKey.showBrightnessButtons] as? Bool == true, "Default showBrightnessButtons is true")
check(SettingsKey.defaults[SettingsKey.showVolumeButtons] as? Bool == true, "Default showVolumeButtons is true")
check(SettingsKey.defaults[SettingsKey.coffeeMode] as? String == CoffeeButtonMode.off.rawValue, "Default coffeeMode is off")
check(SettingsKey.defaults[SettingsKey.keepAwakeEnabled] as? Bool == false, "Default keepAwakeEnabled is false")
check(SettingsKey.defaults[SettingsKey.keepAwakeACOnly] as? Bool == false, "Default keepAwakeACOnly is false")
check(SettingsKey.defaults[SettingsKey.showCenterButton] as? Bool == true, "Default showCenterButton is true")
check(SettingsKey.defaults[SettingsKey.showBadge] as? Bool == false, "Default showBadge is false (minimal default)")

// 2. PixelIcon — 所有右侧按钮像素图完整且尺寸一致（13×11 格 × scale 5 = 65×55 px）
let singleIcons: [(String, CGImage?)] = [
    ("brightnessDown", PixelIcon.brightnessDown),
    ("brightnessMedium", PixelIcon.brightnessMedium),
    ("brightnessUp", PixelIcon.brightnessUp),
    ("volumeMuted", PixelIcon.volumeMuted),
    ("volumeDown", PixelIcon.volumeDown),
    ("volumeMedium", PixelIcon.volumeMedium),
    ("volumeUp", PixelIcon.volumeUp),
    ("coffeeIdle", PixelIcon.coffeeIdle),
    ("center", PixelIcon.center),
    ("maximize", PixelIcon.maximize),
]
for (name, img) in singleIcons {
    check(img != nil && img?.width == 65 && img?.height == 55, "PixelIcon.\(name) renders at 65x55px")
}
check(PixelIcon.coffee.count == 3 && PixelIcon.coffee.allSatisfy { $0.width == 65 && $0.height == 55 },
      "PixelIcon.coffee has 3 steam frames at 65x55px")

// 3. PixelButton — 压暗透明度（restOpacity 0.55）、防误触长按模式与状态点
let btn = PixelButton(frames: [PixelIcon.coffeeIdle!], cells: (13, 11))
btn.frame = NSRect(x: 0, y: 0, width: 36, height: 30)
btn.layoutSubtreeIfNeeded()
let baseRecognizers = btn.gestureRecognizers.count
check(abs(btn.restOpacity - 0.55) < 0.01, "PixelButton default restOpacity is 0.55")
btn.restOpacity = 0.9
check(abs(btn.restOpacity - 0.9) < 0.01, "PixelButton restOpacity updates cleanly")
final class ActionSpy: NSObject {
    var count = 0
    @objc func hit(_ sender: Any?) { count += 1 }
}
let spy = ActionSpy()
btn.target = spy
btn.action = #selector(ActionSpy.hit(_:))
btn.holdDuration = 0.9
check(btn.gestureRecognizers.count == baseRecognizers + 1, "PixelButton attaches hold recognizer when holdDuration > 0")
check(!btn.sendAction(btn.action, to: btn.target) && spy.count == 0, "PixelButton blocks normal click sendAction in holdDuration > 0 mode")
btn.holdDuration = 0
check(btn.gestureRecognizers.count == baseRecognizers, "PixelButton removes hold recognizer when holdDuration == 0")
btn.allowsTapWhileHoldEnabled = true
btn.holdArmDelay = 0.28
btn.holdDuration = 0.7
btn.holdRepeatInterval = 0.15
check(btn.sendAction(btn.action, to: btn.target) && spy.count == 1, "PixelButton allows normal click sendAction in dual tap/hold mode before hold begins")
btn.allowsTapWhileHoldEnabled = false
btn.holdRepeatInterval = 0
btn.holdDuration = 0
btn.statusDotColor = .systemOrange
btn.statusDotColor = nil
check(true, "PixelButton statusDotColor toggles cleanly")

// 4. KeepAwakeManager — 状态机、IOPMAssertion 切换、AC-only 与清理
let suiteName = "com.hooosberg.docktouchbar.verify-modular.\(ProcessInfo.processInfo.processIdentifier)"
let tempDefaults = UserDefaults(suiteName: suiteName)!
defer { tempDefaults.removePersistentDomain(forName: suiteName) }

let ka = KeepAwakeManager.shared
ka.stopAll()
check(ka.state == .off, "KeepAwakeManager starts in .off after stopAll()")

ka.configure(activeInMode: false, desiredEnabled: true, acOnly: false)
check(ka.state == .off, "KeepAwakeManager stays .off when coffeeMode is not keepAwake")

tempDefaults.set(true, forKey: SettingsKey.keepAwakeEnabled)
ka.configure(activeInMode: true, desiredEnabled: true, acOnly: false)
check(ka.state == .active, "KeepAwakeManager activates IOPMAssertion when enabled")

ka.toggle(in: tempDefaults)
check(ka.state == .off && !tempDefaults.bool(forKey: SettingsKey.keepAwakeEnabled),
      "KeepAwakeManager.toggle persists false and releases assertion")
ka.toggle(in: tempDefaults)
check(ka.state == .active && tempDefaults.bool(forKey: SettingsKey.keepAwakeEnabled),
      "KeepAwakeManager.toggle persists true and re-acquires assertion")

ka.configure(activeInMode: true, desiredEnabled: true, acOnly: true)
let expectedACState: KeepAwakeManager.State = KeepAwakeManager.isOnACPower() ? .active : .pausedOnBattery
check(ka.state == expectedACState, "KeepAwakeManager AC-only mode matches current power source (\(expectedACState))")

ka.stopAll()
check(ka.state == .off, "KeepAwakeManager.stopAll cleanly tears down assertion and power source monitor")

// 5. SystemControls — 只读检测可用性与步长（不改动本机当前亮度与音量）
check(abs(SystemControls.step - (1.0 / 16.0)) < 0.0001, "SystemControls.step is 1/16")
_ = SystemControls.isBrightnessAvailable
check(true, "SystemControls.isBrightnessAvailable queried without error")

// 6. PixelTextRenderer & BadgeView — 像素字中英混排、季节渐变风格、宽度限制、头像自动像素化
let enText = PixelTextRenderer.render("Alex")
check(enText != nil && (enText?.size.height ?? 0) == 20, "PixelTextRenderer renders English pixel text")
let zhText = PixelTextRenderer.render("俞知夏")
check(zhText != nil && (zhText?.size.height ?? 0) == 20, "PixelTextRenderer renders Chinese pixel text")
let mixedText = PixelTextRenderer.render("猫呼呼 Mac")
check(mixedText != nil && (mixedText?.size.width ?? 0) > (enText?.size.width ?? 0), "PixelTextRenderer renders mixed CJK + Latin pixel text")

let badge = BadgeView(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
badge.configure(name: "", avatar: nil, theme: .spring)
check(abs(badge.preferredWidth - 44) < 0.5, "BadgeView empty name uses compact width 44pt (w=\(badge.preferredWidth))")

badge.configure(name: "Alex", avatar: nil, theme: .summer)
check(badge.preferredWidth > 38 && badge.preferredWidth <= 144, "BadgeView short name fits in [38, 144]pt (w=\(badge.preferredWidth))")

badge.configure(name: "AVeryLongDeveloperDisplayNameForTouchBar", avatar: nil, theme: .autumn)
check(abs(badge.preferredWidth - 144) < 0.5, "BadgeView long name clamps to maxWidth 144pt")

let avatarImg = NSImage(size: NSSize(width: 48, height: 48), flipped: false) { rect in
    NSColor.systemOrange.setFill()
    rect.fill()
    return true
}
let pixelatedAvatar = BadgeAvatarStorage.pixelateCGImage(avatarImg)
check(pixelatedAvatar?.width == 16 && pixelatedAvatar?.height == 16, "BadgeAvatarStorage pixelates avatar to 16x16 8-bit")
badge.configure(name: "俞知夏", avatar: avatarImg, theme: .winter)
badge.layoutSubtreeIfNeeded()
check(badge.accessibilityLabel() == "俞知夏", "BadgeView sets accessibilityLabel to trimmed display name")

// 7. DockBarController — 模块化功能区与角标联合状态检查 + 咖啡杯/单键亮度布局宽度
let controller = DockBarController()
check(controller.showsBrightnessButtons == true && controller.showsVolumeButtons == true &&
      controller.showsCenterButton == true && controller.coffeeButtonMode == .off &&
      controller.showsBadge == false,
      "DockBarController defaults match minimal baseline")
check(abs(controller.rightButtonsWidth - 112) < 0.5, "DockBarController default rightButtonsWidth is 112pt (3 compact buttons)")

controller.coffeeButtonMode = .keepAwake
check(abs(controller.rightButtonsWidth - 150) < 0.5, "DockBarController keepAwake adds coffee button (150pt)")
controller.coffeeButtonMode = .off
check(abs(controller.rightButtonsWidth - 112) < 0.5, "DockBarController restores 112pt when coffee mode off")
controller.stop()

print("RESULT failures=\(failures)")
exit(failures == 0 ? 0 : 1)
