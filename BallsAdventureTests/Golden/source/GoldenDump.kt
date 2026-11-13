package com.example.ballsadventure.golden

// Golden dump for the iOS port of Balls Adventure. Runs on the JVM against an unmodified copy of the
// Android sources game/*.kt + engine/Noise.kt and writes JSON fingerprints that the Swift tests must match.
//   levels.json  : every level 1..3000 (params, piece types + params hash, coins hash, raw centreline hash,
//                  sampled centreline / surface / spans hashes)
//   physics.json : GameWorld sessions (scripted finger / autopilot / hard steer, dt pattern incl. the cap,
//                  retries) with per-frame state hash chains, listener events and effect requests
//   noise.json   : Noise.hash/value/fbm/n1/value3/fbm3 and Rng sequences
//   levels_detail.json, difficulty.json : full piece/coin lists for a few levels, difficulty(0..3001) bits
//
// Regenerate (pure Kotlin, no Android APIs; JBR 25 aarch64 + Kotlin 2.2.10 were used for the checked-in files):
//   mkdir -p src/game src/engine && cp <android>/app/src/main/java/com/example/ballsadventure/game/*.kt src/game/
//   cp <android>/.../engine/Noise.kt src/engine/
//   java -cp kotlin-compiler-embeddable-2.2.10.jar:kotlin-stdlib-2.2.10.jar:kotlin-script-runtime-2.2.10.jar:\
//        kotlin-reflect.jar:kotlin-daemon-embeddable-2.2.10.jar:trove4j.jar:annotations-13.0.jar \
//        org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -cp kotlin-stdlib-2.2.10.jar -d out \
//        src/game/*.kt src/engine/Noise.kt GoldenDump.kt
//   java -cp out:kotlin-stdlib-2.2.10.jar com.example.ballsadventure.golden.GoldenDumpKt <outDir>
// (or drop this file into app/src/test of a scratch copy and call main() from a JUnit test via Gradle).

import com.example.ballsadventure.engine.Noise
import com.example.ballsadventure.engine.Rng
import com.example.ballsadventure.game.*
import java.io.File
import java.util.IdentityHashMap

class H {
    var h = -3750763034362895579L // FNV-1a 64 offset basis
    fun i(v: Int) { h = (h xor (v.toLong() and 0xffffffffL)) * 1099511628211L }
    fun f(v: Float) = i(java.lang.Float.floatToIntBits(v))
    fun b(v: Boolean) = i(if (v) 1 else 0)
    fun hex(): String = java.lang.Long.toHexString(h)
}

fun typeChar(p: Piece): Char = when (p) {
    is StartPiece -> 'S'
    is CheckpointPiece -> 'C'
    is BoosterPiece -> 'B'
    is NarrowPiece -> 'N'
    is PlainPiece -> 'P'
    is FinishPiece -> 'F'
    is HalfPipePiece -> 'H'
    is GapPiece -> 'G'
    is BouncePiece -> 'J'
    is TiltPiece -> 'T'
    is HolesPiece -> 'O'
    is MovingPiece -> 'M'
    is ConveyorPiece -> 'V'
    is MalletPiece -> 'L'
    is SweeperPiece -> 'W'
    is PusherPiece -> 'U'
    is SplitPiece -> 'X'
    is BarrelPiece -> 'R'
    is CollapsePiece -> 'K'
    else -> '?'
}

fun params(p: Piece): List<Float> = when (p) {
    is HalfPipePiece -> listOf(p.flat, p.k)
    is BoosterPiece -> listOf(p.padS0, p.padS1, p.padW)
    is CheckpointPiece -> listOf(p.flagS)
    is FinishPiece -> listOf(p.gateS)
    is GapPiece -> listOf(p.rampLen, p.gapLen, p.launchS, p.landS)
    is BouncePiece -> listOf(p.padLen, p.gapLen, p.padS0, p.padS1, p.gapS0, p.gapS1)
    is TiltPiece -> listOf(p.maxAngle, p.period, p.phase)
    is HolesPiece -> p.holes.flatMap { it.toList() }
    is MovingPiece -> listOf(p.platW, p.amp, p.period, p.phase, p.m0, p.m1)
    is ConveyorPiece -> listOf(p.dir, p.strength, p.c0, p.c1)
    is MalletPiece -> listOf(p.arm, p.amp, p.period, p.phase, p.pivotS, p.pivotH)
    is SweeperPiece -> listOf(p.omega, p.phase, p.centerS, p.barLen)
    is PusherPiece -> p.blocks.flatMap { it.toList() } + listOf(p.period)
    is SplitPiece -> listOf(p.laneW, p.c, p.e0, p.e1)
    is BarrelPiece -> p.lanes.toList() + listOf(p.speed, p.spacing)
    is CollapsePiece -> listOf(p.count.toFloat())
    else -> emptyList()
}

fun rawTrack(t: Track, name: String): FloatArray {
    val f = Track::class.java.getDeclaredField(name); f.isAccessible = true
    return f.get(t) as FloatArray
}

fun trackN(t: Track): Int {
    val f = Track::class.java.getDeclaredField("n"); f.isAccessible = true
    return f.getInt(t)
}

val SURF_U = floatArrayOf(-2.25f, -1.5f, -0.75f, -0.25f, 0f, 0.5f, 1.0f, 1.75f, 2.5f)
val SURF_T = floatArrayOf(0f, 2.5f)

fun levelJson(n: Int, detail: Boolean): String {
    val l = LevelGenerator.generate(n)
    val tr = l.track
    val sb = StringBuilder()
    sb.append("{\"n\":").append(n)
    sb.append(",\"speed\":").append(java.lang.Float.floatToIntBits(l.speed))
    sb.append(",\"difficulty\":").append(java.lang.Float.floatToIntBits(l.difficulty))
    sb.append(",\"easy\":").append(l.easy)
    sb.append(",\"palette\":").append(l.palette)
    sb.append(",\"finishS\":").append(java.lang.Float.floatToIntBits(l.finishS))
    sb.append(",\"endS\":").append(java.lang.Float.floatToIntBits(l.endS))
    sb.append(",\"checkpoints\":").append(l.checkpoints.size)
    // raw centreline
    val tn = trackN(tr)
    val raw = H()
    raw.i(tn)
    for (name in listOf("xs", "ys", "zs", "yaws")) { val a = rawTrack(tr, name); for (i in 0 until tn) raw.f(a[i]) }
    sb.append(",\"trackN\":").append(tn)
    sb.append(",\"trackLen\":").append(java.lang.Float.floatToIntBits(tr.length))
    sb.append(",\"trackHash\":\"").append(raw.hex()).append('"')
    // sampled centreline (interpolation, extrapolation past the end, slope, curvature, world)
    val sh = H()
    val out = FloatArray(3)
    val kMax = (tr.length / 0.3125f).toInt() + 8
    for (k in 0..kMax) {
        val s = k * 0.3125f
        sh.f(tr.x(s)); sh.f(tr.y(s)); sh.f(tr.z(s)); sh.f(tr.yaw(s)); sh.f(tr.slope(s)); sh.f(tr.curvature(s))
        tr.world(s, 0.8f, out); sh.f(out[0]); sh.f(out[1]); sh.f(out[2])
    }
    sb.append(",\"sampleHash\":\"").append(sh.hex()).append('"')
    // pieces
    val types = StringBuilder()
    val ph = H()
    val index = IdentityHashMap<Piece, Int>()
    for ((i, p) in l.pieces.withIndex()) {
        index[p] = i
        val c = typeChar(p)
        types.append(c)
        ph.i(c.code); ph.f(p.s0); ph.f(p.s1); ph.f(p.width); ph.f(p.len); ph.b(p.rails); ph.b(p.hazard)
        val pr = params(p)
        ph.i(pr.size); for (v in pr) ph.f(v)
    }
    sb.append(",\"types\":\"").append(types).append('"')
    sb.append(",\"pieceHash\":\"").append(ph.hex()).append('"')
    // coins
    val ch = H()
    ch.i(l.coins.size)
    for (c in l.coins) { ch.f(c.s); ch.f(c.u); ch.f(c.y) }
    sb.append(",\"coins\":").append(l.coins.size)
    sb.append(",\"coinHash\":\"").append(ch.hex()).append('"')
    // surface / spans / deck queries on a grid
    val gh = H()
    val spanOut = FloatArray(16)
    var s = -1f
    while (s <= l.endS + 1f) {
        val p = l.pieceAt(s)
        gh.i(index[p] ?: -1)
        for (u in SURF_U) for (t in SURF_T) gh.f(l.surfaceY(s, u, t))
        val k = p.spans(s, spanOut)
        gh.i(k); for (j in 0 until k) gh.f(spanOut[j])
        gh.b(p.hasDeck(s)); gh.b(p.forceSpeed(s)); gh.f(p.halfWidth(s))
        s += 0.5f
    }
    sb.append(",\"gridHash\":\"").append(gh.hex()).append('"')
    if (detail) {
        sb.append(",\"pieceList\":[")
        for ((i, p) in l.pieces.withIndex()) {
            if (i > 0) sb.append(',')
            sb.append("{\"t\":\"").append(typeChar(p)).append("\",\"s0\":").append(p.s0).append(",\"s1\":").append(p.s1)
                .append(",\"w\":").append(p.width).append(",\"rails\":").append(p.rails).append(",\"p\":[")
            sb.append(params(p).joinToString(",")).append("]}")
        }
        sb.append("],\"coinList\":[")
        sb.append(l.coins.joinToString(",") { "[${it.s},${it.u},${it.y}]" })
        sb.append("]")
    }
    sb.append("}")
    return sb.toString()
}

// ---------------------------------------------------------------- physics traces

class RecListener : WorldListener {
    val ev = H()
    var count = 0
    val first = ArrayList<String>()
    private fun rec(code: Int, vararg f: Float, s: String) {
        ev.i(code); for (v in f) ev.f(v); count++
        if (first.size < 60) first += s
    }
    override fun onStart() = rec(1, s = "start")
    override fun onCoin(collected: Int, total: Int) { ev.i(2); ev.i(collected); ev.i(total); count++; if (first.size < 60) first += "coin $collected/$total" }
    override fun onJump() = rec(3, s = "jump")
    override fun onLand(strength: Float) = rec(4, strength, s = "land $strength")
    override fun onBoost() = rec(5, s = "boost")
    override fun onHit(strength: Float) = rec(6, strength, s = "hit $strength")
    override fun onSwing() = rec(7, s = "swing")
    override fun onSplash() = rec(8, s = "splash")
    override fun onCheckpoint() = rec(9, s = "checkpoint")
    override fun onWin(stars: Int, coins: Int) { ev.i(10); ev.i(stars); ev.i(coins); count++; if (first.size < 60) first += "win $stars $coins" }
    override fun onFail() = rec(11, s = "fail")
    override fun onRespawn() = rec(12, s = "respawn")
    override fun onRolling(speed: Float, grounded: Boolean) { ev.i(13); ev.f(speed); ev.b(grounded); count++ }
}

class RecFx : EffectSink {
    val h = H()
    var count = 0
    override fun splash(x: Float, y: Float, z: Float) { h.i(1); h.f(x); h.f(y); h.f(z); count++ }
    override fun sparkle(x: Float, y: Float, z: Float) { h.i(2); h.f(x); h.f(y); h.f(z); count++ }
    override fun dust(x: Float, y: Float, z: Float, amount: Float) { h.i(3); h.f(x); h.f(y); h.f(z); h.f(amount); count++ }
    override fun confetti(x: Float, y: Float, z: Float) { h.i(4); h.f(x); h.f(y); h.f(z); count++ }
    override fun boostBurst(x: Float, y: Float, z: Float) { h.i(5); h.f(x); h.f(y); h.f(z); count++ }
}

fun stateHash(w: GameWorld, h: H) {
    val b = w.ball
    h.i(w.state.ordinal); h.f(w.time); h.f(w.stateTime)
    h.f(b.s); h.f(b.u); h.f(b.y); h.f(b.vs); h.f(b.vCtrl); h.f(b.vPush); h.f(b.vy); h.b(b.grounded); h.f(b.boost); h.f(b.hitCooldown)
    for (v in b.q) h.f(v)
    for (v in b.pos) h.f(v)
    h.i(w.coinsCollected); h.f(w.progress); h.i(w.lastStars)
}

fun stateJson(f: Int, w: GameWorld): String {
    val b = w.ball
    fun bits(v: Float) = java.lang.Float.floatToIntBits(v).toString()
    return "{\"f\":$f,\"st\":${w.state.ordinal},\"t\":${bits(w.time)},\"stt\":${bits(w.stateTime)},\"s\":${bits(b.s)},\"u\":${bits(b.u)},\"y\":${bits(b.y)}," +
        "\"vs\":${bits(b.vs)},\"vc\":${bits(b.vCtrl)},\"vp\":${bits(b.vPush)},\"vy\":${bits(b.vy)},\"g\":${b.grounded},\"bo\":${bits(b.boost)},\"hc\":${bits(b.hitCooldown)}," +
        "\"q\":[${b.q.joinToString(",") { bits(it) }}],\"pos\":[${b.pos.joinToString(",") { bits(it) }}],\"c\":${w.coinsCollected}}"
}

// Script tables shared with the Swift test (integers / exact floats only).
val DT = floatArrayOf(1f / 60f, 1f / 60f, 1f / 120f, 1f / 90f, 1f / 60f, 1f / 30f, 0.07f, 1f / 144f)
val DX = intArrayOf(6, -9, 4, 0, -5, 12, -14, 3, 8, -2, -11, 7, 30, -30, 1, -1, 0, 18, -22, 5)
val DY = intArrayOf(0, 0, 200, 0, -150, 0, 0, 300, -60, 0, 120, 0, -400, 0)

/** Autopilot target lane (track-space u) used by mode 1 traces. */
fun autoTarget(w: GameWorld): Float {
    val l = w.level!!
    val b = w.ball
    val p = l.pieceAt(b.s + 1.5f)
    return when (p) {
        is SplitPiece -> p.c
        is MovingPiece -> p.offset(w.time)
        is HolesPiece -> {
            var t = 0f
            for (h in p.holes) {
                if (h[0] - h[2] - 2f < b.s && b.s < h[0] + h[2] + 0.5f) {
                    t = if (h[1] > 0f) (-p.width * 0.5f + (h[1] - h[3])) * 0.5f else ((h[1] + h[3]) + p.width * 0.5f) * 0.5f
                }
            }
            t
        }
        else -> 0f
    }
}

/** One session: attract -> store -> ready -> play (mode 0: scripted finger, mode 1: autopilot) with retries. */
fun trace(n: Int, sensitivity: Float, maxFrames: Int, mode: Int = 0): String {
    val lis = RecListener()
    val fx = RecFx()
    val w = GameWorld(lis)
    w.effects = fx
    w.sensitivity = sensitivity
    w.input.screenW = 1080f
    w.input.screenH = 2400f
    w.setLevel(LevelGenerator.generate(n))
    val chain = H()
    val samples = ArrayList<String>()
    var frame = 0
    fun tick(dt: Float) {
        w.update(dt)
        stateHash(w, chain)
        if (frame % 50 == 0) samples += stateJson(frame, w)
        frame++
    }
    w.showAttract()
    for (i in 0 until 30) tick(DT[i % DT.size])
    w.showStore()
    for (i in 0 until 30) tick(DT[i % DT.size])
    w.showAttract()
    for (i in 0 until 5) tick(DT[i % DT.size])
    w.prepare()
    var retries = 0
    var wonAt = -1
    var touching = false
    var f = 0
    while (f < maxFrames) {
        // scripted touch: finger goes down at frame 4, lifts every 97 frames for 3 frames
        if (mode == 0) {
            val phase = f % 97
            if (f >= 4 && phase == 3 && !touching) { w.input.down(); touching = true }
            if (touching && phase == 94) { w.input.up(); touching = false }
            if (touching) {
                val seg = (f / 23) % DX.size
                val dx = DX[seg] * (if (f % 5 == 0) 2 else 1)
                val dy = DY[(f / 41) % DY.size]
                w.input.move(dx.toFloat(), dy.toFloat())
            }
        } else if (mode == 1) {
            if (f == 4) { w.input.down(); touching = true }
            if (touching && w.level != null) {
                val dx = ((autoTarget(w) - w.ball.u) * 45f).coerceIn(-60f, 60f)
                w.input.move(dx, 0f)
            }
        } else {
            // mode 2: hard steer (falls off / over half-pipe walls -> splash, respawn on easy levels)
            if (f == 4) { w.input.down(); touching = true }
            if (touching) w.input.move(if ((f / 400) % 2 == 0) 60f else -60f, 0f)
        }
        tick(DT[f % DT.size])
        if (w.state == WorldState.FAILED) {
            if (retries >= 2) break
            retries++
            w.retry()
        }
        if (w.state == WorldState.WON && wonAt < 0) wonAt = f
        if (wonAt >= 0 && f - wonAt > 120) break
        f++
    }
    // force fail path once more at the end (READY state)
    w.retry(); w.forceFail(); tick(DT[0])
    samples += stateJson(frame, w)
    return "{\"n\":$n,\"mode\":$mode,\"sens\":${java.lang.Float.floatToIntBits(sensitivity)},\"maxFrames\":$maxFrames,\"frames\":$frame,\"retries\":$retries," +
        "\"chain\":\"${chain.hex()}\",\"events\":${lis.count},\"eventHash\":\"${lis.ev.hex()}\",\"fx\":${fx.count},\"fxHash\":\"${fx.h.hex()}\"," +
        "\"finalState\":${w.state.ordinal},\"coins\":${w.coinsCollected},\"stars\":${w.lastStars}," +
        "\"firstEvents\":[${lis.first.joinToString(",") { "\"$it\"" }}],\"samples\":[${samples.joinToString(",")}]}"
}

/** The Android test: levels 1..10 with a single tap and no steering (60 Hz). */
fun noInputTrace(n: Int): String {
    val lis = RecListener()
    val w = GameWorld(lis)
    w.setLevel(LevelGenerator.generate(n))
    w.prepare()
    w.input.down(); w.input.up()
    val chain = H()
    var t = 0f
    var frames = 0
    while (t < 240f && w.state != WorldState.WON && w.state != WorldState.FAILED) {
        w.update(1f / 60f); t += 1f / 60f; frames++
        stateHash(w, chain)
    }
    return "{\"n\":$n,\"frames\":$frames,\"t\":${java.lang.Float.floatToIntBits(t)},\"state\":${w.state.ordinal},\"stars\":${w.lastStars},\"coins\":${w.coinsCollected},\"chain\":\"${chain.hex()}\",\"eventHash\":\"${lis.ev.hex()}\"}"
}

// ---------------------------------------------------------------- noise / rng

fun genF(i: Int, mul: Int, mod: Int, div: Float, off: Float): Float = ((i * mul) % mod).toFloat() / div - off

fun noiseJson(): String {
    val sb = StringBuilder("{")
    val hh = H()
    for (x in -50..50 step 7) for (y in -40..40 step 9) for (seed in intArrayOf(0, 1, 7, 31, 104729, -5, 2147483647, -2147483648)) hh.f(Noise.hash(x, y, seed))
    for (i in 0 until 2000) hh.f(Noise.hash(i * 7919, -i * 104729, i * 31))
    sb.append("\"hash\":\"").append(hh.hex()).append('"')
    sb.append(",\"hashSamples\":[").append((0 until 8).joinToString(",") { java.lang.Float.floatToIntBits(Noise.hash(it * 3 - 7, it * it, 11)).toString() }).append("]")
    val vh = H()
    for (i in 0 until 4000) {
        val x = genF(i, 7919, 10007, 997f, 5f)
        val y = genF(i, 104729, 9973, 613f, 8f)
        for (period in intArrayOf(1, 2, 3, 8, 16)) vh.f(Noise.value(x, y, period, i % 13 - 6))
    }
    sb.append(",\"value\":\"").append(vh.hex()).append('"')
    val fh = H()
    for (i in 0 until 3000) {
        val u = genF(i, 31, 101, 101f, 0f)
        val v = genF(i, 7, 103, 103f, 0f)
        val bp = intArrayOf(2, 3, 4, 6, 8, 16, 32, 64)[i % 8]
        val oct = 1 + i % 6
        fh.f(Noise.fbm(u, v, bp, oct, i % 200, if (i % 3 == 0) 0.55f else 0.5f))
        fh.f(Noise.fbm(u * 0.25f, v, bp, oct, 77))
    }
    sb.append(",\"fbm\":\"").append(fh.hex()).append('"')
    val nh = H()
    for (i in 0 until 5000) nh.f(Noise.n1(genF(i, 7919, 10007, 37f, 130f), i % 5))
    sb.append(",\"n1\":\"").append(nh.hex()).append('"')
    val v3 = H()
    for (i in 0 until 3000) {
        val x = genF(i, 7919, 10007, 997f, 5f)
        val y = genF(i, 104729, 9973, 613f, 8f)
        val z = genF(i, 31, 1009, 211f, 2f)
        v3.f(Noise.value3(x, y, z, i % 17))
        v3.f(Noise.fbm3(x, y, z, 1 + i % 5, i % 60))
        v3.f(Noise.len(x, y, z))
    }
    sb.append(",\"value3\":\"").append(v3.hex()).append('"')
    // Rng sequences
    sb.append(",\"rng\":[")
    val seeds = longArrayOf(0L, 1L, -1L, 42L, 7919L + 104729L, 2999L * 7919L + 104729L, Long.MIN_VALUE, Long.MAX_VALUE, 99L, 31L * 7 + 7)
    for ((k, seed) in seeds.withIndex()) {
        if (k > 0) sb.append(',')
        val r = Rng(seed)
        val longs = (0 until 6).map { r.nextLong() }
        val nexts = (0 until 6).map { java.lang.Float.floatToIntBits(r.next()) }
        val rh = H()
        for (i in 0 until 500) {
            rh.f(r.range(-3f, 5f)); rh.i(r.int(7)); rh.i(r.int(1000)); rh.b(r.chance(0.3f)); rh.f(r.sign()); rh.f(r.next())
        }
        sb.append("{\"seed\":\"").append(seed).append("\",\"longs\":[").append(longs.joinToString(",") { "\"$it\"" })
            .append("],\"nexts\":[").append(nexts.joinToString(",")).append("],\"mix\":\"").append(rh.hex()).append("\"}")
    }
    sb.append("]}")
    return sb.toString()
}

fun main(args: Array<String>) {
    val outDir = File(args[0]); outDir.mkdirs()
    val t0 = System.currentTimeMillis()
    // levels
    val detailLevels = setOf(1, 2, 3, 5, 10, 11, 13, 17, 19, 23, 27, 32, 38, 39, 101, 777, 2999, 3000)
    File(outDir, "levels.json").bufferedWriter().use { w ->
        w.write("{\"maxLevel\":${LevelGenerator.MAX_LEVEL},\"levels\":[\n")
        for (n in 1..LevelGenerator.MAX_LEVEL) {
            w.write(levelJson(n, false)); w.write(if (n < LevelGenerator.MAX_LEVEL) ",\n" else "\n")
        }
        w.write("]}\n")
    }
    File(outDir, "levels_detail.json").bufferedWriter().use { w ->
        w.write("[\n"); w.write(detailLevels.sorted().joinToString(",\n") { levelJson(it, true) }); w.write("\n]\n")
    }
    // difficulty curve, all levels (cheap, exact)
    File(outDir, "difficulty.json").writeText("[" + (0..3001).joinToString(",") { java.lang.Float.floatToIntBits(LevelGenerator.difficulty(it)).toString() } + "]\n")
    val t1 = System.currentTimeMillis()
    // physics
    val autoLevels = intArrayOf(11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 32, 35, 38, 45, 60, 99, 150, 333, 1000, 2000, 2500, 3000)
    val traceLevels = intArrayOf(1, 2, 3, 5, 7, 9, 10, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 32, 35, 38, 40, 55, 101, 250, 777, 1500, 2999, 3000)
    File(outDir, "physics.json").bufferedWriter().use { w ->
        w.write("{\"traces\":[\n")
        val list = ArrayList<String>()
        for ((i, n) in traceLevels.withIndex()) list += trace(n, if (i % 3 == 1) 1.6f else if (i % 3 == 2) 0.6f else 1f, 4000)
        for (n in autoLevels) list += trace(n, 1f, 6000, 1)
        for (n in intArrayOf(7, 8, 10, 11, 50, 1200)) list += trace(n, 1f, 5000, 2)
        w.write(list.joinToString(",\n"))
        w.write("\n],\"noInput\":[\n")
        w.write((1..10).joinToString(",\n") { noInputTrace(it) })
        w.write("\n]}\n")
    }
    val t2 = System.currentTimeMillis()
    File(outDir, "noise.json").writeText(noiseJson() + "\n")
    val t3 = System.currentTimeMillis()
    println("levels ${t1 - t0} ms, physics ${t2 - t1} ms, noise ${t3 - t2} ms  java=${System.getProperty("java.version")} arch=${System.getProperty("os.arch")}")
}
