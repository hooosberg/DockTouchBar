import AppKit

/// 右侧功能按钮的像素画图标：白色、8 位机风格，和长按提示里的像素画是一个味道。每格 2.5pt。
/// 咖啡杯有 11 行，2.5pt/格正好在 30pt 的按钮高度里撑到接近顶格（27.5pt）又不溢出；
/// cell 和下面的栅格 scale 要保持 cell×2＝scale（contentsScale 是 2），不然贴图会被非整数倍放大，糊。
enum PixelIcon {
    static let cell: CGFloat = 2.5
    /// 每格在图片里占几个像素（Retina 屏 2 倍）。
    private static let scale = 5

    private static let cupRows = [
        ".#########...",
        ".#.......####",
        ".#########..#",
        ".#########..#",
        ".############",
        "..#######....",
        ".###########.",
    ]

    /// 静止咖啡杯（13×11 格）：无热气，用于“防休眠未开启 / 暂停”状态，一眼就能和冒热气的开启状态区分开。
    static let coffeeIdle: CGImage? = image([
        ".............",
        ".............",
        ".............",
        ".............",
    ] + cupRows)

    /// 咖啡杯（13×11 格）：杯口、咖啡、杯把、托盘；上面 4 行是蒸汽，一共三帧，轮流播放就是热气往上飘。
    static let coffee: [CGImage] = {
        let steam = [
            [".............", "....#...#....", "...#...#.....", "....#...#...."],
            ["...#...#.....", "....#...#....", "...#...#.....", "............."],
            ["....#...#....", "...#...#.....", ".............", "............."],
        ]
        return steam.compactMap { image($0 + cupRows) }
    }()

    /// 屏幕亮度低（13×11 格）：小太阳 + 短光芒，直观表示低亮度（无加减号）。
    static let brightnessDown: CGImage? = image([
        ".............",
        ".............",
        "......#......",
        "....#...#....",
        ".....###.....",
        "...#.###.#...",
        ".....###.....",
        "....#...#....",
        "......#......",
        ".............",
        ".............",
    ])

    /// 屏幕亮度中（13×11 格）：中太阳 + 中光芒，随屏幕亮度在低/中/高三档之间同步切换。
    static let brightnessMedium: CGImage? = image([
        ".............",
        "......#......",
        "...#.....#...",
        ".....###.....",
        "....#####....",
        ".#..#####..#.",
        "....#####....",
        ".....###.....",
        "...#.....#...",
        "......#......",
        ".............",
    ])

    /// 屏幕亮度高（13×11 格）：大太阳 + 长光芒，与小/中太阳形成直观大小对比（无加减号）。
    static let brightnessUp: CGImage? = image([
        "......#......",
        "..#...#...#..",
        "...#.....#...",
        ".....###.....",
        "....#####....",
        ".##.#####.##.",
        "....#####....",
        ".....###.....",
        "...#.....#...",
        "..#...#...#..",
        "......#......",
    ])

    /// 全局音量静音（13×11 格）：扬声器 + 斜线，与系统静音 / 零音量状态同步。
    static let volumeMuted: CGImage? = image([
        ".............",
        "..#..........",
        "...#...#.....",
        "....#.##.....",
        "...#.#.#.....",
        "...##.#......",
        "...###.#.....",
        "......#.#....",
        ".........#...",
        "..........#..",
        ".............",
    ])

    /// 全局音量减（13×11 格）：扬声器 + 1 道短声波（无加减号）。
    static let volumeDown: CGImage? = image([
        ".............",
        ".............",
        "......#......",
        ".....##......",
        "...####.#....",
        "...####..#...",
        "...####.#....",
        ".....##......",
        "......#......",
        ".............",
        ".............",
    ])

    /// 全局音量中（13×11 格）：扬声器 + 2 道声波，随系统音量在 静音 / 低 / 中 / 高 四档之间同步。
    static let volumeMedium: CGImage? = image([
        ".............",
        ".............",
        "....#........",
        "...##....#...",
        ".####.#...#..",
        ".####..#..#..",
        ".####.#...#..",
        "...##....#...",
        "....#........",
        ".............",
        ".............",
    ])

    /// 全局音量加（13×11 格）：扬声器 + 3 道声波（无加减号）。
    static let volumeUp: CGImage? = image([
        ".............",
        ".........#...",
        "...#......#..",
        "..##...#...#.",
        "####.#..#..#.",
        "####..#.#..#.",
        "####.#..#..#.",
        "..##...#...#.",
        "...#......#..",
        ".........#...",
        ".............",
    ])

    /// 窗口居中（13×11 格，图形本身还是 9 行，上面垫两行空的）：四个角的取景框，中间一个居中的窗口。
    /// 垫的两行空的是为了和咖啡杯（13×11）一样高——两个按钮的图形底边都贴着按钮下边，垫过之后顶边也就对齐了。
    static let center: CGImage? = image([
        ".............",
        ".............",
        "###.......###",
        "#...........#",
        "#...........#",
        "...#######...",
        "...#######...",
        "...#######...",
        "#...........#",
        "#...........#",
        "###.......###",
    ])

    /// 窗口最大化（13×11 格，同上垫两行）：一个闭合的外框，里面一块几乎铺满的窗口。和居中的取景框一眼能分开。
    static let maximize: CGImage? = image([
        ".............",
        ".............",
        "#############",
        "#...........#",
        "#.#########.#",
        "#.#########.#",
        "#.#########.#",
        "#.#########.#",
        "#.#########.#",
        "#...........#",
        "#############",
    ])

    /// `#` 画成白色的一格，其他留空。
    private static func image(_ art: [String]) -> CGImage? {
        guard let width = art.first?.count,
              let context = CGContext(data: nil, width: width * scale, height: art.count * scale, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 0.92)
        for (row, line) in art.enumerated() {
            for (column, ch) in line.enumerated() where ch == "#" {
                context.fill(CGRect(x: column * scale, y: (art.count - 1 - row) * scale, width: scale, height: scale))
            }
        }
        return context.makeImage()
    }
}

/// 只画一幅像素画的按钮。
/// - 默认静止透明度为 `0.55`（压暗右侧功能区，不和中间 App 列表抢视觉焦点），按下时亮起提示反馈。
/// - `holdDuration > 0` 时切换为“按住 N 秒触发”模式（底部显示生长进度条，用于防休眠咖啡杯防 Touch ID 误触）。
final class PixelButton: NSButton {
    private let iconLayer = CALayer()
    private let progressTrackLayer = CALayer()
    private let progressFillLayer = CALayer()
    private let statusDotLayer = CALayer()
    private var frames: [CGImage]
    private let iconSize: CGSize
    private let frameDuration: TimeInterval
    private var repeatCount: Float

    private lazy var holdRecognizer: NSPressGestureRecognizer = {
        let r = NSPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))
        r.allowedTouchTypes = .direct
        r.minimumPressDuration = 0.02
        r.allowableMovement = 15
        return r
    }()
    private var holdWork: DispatchWorkItem?
    private var repeatTimer: Timer?
    private var holdBeganAt: Date?
    private var holdCompleted = false
    private var isRepeatingHold = false
    private var suppressTapUntil = Date.distantPast

    /// 静止状态下的透明度（默认 0.55 压暗右区，保持中心 App 列表视觉主权）。
    var restOpacity: Float = 0.55 {
        didSet {
            if !isHighlighted { iconLayer.opacity = restOpacity }
        }
    }
    var highlightOpacity: Float = 0.95

    /// 触发长按手势前的等待时长（默认 `0.02s` 用于防误触按钮；设为 `0.28s` 时短按会走普通点击 `action`）。
    var holdArmDelay: TimeInterval = 0.02 {
        didSet { holdRecognizer.minimumPressDuration = max(0.01, holdArmDelay) }
    }
    /// 是否允许“短按走单击、长按走 hold”双模式（如单键亮度：单击调亮，长按调暗）。
    var allowsTapWhileHoldEnabled = false

    /// 设为 `> 0` 时启用长按模式：按满 `holdDuration` 秒后调用 `onHoldComplete`。
    var holdDuration: TimeInterval = 0 {
        didSet {
            guard oldValue != holdDuration else { return }
            if holdDuration > 0 {
                if !(gestureRecognizers.contains { $0 === holdRecognizer }) {
                    addGestureRecognizer(holdRecognizer)
                }
            } else {
                cancelHold()
                removeGestureRecognizer(holdRecognizer)
            }
        }
    }
    /// 设为 `> 0` 时，长按倒计时走满后进入连续触发模式，每隔 `holdRepeatInterval` 秒调用 `onHoldRepeat`，直到松手调用 `onHoldRepeatEnded`。
    var holdRepeatInterval: TimeInterval = 0
    var onHoldBegan: (() -> Void)?
    var onHoldComplete: (() -> Void)?
    var onHoldRepeat: (() -> Void)?
    var onHoldRepeatEnded: (() -> Void)?
    var onHoldCancelled: ((TimeInterval) -> Void)?

    /// 底部居中微弱状态点（可选，例如防休眠激活时展示暖色调状态点，平时隐藏）。
    var statusDotColor: NSColor? {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let statusDotColor {
                statusDotLayer.isHidden = false
                statusDotLayer.backgroundColor = statusDotColor.cgColor
            } else {
                statusDotLayer.isHidden = true
            }
            CATransaction.commit()
        }
    }

    init(frames: [CGImage], cells: (columns: Int, rows: Int), frameDuration: TimeInterval = 0.4, repeatCount: Float = 3) {
        self.frames = frames
        self.frameDuration = frameDuration
        self.repeatCount = repeatCount
        iconSize = CGSize(width: CGFloat(cells.columns) * PixelIcon.cell, height: CGFloat(cells.rows) * PixelIcon.cell)
        super.init(frame: .zero)
        title = ""
        isBordered = false
        wantsLayer = true
        iconLayer.contents = frames.first
        iconLayer.contentsScale = 2
        iconLayer.magnificationFilter = .nearest
        iconLayer.minificationFilter = .nearest
        iconLayer.bounds = CGRect(origin: .zero, size: iconSize)
        iconLayer.opacity = restOpacity
        layer?.addSublayer(iconLayer)

        progressTrackLayer.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor
        progressTrackLayer.cornerRadius = 1.25
        progressTrackLayer.isHidden = true
        layer?.addSublayer(progressTrackLayer)

        progressFillLayer.backgroundColor = NSColor.systemOrange.cgColor
        progressFillLayer.cornerRadius = 1.25
        progressFillLayer.isHidden = true
        layer?.addSublayer(progressFillLayer)

        statusDotLayer.cornerRadius = 2
        statusDotLayer.isHidden = true
        layer?.addSublayer(statusDotLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet {
            if holdDuration > 0 && (!allowsTapWhileHoldEnabled || holdBeganAt != nil || isRepeatingHold) { return }
            iconLayer.opacity = isHighlighted ? highlightOpacity : restOpacity
        }
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        // 长按防误触模式下（咖啡杯）吞掉普通单击；双模式下若已触发长按识别或正在连续调节，同样吞掉松手时的单击。
        if holdDuration > 0 {
            if !allowsTapWhileHoldEnabled || holdBeganAt != nil || isRepeatingHold || Date() < suppressTapUntil {
                return false
            }
        }
        return super.sendAction(action, to: target)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // 水平居中；竖直方向贴着按钮下边（和 Dock 图标共用同一条基线），不再上下居中。
        // 落在整数点上，方块的边才利落。
        iconLayer.position = CGPoint(x: (bounds.width / 2).rounded(), y: (iconSize.height / 2).rounded())
        let barW = max(16, bounds.width - 8)
        let barX = ((bounds.width - barW) / 2).rounded()
        progressTrackLayer.frame = CGRect(x: barX, y: 1, width: barW, height: 2.5)
        if progressFillLayer.isHidden {
            progressFillLayer.frame = CGRect(x: barX, y: 1, width: 0, height: 2.5)
        }
        statusDotLayer.frame = CGRect(x: ((bounds.width - 4) / 2).rounded(), y: 0.5, width: 4, height: 4)
        CATransaction.commit()
    }

    /// 换一幅图（居中 ↔ 最大化，或咖啡杯 静止 ↔ 冒烟）。大小和格数要和创建时一样。
    func setFrames(_ frames: [CGImage], repeatCount: Float? = nil) {
        self.frames = frames
        if let repeatCount { self.repeatCount = repeatCount }
        iconLayer.removeAnimation(forKey: "frames")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconLayer.contents = frames.first
        CATransaction.commit()
        startAnimating()
    }

    /// 挂到 Touch Bar 上（重新挂上）时播放几轮，离开窗口时撤掉动画。
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            startAnimating()
        } else {
            cancelHold()
            iconLayer.removeAnimation(forKey: "frames")
        }
    }

    private func startAnimating() {
        guard frames.count > 1 else { return }
        iconLayer.removeAnimation(forKey: "frames")
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames
        animation.calculationMode = .discrete
        animation.duration = frameDuration * Double(frames.count)
        animation.repeatCount = repeatCount
        iconLayer.add(animation, forKey: "frames")
    }

    // MARK: - 长按防误触进度条

    @objc private func handleHold(_ recognizer: NSPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            beginHold()
        case .ended, .cancelled, .failed:
            cancelHold(notify: true)
        default:
            break
        }
    }

    private func beginHold() {
        cancelHold()
        holdCompleted = false
        holdBeganAt = Date()
        suppressTapUntil = Date().addingTimeInterval(holdDuration + 0.5)
        let duration = max(0.2, holdDuration)
        let barW = max(16, bounds.width - 8)
        let barX = ((bounds.width - barW) / 2).rounded()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconLayer.opacity = highlightOpacity
        progressTrackLayer.isHidden = false
        progressFillLayer.isHidden = false
        progressFillLayer.removeAllAnimations()
        progressFillLayer.frame = CGRect(x: barX, y: 1, width: 0, height: 2.5)
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        progressFillLayer.frame = CGRect(x: barX, y: 1, width: barW, height: 2.5)
        CATransaction.commit()

        onHoldBegan?()

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.holdCompleted = true
            self.suppressTapUntil = Date().addingTimeInterval(0.45)
            if self.holdRepeatInterval > 0 {
                self.isRepeatingHold = true
                self.hideProgress(keepBright: true)
                self.onHoldComplete?()
                let timer = Timer(timeInterval: self.holdRepeatInterval, repeats: true) { [weak self] _ in
                    guard let self, self.isRepeatingHold else { return }
                    self.suppressTapUntil = Date().addingTimeInterval(0.45)
                    self.onHoldRepeat?()
                }
                RunLoop.main.add(timer, forMode: .common)
                self.repeatTimer = timer
            } else {
                self.holdBeganAt = nil
                self.hideProgress()
                self.onHoldComplete?()
            }
        }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func cancelHold(notify: Bool = false) {
        holdWork?.cancel()
        holdWork = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
        let wasRepeating = isRepeatingHold
        let wasCompleted = holdCompleted
        let startedAt = holdBeganAt
        isRepeatingHold = false
        holdBeganAt = nil
        holdCompleted = false
        if startedAt != nil || wasCompleted || wasRepeating {
            suppressTapUntil = Date().addingTimeInterval(0.3)
        }
        if wasRepeating {
            hideProgress()
            if notify {
                onHoldRepeatEnded?()
            }
        } else if !wasCompleted {
            hideProgress()
            if notify, let startedAt {
                onHoldCancelled?(Date().timeIntervalSince(startedAt))
            }
        }
    }

    private func hideProgress(keepBright: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconLayer.opacity = keepBright ? highlightOpacity : restOpacity
        progressFillLayer.removeAllAnimations()
        progressTrackLayer.isHidden = true
        progressFillLayer.isHidden = true
        CATransaction.commit()
    }
}
