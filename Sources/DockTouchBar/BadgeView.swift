import AppKit

/// 把用户选择的头像图片居中裁切并自动转换为 16×16 8-bit 像素画 PNG 存进 Application Support，
/// 兼顾设置页预览与 Touch Bar 8 位机像素风展示（不带圆形裁剪与粗边框）。
enum BadgeAvatarStorage {
    static let pixelSide = 16

    private static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(AppInfo.fileName, isDirectory: true)
    }

    static var fileURL: URL {
        supportDir.appendingPathComponent("badge-avatar.png")
    }

    static func loadImage() -> NSImage? {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let image = NSImage(contentsOf: fileURL) else { return nil }
        return pixelate(image, side: pixelSide)
    }

    @discardableResult
    static func save(from sourceURL: URL, in defaults: UserDefaults = .standard) -> Bool {
        guard let image = NSImage(contentsOf: sourceURL),
              let pixelated = pixelateCGImage(image, side: pixelSide) else { return false }
        let rep = NSBitmapImageRep(cgImage: pixelated)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
            try png.write(to: fileURL, options: .atomic)
            defaults.set(defaults.integer(forKey: SettingsKey.badgeAvatarVersion) + 1, forKey: SettingsKey.badgeAvatarVersion)
            return true
        } catch {
            return false
        }
    }

    static func clear(in defaults: UserDefaults = .standard) {
        try? FileManager.default.removeItem(at: fileURL)
        defaults.set(defaults.integer(forKey: SettingsKey.badgeAvatarVersion) + 1, forKey: SettingsKey.badgeAvatarVersion)
    }

    /// 把任意图片居中裁切为正方形并转换为 `side × side` 的 8-bit 像素画，已为目标像素尺寸时直接保留。
    static func pixelate(_ image: NSImage, side: Int = pixelSide) -> NSImage? {
        guard let cg = pixelateCGImage(image, side: side) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: side, height: side))
    }

    static func pixelateCGImage(_ image: NSImage, side: Int = pixelSide) -> CGImage? {
        if let existing = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           existing.width == side && existing.height == side {
            return existing
        }
        let bytesPerRow = side * 4
        var raw = [UInt8](repeating: 0, count: side * bytesPerRow)
        let drew: Bool = raw.withUnsafeMutableBytes { buf in
            guard let ptr = buf.baseAddress,
                  let context = CGContext(
                      data: ptr, width: side, height: side, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.interpolationQuality = .medium
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let srcSize = image.size
            let cropSide = min(srcSize.width, srcSize.height)
            guard cropSide > 0 else {
                NSGraphicsContext.restoreGraphicsState()
                return false
            }
            let srcRect = NSRect(
                x: (srcSize.width - cropSide) / 2,
                y: (srcSize.height - cropSide) / 2,
                width: cropSide,
                height: cropSide
            )
            image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: srcRect, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        guard drew else { return nil }

        // 8-bit 像素画后处理：对比度与饱和度微提 + 2×2 Bayer 有序抖动 + 5 级/通道（125 色）量化 + 硬边 Alpha。
        let bayer2x2: [[Double]] = [
            [-0.375,  0.125],
            [ 0.375, -0.125],
        ]
        let levels = 4.0 // 每通道 0, 1, 2, 3, 4 共 5 级（step = 63.75）
        let step = 255.0 / levels
        for y in 0..<side {
            for x in 0..<side {
                let idx = (y * side + x) * 4
                let a = raw[idx + 3]
                if a < 96 {
                    raw[idx] = 0
                    raw[idx + 1] = 0
                    raw[idx + 2] = 0
                    raw[idx + 3] = 0
                    continue
                }
                let af = Double(a) / 255.0
                var r = min(255.0, max(0.0, Double(raw[idx]) / af))
                var g = min(255.0, max(0.0, Double(raw[idx + 1]) / af))
                var b = min(255.0, max(0.0, Double(raw[idx + 2]) / af))

                // 轻度增强对比度与饱和度，避免 16×16 下照片发灰糊成一片。
                r = (r - 127.5) * 1.18 + 127.5
                g = (g - 127.5) * 1.18 + 127.5
                b = (b - 127.5) * 1.18 + 127.5
                let luma = 0.299 * r + 0.587 * g + 0.114 * b
                r = luma + (r - luma) * 1.16
                g = luma + (g - luma) * 1.16
                b = luma + (b - luma) * 1.16

                let dither = bayer2x2[y & 1][x & 1] * step * 0.72
                func quantize(_ v: Double) -> UInt8 {
                    let clamped = min(255.0, max(0.0, v + dither))
                    let q = (clamped / step).rounded() * step
                    return UInt8(min(255, max(0, Int(q.rounded()))))
                }
                raw[idx] = quantize(r)
                raw[idx + 1] = quantize(g)
                raw[idx + 2] = quantize(b)
                raw[idx + 3] = 255
            }
        }

        return raw.withUnsafeMutableBytes { buf -> CGImage? in
            guard let ptr = buf.baseAddress,
                  let outCtx = CGContext(
                      data: ptr, width: side, height: side, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            return outCtx.makeImage()
        }
    }
}

/// 把中英文/符号名称渲染成与 Touch Bar 像素按钮一脉相承的清晰像素字贴图：
/// - ASCII / 英文数字使用手写 5×7 像素字模（每格 2pt，高 14pt，和 `PixelIcon` / `QuitHintView` 尺寸协调）。
/// - 中文及非 ASCII 字符使用 13px 栅格阈值化位图（每格 1.5pt，笔画更密且清晰可辨）。
enum PixelTextRenderer {
    /// 渲染结果包含 CGImage（contentsScale = 2）与逻辑显示尺寸（pt）。
    static func render(_ text: String) -> (image: CGImage, size: CGSize)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        struct GlyphRun {
            let bitmap: [[UInt8]] // rows from top to bottom, alpha 0..255
            let cellPt: CGFloat
            let baselineOffsetPt: CGFloat
        }

        var runs: [GlyphRun] = []
        for scalar in trimmed.unicodeScalars {
            let ch = Character(scalar)
            if scalar.isASCII, let asciiGrid = asciiGlyph(for: ch) {
                runs.append(GlyphRun(bitmap: asciiGrid, cellPt: 2.0, baselineOffsetPt: 0))
            } else {
                if let cjkGrid = rasterizeGlyph(String(ch), gridHeight: 13) {
                    // 13 * 1.5 = 19.5pt，上下各比 14pt 英文多出约 2–3pt，基线自然对齐。
                    runs.append(GlyphRun(bitmap: cjkGrid, cellPt: 1.5, baselineOffsetPt: -2.0))
                }
            }
        }
        guard !runs.isEmpty else { return nil }

        let gapPt: CGFloat = 2.0
        var totalWidthPt: CGFloat = 0
        for (idx, run) in runs.enumerated() {
            let cols = run.bitmap.first?.count ?? 0
            totalWidthPt += CGFloat(cols) * run.cellPt
            if idx < runs.count - 1 { totalWidthPt += gapPt }
        }
        let canvasHeightPt: CGFloat = 20
        let scale = 2 // Retina 2x
        let pixelW = max(2, Int(ceil(totalWidthPt * CGFloat(scale))))
        let pixelH = Int(canvasHeightPt) * scale

        guard let ctx = CGContext(
            data: nil, width: pixelW, height: pixelH, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        var cursorXPt: CGFloat = 0
        let asciiBottomPt: CGFloat = 3 // 把 14pt 英文垂直居中在 20pt 画布中（y = 3..17）
        for (idx, run) in runs.enumerated() {
            let rows = run.bitmap.count
            let cols = run.bitmap.first?.count ?? 0
            let runBottomPt = asciiBottomPt + run.baselineOffsetPt
            for r in 0..<rows {
                for c in 0..<cols {
                    let a = run.bitmap[r][c]
                    guard a > 0 else { continue }
                    let alpha = CGFloat(a) / 255.0
                    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: alpha)
                    let x = (cursorXPt + CGFloat(c) * run.cellPt) * CGFloat(scale)
                    let y = (runBottomPt + CGFloat(rows - 1 - r) * run.cellPt) * CGFloat(scale)
                    let w = run.cellPt * CGFloat(scale)
                    ctx.fill(CGRect(x: x.rounded(), y: y.rounded(), width: ceil(w), height: ceil(w)))
                }
            }
            cursorXPt += CGFloat(cols) * run.cellPt
            if idx < runs.count - 1 { cursorXPt += gapPt }
        }
        guard let image = ctx.makeImage() else { return nil }
        return (image, CGSize(width: totalWidthPt, height: canvasHeightPt))
    }

    /// 把单个非 ASCII 字符（如中文）渲染进 `gridHeight` 高的像素网格，再做阈值化得到清晰硬朗的像素笔画。
    private static func rasterizeGlyph(_ str: String, gridHeight: Int) -> [[UInt8]]? {
        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let measured = (str as NSString).size(withAttributes: attr)
        let gridWidth = max(6, min(16, Int(ceil(measured.width))))

        var pixels = [UInt8](repeating: 0, count: gridWidth * gridHeight * 4)
        let ok: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ptr = buf.baseAddress,
                  let ctx = CGContext(
                      data: ptr, width: gridWidth, height: gridHeight, bitsPerComponent: 8,
                      bytesPerRow: gridWidth * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let drawY = ((CGFloat(gridHeight) - measured.height) / 2).rounded(.down) + 0.5
            (str as NSString).draw(at: NSPoint(x: 0, y: drawY), withAttributes: attr)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        guard ok else { return nil }

        // 二级阈值化：保住复杂汉字细笔画同时消除模糊灰边。
        var grid = Array(repeating: Array(repeating: UInt8(0), count: gridWidth), count: gridHeight)
        var minCol = gridWidth, maxCol = -1
        for y in 0..<gridHeight {
            let srcRow = gridHeight - 1 - y
            for x in 0..<gridWidth {
                let a = pixels[(srcRow * gridWidth + x) * 4 + 3]
                let snapped: UInt8 = a >= 100 ? 245 : (a >= 58 ? 155 : 0)
                grid[y][x] = snapped
                if snapped > 0 {
                    minCol = min(minCol, x)
                    maxCol = max(maxCol, x)
                }
            }
        }
        guard maxCol >= minCol else {
            return Array(repeating: Array(repeating: UInt8(0), count: 4), count: gridHeight)
        }
        return grid.map { Array($0[minCol...maxCol]) }
    }

    /// 5×7 比例像素字模（每行 `.` / `#` 长度即该字符列宽）。
    private static func asciiGlyph(for ch: Character) -> [[UInt8]]? {
        guard let rows = asciiTable[ch] ?? asciiTable[Character(String(ch).uppercased())] else {
            return nil
        }
        return rows.map { line in line.map { $0 == "#" ? 240 : 0 } }
    }

    private static let asciiTable: [Character: [String]] = [
        " ": ["...", "...", "...", "...", "...", "...", "..."],
        "!": ["#", "#", "#", "#", "#", ".", "#"],
        "-": ["...", "...", "...", "###", "...", "...", "..."],
        "_": ["...", "...", "...", "...", "...", "...", "####"],
        ".": [".", ".", ".", ".", ".", ".", "#"],
        ",": ["..", "..", "..", "..", "..", ".#", "#."],
        ":": [".", ".", "#", ".", "#", ".", "."],
        "/": ["..#", "..#", ".#.", ".#.", ".#.", "#..", "#.."],
        "+": ["...", "...", ".#.", "###", ".#.", "...", "..."],
        "&": [".##.", "#..#", ".##.", ".#.#", "#..#", "#.#.", ".##."],
        "@": [".###.", "#...#", "#.###", "#.#.#", "#.###", "#....", ".###."],
        "0": [".##.", "#..#", "#.##", "##.#", "#..#", "#..#", ".##."],
        "1": [".#.", "##.", ".#.", ".#.", ".#.", ".#.", "###"],
        "2": [".##.", "#..#", "...#", "..#.", ".#..", "#...", "####"],
        "3": ["###.", "...#", "...#", ".##.", "...#", "...#", "###."],
        "4": ["#..#", "#..#", "#..#", "####", "...#", "...#", "...#"],
        "5": ["####", "#...", "###.", "...#", "...#", "#..#", ".##."],
        "6": [".##.", "#...", "###.", "#..#", "#..#", "#..#", ".##."],
        "7": ["####", "...#", "..#.", "..#.", ".#..", ".#..", ".#.."],
        "8": [".##.", "#..#", "#..#", ".##.", "#..#", "#..#", ".##."],
        "9": [".##.", "#..#", "#..#", ".###", "...#", "...#", ".##."],
        "A": [".##.", "#..#", "#..#", "####", "#..#", "#..#", "#..#"],
        "B": ["###.", "#..#", "#..#", "###.", "#..#", "#..#", "###."],
        "C": [".###", "#...", "#...", "#...", "#...", "#...", ".###"],
        "D": ["###.", "#..#", "#..#", "#..#", "#..#", "#..#", "###."],
        "E": ["####", "#...", "#...", "###.", "#...", "#...", "####"],
        "F": ["####", "#...", "#...", "###.", "#...", "#...", "#..."],
        "G": [".###", "#...", "#...", "#.##", "#..#", "#..#", ".###"],
        "H": ["#..#", "#..#", "#..#", "####", "#..#", "#..#", "#..#"],
        "I": ["###", ".#.", ".#.", ".#.", ".#.", ".#.", "###"],
        "J": ["..##", "...#", "...#", "...#", "#..#", "#..#", ".##."],
        "K": ["#..#", "#.#.", "##..", "#...", "##..", "#.#.", "#..#"],
        "L": ["#...", "#...", "#...", "#...", "#...", "#...", "####"],
        "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#", "#...#", "#...#"],
        "N": ["#..#", "##.#", "##.#", "#.##", "#.##", "#..#", "#..#"],
        "O": [".##.", "#..#", "#..#", "#..#", "#..#", "#..#", ".##."],
        "P": ["###.", "#..#", "#..#", "###.", "#...", "#...", "#..."],
        "Q": [".##.", "#..#", "#..#", "#..#", "#.##", "#.#.", ".###"],
        "R": ["###.", "#..#", "#..#", "###.", "#.#.", "#..#", "#..#"],
        "S": [".###", "#...", "#...", ".##.", "...#", "...#", "###."],
        "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
        "U": ["#..#", "#..#", "#..#", "#..#", "#..#", "#..#", ".##."],
        "V": ["#...#", "#...#", "#...#", "#...#", ".#.#.", ".#.#.", "..#.."],
        "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"],
        "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
        "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
        "Z": ["####", "...#", "..#.", ".#..", "#...", "#...", "####"],
        "a": ["....", "....", ".##.", "...#", ".###", "#..#", ".###"],
        "b": ["#...", "#...", "###.", "#..#", "#..#", "#..#", "###."],
        "c": ["...", "...", ".##", "#..", "#..", "#..", ".##"],
        "d": ["...#", "...#", ".###", "#..#", "#..#", "#..#", ".###"],
        "e": ["....", "....", ".##.", "#..#", "####", "#...", ".###"],
        "f": [".##", "#..", "###", "#..", "#..", "#..", "#.."],
        "g": ["....", "....", ".###", "#..#", ".###", "...#", "###."],
        "h": ["#...", "#...", "###.", "#..#", "#..#", "#..#", "#..#"],
        "i": [".", "#", ".", "#", "#", "#", "#"],
        "j": ["..#", "...", "..#", "..#", "..#", "#.#", ".#."],
        "k": ["#...", "#...", "#.#.", "##..", "##..", "#.#.", "#..#"],
        "l": ["#", "#", "#", "#", "#", "#", "#"],
        "m": [".....", ".....", "##.#.", "#.#.#", "#.#.#", "#...#", "#...#"],
        "n": ["....", "....", "###.", "#..#", "#..#", "#..#", "#..#"],
        "o": ["....", "....", ".##.", "#..#", "#..#", "#..#", ".##."],
        "p": ["....", "....", "###.", "#..#", "###.", "#...", "#..."],
        "q": ["....", "....", ".###", "#..#", ".###", "...#", "...#"],
        "r": ["...", "...", "#.#", "##.", "#..", "#..", "#.."],
        "s": ["...", "...", ".##", "#..", ".#.", "..#", "##."],
        "t": [".#.", "###", ".#.", ".#.", ".#.", ".#.", "..#"],
        "u": ["....", "....", "#..#", "#..#", "#..#", "#..#", ".###"],
        "v": ["...", "...", "#.#", "#.#", "#.#", ".#.", ".#."],
        "w": [".....", ".....", "#...#", "#...#", "#.#.#", "#.#.#", ".#.#."],
        "x": ["...", "...", "#.#", "#.#", ".#.", "#.#", "#.#"],
        "y": ["....", "....", "#..#", "#..#", ".###", "...#", "###."],
        "z": ["...", "...", "###", "..#", ".#.", "#..", "###"],
    ]
}

/// Touch Bar 左侧个性化角标：复用 `QuitHintTheme` 季节像素风格渐变压底 + 像素化头像小图标 + 中英文像素名称（默认关闭，点击打开设置）。
final class BadgeView: NSView {
    private enum Layout {
        static let height: CGFloat = 30
        static let avatarSize: CGFloat = 24
        static let defaultGlyphSize = CGSize(width: 22.5, height: 22.5) // 9×9 @ 2.5pt
        static let leadingPad: CGFloat = 6
        static let avatarNameGap: CGFloat = 6
        static let trailingPad: CGFloat = 14
        static let minWidth: CGFloat = 38
        static let maxWidth: CGFloat = 144
        /// 与右侧 `PixelButton.restOpacity` 一致（0.55）：两侧同步压暗，把视觉焦点留给中间全亮 App 列表。
        static let contentOpacity: Float = 0.55
    }

    private let scrim = CAGradientLayer()
    private let glow = CAGradientLayer()
    private let pixelStrip = CALayer()
    private let avatarLayer = CALayer()
    private let nameLayer = CALayer()

    private var nameSize: CGSize = .zero
    private var hasAvatar = false
    private var isDefaultGlyph = false
    private var hasName = false
    private var currentTheme = QuitHintTheme.spring

    private(set) var preferredWidth: CGFloat = 90
    var onTap: (() -> Void)?

    /// 无头像且无名字时的默认 9×9 像素微笑图标，保持像素风格一致。
    private static let defaultGlyph: CGImage? = {
        let rows = [
            "..#####..",
            ".#.....#.",
            "#.......#",
            "#.#...#.#",
            "#.......#",
            "#.#...#.#",
            "#..###..#",
            ".#.....#.",
            "..#####..",
        ]
        let scale = 5
        guard let ctx = CGContext(
            data: nil, width: 9 * scale, height: 9 * scale, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 0.88)
        for (r, line) in rows.enumerated() {
            for (c, ch) in line.enumerated() where ch == "#" {
                ctx.fill(CGRect(x: c * scale, y: (8 - r) * scale, width: scale, height: scale))
            }
        }
        return ctx.makeImage()
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        // 沿用 QuitHintView 的暗色梯度底 + 季节微光，从左侧渐隐溶入中间 App 列表。
        scrim.locations = [0, 0.35, 0.72, 1]
        scrim.startPoint = CGPoint(x: 0, y: 0.5)
        scrim.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(scrim)

        glow.locations = [0, 0.55, 1]
        glow.startPoint = CGPoint(x: 0, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(glow)

        pixelStrip.contentsScale = 2
        pixelStrip.magnificationFilter = .nearest
        pixelStrip.minificationFilter = .nearest
        pixelStrip.contentsGravity = .resize
        layer?.addSublayer(pixelStrip)

        avatarLayer.contentsScale = 2
        avatarLayer.magnificationFilter = .nearest
        avatarLayer.minificationFilter = .nearest
        avatarLayer.contentsGravity = .resizeAspect
        avatarLayer.opacity = Layout.contentOpacity
        layer?.addSublayer(avatarLayer)

        nameLayer.contentsScale = 2
        nameLayer.magnificationFilter = .nearest
        nameLayer.minificationFilter = .nearest
        nameLayer.contentsGravity = .left
        nameLayer.opacity = Layout.contentOpacity
        nameLayer.shadowColor = NSColor.black.cgColor
        nameLayer.shadowOpacity = 0.5
        nameLayer.shadowRadius = 2
        nameLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(nameLayer)

        let tap = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        tap.allowedTouchTypes = .direct
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(name: String, avatar: NSImage?, theme: QuitHintTheme) {
        currentTheme = theme
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let look = theme.look

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        scrim.colors = [0.95, 0.85, 0.45, 0].map { look.scrim.withAlphaComponent($0).cgColor }
        glow.colors = [0.24, 0.08, 0].map { look.glow.withAlphaComponent($0).cgColor }
        pixelStrip.contents = makeSeasonalGroundStrip(theme: theme)

        if let avatar, let cg = BadgeAvatarStorage.pixelateCGImage(avatar) {
            hasAvatar = true
            isDefaultGlyph = false
            avatarLayer.contents = cg
            avatarLayer.isHidden = false
        } else if trimmed.isEmpty {
            hasAvatar = true
            isDefaultGlyph = true
            avatarLayer.contents = Self.defaultGlyph
            avatarLayer.isHidden = false
        } else {
            hasAvatar = false
            isDefaultGlyph = false
            avatarLayer.contents = nil
            avatarLayer.isHidden = true
        }

        if let rendered = PixelTextRenderer.render(trimmed) {
            hasName = true
            nameSize = rendered.size
            nameLayer.contents = rendered.image
            nameLayer.isHidden = false
        } else {
            hasName = false
            nameSize = .zero
            nameLayer.contents = nil
            nameLayer.isHidden = true
        }
        CATransaction.commit()

        var contentW: CGFloat = Layout.leadingPad
        if hasAvatar {
            contentW += Layout.avatarSize
            if hasName { contentW += Layout.avatarNameGap }
        }
        if hasName {
            contentW += ceil(nameSize.width)
        }
        contentW += Layout.trailingPad
        preferredWidth = min(Layout.maxWidth, max(Layout.minWidth, contentW))

        setAccessibilityLabel(trimmed.isEmpty ? L10n.tr("个人角标", "Personal badge") : trimmed)
        needsLayout = true
    }

    /// 底部 2pt 季节像素地平线：紧贴 Touch Bar 底边，右侧随渐变稀疏溶解。
    private func makeSeasonalGroundStrip(theme: QuitHintTheme) -> CGImage? {
        let cols = 72
        let rows = 2
        let groundColor = theme.look.glow.blended(withFraction: 0.45, of: theme.look.scrim) ?? theme.look.glow
        guard let ctx = CGContext(
            data: nil, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        for x in 0..<cols {
            let ratio = CGFloat(x) / CGFloat(cols)
            // 越靠右越稀疏溶解
            if ratio > 0.72 && (x % 3 != 0) { continue }
            if ratio > 0.5 && (x % 2 == 1) { continue }
            let alpha = max(0.05, 0.55 * (1 - ratio))
            ctx.setFillColor(groundColor.withAlphaComponent(alpha).cgColor)
            ctx.fill(CGRect(x: x, y: 0, width: 1, height: 1))
            if x % 4 == 0 && ratio < 0.65 {
                ctx.fill(CGRect(x: x, y: 1, width: 1, height: 1))
            }
        }
        return ctx.makeImage()
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        guard w > 0, h > 0 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        scrim.frame = bounds
        glow.frame = bounds
        pixelStrip.frame = CGRect(x: 0, y: 0, width: w, height: 2)

        var cursorX = Layout.leadingPad
        if hasAvatar {
            let iconSize = isDefaultGlyph ? Layout.defaultGlyphSize : CGSize(width: Layout.avatarSize, height: Layout.avatarSize)
            let iconY = ((h - iconSize.height) / 2).rounded()
            avatarLayer.frame = CGRect(x: cursorX, y: iconY, width: iconSize.width, height: iconSize.height)
            cursorX += iconSize.width + Layout.avatarNameGap
        }
        if hasName {
            let maxNameW = max(0, w - cursorX - Layout.trailingPad + 4)
            let drawW = min(nameSize.width, maxNameW)
            let nameY = ((h - nameSize.height) / 2).rounded()
            nameLayer.frame = CGRect(x: cursorX, y: nameY, width: drawW, height: nameSize.height)
            nameLayer.masksToBounds = drawW < nameSize.width
        }
        CATransaction.commit()
    }

    @objc private func handleTap() {
        for sub in [avatarLayer, nameLayer] {
            let flash = CABasicAnimation(keyPath: "opacity")
            flash.fromValue = Float(0.95)
            flash.toValue = Layout.contentOpacity
            flash.duration = 0.25
            sub.add(flash, forKey: "tapFlash")
        }
        onTap?()
    }
}
