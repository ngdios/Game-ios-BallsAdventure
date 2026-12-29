import SwiftUI
import GameKit

private let PER_CHAPTER = 100

/// Android `LevelsScreen`: a winding boardwalk map (level 1 at the bottom) or a 5-column grid with a
/// header per chapter of 100 levels; locked levels open the unlock prompt.
struct LevelsScreen: View {
    let nav: Navigator
    @Environment(AppGraph.self) private var g
    @State private var askUnlock: Int?
    @State private var justUnlocked = -1
    @State private var chestChapter: Int?

    init(_ nav: Navigator) { self.nav = nav }

    var body: some View {
        let progress = g.progress.state
        let current = progress.currentLevel
        let mapMode = g.settings.state.levelsMap
        ScrollViewReader { proxy in
            ZStack {
                if mapMode {
                    Color(argb: 0xFF1B6F67).ignoresSafeArea()
                    LevelMap(progress: progress, current: current, justUnlocked: justUnlocked, onLevel: onLevel)
                        .ignoresSafeArea()
                } else {
                    LagoonBackground()
                }
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        RoundButton(.BACK, { nav.pop() })
                        Spacer().frame(width: 10)
                        GameText("LEVELS", size: 32)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        RoundButton(mapMode ? .GRID : .MAP, { g.updateSettings { $0.levelsMap.toggle() } }, size: 46, color: .BLUE)
                        Spacer().frame(width: 8)
                        ChestButton(ready: readyChest(progress) != nil) {
                            chestChapter = readyChest(progress) ?? (current - 1) / PER_CHAPTER
                        }
                        Spacer().frame(width: 8)
                        StarCounter(stars: progress.totalStars)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(LinearGradient(colors: [Color(argb: 0xCC0B3330), Color(argb: 0x000B3330)], startPoint: .top, endPoint: .bottom))
                    if !mapMode {
                        LevelGrid(progress: progress, current: current, justUnlocked: justUnlocked, onLevel: onLevel,
                                  onChest: { chestChapter = $0 })
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                RoundButton(.PLAY, {
                    withAnimation(.tween(450)) { scrollToCurrent(proxy, current, mapMode) }
                }, size: 60, color: .GREEN)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)

                let n = askUnlock
                WatchAdDialog(
                    visible: n != nil,
                    title: "LOCKED",
                    message: AdCopy.unlockLevelMessage(n.map { "\($0)" } ?? ""),
                    onWatch: {
                        guard let lvl = n else { return }
                        askUnlock = nil
                        g.ads.show(.unlockLevel, onReward: {
                            g.progress.unlockLevel(lvl)
                            justUnlocked = lvl
                            g.playUnlock()
                        })
                    },
                    onDismiss: { askUnlock = nil }
                ) {
                    let shape = RoundedRectangle(cornerRadius: 26, style: .circular)
                    GameText("\(n ?? 0)", size: (n ?? 0) >= 1000 ? 26 : 36)
                        .frame(width: 100, height: 100)
                        .background(shape.fill(LinearGradient(colors: [GameColors.WoodLight, GameColors.Wood], startPoint: .top, endPoint: .bottom)))
                        .overlay(shape.strokeBorder(GameColors.WoodDark, lineWidth: 3))
                }

                StarChestDialog(visible: chestChapter != nil, chapter: chestChapter ?? 0, progress: progress, onOpen: {
                    if let c = chestChapter, g.progress.openChest(c) > 0 { g.playUnlock() }
                    chestChapter = nil
                }, onDismiss: { chestChapter = nil })
            }
            .onAppear {
                // open scrolled to the current level (Compose initialFirstVisibleItemIndex)
                DispatchQueue.main.async { scrollToCurrent(proxy, current, mapMode, initial: true) }
            }
            .onChange(of: mapMode) { _, m in
                DispatchQueue.main.async { scrollToCurrent(proxy, current, m, initial: true) }
            }
        }
    }

    /// First chapter whose chest is ready to open.
    private func readyChest(_ p: Progress) -> Int? {
        (0..<Progress.chapters).first { p.canOpenChest($0) }
    }

    private func onLevel(_ n: Int) {
        if g.progress.state.isLevelUnlocked(n) {
            g.progress.setCurrentLevel(n)
            nav.replace(.Game(level: n))
        } else {
            askUnlock = n
        }
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, _ current: Int, _ mapMode: Bool, initial: Bool = false) {
        if mapMode {
            // reverse layout: item (current − 3) is the first visible one, at the bottom
            if initial && current <= 3 { return }
            proxy.scrollTo(MapId(n: max(1, current - 2)), anchor: .bottom)
        } else {
            let chapter = (current - 1) / PER_CHAPTER
            let gridStart = chapter * (PER_CHAPTER + 1) + 1 + ((current - 1) % PER_CHAPTER) / 5 * 5
            let index = initial ? max(gridStart - 10, chapter * (PER_CHAPTER + 1)) : max(gridStart - 10, 0)
            proxy.scrollTo(GridId.forIndex(index), anchor: .top)
        }
    }
}

/// Scroll ids (separate types keep map rows, grid tiles and headers apart).
private struct MapId: Hashable { let n: Int }

private enum GridId: Hashable {
    case header(Int)
    case tile(Int)

    /// Flat LazyVerticalGrid index (header + 100 tiles per chapter) → item.
    static func forIndex(_ i: Int) -> GridId {
        let c = i / (PER_CHAPTER + 1), k = i % (PER_CHAPTER + 1)
        return k == 0 ? .header(c) : .tile(c * PER_CHAPTER + k)
    }
}

// MARK: - Grid

private struct LevelGrid: View {
    let progress: Progress
    let current: Int
    let justUnlocked: Int
    let onLevel: (Int) -> Void
    let onChest: (Int) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 12) {
                ForEach(0..<(LevelGenerator.MAX_LEVEL / PER_CHAPTER), id: \.self) { c in
                    Section {
                        ForEach((c * PER_CHAPTER + 1)...(c * PER_CHAPTER + PER_CHAPTER), id: \.self) { n in
                            LevelTile(n: n, unlocked: progress.isLevelUnlocked(n), stars: progress.starsFor(n),
                                      current: n == current, celebrate: n == justUnlocked) { onLevel(n) }
                                .id(GridId.tile(n))
                        }
                    } header: {
                        ChapterHeader(c: c, chestReady: progress.canOpenChest(c), chestOpened: progress.openedChests.contains(c),
                                      onChest: { onChest(c) }).id(GridId.header(c))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 96)
        }
    }
}

private struct ChapterHeader: View {
    let c: Int
    let chestReady: Bool
    let chestOpened: Bool
    let onChest: () -> Void
    @Environment(AppGraph.self) private var g
    var body: some View {
        let pal = Palette.all[c % Palette.all.count]
        let from = c * PER_CHAPTER + 1
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 9, style: .circular)
                .fill(LinearGradient(colors: [Color(r: pal.zenith[0], g: pal.zenith[1], b: pal.zenith[2]),
                                              Color(r: pal.horizon[0], g: pal.horizon[1], b: pal.horizon[2]),
                                              Color(r: pal.water[0], g: pal.water[1], b: pal.water[2])],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 30, height: 30)
            Spacer().frame(width: 10)
            VStack(alignment: .leading, spacing: 0) {
                GameText("CHAPTER \(c + 1)", size: 18, maxLines: 1)
                GameText(pal.name, size: 13, color: GameColors.SkyPale, maxLines: 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GameText("\(from)-\(from + PER_CHAPTER - 1)", size: 14, color: Color(argb: 0xFFBFE3D3), maxLines: 1)
            Spacer().frame(width: 8)
            Pressable(label: "Star chest", action: { g.click(); onChest() }) { _ in
                GameIcon(.CHEST, size: 34)
                    .opacity(chestOpened ? 0.4 : 1)
                    .pulseScale(0.9, 1.12, period: 700, enabled: chestReady)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16, style: .circular).fill(Color(argb: 0x99062420)))
        .padding(.top, 10)
        .padding(.bottom, 2)
    }
}

private struct LevelTile: View {
    let n: Int
    let unlocked: Bool
    let stars: Int
    let current: Bool
    let celebrate: Bool
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g
    @State private var pop = 0

    var body: some View {
        let challenge = n % 10 == 0
        let top: Color = !unlocked ? Color(argb: 0xFF8D9C98) : current ? Color(argb: 0xFF6CCBFF) : challenge ? Color(argb: 0xFFFF9C6E) : GameColors.WoodLight
        let bottom: Color = !unlocked ? Color(argb: 0xFF5E6C69) : current ? GameColors.OceanDark : challenge ? GameColors.CoralDark : GameColors.Wood
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        let lip = bottom.scaled(0.7)
        Pressable(label: "Level \(n)", action: { g.click(); onClick() }) { pressed in
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .top) {
                    shape.fill(lip)
                        .frame(width: w, height: w)
                        .elevation(4)
                        .offset(y: 4)
                    ZStack {
                        shape.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                        shape.strokeBorder(Color.white.opacity(current ? 0.95 : 0.4), lineWidth: 2)
                        if unlocked {
                            GameText("\(n)", size: n >= 1000 ? 15 : (n >= 100 ? 18 : 22), maxLines: 1)
                        } else {
                            GameIcon(.LOCK, size: 26, tint: Color(argb: 0xFFE5ECEA))
                        }
                        if challenge && unlocked {
                            GameIcon(.CROWN, tint: GameColors.Sun)
                                .frame(width: 13, height: 13)
                                .padding(.top, 3)
                                .padding(.trailing, 3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        }
                    }
                    .frame(width: w, height: w)
                    if unlocked {
                        HStack(spacing: 1) {
                            ForEach(0..<3, id: \.self) { i in
                                GameIcon(.STAR, size: 15, tint: i < stars ? GameColors.Sun : Color(argb: 0x66000000))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            .aspectRatio(0.86, contentMode: .fit)
            .scaleEffect(pressed ? 0.9 : 1)
        }
        .pulseScale(0.95, 1.06, period: 700, enabled: current)
        .popScale(trigger: pop, from: 0.5, spring: .compose(dampingRatio: 0.35, stiffness: 300))
        .onChange(of: celebrate, initial: true) { _, c in if c { pop += 1 } }
    }
}

// MARK: - Winding map

private let MAP_ROW: CGFloat = 104

/// Horizontal position (0..1) of a level's stop on the winding boardwalk.
private func nodeX(_ n: Int) -> CGFloat {
    let f = Float(n)
    return CGFloat(0.5 as Float + 0.27 * Kt.sin(f * 0.62) + 0.07 * Kt.sin(f * 1.71 + 1))
}

private struct LevelMap: View {
    let progress: Progress
    let current: Int
    let justUnlocked: Int
    let onLevel: (Int) -> Void

    var body: some View {
        let ballId = progress.selectedBall
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach((1...LevelGenerator.MAX_LEVEL).reversed(), id: \.self) { n in
                    MapRow(n: n, unlocked: progress.isLevelUnlocked(n), nextUnlocked: progress.isLevelUnlocked(n + 1),
                           stars: progress.starsFor(n), current: n == current, celebrate: n == justUnlocked, ballId: ballId) { onLevel(n) }
                        .id(MapId(n: n))
                }
            }
            .padding(.top, 90)
            .padding(.bottom, 40)
        }
        .defaultScrollAnchor(.bottom)
    }
}

private struct MapRow: View {
    let n: Int
    let unlocked: Bool
    let nextUnlocked: Bool
    let stars: Int
    let current: Bool
    let celebrate: Bool
    let ballId: Int
    let onClick: () -> Void

    var body: some View {
        let size: CGFloat = current ? 66 : (n % 10 == 0 ? 58 : 52)
        let lit = unlocked && nextUnlocked
        let level = n, open = unlocked
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Canvas { ctx, sz in MapArt.draw(ctx, sz, n: level, unlocked: open, lit: lit) }
                MapNode(n: n, unlocked: unlocked, stars: stars, current: current, celebrate: celebrate, ballId: ballId,
                        size: size, onClick: onClick)
                    .offset(x: w * nodeX(n) - size / 2)
            }
        }
        .frame(height: MAP_ROW)
    }
}

/// The painted part of a map row: water band, glints, decoration and the boardwalk segment.
private enum MapArt {
    static func draw(_ ctx: GraphicsContext, _ size: CGSize, n: Int, unlocked: Bool, lit: Bool) {
        let w = size.width, h = size.height
        let cy = h / 2
        let pal = Palette.all[LevelGenerator.palette(n)]
        let water = Color(r: pal.water[0] * 0.75 + 0.05, g: pal.water[1] * 0.8 + 0.08, b: pal.water[2] * 0.8 + 0.06)
        let deep = Color(r: pal.waterDeep[0] + 0.04, g: pal.waterDeep[1] + 0.12, b: pal.waterDeep[2] + 0.1)
        let x = nodeX(n) * w
        let xPrev = nodeX(n - 1) * w
        let xNext = nodeX(n + 1) * w
        // the two boardwalk halves that fall inside this row (previous stop below, next stop above)
        var path = Path()
        if n > 1 {
            path.move(to: CGPoint(x: xPrev, y: cy + h))
            path.addCurve(to: CGPoint(x: x, y: cy), control1: CGPoint(x: xPrev, y: cy + h * 0.5), control2: CGPoint(x: x, y: cy + h * 0.5))
        } else {
            path.move(to: CGPoint(x: x, y: cy))
        }
        if n < LevelGenerator.MAX_LEVEL {
            path.addCurve(to: CGPoint(x: xNext, y: cy - h), control1: CGPoint(x: x, y: cy - h * 0.5), control2: CGPoint(x: xNext, y: cy - h * 0.5))
        }
        let plankW: CGFloat = 26
        let rng = JavaRandom(Int64(n) * 7919)
        let decoSide: CGFloat = nodeX(n) < 0.5 ? 1 : -1
        let decoKind = rng.nextInt(10)
        let decoX = w * (0.5 + decoSide * (0.30 + CGFloat(rng.nextFloat()) * 0.12))
        // keep decorations inside this row so the row above can't paint over them
        let decoY = cy + h * (0.12 + CGFloat(rng.nextFloat()) * 0.12)
        let wood = unlocked ? GameColors.WoodLight : Color(argb: 0xFF9AA39F)
        let woodDark = unlocked ? GameColors.WoodDark : Color(argb: 0xFF5E6765)

        // water band (tinted per chapter) with a few glints
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(colors: [deep, water, deep]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
        for k in 0..<3 {
            let gx = CGFloat((n * 37 + k * 131) % 100) / 100 * w
            let gy = CGFloat((n * 53 + k * 71) % 100) / 100 * h
            ctx.stroke(line(CGPoint(x: gx, y: gy), CGPoint(x: gx + w * 0.08, y: gy)), with: .color(Color.white.opacity(0.10)),
                       style: StrokeStyle(lineWidth: 3 * PX, lineCap: .round))
        }
        // decoration on the open side
        if n % 100 == 1 {
            chapterSign(ctx, size, decoX, cy, pal.name, (n - 1) / 100 + 1)
        } else if decoKind < 3 {
            island(ctx, decoX, decoY, h * (0.24 + CGFloat(rng.nextFloat()) * 0.04))
        } else if decoKind < 5 {
            rocks(ctx, decoX, decoY, h * 0.18)
        } else if decoKind < 7 {
            lilies(ctx, decoX, decoY, h * 0.12)
        }
        // boardwalk: drop shadow, dark border, planks, seams and a dashed rope line
        var c = ctx
        c.clip(to: Path(CGRect(origin: .zero, size: size)))
        c.stroke(path, with: .color(Color.black.opacity(0.22)), style: StrokeStyle(lineWidth: plankW + 10, lineCap: .round))
        c.stroke(path, with: .color(woodDark), style: StrokeStyle(lineWidth: plankW + 6, lineCap: .round))
        c.stroke(path, with: .color(wood), style: StrokeStyle(lineWidth: plankW, lineCap: .round))
        c.fill(seams(path, plankW: plankW, advance: 11), with: .color(woodDark.opacity(0.55)))
        c.stroke(path, with: .color(Color.white.opacity(lit ? 0.35 : 0.12)), style: StrokeStyle(lineWidth: 2, dash: [4, 7]))
    }

    /// Compose `PathEffect.stampedPathEffect(rect(2.4 px × plankW), advance, 0, Rotate)`: thin seams across the
    /// boardwalk every `advance` points along the path, turned with the tangent.
    private static func seams(_ path: Path, plankW: CGFloat, advance: CGFloat) -> Path {
        var pts: [CGPoint] = []
        var last = CGPoint.zero
        path.forEach { el in
            switch el {
            case .move(let p):
                pts.append(p); last = p
            case .line(let p):
                pts.append(p); last = p
            case .curve(let p, let c1, let c2):
                let p0 = last
                for i in 1...32 {
                    let t = CGFloat(i) / 32, u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, cc = 3 * u * t * t, d = t * t * t
                    pts.append(CGPoint(x: a * p0.x + b * c1.x + cc * c2.x + d * p.x, y: a * p0.y + b * c1.y + cc * c2.y + d * p.y))
                }
                last = p
            case .quadCurve(let p, _):
                pts.append(p); last = p
            case .closeSubpath:
                break
            }
        }
        var out = Path()
        guard pts.count > 1 else { return out }
        let stamp = Path(CGRect(x: -1.2 * PX, y: -plankW / 2, width: 2.4 * PX, height: plankW))
        var dist: CGFloat = 0
        var next: CGFloat = 0
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let seg = hypot(b.x - a.x, b.y - a.y)
            if seg <= 0 { continue }
            let ang = atan2(b.y - a.y, b.x - a.x)
            while next <= dist + seg {
                let f = (next - dist) / seg
                let p = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
                out.addPath(stamp, transform: CGAffineTransform(translationX: p.x, y: p.y).rotated(by: ang))
                next += advance
            }
            dist += seg
        }
        return out
    }

    private static func island(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 1.25, y: y - r * 0.55, width: r * 2.5, height: r * 1.1)), with: .color(Color.white.opacity(0.18)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 0.42, width: r * 2, height: r * 0.84)), with: .color(Color(argb: 0xFFE9D9A6)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.7, y: y - r * 0.38, width: r * 1.4, height: r * 0.5)), with: .color(Color(argb: 0xFF7DB45A)))
        // palm
        let top = CGPoint(x: x + r * 0.15, y: y - r * 1.25)
        var trunk = Path()
        trunk.move(to: CGPoint(x: x - r * 0.06, y: y - r * 0.1))
        trunk.addQuadCurve(to: top, control: CGPoint(x: x - r * 0.05, y: y - r * 0.8))
        trunk.addLine(to: CGPoint(x: top.x + r * 0.06, y: top.y + r * 0.02))
        trunk.addQuadCurve(to: CGPoint(x: x + r * 0.06, y: y - r * 0.1), control: CGPoint(x: x + r * 0.05, y: y - r * 0.8))
        trunk.closeSubpath()
        ctx.fill(trunk, with: .color(Color(argb: 0xFF8A6A45)))
        for k in 0..<6 {
            let a = -CGFloat.pi * (0.02 + CGFloat(k) / 5 * 0.96)
            let len = r * 0.95
            let end = CGPoint(x: top.x + cos(a) * len, y: top.y + sin(a) * len * 0.45 + len * 0.3)
            let ctrl = CGPoint(x: top.x + cos(a) * len * 0.5, y: top.y + sin(a) * len * 0.55 - len * 0.08)
            var leaf = Path()
            leaf.move(to: top)
            leaf.addQuadCurve(to: end, control: CGPoint(x: ctrl.x, y: ctrl.y - len * 0.1))
            leaf.addQuadCurve(to: top, control: CGPoint(x: ctrl.x, y: ctrl.y + len * 0.08))
            leaf.closeSubpath()
            ctx.fill(leaf, with: .color(k % 2 == 0 ? Color(argb: 0xFF3F8F3A) : Color(argb: 0xFF56A848)))
        }
        ctx.fill(circlePath(CGPoint(x: top.x - r * 0.05, y: top.y + r * 0.08), r * 0.07), with: .color(Color(argb: 0xFF6B4A2A)))
    }

    private static func rocks(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 1.6, y: y - r * 0.2, width: r * 3.2, height: r * 1.0)), with: .color(Color.white.opacity(0.16)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 0.9, width: r * 1.6, height: r * 1.3)), with: .color(Color(argb: 0xFF7C8A84)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.85, y: y - r * 0.85, width: r * 1.0, height: r * 0.6)), with: .color(Color(argb: 0xFF95A39C)))
        ctx.fill(Path(ellipseIn: CGRect(x: x + r * 0.3, y: y - r * 0.45, width: r * 0.9, height: r * 0.75)), with: .color(Color(argb: 0xFF6E7C76)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.7, y: y - r * 0.95, width: r * 0.8, height: r * 0.3)), with: .color(Color(argb: 0xFF6FA055).opacity(0.7)))
    }

    private static func lilies(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        for k in 0..<3 {
            let px = x + CGFloat(k - 1) * r * 1.6
            let py = y + CGFloat(k % 2) * r * 0.9
            ctx.fill(arcPath(CGRect(x: px - r, y: py - r * 0.6, width: r * 2, height: r * 1.2), start: 30 + Double(k) * 40, sweep: 320, useCenter: true),
                     with: .color(Color(argb: 0xFF4F9A3E)))
            if k == 1 { ctx.fill(circlePath(CGPoint(x: px, y: py), r * 0.32), with: .color(Color(argb: 0xFFFF9EC4))) }
        }
    }

    private static func chapterSign(_ ctx: GraphicsContext, _ size: CGSize, _ x: CGFloat, _ y: CGFloat, _ name: String, _ chapter: Int) {
        let w: CGFloat = 120, h: CGFloat = 50
        let cx = min(max(x, w / 2 + 8 * PX), size.width - w / 2 - 8 * PX)
        ctx.fill(Path(CGRect(x: cx - 3, y: y, width: 6, height: h * 0.9)), with: .color(Color(argb: 0xFF5B3A1C)))
        ctx.fill(roundRectPath(CGPoint(x: cx - w / 2, y: y - h + 4 * PX), CGSize(width: w, height: h), 10), with: .color(Color.black.opacity(0.25)))
        let sign = roundRectPath(CGPoint(x: cx - w / 2, y: y - h), CGSize(width: w, height: h), 10)
        ctx.fill(sign, with: .linearGradient(Gradient(colors: [GameColors.WoodLight, GameColors.Wood]),
                                             startPoint: CGPoint(x: 0, y: y - h), endPoint: CGPoint(x: 0, y: y)))
        ctx.stroke(sign, with: .color(GameColors.WoodDark), lineWidth: 2.5)
        // android.graphics text: Typeface.DEFAULT_BOLD, centred on the baseline, hard shadow 2 px down
        drawLabel(ctx, "CHAPTER \(chapter)", size: 15, color: Color(rgb: 0xFFF6DC), at: CGPoint(x: cx, y: y - h * 0.55))
        drawLabel(ctx, name.uppercased(), size: 11, color: Color(rgb: 0xFFECAA), at: CGPoint(x: cx, y: y - h * 0.2))
    }

    private static func drawLabel(_ ctx: GraphicsContext, _ s: String, size: CGFloat, color: Color, at baseline: CGPoint) {
        let shadow = ctx.resolve(Text(verbatim: s).font(.system(size: size, weight: .bold)).foregroundColor(Color(argb: 0xA03B230F)))
        let text = ctx.resolve(Text(verbatim: s).font(.system(size: size, weight: .bold)).foregroundColor(color))
        let m = text.measure(in: CGSize(width: 1000, height: 100))
        let base = text.firstBaseline(in: m)
        let origin = CGPoint(x: baseline.x - m.width / 2, y: baseline.y - base)
        ctx.draw(shadow, in: CGRect(origin: CGPoint(x: origin.x, y: origin.y + 2 * PX), size: m))
        ctx.draw(text, in: CGRect(origin: origin, size: m))
    }
}

private struct MapNode: View {
    let n: Int
    let unlocked: Bool
    let stars: Int
    let current: Bool
    let celebrate: Bool
    let ballId: Int
    let size: CGFloat
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g
    @State private var pop = 0

    var body: some View {
        let challenge = n % 10 == 0
        let done = stars > 0
        let top: Color = !unlocked ? Color(argb: 0xFF9DA8A4) : current ? Color(argb: 0xFF6CCBFF) : done ? Color(argb: 0xFF9BE05A) : challenge ? Color(argb: 0xFFFFA36E) : GameColors.WoodLight
        let bottom: Color = !unlocked ? Color(argb: 0xFF5E6C69) : current ? GameColors.OceanDark : done ? GameColors.MossDark : challenge ? GameColors.CoralDark : GameColors.Wood
        let s = size
        ZStack(alignment: .bottom) {
            if current {
                // the selected ball hops on the player's current stop
                TimelineView(.animation) { tl in
                    let hop = CGFloat(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9)
                    BallThumb(ballId)
                        .frame(width: 34, height: 34)
                        .rotationEffect(.degrees(Double(hop * 360)))
                        .offset(y: -abs(sin(hop * .pi)) * 14)
                }
                .frame(width: 34, height: 34)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            Pressable(label: "Level \(n)", action: { g.click(); onClick() }) { pressed in
                ZStack {
                    Circle().fill(Color.black.opacity(0.28)).offset(y: 4)
                    Circle().fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                    Circle().strokeBorder(Color.white.opacity(current ? 0.95 : 0.6), lineWidth: current ? 4 : 3)
                    if unlocked {
                        GameText("\(n)", size: n >= 1000 ? 15 : (n >= 100 ? 18 : 22), maxLines: 1)
                    } else {
                        GameIcon(.LOCK, size: s * 0.45, tint: Color(argb: 0xFFE5ECEA))
                    }
                    if challenge && unlocked {
                        GameIcon(.CROWN, size: 20, tint: GameColors.Sun)
                            .offset(y: -12)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .frame(width: s, height: s)
                .scaleEffect(pressed ? 0.9 : 1)
            }
            .pulseScale(0.94, 1.08, period: 750, enabled: current)
            .popScale(trigger: pop, from: 0.4, spring: .compose(dampingRatio: 0.35, stiffness: 300))
            .padding(.bottom, 4)
            if unlocked && done {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<3, id: \.self) { i in
                        GameIcon(.STAR, size: i == 1 ? 18 : 14, tint: i < stars ? GameColors.Sun : Color(argb: 0x55000000))
                            .offset(y: i == 1 ? -4 : 0)
                    }
                }
                .offset(y: 2)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(width: size + 40, height: size + 34)
        .onChange(of: celebrate, initial: true) { _, c in if c { pop += 1 } }
    }
}

/// Top-bar star chest button; glows when a chest is ready.
private struct ChestButton: View {
    let ready: Bool
    let onClick: () -> Void
    @Environment(AppGraph.self) private var g

    var body: some View {
        Pressable(label: "Star chest", action: { g.click(); onClick() }) { pressed in
            ZStack {
                Circle().fill(LinearGradient(colors: [GameColors.WoodLight, GameColors.Wood], startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 2)
                GameIcon(.CHEST, size: 30)
                if ready {
                    Circle().fill(GameColors.Sun)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                        .frame(width: 14, height: 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(width: 46, height: 46)
            .scaleEffect(pressed ? 0.92 : 1)
            .pulseScale(0.94, 1.08, period: 700, enabled: ready)
        }
    }
}
