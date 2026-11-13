import Foundation
import simd

// Port of Kotlin `engine/Shaders.kt`: every GLSL ES 3.00 pass translated 1:1 to Metal Shading Language.
// The source is compiled at runtime (`MTLDevice.makeLibrary(source:)`, started at the splash) so the build
// needs no Metal toolchain. The `SIMPLE` variant of the lit pass (reflection pass) is a function constant.
//
// GL → Metal notes: matrices arrive already converted to Metal clip space (z in [0, w]); the shadow map
// lookup matrix flips v (Metal textures have v = 0 at the top); the planar reflection is sampled with a
// flipped v for the same reason. `smoothstep`/`mix` with reversed or out-of-range parameters use explicit
// formulas (Metal leaves those cases undefined, GLSL drivers evaluate the formula).

/// Uniform blocks shared with the shaders (layouts must match the MSL structs in `Shaders.source`).
struct LitU {
    var viewProj = simd_float4x4()
    var model = simd_float4x4()
    var shadowMat = simd_float4x4()
    var camPos = SIMD4<Float>()
    var sunDir = SIMD4<Float>()
    var sunColor = SIMD4<Float>()
    var skyColor = SIMD4<Float>()
    var groundColor = SIMD4<Float>()
    var fogColor = SIMD4<Float>()
    var tint = SIMD4<Float>()
    var horizon = SIMD4<Float>()
    var zenith = SIMD4<Float>()
    var waterColor = SIMD4<Float>()
    var metalTint = SIMD4<Float>()
    var uvOffset = SIMD2<Float>()
    var wind: Float = 0
    var flap: Float = 0
    var time: Float = 0
    var fogDensity: Float = 0
    var clipY: Float = 0
    var alphaTest: Float = 0
    var spec: Float = 0
    var gloss: Float = 0
    var emissive: Float = 0
    var bump: Float = 0
    var translucent: Float = 0
    var wet: Float = 0
    var shadowOn: Float = 0
    var shadowTexel: Float = 0
    var reflect: Float = 0
    var clearcoat: Float = 0
    var sheen: Float = 0
    var pad0: Float = 0
}

struct DepthU {
    var lightMat = simd_float4x4()
    var model = simd_float4x4()
    var time: Float = 0
    var wind: Float = 0
    var alphaTest: Float = 0
    var pad0: Float = 0
}

struct SkyU {
    var viewProj = simd_float4x4()
    var camPos = SIMD4<Float>()
    var horizon = SIMD4<Float>()
    var zenith = SIMD4<Float>()
    var sunDir = SIMD4<Float>()
    var sunColor = SIMD4<Float>()
    var fogColor = SIMD4<Float>()
    var flip: Float = 0
    var time: Float = 0
    var cloudAmount: Float = 0
    var fogDensity: Float = 0
}

struct WaterU {
    var viewProj = simd_float4x4()
    var shadowMat = simd_float4x4()
    var camPos = SIMD4<Float>()
    var sunDir = SIMD4<Float>()
    var sunColor = SIMD4<Float>()
    var horizon = SIMD4<Float>()
    var zenith = SIMD4<Float>()
    var waterColor = SIMD4<Float>()
    var waterDeep = SIMD4<Float>()
    var fogColor = SIMD4<Float>()
    var time: Float = 0
    var fogDensity: Float = 0
    var useReflection: Float = 0
    var shadowOn: Float = 0
    var shadowTexel: Float = 0
    var pad0: Float = 0
    var pad1: Float = 0
    var pad2: Float = 0
}

struct UnlitU {
    var viewProj = simd_float4x4()
    var model = simd_float4x4()
    var tint = SIMD4<Float>()
    var camPos = SIMD4<Float>()
    var fogColor = SIMD4<Float>()
    var uvOffset = SIMD2<Float>()
    var ring: Float = 0
    var foam: Float = 0
    var time: Float = 0
    var fogDensity: Float = 0
    var pad0: Float = 0
    var pad1: Float = 0
}

struct PointU {
    var viewProj = simd_float4x4()
    var viewportH: Float = 0
    var pad0: Float = 0
    var pad1: Float = 0
    var pad2: Float = 0
}

enum Shaders {
    static let source = """
#include <metal_stdlib>
using namespace metal;

constant bool SIMPLE [[function_constant(0)]];

struct LitU {
    float4x4 viewProj; float4x4 model; float4x4 shadowMat;
    float4 camPos; float4 sunDir; float4 sunColor; float4 skyColor; float4 groundColor; float4 fogColor;
    float4 tint; float4 horizon; float4 zenith; float4 waterColor; float4 metalTint;
    float2 uvOffset; float wind; float flap;
    float time; float fogDensity; float clipY; float alphaTest;
    float spec; float gloss; float emissive; float bump;
    float translucent; float wet; float shadowOn; float shadowTexel;
    float reflect; float clearcoat; float sheen; float pad0;
};
struct DepthU { float4x4 lightMat; float4x4 model; float time; float wind; float alphaTest; float pad0; };
struct SkyU {
    float4x4 viewProj; float4 camPos; float4 horizon; float4 zenith; float4 sunDir; float4 sunColor; float4 fogColor;
    float flip; float time; float cloudAmount; float fogDensity;
};
struct WaterU {
    float4x4 viewProj; float4x4 shadowMat;
    float4 camPos; float4 sunDir; float4 sunColor; float4 horizon; float4 zenith; float4 waterColor; float4 waterDeep; float4 fogColor;
    float time; float fogDensity; float useReflection; float shadowOn;
    float shadowTexel; float pad0; float pad1; float pad2;
};
struct UnlitU {
    float4x4 viewProj; float4x4 model; float4 tint; float4 camPos; float4 fogColor;
    float2 uvOffset; float ring; float foam;
    float time; float fogDensity; float pad0; float pad1;
};
struct PointU { float4x4 viewProj; float viewportH; float pad0; float pad1; float pad2; };

struct VIn {
    float3 pos [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 uv [[attribute(2)]];
    float4 color [[attribute(3)]];
};

// ---- COMMON: fog + filmic grade shared by every lit surface -------------------------------------
static inline float ss(float e0, float e1, float x) { float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
static inline float2 ss2(float2 e0, float2 e1, float2 x) { float2 t = clamp((x - e0) / (e1 - e0), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
static inline float3 applyFog(float3 col, float dist, float3 fogColor, float fogDensity) {
    float f = dist * fogDensity;
    return mix(fogColor, col, exp(-f * f));
}
static inline float3 shoulder(float3 c) {
    // linear up to the knee, then a soft roll-off so bright highlights never clip harshly
    float3 over = max(c - 0.78, 0.0);
    return min(c, float3(0.78)) + 0.22 * over / (over + 0.22);
}
static inline float3 grade(float3 c) {
    c = shoulder(c);
    float l = dot(c, float3(0.299, 0.587, 0.114));
    c = float3(l) + (c - float3(l)) * 1.12;
    c = mix(c, c * c * (3.0 - 2.0 * c), 0.18);
    return clamp(c, 0.0, 1.0);
}

// ---- SHADOW: sampler2DShadow -> depth2d + compare sampler (bilinear PCF), faded at the box edge ----
constexpr sampler shadowS(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
static inline float shadowAt(float4 sc, float shadowOn, depth2d<float> tex) {
    if (shadowOn < 0.5) return 1.0;
    float3 p = sc.xyz;
    if (p.x <= 0.002 || p.x >= 0.998 || p.y <= 0.002 || p.y >= 0.998 || p.z >= 1.0) return 1.0;
    float s = tex.sample_compare(shadowS, p.xy, p.z, level(0));
    // fade out at the edge of the shadow box
    float2 e = ss2(float2(0.0), float2(0.08), p.xy) * ss2(float2(0.0), float2(0.08), 1.0 - p.xy);
    return mix(1.0, s, e.x * e.y);
}

// ---- LIT ------------------------------------------------------------------------------------------
struct LitV {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float2 uv;
    float3 color;
    float4 shadow;
    float dist;
};

vertex LitV lit_vs(VIn in [[stage_in]], constant LitU& U [[buffer(1)]]) {
    float4 w = U.model * float4(in.pos, 1.0);
    float sway = (1.0 - in.color.a);
    if (sway > 0.0) {
        float ph = U.time * 1.4 + w.x * 0.11 + w.z * 0.07;
        w.x += sin(ph) * sway * U.wind;
        w.z += cos(ph * 0.83) * sway * U.wind * 0.7;
        w.y += sin(ph * 1.7) * sway * U.wind * 0.25 + sin(U.time * 9.0 + w.x) * sway * U.flap;
    }
    LitV o;
    o.world = w.xyz;
    o.normal = float3x3(U.model[0].xyz, U.model[1].xyz, U.model[2].xyz) * in.normal;
    o.uv = in.uv + U.uvOffset;
    o.color = in.color.rgb;
    o.shadow = U.shadowMat * float4(w.xyz + normalize(o.normal) * 0.05, 1.0);
    o.dist = length(U.camPos.xyz - w.xyz);
    o.position = U.viewProj * w;
    return o;
}

fragment float4 lit_fs(LitV in [[stage_in]], bool front [[front_facing]],
                       constant LitU& U [[buffer(1)]],
                       texture2d<float> uTex [[texture(0)]], sampler uTexS [[sampler(0)]],
                       depth2d<float> uShadow [[texture(2)]]) {
    if (U.clipY > 0.5 && in.world.y < 0.0) discard_fragment();
    float4 tex = uTex.sample(uTexS, in.uv);
    if (tex.a < U.alphaTest) discard_fragment();
    float3 n = normalize(in.normal);
    if (!front) n = -n;
    float dist = in.dist;
    float3 v = normalize(U.camPos.xyz - in.world);
    float sh = 1.0;
    if (!SIMPLE) {
        if (U.bump > 0.0) {
            // bump from albedo luminance using screen-space derivatives (no tangents needed)
            float h = dot(tex.rgb, float3(0.3, 0.5, 0.2)) * U.bump / (1.0 + dist * 0.06);
            float3 dpdx = dfdx(in.world);
            float3 dpdy = dfdy(in.world);
            float3 r1 = cross(dpdy, n);
            float3 r2 = cross(n, dpdx);
            float det = dot(dpdx, r1);
            float3 grad = sign(det) * (dfdx(h) * r1 + dfdy(h) * r2);
            n = normalize(abs(det) * n - grad);
        }
        sh = shadowAt(in.shadow, U.shadowOn, uShadow);
    }
    float3 sunDir = U.sunDir.xyz;
    float3 sunColor = U.sunColor.rgb;
    float ndl = dot(n, sunDir);
    float wrap = max((ndl + 0.3) / 1.3, 0.0);
    float diff = mix(max(ndl, 0.0), wrap, 0.3) * sh;
    float3 amb = mix(U.groundColor.rgb, U.skyColor.rgb, n.y * 0.5 + 0.5);
    // ambient is a little darker where the sun is blocked, so shadows read as soft and cool
    amb *= mix(0.82, 1.0, sh);
    float3 base = tex.rgb * in.color * U.tint.rgb;
    float3 h = normalize(v + sunDir);
    float spec = pow(max(dot(n, h), 0.0), U.gloss) * U.spec * max(ndl, 0.0) * sh;
    float bounce = clamp(1.0 - in.world.y * 0.18, 0.0, 1.0) * max(-n.y, 0.0) * 0.28;
    float3 col = base * (amb + sunColor * diff + float3(0.32, 0.46, 0.42) * bounce) + sunColor * spec;
    if (!SIMPLE) {
        if (U.translucent > 0.0) {
            float back = max(dot(-n, sunDir), 0.0) * max(dot(-v, sunDir) * 0.5 + 0.5, 0.0);
            col += base * sunColor * float3(0.9, 1.1, 0.5) * back * U.translucent * (0.4 + 0.6 * sh);
        }
        if (U.wet > 0.0) {
            // darker, greener wet band where posts and rocks meet the lagoon
            float wet = 1.0 - ss(0.05, 0.9, in.world.y);
            float algae = ss(0.0, 0.15, in.world.y) * (1.0 - ss(0.25, 0.55, in.world.y));
            col *= mix(1.0, 0.55, wet * U.wet);
            col = mix(col, col * float3(0.7, 1.1, 0.6), algae * U.wet * 0.8);
            col += sunColor * pow(max(dot(n, h), 0.0), 60.0) * wet * U.wet * 0.25 * sh;
        }
        col += base * U.emissive;
        return float4(grade(applyFog(col, dist, U.fogColor.rgb, U.fogDensity)), U.tint.a);
    } else {
        col += base * U.emissive;
        // reflections are graded once, by the water shader
        return float4(applyFog(col, dist, U.fogColor.rgb, U.fogDensity), U.tint.a);
    }
}

// ---- BALL -----------------------------------------------------------------------------------------
static float3 env(float3 r, float rough, constant LitU& U) {
    float soft = mix(0.04, 0.5, rough);
    float3 sky = mix(U.horizon.rgb, U.zenith.rgb, ss(0.0, 0.65, r.y));
    // warm deck right below the ball, lagoon further out
    float3 deck = float3(0.62, 0.55, 0.40);
    float3 below = mix(mix(U.waterColor.rgb, U.horizon.rgb, 0.25), deck, ss(-0.25, -0.75, r.y));
    float3 c = mix(below, sky, ss(-soft, soft * 0.5, r.y));
    float sd = max(dot(r, U.sunDir.xyz), 0.0);
    c += U.sunColor.rgb * (pow(sd, mix(900.0, 30.0, rough)) * mix(5.0, 0.8, rough));
    return c;
}

fragment float4 ball_fs(LitV in [[stage_in]], constant LitU& U [[buffer(1)]],
                        texture2d<float> uTex [[texture(0)]], sampler uTexS [[sampler(0)]],
                        texture2d<float> uNormalMap [[texture(1)]], sampler uNormS [[sampler(1)]],
                        depth2d<float> uShadow [[texture(2)]]) {
    if (U.clipY > 0.5 && in.world.y < 0.0) discard_fragment();
    float4 tex = uTex.sample(uTexS, in.uv);
    float4 nm = uNormalMap.sample(uNormS, in.uv);
    float3x3 m3 = float3x3(U.model[0].xyz, U.model[1].xyz, U.model[2].xyz);
    float3 n = normalize(m3 * (nm.xyz * 2.0 - 1.0));
    float3 ng = normalize(in.normal);
    float glossMask = nm.a;
    float3 vv = U.camPos.xyz - in.world;
    float dist = length(vv);
    float3 v = vv / dist;
    float3 sunDir = U.sunDir.xyz;
    float3 sunColor = U.sunColor.rgb;
    float sh = shadowAt(in.shadow, U.shadowOn, uShadow);
    float ndl = max(dot(n, sunDir), 0.0);
    float ndv = max(dot(n, v), 0.0);
    float3 amb = mix(U.groundColor.rgb * 1.1, U.skyColor.rgb, n.y * 0.5 + 0.5);
    // soft contact occlusion on the underside
    float ao = mix(0.55, 1.0, ss(-0.9, 0.1, ng.y));
    float3 base = tex.rgb;
    float rough = clamp(1.0 - log2(max(U.gloss, 2.0)) / 9.0, 0.0, 1.0);
    float3 col = base * (amb * ao + sunColor * ndl * sh) * (1.0 - U.reflect * 0.85);
    float3 r = reflect(-v, n);
    float fres = pow(1.0 - ndv, 5.0);
    float3 F = mix(float3(U.reflect) * U.metalTint.rgb, float3(1.0), fres * 0.6 * glossMask);
    col += env(r, rough, U) * F * (0.35 + 0.65 * glossMask) * mix(1.0, ao, 0.5);
    float3 h = normalize(v + sunDir);
    float nh = max(dot(n, h), 0.0);
    col += sunColor * U.metalTint.rgb * pow(nh, U.gloss) * U.spec * glossMask * sh * (0.4 + ndl);
    if (U.clearcoat > 0.0) {
        // glassy top coat uses the smooth geometric normal
        float3 rc = reflect(-v, ng);
        float fc = 0.04 + 0.96 * pow(1.0 - max(dot(ng, v), 0.0), 5.0);
        col += env(rc, 0.0, U) * fc * U.clearcoat * 0.6;
        col += sunColor * pow(max(dot(ng, h), 0.0), 600.0) * U.clearcoat * 2.5 * sh;
    }
    float rim = pow(1.0 - ndv, 3.0);
    col += U.skyColor.rgb * rim * (0.14 + U.sheen * 0.45) * ao;
    col += sunColor * base * U.sheen * pow(1.0 - ndv, 2.0) * ndl * 0.35;
    float pulse = 0.85 + 0.15 * sin(U.time * 3.0);
    col += base * (1.0 - tex.a) * U.emissive * pulse;
    return float4(grade(applyFog(col, dist, U.fogColor.rgb, U.fogDensity)), 1.0);
}

// ---- DEPTH (shadow map) -----------------------------------------------------------------------------
struct DepthV { float4 position [[position]]; float2 uv; };

vertex DepthV depth_vs(VIn in [[stage_in]], constant DepthU& U [[buffer(1)]]) {
    float4 w = U.model * float4(in.pos, 1.0);
    float sway = (1.0 - in.color.a) * U.wind;
    if (sway > 0.0) {
        float ph = U.time * 1.4 + w.x * 0.11 + w.z * 0.07;
        w.x += sin(ph) * sway;
        w.z += cos(ph * 0.83) * sway * 0.7;
    }
    DepthV o;
    o.uv = in.uv;
    o.position = U.lightMat * w;
    return o;
}

fragment void depth_fs(DepthV in [[stage_in]], constant DepthU& U [[buffer(1)]],
                       texture2d<float> uTex [[texture(0)]], sampler uTexS [[sampler(0)]]) {
    if (U.alphaTest > 0.0 && uTex.sample(uTexS, in.uv).a < U.alphaTest) discard_fragment();
}

// ---- SKY --------------------------------------------------------------------------------------------
struct SkyV { float4 position [[position]]; float3 dir; };

vertex SkyV sky_vs(VIn in [[stage_in]], constant SkyU& U [[buffer(1)]]) {
    SkyV o;
    o.dir = in.pos;
    float4 p = U.viewProj * float4(in.pos * 500.0 + U.camPos.xyz, 1.0);
    o.position = float4(p.x, p.y, p.w, p.w);
    return o;
}

fragment float4 sky_fs(SkyV in [[stage_in]], constant SkyU& U [[buffer(1)]],
                       texture2d<float> uClouds [[texture(0)]], sampler uCloudS [[sampler(0)]]) {
    float3 d = normalize(in.dir);
    d.y *= U.flip;
    float y = max(d.y, 0.0);
    float3 col = mix(U.horizon.rgb, U.zenith.rgb, pow(y, 0.5));
    // brighter haze band hugging the horizon
    col = mix(col, U.horizon.rgb * 1.06, (1.0 - ss(0.0, 0.08, y)) * 0.6);
    float sd = max(dot(d, U.sunDir.xyz), 0.0);
    col += U.sunColor.rgb * (pow(sd, 5.0) * 0.20 + pow(sd, 48.0) * 0.45 + pow(sd, 400.0) * 0.8);
    col += float3(1.0, 0.98, 0.9) * ss(0.9975, 0.9988, sd) * 1.6;
    // clouds are sampled outside the branch so the quad derivatives stay valid at the horizon
    float2 base = d.xz / max(d.y + 0.16, 0.16);
    float4 c1 = uClouds.sample(uCloudS, base * 0.20 + float2(U.time * 0.004, U.time * 0.0015));
    float4 c2 = uClouds.sample(uCloudS, base * 0.47 + float2(-U.time * 0.006, U.time * 0.003) + 0.37);
    if (d.y > 0.0) {
        float a = clamp(c1.a + c2.a * 0.55 - c1.a * c2.a * 0.4, 0.0, 1.0);
        a *= ss(0.0, 0.22, d.y) * U.cloudAmount;
        float lit = clamp(c1.r * 0.7 + c2.r * 0.3, 0.0, 1.0);
        float3 cloudCol = mix(U.horizon.rgb * 0.92 + float3(0.03, 0.04, 0.06), float3(1.02), lit);
        cloudCol += U.sunColor.rgb * pow(sd, 6.0) * 0.55;
        // silver lining when clouds pass the sun
        cloudCol += U.sunColor.rgb * pow(sd, 60.0) * (1.0 - c1.a) * 1.2;
        col = mix(col, cloudCol, a);
    }
    return float4(grade(col), 1.0);
}

// ---- WATER ------------------------------------------------------------------------------------------
struct WaterV { float4 position [[position]]; float3 world; float4 clip; float4 shadow; };

vertex WaterV water_vs(VIn in [[stage_in]], constant WaterU& U [[buffer(1)]]) {
    WaterV o;
    float3 w = float3(in.pos.x + U.camPos.x, 0.0, in.pos.z + U.camPos.z);
    o.world = w;
    o.clip = U.viewProj * float4(w, 1.0);
    o.shadow = U.shadowMat * float4(w, 1.0);
    o.position = o.clip;
    return o;
}

constexpr sampler reflS(coord::normalized, filter::linear, address::clamp_to_edge);

fragment float4 water_fs(WaterV in [[stage_in]], constant WaterU& U [[buffer(1)]],
                         texture2d<float> uNormals [[texture(0)]], sampler uNormS [[sampler(0)]],
                         texture2d<float> uReflection [[texture(1)]],
                         depth2d<float> uShadow [[texture(2)]]) {
    float3 vv = U.camPos.xyz - in.world;
    float dist = length(vv);
    float3 v = vv / dist;
    float3 sunDir = U.sunDir.xyz;
    float3 sunColor = U.sunColor.rgb;
    float2 uv1 = in.world.xz * 0.045 + float2(U.time * 0.018, U.time * 0.011);
    float2 uv2 = in.world.xz * 0.13 + float2(-U.time * 0.024, U.time * 0.018);
    float3 n1 = uNormals.sample(uNormS, uv1).xyz * 2.0 - 1.0;
    float3 n2 = uNormals.sample(uNormS, uv2).xyz * 2.0 - 1.0;
    float detail = 1.0 / (1.0 + dist * 0.025);
    float3 n3 = n2;
    float3 nt = n1 + n2 * 0.75;
    float3 n = normalize(float3(nt.x, 2.3, nt.y));
    float sh = shadowAt(in.shadow, U.shadowOn, uShadow);
    float fres = 0.26 + 0.74 * pow(1.0 - max(dot(v, n), 0.0), 3.0);
    float3 r = reflect(-v, n);
    float3 refl;
    if (U.useReflection > 0.5) {
        float2 suv = in.clip.xy / in.clip.w * 0.5 + 0.5;
        suv += n.xz * (0.04 / (1.0 + dist * 0.02));
        suv = clamp(suv, 0.002, 0.998);
        refl = uReflection.sample(reflS, float2(suv.x, 1.0 - suv.y)).rgb;
    } else {
        refl = mix(U.horizon.rgb, U.zenith.rgb, ss(0.0, 0.6, r.y));
    }
    float3 water = mix(U.waterDeep.rgb, U.waterColor.rgb, 0.55 + 0.45 * (n1.x * 0.5 + 0.5));
    // a touch of light scattering in the wave crests
    water += sunColor * float3(0.05, 0.12, 0.10) * max(nt.x + nt.y, 0.0);
    water *= mix(0.62, 1.0, sh);
    float3 col = mix(water, refl * mix(0.8, 1.0, sh), clamp(fres, 0.0, 0.9));
    float sp = pow(max(dot(r, sunDir), 0.0), 420.0);
    col += sunColor * sp * 2.6 * sh;
    col += sunColor * pow(max(dot(r, sunDir), 0.0), 40.0) * 0.12 * sh;
    // glitter: sparse sharp sparkles from the fine normal layer
    float glit = pow(max(dot(reflect(-v, normalize(float3(n3.x, 1.0, n3.y))), sunDir), 0.0), 900.0);
    col += sunColor * glit * 3.0 * detail * sh;
    return float4(grade(applyFog(col, dist * 0.8, U.fogColor.rgb, U.fogDensity)), 1.0);
}

// ---- UNLIT (foam, contact shadow, ripples, trail) --------------------------------------------------
struct UnlitV { float4 position [[position]]; float3 world; float2 uv; float4 color; };

vertex UnlitV unlit_vs(VIn in [[stage_in]], constant UnlitU& U [[buffer(1)]]) {
    UnlitV o;
    float4 w = U.model * float4(in.pos, 1.0);
    o.world = w.xyz;
    o.uv = in.uv + U.uvOffset;
    o.color = in.color;
    o.position = U.viewProj * w;
    return o;
}

fragment float4 unlit_fs(UnlitV in [[stage_in]], constant UnlitU& U [[buffer(1)]],
                         texture2d<float> uTex [[texture(0)]], sampler uTexS [[sampler(0)]]) {
    float4 c = in.color * U.tint;
    if (U.ring > 0.0) {
        float d = length(in.uv - 0.5) * 2.0;
        float ring = ss(U.ring - 0.12, U.ring, d) * (1.0 - ss(U.ring, U.ring + 0.05, d));
        c.a *= ring;
    } else {
        c *= uTex.sample(uTexS, in.uv);
    }
    if (U.foam > 0.0) {
        float ph = U.time * 1.6 + in.world.x * 0.9 + in.world.z * 0.6;
        c.a *= 0.55 + 0.45 * sin(ph);
    }
    float dist = length(U.camPos.xyz - in.world);
    return float4(applyFog(c.rgb, dist, U.fogColor.rgb, U.fogDensity), c.a);
}

// ---- POINT sprites ----------------------------------------------------------------------------------
struct PIn {
    float3 pos [[attribute(0)]];
    float4 color [[attribute(1)]];
    float size [[attribute(2)]];
};
struct PV { float4 position [[position]]; float pointSize [[point_size]]; float4 color; };

vertex PV point_vs(PIn in [[stage_in]], constant PointU& U [[buffer(1)]]) {
    PV o;
    float4 p = U.viewProj * float4(in.pos, 1.0);
    o.position = p;
    o.pointSize = clamp(in.size * U.viewportH * 0.9 / max(p.w, 0.1), 1.0, 96.0);
    o.color = in.color;
    return o;
}

fragment float4 point_fs(PV in [[stage_in]], float2 pc [[point_coord]]) {
    float d = length(pc - 0.5) * 2.0;
    float a = 1.0 - ss(0.35, 1.0, d);
    return float4(in.color.rgb, in.color.a * a);
}
"""
}
