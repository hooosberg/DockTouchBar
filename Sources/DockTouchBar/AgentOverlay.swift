import AppKit

/// 盖在图标上的 Agent 状态层，整个图标变成一块 8-bit 的老式 CRT 屏幕：
/// 原图标被重画成像素版；屏幕边缘贴着图标自己的圆角，有暗色玻璃边、内阴影和左上角的反光；
/// 从下往上一层深色渐变托着内容。工作中是黑客帝国式的字符雨往下掉；做完是靠下的、粗笔画的像素 “OK” 加闪烁的光标。
/// 形状用图标自己的轮廓裁，所以圆角处不会溢出。动画由系统在自己的进程里播放，App 本身不会被唤醒。
final class AgentOverlayLayer: CALayer {
    private static let green = CGColor(srgbRed: 0.17, green: 1.0, blue: 0.53, alpha: 1)
    // 整个图标共用一个像素格：1pt = 2×2 设备像素（和 8-bit 原图标的 28×28 格子、OK、边框完全对齐）。
    // 字符雨的字符是 3×5 格的点阵，一个字符一格不多一格不少；字符带的图片一个像素就是一格（contentsScale = 1）。
    private static let glyphW = 3, glyphH = 5
    /// 每行的高（5 格字符＋1 格行距）、一个周期的行数。
    private static let rowPitch = 6, rows = 16
    /// 列间距（格）：字符 3 格＋1 格空隙。
    private static let columnPitch: CGFloat = 4
    private static let variants = 4
    private static let glyphBitmaps: [[String]] = {
        // 数字和几个像“片假名”的记号，3×5 点阵，整体左右镜像（像电影里一样）。
        let art: [[String]] = [
            ["###", "#.#", "#.#", "#.#", "###"], [".#.", "##.", ".#.", ".#.", "###"],
            ["###", "..#", "###", "#..", "###"], ["###", "..#", "###", "..#", "###"],
            ["#.#", "#.#", "###", "..#", "..#"], ["###", "#..", "###", "..#", "###"],
            ["###", "#..", "###", "#.#", "###"], ["###", "..#", ".#.", ".#.", ".#."],
            ["###", "#.#", "###", "#.#", "###"], ["###", "#.#", "###", "..#", "###"],
            ["###", ".#.", "#.#", "..#", "..#"], [".#.", "###", ".#.", "#.#", "#.#"],
            ["#..", "###", "#.#", "#.#", "..#"], ["###", "..#", ".#.", "#.#", "#.."],
            [".##", "#..", "###", "#..", ".##"], ["#.#", "#.#", "#.#", ".#.", "#.."],
        ]
        return art.map { $0.map { String($0.reversed()) } }
    }()

    private let rain = CALayer()
    /// “OK” 两个字（5×7 点阵，每个点 1pt，8-bit 的粗笔画）和后面闪烁的光标。
    private let okText = CALayer()
    private let cursor = CALayer()
    /// 从下往上的深色渐变：托住下面的内容（字符、OK），往上渐渐透明。
    private let shade = CAGradientLayer()
    private let shape = CALayer()
    /// 工作中/做完时，原图标被重画成 8-bit 像素版（低分辨率、限色），放在屏幕里。
    private let sprite = CALayer()
    /// 被图标轮廓裁剪的内容（渐变、字符雨、OK）；轮廓线本身不裁，光晕才能往外晕开一点。
    private let content = CALayer()
    private let outline = CALayer()

    private var applied: (state: AgentState, glyph: CGRect, key: URL?)?

    override init() {
        super.init()
        commonInit()
    }

    override init(layer: Any) {
        super.init(layer: layer)
        commonInit()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func commonInit() {
        contentsScale = 2
        shade.colors = [CGColor(gray: 0, alpha: 0.8), CGColor(gray: 0, alpha: 0.38), CGColor(gray: 0, alpha: 0)]
        shade.locations = [0, 0.45, 0.9]
        shade.startPoint = CGPoint(x: 0.5, y: 0)
        shade.endPoint = CGPoint(x: 0.5, y: 1)
        shade.contentsScale = 2
        rain.masksToBounds = true
        rain.contentsScale = 1
        rain.magnificationFilter = .nearest
        rain.minificationFilter = .nearest
        okText.contentsScale = 2
        okText.magnificationFilter = .nearest
        okText.minificationFilter = .nearest
        okText.contents = Self.okImage()
        cursor.backgroundColor = Self.green
        shape.contentsGravity = .resizeAspect
        shape.contentsScale = 2
        sprite.contentsScale = 2
        sprite.magnificationFilter = .nearest
        sprite.minificationFilter = .nearest
        content.addSublayer(sprite)
        content.addSublayer(shade)
        content.addSublayer(rain)
        content.addSublayer(okText)
        content.addSublayer(cursor)
        content.mask = shape
        addSublayer(content)
        // 贴着图标圆角的 CRT 玻璃边、内阴影和反光。
        outline.contentsScale = 2
        outline.magnificationFilter = .nearest
        addSublayer(outline)
        isHidden = true
    }

    /// 在图标层 `frame` 里按图形范围 `glyph`（原点左下，和 `IconCache.contentRect` 同一套）铺好。
    /// `key` 是图标的来源，换了图标要重做遮罩。
    func update(state: AgentState, size: CGFloat, glyph: CGRect, icon: CGImage?, key: URL?) {
        if let applied, applied.state == state, applied.glyph == glyph, applied.key == key { return }
        applied = (state, glyph, key)
        frame = CGRect(x: frame.minX, y: frame.minY, width: size, height: size)
        content.frame = CGRect(x: 0, y: 0, width: size, height: size)
        outline.frame = content.frame
        shape.frame = content.bounds
        shape.contents = icon
        outline.contents = icon.flatMap { Self.crtFrame(of: $0) }
        sprite.frame = content.bounds
        sprite.contents = icon.flatMap { Self.pixelated($0) }
        shade.frame = glyph
        isHidden = state == .idle
        rain.removeAllAnimations()
        rain.contents = nil
        cursor.removeAllAnimations()
        rain.isHidden = true
        okText.isHidden = true
        cursor.isHidden = true
        guard state != .idle else { return }

        // 内容放在玻璃边里面（边缘约 3pt 是玻璃边和内阴影）。
        let screen = CGRect(x: glyph.minX.rounded(.up) + 3, y: glyph.minY.rounded(.up) + 3,
                            width: (glyph.width - 6).rounded(.down), height: (glyph.height - 6).rounded(.down))
        switch state {
        case .working: startRain(in: screen)
        case .done: showOK(in: glyph)
        case .idle: break
        }
    }

    private func startRain(in area: CGRect) {
        let width = max(1, Int(area.width.rounded(.down)))
        let height = max(1, Int(area.height.rounded(.down)))
        rain.isHidden = false
        rain.frame = CGRect(x: area.minX, y: area.minY, width: CGFloat(width), height: CGFloat(height))
        let frames = Self.rainFrames(width: width, height: height)
        guard !frames.isEmpty else { return }
        rain.contents = frames.first
        let anim = CAKeyframeAnimation(keyPath: "contents")
        anim.values = frames
        anim.calculationMode = .discrete
        // 5 FPS 离散步进：既保留 8-bit CRT 下落感，又把合成帧率从 60fps 降到 5fps，大幅减轻 TouchBarServer/WindowServer 负载。
        anim.duration = Double(frames.count) * 0.2
        anim.repeatCount = .infinity
        rain.add(anim, forKey: "rain")
    }

    private func showOK(in area: CGRect) {
        okText.isHidden = false
        cursor.isHidden = false
        // 8-bit 的粗笔画：每个点 1pt（2×2 设备像素）。字 5×7 点，外面描一圈半透明黑边；光标 2×7 点。靠屏幕下方，水平居中。
        let (width, height) = Self.okImageSize
        let textSize = CGSize(width: CGFloat(width), height: CGFloat(height))
        let total = textSize.width + 1 + 2
        let left = (area.midX - total / 2).rounded()
        let bottom = (area.minY + 4).rounded()
        okText.frame = CGRect(origin: CGPoint(x: left, y: bottom), size: textSize)
        cursor.frame = CGRect(x: left + textSize.width + 1, y: bottom + 1, width: 2, height: 7)
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0]
        blink.keyTimes = [0, 0.5, 0.5, 1]
        blink.calculationMode = .discrete
        blink.duration = 1
        // 闪烁 15 秒后保持常亮，避免未点击图标时无限唤醒合成器。
        blink.repeatCount = 15
        cursor.add(blink, forKey: "blink")
    }

    /// 字 5×7 点，两个字之间空 1 点，再加一圈 1 点的黑边：整张 13×9。
    private static let okImageSize = (width: 13, height: 9)

    private static func okImage() -> CGImage? {
        let (width, height) = okImageSize
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let o = [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."]
        let k = ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"]
        var pixels = Set<[Int]>()
        for (letter, art) in [(0, o), (1, k)] {
            for (row, line) in art.enumerated() {
                for (column, ch) in line.enumerated() where ch == "#" {
                    pixels.insert([1 + letter * 6 + column, 1 + (6 - row)])
                }
            }
        }
        context.setFillColor(CGColor(gray: 0, alpha: 0.7))
        for p in pixels {
            for dx in -1...1 { for dy in -1...1 where !pixels.contains([p[0] + dx, p[1] + dy]) {
                context.fill(CGRect(x: p[0] + dx, y: p[1] + dy, width: 1, height: 1))
            } }
        }
        context.setFillColor(green)
        for p in pixels { context.fill(CGRect(x: p[0], y: p[1], width: 1, height: 1)) }
        return context.makeImage()
    }

    /// 把图标重画成游戏里那种锐利的 8-bit 像素画，不是“缩小再限色”（那只是糊了一下），也没有渐变和抖动：
    /// 1. 先在 56×56 的原图上加强饱和度和对比度——像素画靠鲜明的色块说话；
    /// 2. 为每个图标单独提取一个只有 `paletteSize` 种颜色的小调色板（median cut）；
    /// 3. 每个像素直接归到最近的调色板颜色——不平均，所以不会出现调色板以外的“中间色”；
    /// 4. 缩成 28×28 个格子（每格 2×2 像素）时，每格取出现最多的那种颜色；平局取更暗的，这样细线条（轮廓、文字）不会被吃掉；
    /// 5. 去掉孤立的噪点格（四邻居颜色都一样、只有自己不同），色块边界干净；
    /// 6. 半透明的格子要么实心要么留空。放大时不插值，一格就是一个大像素。
    private static let paletteSize = 8

    private static func pixelated(_ icon: CGImage) -> CGImage? {
        let n = 28, work = n * 2
        guard let source = CGContext(data: nil, width: work, height: work, bitsPerComponent: 8, bytesPerRow: work * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let out = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let src = source.data?.assumingMemoryBound(to: UInt8.self),
              let dst = out.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        source.interpolationQuality = .high
        source.draw(icon, in: CGRect(x: 0, y: 0, width: work, height: work))

        typealias RGB = (r: Float, g: Float, b: Float)
        // 1. 每个不透明像素：还原成不透明颜色，加强饱和度和对比度。
        var pixels = [RGB?](repeating: nil, count: work * work)
        for i in 0..<(work * work) {
            let o = i * 4
            let a = Float(src[o + 3])
            guard a >= 128 else { continue }
            let c: RGB = (min(Float(src[o]) / a, 1), min(Float(src[o + 1]) / a, 1), min(Float(src[o + 2]) / a, 1))
            let mean = (c.r + c.g + c.b) / 3
            func boost(_ v: Float) -> Float { min(max(((mean + (v - mean) * 1.4) - 0.5) * 1.2 + 0.5, 0), 1) }
            pixels[i] = (boost(c.r), boost(c.g), boost(c.b))
        }
        // 2. 这个图标自己的小调色板。
        let palette = medianCut(pixels.compactMap { $0 }, count: paletteSize)
        guard !palette.isEmpty else { return nil }
        func luminance(_ c: RGB) -> Float { 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
        // 3. 每个像素归到最近的调色板颜色（下标），透明的是 -1。
        let index: [Int] = pixels.map { pixel in
            guard let c = pixel else { return -1 }
            var best = 0, bestDistance = Float.greatestFiniteMagnitude
            for (k, candidate) in palette.enumerated() {
                let dr = c.r - candidate.r, dg = c.g - candidate.g, db = c.b - candidate.b
                let distance = dr * dr + dg * dg + db * db
                if distance < bestDistance { bestDistance = distance; best = k }
            }
            return best
        }
        // 4. 2×2 一格：取出现最多的颜色，平局取更暗的。不透明的像素不到 2 个就留空。
        var cells = [Int](repeating: -1, count: n * n)
        for y in 0..<n { for x in 0..<n {
            var counts = [Int](repeating: 0, count: palette.count)
            var opaque = 0
            for dy in 0..<2 { for dx in 0..<2 {
                let k = index[(y * 2 + dy) * work + x * 2 + dx]
                if k >= 0 { counts[k] += 1; opaque += 1 }
            } }
            guard opaque >= 2 else { continue }
            var best = -1
            for k in palette.indices where counts[k] > 0 {
                if best < 0 || counts[k] > counts[best] || (counts[k] == counts[best] && luminance(palette[k]) < luminance(palette[best])) { best = k }
            }
            cells[y * n + x] = best
        } }
        // 5. 去孤立噪点：四个邻居颜色一样、自己不同，就并进邻居。
        var cleaned = cells
        for y in 1..<(n - 1) { for x in 1..<(n - 1) {
            let here = cells[y * n + x]
            guard here >= 0 else { continue }
            let around = [cells[y * n + x - 1], cells[y * n + x + 1], cells[(y - 1) * n + x], cells[(y + 1) * n + x]]
            if let first = around.first, first >= 0, around.allSatisfy({ $0 == first }), first != here { cleaned[y * n + x] = first }
        } }
        // 6. 写出。位图内存的第 0 行是画面最上面一行，读和写用同一个方向。
        for i in 0..<(n * n) {
            let target = i * 4
            guard cleaned[i] >= 0 else { dst[target] = 0; dst[target + 1] = 0; dst[target + 2] = 0; dst[target + 3] = 0; continue }
            let c = palette[cleaned[i]]
            dst[target] = UInt8(c.r * 255); dst[target + 1] = UInt8(c.g * 255); dst[target + 2] = UInt8(c.b * 255); dst[target + 3] = 255
        }
        return out.makeImage()
    }

    /// median cut：把所有颜色放进一个盒子，反复把“某个通道跨度最大”的盒子沿中位数切成两半，直到有 `count` 个盒子，每个盒子取平均色。
    private static func medianCut(_ colors: [(r: Float, g: Float, b: Float)], count: Int) -> [(r: Float, g: Float, b: Float)] {
        typealias RGB = (r: Float, g: Float, b: Float)
        guard !colors.isEmpty else { return [] }
        var boxes: [[RGB]] = [colors]
        func widest(_ box: [RGB]) -> (channel: Int, range: Float) {
            var low: [Float] = [1, 1, 1], high: [Float] = [0, 0, 0]
            for c in box {
                let v = [c.r, c.g, c.b]
                for i in 0..<3 { low[i] = min(low[i], v[i]); high[i] = max(high[i], v[i]) }
            }
            let ranges = (0..<3).map { high[$0] - low[$0] }
            let channel = ranges.indices.max { ranges[$0] < ranges[$1] } ?? 0
            return (channel, ranges[channel])
        }
        while boxes.count < count {
            guard let index = boxes.indices.filter({ boxes[$0].count > 1 }).max(by: { widest(boxes[$0]).range * Float(boxes[$0].count) < widest(boxes[$1]).range * Float(boxes[$1].count) }),
                  widest(boxes[index]).range > 0.02 else { break }
            let box = boxes[index]
            let channel = widest(box).channel
            let sorted = box.sorted { [$0.r, $0.g, $0.b][channel] < [$1.r, $1.g, $1.b][channel] }
            let middle = sorted.count / 2
            boxes[index] = Array(sorted[..<middle])
            boxes.append(Array(sorted[middle...]))
        }
        return boxes.map { box in
            let total = Float(box.count)
            return (box.reduce(0) { $0 + $1.r } / total, box.reduce(0) { $0 + $1.g } / total, box.reduce(0) { $0 + $1.b } / total)
        }
    }

    /// 贴着图标圆角的 CRT 玻璃，按和精灵、OK、字符雨相同的格子来画（1 格 = 1pt = 2×2 设备像素，整个图标是 28×28 格）：
    /// 按“离图标边缘有几格”分层上色，所以圆角、异形图标都自然贴合——最外一格奶白色机身边（上亮下暗），
    /// 往里一格暗色玻璃边，再往里两格由深到浅的内阴影；左上角沿内阴影画一道弧形反光，越靠角越亮、往两边渐隐。
    /// 圆角因此是按格的阶梯状，和像素版图标是同一种“像素”。
    private static func crtFrame(of icon: CGImage) -> CGImage? {
        let w = icon.width, h = icon.height
        let cell = 2
        let gw = w / cell, gh = h / cell
        guard gw > 12, gh > 12,
              let source = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let output = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        source.draw(icon, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = source.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        // 格子坐标 (x, y)：y 从画布底边往上数，和输出画布一致；内存里的行是从上往下的，这里换算一下。一格里 4 个像素的平均不透明度过半才算“实”。
        func solid(_ gx: Int, _ gy: Int) -> Bool {
            guard gx >= 0, gx < gw, gy >= 0, gy < gh else { return false }
            let top = gh - 1 - gy
            var total = 0
            for dy in 0..<cell { for dx in 0..<cell { total += Int(data[((top * cell + dy) * w + gx * cell + dx) * 4 + 3]) } }
            return total / (cell * cell) >= 128
        }
        // 每个实心格到最近的空格（或画布外）有几格，4 邻域逐层往里推。
        var depth = [Int](repeating: 0, count: gw * gh)
        var frontier: [(Int, Int)] = []
        for y in 0..<gh { for x in 0..<gw where solid(x, y) {
            if !solid(x - 1, y) || !solid(x + 1, y) || !solid(x, y - 1) || !solid(x, y + 1) {
                depth[y * gw + x] = 1
                frontier.append((x, y))
            }
        } }
        var level = 1
        while !frontier.isEmpty {
            level += 1
            var next: [(Int, Int)] = []
            for (x, y) in frontier {
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let nx = x + dx, ny = y + dy
                    if solid(nx, ny), depth[ny * gw + nx] == 0 { depth[ny * gw + nx] = level; next.append((nx, ny)) }
                }
            }
            frontier = next
        }
        guard let top = (0..<gh).last(where: { y in (0..<gw).contains { solid($0, y) } }),
              let left = (0..<gw).first(where: { x in (0..<gh).contains { solid(x, $0) } }) else { return nil }
        let glareReach = 13
        for y in 0..<gh {
            let t = CGFloat(y) / CGFloat(gh - 1)
            for x in 0..<gw where solid(x, y) {
                let d = depth[y * gw + x]
                var color: CGColor?
                switch d {
                case 1: color = CGColor(srgbRed: 0.93, green: 0.91, blue: 0.82, alpha: 0.5 + 0.4 * t)
                case 2: color = CGColor(gray: 0.04, alpha: 0.88)
                case 3: color = CGColor(gray: 0, alpha: 0.4)
                case 4: color = CGColor(gray: 0, alpha: 0.2)
                default: break
                }
                // 反光：深度 4 的那一圈（最里面的内阴影），离左上角越近越亮。
                if d == 4 {
                    let distance = (x - left) + (top - y)
                    if distance < glareReach { color = CGColor(gray: 1, alpha: 0.65 * (1 - CGFloat(distance) / CGFloat(glareReach))) }
                }
                if let color {
                    output.setFillColor(color)
                    output.fill(CGRect(x: x * cell, y: y * cell, width: cell, height: cell))
                }
            }
        }
        return output.makeImage()
    }

    /// 预渲染一轮 16 帧、把各列字符雨和纵向渐变透明直接合进位图（1 格 = 1pt），运行时无需子层或嵌套遮罩。
    private static func rainFrames(width: Int, height: Int) -> [CGImage] {
        let columns = max(3, width / Int(columnPitch))
        let offset = (width - columns * Int(columnPitch)) / 2
        let periodPt = rows * rowPitch
        let frameCount = 16
        struct Column {
            let x: Int
            let depth: CGFloat
            let phase: Int
            let stepPerFrame: Int
            let streams: [(head: Int, trail: Int)]
            var glyphs: [Int]
            var variants: [[Int]]
        }
        var cols: [Column] = []
        for column in 0..<columns {
            var gen = SeededGenerator(seed: UInt64(column) &* 7919 &+ 17)
            let depth = CGFloat.random(in: 0.65...1, using: &gen)
            let head = Int.random(in: 0..<rows, using: &gen)
            let streams = [(head: head, trail: Int.random(in: 4...6, using: &gen)),
                           (head: (head + rows / 2) % rows, trail: Int.random(in: 4...6, using: &gen))]
            var base = (0..<rows).map { _ in Int.random(in: 0..<glyphBitmaps.count, using: &gen) }
            var variants: [[Int]] = []
            for _ in 0..<Self.variants {
                for row in 0..<rows where streams.contains(where: { $0.head == row }) || Double.random(in: 0..<1, using: &gen) < 0.4 {
                    base[row] = Int.random(in: 0..<glyphBitmaps.count, using: &gen)
                }
                variants.append(base)
            }
            // 每帧下移 6pt（刚好一行）或 12pt（两行），保证 16 帧后正好回到周期起点无缝衔接。
            let step = depth > 0.85 ? rowPitch * 2 : rowPitch
            cols.append(Column(x: offset + column * Int(columnPitch), depth: depth,
                               phase: (column * 19) % periodPt, stepPerFrame: step,
                               streams: streams, glyphs: base, variants: variants))
        }
        var frames: [CGImage] = []
        for frame in 0..<frameCount {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.setShouldAntialias(false)
            for (colIdx, col) in cols.enumerated() {
                let shift = (col.phase + frame * col.stepPerFrame) % periodPt
                let variantIdx = (frame / 2 + colIdx) % col.variants.count
                let glyphs = col.variants[variantIdx]
                for (head, trail) in col.streams {
                    for step in stride(from: trail - 1, through: 0, by: -1) {
                        for cycle in -1...2 {
                            let rowIndex = head - step + cycle * rows
                            let rowTop = height - (rowIndex * rowPitch + shift)
                            if rowTop <= 0 || rowTop - glyphH >= height { continue }
                            let art = glyphBitmaps[glyphs[((rowIndex % rows) + rows) % rows]]
                            let fade = pow(1 - CGFloat(step) / CGFloat(trail), 1.7)
                            let isHead = step == 0
                            // 把原来的 top=0.5..bottom=1.0 渐变直接融进像素透明度里。
                            let yNorm = min(max(CGFloat(rowTop) / CGFloat(max(1, height)), 0), 1)
                            let verticalFade = 0.5 + 0.5 * (1 - yNorm)
                            let alphaScale = col.depth * verticalFade
                            if isHead {
                                context.setFillColor(CGColor(srgbRed: 0.1, green: 1, blue: 0.4, alpha: 0.28 * alphaScale))
                                for (r, line) in art.enumerated() {
                                    for (c, ch) in line.enumerated() where ch == "#" {
                                        context.fill(CGRect(x: col.x + c - 1, y: rowTop - 1 - r - 1, width: 3, height: 3))
                                    }
                                }
                            }
                            let baseAlpha = isHead ? 1.0 : (0.2 + 0.8 * fade)
                            let color = isHead
                                ? CGColor(srgbRed: 0.88, green: 1, blue: 0.93, alpha: baseAlpha * alphaScale)
                                : CGColor(srgbRed: 0.05 + 0.25 * fade, green: 0.55 + 0.45 * fade,
                                          blue: 0.25 + 0.2 * fade, alpha: baseAlpha * alphaScale)
                            context.setFillColor(color)
                            for (r, line) in art.enumerated() {
                                for (c, ch) in line.enumerated() where ch == "#" {
                                    context.fill(CGRect(x: col.x + c, y: rowTop - 1 - r, width: 1, height: 1))
                                }
                            }
                        }
                    }
                }
            }
            if let img = context.makeImage() { frames.append(img) }
        }
        return frames
    }
}

/// 固定种子的随机数，字符雨每次出来都是同一串，不会因为刷新一下就换样子。
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
