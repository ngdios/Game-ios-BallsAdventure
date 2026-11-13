import SwiftUI
import GameKit

// Android `ui/components/AdUi.kt`: the unlock prompt, confetti and ball thumbnails.
// `FakeAdOverlay` / `CountdownRing` are not ported: iOS never shows a fake ad (see Ads/RewardedAdGateway.swift).

/// "Watch an ad to unlock" prompt.
struct WatchAdDialog<Preview: View>: View {
    let visible: Bool
    let title: String
    let message: String
    let onWatch: () -> Void
    let onDismiss: () -> Void
    let preview: Preview

    init(visible: Bool, title: String, message: String, onWatch: @escaping () -> Void, onDismiss: @escaping () -> Void,
         @ViewBuilder preview: () -> Preview) {
        self.visible = visible
        self.title = title
        self.message = message
        self.onWatch = onWatch
        self.onDismiss = onDismiss
        self.preview = preview()
    }

    var body: some View {
        GameDialog(visible, onDismiss: onDismiss) {
            WoodPanel(title: title) {
                ZStack {
                    preview.pulseScale(0.94, 1.06)
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .circular).fill(GameColors.Coral)
                        GameIcon(.LOCK, size: 26)
                    }
                    .frame(width: 42, height: 42)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                .frame(width: 120, height: 120)
                Spacer().frame(height: 10)
                GameText(message, size: 18, color: Color(argb: 0xFFEAF8EE), maxLines: 3)
                Spacer().frame(height: 18)
                WoodButton(AdCopy.watchAd, onWatch, color: .GOLD, icon: .AD)
                    .fillMaxWidth()
                Spacer().frame(height: 8)
                WoodButton("NO THANKS", onDismiss, color: .GRAY, height: 46, textSize: 18)
                    .fillMaxWidth(0.75)
            }
            .fillMaxWidth()
        }
    }
}

// MARK: - Confetti

/// Confetti burst for the win screen (110 pieces from java.util.Random(trigger·31 + 7), 5 s).
struct ConfettiOverlay: View {
    let trigger: Int
    @State private var pieces: [ConfettiPiece] = []
    @State private var start: Date?

    private static let colors: [Color] = [Color(argb: 0xFFFF5A5A), GameColors.Sun, Color(argb: 0xFF52B6FF),
                                          GameColors.Leaf, Color(argb: 0xFFFF7AD9), .white]

    var body: some View {
        ZStack {
            if trigger != 0, let start {
                TimelineView(.animation) { tl in
                    let t = Float(tl.date.timeIntervalSince(start))
                    if t < 5 {
                        let ps = pieces
                        Canvas { ctx, size in
                            Self.draw(ctx, size, ps, t)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: trigger) { _, n in
            guard n != 0 else { start = nil; return }
            pieces = Self.make(n)
            start = Date()
        }
    }

    struct ConfettiPiece {
        let x: Float, y: Float, vx: Float, vy: Float, rot: Float, spin: Float, color: Int
    }

    static func make(_ trigger: Int) -> [ConfettiPiece] {
        let r = JavaRandom(Int64(trigger) * 31 + 7)
        return (0..<110).map { _ in
            let x = r.nextFloat()
            let y = -0.1 - r.nextFloat() * 0.5
            let vx = (r.nextFloat() - 0.5) * 0.5
            let vy = 0.25 + r.nextFloat() * 0.45
            let rot = r.nextFloat() * 360
            let spin = (r.nextFloat() - 0.5) * 720
            let c = r.nextInt(6)
            return ConfettiPiece(x: x, y: y, vx: vx, vy: vy, rot: rot, spin: spin, color: c)
        }
    }

    private static func draw(_ ctx: GraphicsContext, _ size: CGSize, _ pieces: [ConfettiPiece], _ t: Float) {
        let w = Float(size.width), h = Float(size.height)
        for p in pieces {
            let x = (p.x + p.vx * t * 0.3 + sin(t * 3 + p.rot) * 0.02) * w
            let y = (p.y + p.vy * t) * h
            if y < -20 * Float(PX) || y > h + 20 * Float(PX) { continue }
            let c = cos(t * 8 + p.rot)
            var g = ctx
            g.translateBy(x: CGFloat(x), y: CGFloat(y))
            g.rotate(by: .degrees(Double(p.rot + p.spin * t)))
            let rh = (8 + 4 * c * c) * Float(PX)
            g.fill(Path(CGRect(x: -7 * PX, y: -4 * PX, width: 14 * PX, height: CGFloat(rh))), with: .color(colors[p.color]))
        }
    }
}

// MARK: - Ball thumbnails

/// Ball preview image rendered on the CPU from the same skin as the 3D ball.
struct BallThumb: View {
    let id: Int
    var locked: Bool = false
    @State private var image: CGImage?
    @State private var shown = false

    init(_ id: Int, locked: Bool = false) {
        self.id = id
        self.locked = locked
        let cached = ThumbCache.peek(id)
        _image = State(initialValue: cached)
        _shown = State(initialValue: cached != nil)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .opacity((shown ? 1 : 0) * (locked ? 0.55 : 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: id) {
            if let c = ThumbCache.peek(id) {
                if image !== c { image = c; shown = true }
                return
            }
            image = nil
            shown = false
            let img = await ThumbCache.get(id)
            if Task.isCancelled { return }
            image = img
            withAnimation(.tween(250)) { shown = true }
        }
    }
}

/// Thumbnail cache. One low-priority queue so thumbnail work never competes with the game for CPU.
enum ThumbCache {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [Int: CGImage] = [:]
    private static let queue = DispatchQueue(label: "thumbs", qos: .utility)
    /// Pixel size of a thumbnail: 100 pt (the largest preview) at the screen scale.
    nonisolated(unsafe) static var pixelSize = 300

    static func peek(_ id: Int) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        return cache[id]
    }

    static func get(_ id: Int) async -> CGImage? {
        if let c = peek(id) { return c }
        return await withCheckedContinuation { (cont: CheckedContinuation<CGImage?, Never>) in
            queue.async { cont.resume(returning: getBlocking(id)) }
        }
    }

    /// Generates (or returns) the thumbnail on the calling thread.
    static func getBlocking(_ id: Int) -> CGImage? {
        if let c = peek(id) { return c }
        let size = pixelSize
        let px = BallSkins.thumbnail(id, size)
        guard let img = makeImage(px, size) else { return nil }
        lock.lock(); cache[id] = img; lock.unlock()
        return img
    }

    /// ARGB ints (Android `Bitmap.createBitmap(int[], …, ARGB_8888)`, straight alpha) → CGImage.
    static func makeImage<T: BinaryInteger>(_ px: [T], _ size: Int) -> CGImage? {
        guard px.count >= size * size else { return nil }
        var argb = [UInt32](repeating: 0, count: size * size)
        for i in 0..<(size * size) { argb[i] = UInt32(truncatingIfNeeded: px[i]) }
        let data = argb.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.first.rawValue)
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
