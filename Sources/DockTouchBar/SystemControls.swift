import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics

/// 全局屏幕亮度与系统默认输出设备音量控制，外加原生 OSD 浮窗提示（运行时按需解析，不强依赖私有框）。
enum SystemControls {
    static let step: Float = 1.0 / 16.0

    // MARK: - 屏幕亮度（DisplayServices）

    private typealias CanChangeFn = @convention(c) (UInt32) -> Bool
    private typealias GetBrightnessFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (UInt32, Float) -> Int32

    private static let displayServicesHandle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static let canChangeBrightnessFn: CanChangeFn? = displayServicesHandle
        .flatMap { dlsym($0, "DisplayServicesCanChangeBrightness") }
        .map { unsafeBitCast($0, to: CanChangeFn.self) }

    private static let getBrightnessFn: GetBrightnessFn? = displayServicesHandle
        .flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: GetBrightnessFn.self) }

    private static let setBrightnessFn: SetBrightnessFn? = displayServicesHandle
        .flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: SetBrightnessFn.self) }

    static var isBrightnessAvailable: Bool {
        getBrightnessFn != nil && setBrightnessFn != nil
    }

    static func currentBrightness() -> Float? {
        guard let getFn = getBrightnessFn else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(8, &ids, &count) == .success else { return nil }
        let mainID = CGMainDisplayID()
        let ordered = [mainID] + ids.prefix(Int(count)).filter { $0 != mainID }
        for id in ordered {
            let supported = canChangeBrightnessFn?(id) ?? (CGDisplayIsBuiltin(id) != 0)
            guard supported else { continue }
            var current: Float = 0
            if getFn(id, &current) == 0 {
                return clamp(current)
            }
        }
        return nil
    }

    @discardableResult
    static func adjustBrightness(delta: Float) -> Bool {
        guard let getFn = getBrightnessFn, let setFn = setBrightnessFn else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(8, &ids, &count) == .success else { return false }

        var changed = false
        for id in ids.prefix(Int(count)) {
            let supported = canChangeBrightnessFn?(id) ?? (CGDisplayIsBuiltin(id) != 0)
            guard supported else { continue }
            var current: Float = 0
            guard getFn(id, &current) == 0 else { continue }
            let target = clamp(current + delta)
            if setFn(id, target) == 0 {
                changed = true
                SystemOSD.showBrightness(level: target, displayID: id)
            }
        }
        return changed
    }

    // MARK: - 系统全局音量（CoreAudio 默认输出设备）

    static func currentVolumeState() -> (level: Float, muted: Bool)? {
        guard let deviceID = defaultOutputDeviceID() else { return nil }
        let muted = isMuted(deviceID: deviceID)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &volAddr) else {
            return (muted ? 0 : 1, muted)
        }
        var current: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &size, &current) == noErr else {
            return (muted ? 0 : 1, muted)
        }
        return (clamp(current), muted || current <= 0.001)
    }

    @discardableResult
    static func adjustVolume(delta: Float) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &volAddr) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &volAddr, &settable) == noErr,
              settable.boolValue else { return false }

        var current: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &size, &current) == noErr else { return false }

        var wasMuted = isMuted(deviceID: deviceID)
        var target = clamp(current + delta)

        // 静音状态下点“音量 +”，取消静音并至少恢复一格或原音量。
        if delta > 0, wasMuted {
            setMute(deviceID: deviceID, muted: false)
            wasMuted = false
            if current > 0.01 { target = current }
        }

        var next = Float32(target)
        guard AudioObjectSetPropertyData(deviceID, &volAddr, 0, nil, size, &next) == noErr else { return false }

        let nowMuted: Bool
        if target <= 0.001 {
            setMute(deviceID: deviceID, muted: true)
            nowMuted = true
        } else {
            nowMuted = wasMuted
        }
        SystemOSD.showVolume(level: target, muted: nowMuted)
        return true
    }

    /// 零轮询监听系统默认输出设备切换、音量及静音状态变化（供 Touch Bar 静音图标即时同步）。
    final class AudioObserver {
        private let queue = DispatchQueue.main
        private var onChange: () -> Void
        private var isRunning = false
        private var observedDeviceID: AudioDeviceID = kAudioDeviceUnknown
        private var systemBlock: AudioObjectPropertyListenerBlock?
        private var deviceBlock: AudioObjectPropertyListenerBlock?

        init(onChange: @escaping () -> Void) {
            self.onChange = onChange
        }

        deinit {
            stop()
        }

        func start() {
            guard !isRunning else { return }
            isRunning = true
            let sysBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.rebindDeviceListener()
                self?.onChange()
            }
            systemBlock = sysBlock
            var defaultAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddr, queue, sysBlock)
            rebindDeviceListener()
        }

        func stop() {
            guard isRunning else { return }
            isRunning = false
            if let sysBlock = systemBlock {
                var defaultAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddr, queue, sysBlock)
                systemBlock = nil
            }
            unbindDeviceListener()
        }

        private func rebindDeviceListener() {
            unbindDeviceListener()
            guard isRunning, let dev = SystemControls.defaultOutputDeviceID() else { return }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.onChange()
            }
            deviceBlock = block
            observedDeviceID = dev
            for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
                var addr = AudioObjectPropertyAddress(
                    mSelector: selector,
                    mScope: kAudioDevicePropertyScopeOutput,
                    mElement: kAudioObjectPropertyElementMain
                )
                if AudioObjectHasProperty(dev, &addr) {
                    AudioObjectAddPropertyListenerBlock(dev, &addr, queue, block)
                }
            }
        }

        private func unbindDeviceListener() {
            guard observedDeviceID != kAudioDeviceUnknown, let block = deviceBlock else { return }
            for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
                var addr = AudioObjectPropertyAddress(
                    mSelector: selector,
                    mScope: kAudioDevicePropertyScopeOutput,
                    mElement: kAudioObjectPropertyElementMain
                )
                if AudioObjectHasProperty(observedDeviceID, &addr) {
                    AudioObjectRemovePropertyListenerBlock(observedDeviceID, &addr, queue, block)
                }
            }
            observedDeviceID = kAudioDeviceUnknown
            deviceBlock = nil
        }
    }

    private static func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return status == noErr && deviceID != kAudioDeviceUnknown ? deviceID : nil
    }

    private static func isMuted(deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr else { return false }
        return muted != 0
    }

    private static func setMute(deviceID: AudioDeviceID, muted: Bool) {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr,
              settable.boolValue else { return }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &value)
    }

    private static func clamp(_ value: Float) -> Float {
        min(1, max(0, value))
    }
}

/// 运行时按需加载 OSD.framework，调出系统原生的亮度 / 音量浮窗格；系统删掉接口时静默跳过。
private enum SystemOSD {
    private typealias ShowImageIMP = @convention(c) (
        AnyObject, Selector, Int64, UInt32, UInt32, UInt32, UInt32, UInt32, Bool
    ) -> Void

    private static let showSel = NSSelectorFromString(
        "showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:"
    )

    private static let manager: AnyObject? = {
        _ = dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY)
        guard let cls = NSClassFromString("OSDManager") as? NSObject.Type else { return nil }
        let sharedSel = NSSelectorFromString("sharedManager")
        guard cls.responds(to: sharedSel) else { return nil }
        return cls.perform(sharedSel)?.takeUnretainedValue()
    }()

    private static let showIMP: ShowImageIMP? = {
        guard let manager = manager as? NSObject,
              let method = class_getInstanceMethod(type(of: manager), showSel) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: ShowImageIMP.self)
    }()

    static func showBrightness(level: Float, displayID: CGDirectDisplayID) {
        show(image: 1, displayID: displayID, level: level)
    }

    static func showVolume(level: Float, muted: Bool) {
        let displayID = CGMainDisplayID()
        if muted || level <= 0.001 {
            show(image: 4, displayID: displayID, level: 0)
        } else {
            show(image: 3, displayID: displayID, level: level)
        }
    }

    private static func show(image: Int64, displayID: CGDirectDisplayID, level: Float) {
        guard let manager, let showIMP else { return }
        let total: UInt32 = 16
        let filled = min(total, UInt32(max(0, (level * Float(total)).rounded())))
        showIMP(manager, showSel, image, displayID, 0x1f4, 1000, filled, total, false)
    }
}
