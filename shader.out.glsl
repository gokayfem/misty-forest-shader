// ethereal-forest-cat-approach: the forest scene.
// The magical forest of reference B's first frame, still camera, with its lights glowing. No cat: the scope was
// changed to the forest alone. Single pass, no textures. Written against the shader-skills library.
//
// All layout constants are in REFERENCE PIXELS: origin top-left, x right, y down, 1024 x 640. SPEC.md has the
// specification, OBJECTS.md the per-object checklist, WORKFLOW.md the component process.
//
// REFERENCE: one fixed composition, B f01 (ref/f01.png; f02-f12 are copies of it). The cat's box in that frame
//   (x 440-532, y 340-446) was never seen empty: what is painted there is an inferred continuation.
// LAYERS, back to front (one module each in scene/, assembled by scene/env.glsl): distant forest, far mist and
//   light shafts, trees, roots, path, near mist veil, moss, ferns, mushrooms, near leaves, lights and spores.
// MOTION: geometry and camera never move. Only existing light sources animate: mushrooms breathe, small warm
//   lights and spores twinkle and drift a little, with local light spill. Everything repeats over LOOP.
// HOUSE STYLE: no camera shake, no line boil, no envelope flicker: the reference is a locked, calm shot.

#define GIF_STEPPED 0     // 1 = hold each export frame time, 0 = continuous motion
#define FREEZE_TIME -1.0  // >= 0 freezes the loop at that time in seconds
#define LIGHTMAP 1        // 0 = no painted light map (tools/refit.py renders with this off to fit it)
#define GLOW 1.0          // strength of the light animation: 0 = lights hold their static state
#define MIST 1.0          // strength of the moving mist: 0 = the atmosphere holds still
#define SOLO 0            // one component alone over soloBg(): 1 distant, 2 mist + shafts, 3 trees, 4 roots, 5 path,
                          // 6 moss, 7 ferns, 8 near leaves, 9 mushrooms, 10 lights + spores; 0 = assembled
#define DIAG 0            // 1 = diagnostic lighting: no light map, no mist
#define SOLO_KEY 0        // 1 = solo background is pure magenta, no dither or roll-off (objcmp.py builds masks from it)

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// 4D integer hash, four decorrelated outputs (0 BigCrush failures in the JCGT study).
uvec4 pcg4d(uvec4 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    v ^= v >> 16u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
// Random vec4 in [0,1)^4 for an integer-valued 4D input.
vec4 hash44(vec4 p) { return uintToUnit(pcg4d(uvec4(ivec4(floor(p))))); }
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}

// ---- shader-skills library: sdf3d ----
// Unsigned distance to a 3D quadratic Bezier curve A-B-C; subtract a radius for a tube. Solves the closest-point cubic analytically. Falls back to a segment when the curve is straight.
float sdQuadraticBezier(vec3 pos, vec3 A, vec3 B, vec3 C) {
    vec3 a = B - A;
    vec3 b = A - 2.0 * B + C;
    vec3 c = a * 2.0;
    vec3 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) {
        vec3 pa = pos - A, ca = C - A;
        return length(pa - ca * clamp(dot(pa, ca) / dot(ca, ca), 0.0, 1.0));
    }
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: sdf2d ----
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}
// Unsigned distance to a quadratic Bezier curve A-B-C. Solves the closest-point cubic analytically. Falls back to a segment when the curve degenerates to a line. Float error in the cubic solve is about 1e-4.
float sdQuadraticBezier(vec2 pos, vec2 A, vec2 B, vec2 C) {
    vec2 a = B - A;
    vec2 b = A - 2.0 * B + C;
    vec2 c = a * 2.0;
    vec2 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) return sdSegment(pos, A, C);
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const int NF = 12;             // export frames per loop
const float DT = 0.5;          // seconds per export frame
const float LOOP = float(NF) * DT;
const float REF = 640.0;       // reference height
const float REFW = 1024.0;     // reference width

// ---- helpers available to every module -----------------------------------------------------------------------
vec3 rgb(float r, float g, float b) { return srgbToLinear(vec3(r, g, b) / 255.0); }
float ramp(float a, float b, float x) { return clamp((x - a) / (b - a), 0.0, 1.0); }
float sq(float x) { return x * x; }

float profile4(float x, vec2 a, vec2 b, vec2 c, vec2 d) {
    if (x < a.x || x > d.x) return 1e4;
    if (x < b.x) return mix(a.y, b.y, ramp(a.x, b.x, x));
    if (x < c.x) return mix(b.y, c.y, ramp(b.x, c.x, x));
    return mix(c.y, d.y, ramp(c.x, d.x, x));
}

float polyline(vec2 p, vec2 a, vec2 b, vec2 c, vec2 d, vec2 e, vec2 f, int n) {
    float r = sdSegment(p, a, b);
    if (n > 2) r = min(r, sdSegment(p, b, c));
    if (n > 3) r = min(r, sdSegment(p, c, d));
    if (n > 4) r = min(r, sdSegment(p, d, e));
    if (n > 5) r = min(r, sdSegment(p, e, f));
    return r;
}

// ---- glow clock ----------------------------------------------------------------------------------------------
// gT is the loop time in seconds, set once in mainImage. Light sources read it through these two functions only,
// so every animation repeats exactly over LOOP and nothing strobes.
float gT = 0.0;

// Smooth 0..1 breathing with its own phase. `cycles` must be a whole number of cycles per loop.
float glowPulse(float seed, float cycles) {
    return 0.5 + 0.5 * sin(6.2831853 * (cycles * gT / LOOP + hash11(seed)));
}

// Gain around 1 for a light source: 1 at gT = 0 whatever the phase (the light map is fitted at gT = 0), then
// breathing by up to about +-2 * amp. `cycles` must be a whole number.
float glowGain(float seed, float cycles, float amp) {
    float ph = 6.2831853 * hash11(seed);
    return 1.0 + GLOW * amp * (sin(6.2831853 * cycles * gT / LOOP + ph) - sin(ph));
}

// ---- moving atmosphere: seamlessly looping drift ------------------------------------------------------------------
// flowNoise is a noise field that DRIFTS with velocity `vel` (noise units per second) and loops exactly over LOOP,
// without ever resetting visibly and without repeating in space. Two copies of the field run half a loop apart;
// each is faded to zero weight (and zero weight slope) at the instant it jumps back, so the value and its rate of
// change are continuous at every time, including the loop boundary. Normalised so contrast stays even.
// q: position already divided by the feature size. Signed, about -0.7..0.7 like fbm.
float flowNoise(vec2 q, vec2 vel, float seed, int oct) {
    float ph = MIST > 0.0 ? gT / LOOP : 0.0;                      // MIST 0: one fixed field, nothing cross-fades
    float a = fract(ph), b = fract(ph + 0.5);
    float wa = 0.5 - 0.5 * cos(6.2831853 * a), wb = 1.0 - wa;
    vec2 d = vel * LOOP * MIST;
    float na = fbm(q - d * (a - 0.5) + seed * 17.0, oct);
    float nb = fbm(q - d * (b - 0.5) + seed * 17.0 + 31.7, oct);
    return (wa * na + wb * nb) / sqrt(wa * wa + wb * wb);
}

// A slow periodic swirl offset (noise units) for curling a field in place: whole cycles per loop, own phase.
vec2 flowCurl(vec2 q, float seed, float amp) {
    float t = 6.2831853 * gT / LOOP;
    vec2 h = hash22(vec2(seed, seed * 1.7)) * 6.2831853;
    return MIST * amp * vec2(sin(t + h.x + q.y * 1.7), cos(t + h.y + q.x * 1.3));
}

// ---- one atmosphere for every module ----------------------------------------------------------------------------
// depth: 0 = at the camera, 1 = the far backdrop. Every layer goes through this exactly once, so distant things
// lose contrast and drift toward the same blue-violet air, smoothly with distance. Colour probed from B's far mist.
const vec3 ATMO_COL = vec3(0.162, 0.262, 0.434);                 // linear; about rgb(112, 140, 176)
vec3 atmoHaze(vec3 col, float depth) {
    return mix(col, ATMO_COL, 0.92 * (1.0 - exp(-2.2 * clamp(depth, 0.0, 1.0))));
}

// ---- painted light map (generated by tools/refit.py from B f01) ----------------------------------------------
// Generated by tools/fitmap.py from frame 1. 40 x 25 linear-RGB gains over x 0..1024, y 0..640.
const vec3 LM[1000] = vec3[1000](
    vec3(1.00, 0.88, 0.86), vec3(0.66, 0.56, 0.50), vec3(0.98, 0.75, 0.56), vec3(1.36, 1.08, 0.95), vec3(1.10, 0.98, 1.01), vec3(0.70, 0.62, 0.55), vec3(0.95, 0.78, 0.55), vec3(1.21, 1.41, 1.61), vec3(1.41, 2.04, 2.50), vec3(1.01, 1.33, 1.70), vec3(0.91, 1.07, 1.20), vec3(0.80, 1.04, 1.25), vec3(0.78, 1.07, 1.27), vec3(0.65, 0.72, 0.73), vec3(0.95, 0.74, 0.69), vec3(1.52, 1.24, 1.32), vec3(1.28, 1.17, 1.22), vec3(1.22, 1.13, 1.09), vec3(1.01, 0.99, 0.99), vec3(0.82, 0.80, 0.79), vec3(0.75, 0.74, 0.72), vec3(0.73, 0.74, 0.68), vec3(0.74, 0.76, 0.72), vec3(0.87, 0.82, 0.71), vec3(0.96, 0.98, 0.82), vec3(0.86, 1.08, 0.95), vec3(0.79, 1.01, 0.89), vec3(1.04, 1.11, 0.95), vec3(1.04, 0.98, 0.86), vec3(1.27, 1.05, 0.88), vec3(1.86, 1.51, 1.28), vec3(2.32, 1.79, 1.57), vec3(1.91, 1.41, 1.30), vec3(1.81, 1.49, 1.49), vec3(1.94, 1.78, 1.88), vec3(1.19, 1.23, 1.33), vec3(0.78, 0.85, 0.88), vec3(0.91, 1.04, 1.08), vec3(1.03, 1.18, 1.27), vec3(1.20, 1.33, 1.48),
    vec3(0.96, 0.81, 0.76), vec3(0.46, 0.38, 0.35), vec3(1.13, 0.81, 0.51), vec3(1.62, 1.19, 0.84), vec3(1.11, 0.91, 0.79), vec3(0.63, 0.56, 0.52), vec3(1.35, 1.05, 0.67), vec3(1.36, 1.60, 1.79), vec3(1.32, 1.94, 2.16), vec3(0.87, 0.97, 0.97), vec3(1.00, 0.94, 0.81), vec3(0.77, 0.86, 0.92), vec3(1.14, 1.47, 1.61), vec3(0.72, 0.81, 0.83), vec3(0.89, 0.69, 0.58), vec3(1.20, 1.07, 1.07), vec3(1.08, 1.09, 1.12), vec3(1.63, 1.45, 1.42), vec3(1.11, 1.08, 1.10), vec3(0.79, 0.77, 0.75), vec3(0.77, 0.76, 0.74), vec3(0.82, 0.81, 0.74), vec3(0.82, 0.86, 0.84), vec3(0.75, 0.71, 0.61), vec3(0.85, 0.87, 0.70), vec3(1.17, 1.47, 1.24), vec3(1.13, 1.45, 1.19), vec3(1.57, 1.74, 1.39), vec3(1.35, 1.30, 1.07), vec3(1.27, 1.06, 0.90), vec3(1.60, 1.35, 1.17), vec3(2.50, 1.96, 1.63), vec3(2.50, 1.77, 1.57), vec3(2.07, 1.63, 1.63), vec3(2.09, 1.90, 2.01), vec3(1.22, 1.21, 1.21), vec3(1.01, 1.04, 1.02), vec3(1.16, 1.29, 1.33), vec3(1.16, 1.30, 1.39), vec3(1.34, 1.48, 1.67),
    vec3(0.88, 0.78, 0.80), vec3(0.48, 0.41, 0.38), vec3(0.67, 0.51, 0.36), vec3(1.33, 0.98, 0.53), vec3(0.97, 0.77, 0.51), vec3(0.63, 0.61, 0.63), vec3(0.99, 0.86, 0.65), vec3(1.34, 1.74, 2.22), vec3(1.27, 1.66, 1.65), vec3(1.01, 1.14, 1.03), vec3(0.92, 1.05, 0.96), vec3(0.89, 1.05, 1.00), vec3(1.11, 1.35, 1.42), vec3(0.77, 0.92, 0.94), vec3(0.72, 0.71, 0.66), vec3(0.70, 0.74, 0.73), vec3(0.80, 0.96, 1.10), vec3(1.67, 1.60, 1.57), vec3(1.23, 1.23, 1.23), vec3(0.76, 0.82, 0.84), vec3(0.74, 0.74, 0.73), vec3(0.81, 0.83, 0.80), vec3(0.75, 0.80, 0.75), vec3(0.72, 0.69, 0.57), vec3(0.93, 1.00, 0.80), vec3(1.16, 1.38, 1.07), vec3(1.45, 1.68, 1.26), vec3(1.51, 1.61, 1.30), vec3(1.73, 1.81, 1.54), vec3(1.61, 1.48, 1.35), vec3(2.02, 1.64, 1.54), vec3(2.50, 2.50, 2.31), vec3(2.42, 1.83, 1.69), vec3(1.83, 1.51, 1.59), vec3(1.26, 1.26, 1.35), vec3(1.82, 1.76, 1.77), vec3(1.72, 1.75, 1.83), vec3(1.43, 1.55, 1.62), vec3(2.07, 2.09, 2.19), vec3(2.50, 2.50, 2.50),
    vec3(1.46, 1.30, 1.16), vec3(2.50, 2.50, 2.50), vec3(1.79, 1.86, 2.30), vec3(1.39, 1.48, 2.01), vec3(1.57, 1.64, 2.13), vec3(1.12, 1.28, 1.91), vec3(1.22, 1.61, 2.50), vec3(1.38, 1.68, 1.73), vec3(1.03, 1.42, 1.33), vec3(0.92, 1.37, 1.31), vec3(0.76, 0.92, 0.82), vec3(0.85, 1.04, 0.88), vec3(1.00, 1.25, 1.25), vec3(1.24, 1.58, 1.60), vec3(0.88, 0.97, 0.88), vec3(0.85, 0.89, 0.86), vec3(0.77, 0.96, 1.16), vec3(0.95, 1.22, 1.45), vec3(0.82, 1.01, 1.13), vec3(0.82, 0.90, 0.95), vec3(0.85, 0.86, 0.84), vec3(0.74, 0.76, 0.67), vec3(0.61, 0.61, 0.51), vec3(0.71, 0.73, 0.61), vec3(0.78, 0.83, 0.71), vec3(0.75, 0.86, 0.73), vec3(0.73, 0.88, 0.77), vec3(1.11, 1.19, 0.97), vec3(1.71, 1.86, 1.50), vec3(1.85, 1.91, 1.78), vec3(2.08, 2.00, 2.06), vec3(2.50, 2.40, 2.39), vec3(1.97, 1.77, 1.85), vec3(0.97, 1.04, 1.10), vec3(1.26, 1.25, 1.33), vec3(1.45, 1.58, 1.86), vec3(1.27, 1.35, 1.44), vec3(1.86, 1.83, 1.65), vec3(1.76, 1.67, 1.56), vec3(1.37, 1.40, 1.41),
    vec3(2.50, 2.50, 2.50), vec3(1.83, 1.94, 2.50), vec3(1.21, 1.29, 2.00), vec3(1.59, 1.68, 2.23), vec3(1.99, 2.08, 2.50), vec3(1.78, 2.00, 2.50), vec3(1.32, 1.82, 2.50), vec3(1.05, 1.37, 1.44), vec3(0.74, 1.05, 0.99), vec3(0.62, 0.91, 0.82), vec3(0.65, 0.77, 0.69), vec3(0.73, 0.87, 0.79), vec3(0.93, 1.15, 1.12), vec3(1.84, 2.16, 2.03), vec3(1.13, 1.25, 1.03), vec3(1.17, 1.13, 1.03), vec3(1.02, 1.18, 1.29), vec3(1.18, 1.35, 1.50), vec3(1.13, 1.22, 1.28), vec3(1.08, 1.06, 1.01), vec3(0.74, 0.75, 0.66), vec3(0.63, 0.66, 0.57), vec3(0.84, 0.90, 0.80), vec3(1.09, 1.11, 1.07), vec3(1.00, 1.06, 0.96), vec3(0.98, 1.13, 0.93), vec3(1.02, 1.20, 0.99), vec3(1.34, 1.51, 1.19), vec3(1.46, 1.71, 1.47), vec3(1.89, 1.97, 1.93), vec3(1.85, 1.82, 2.04), vec3(2.50, 2.50, 2.50), vec3(2.40, 2.21, 2.35), vec3(1.08, 1.13, 1.17), vec3(1.09, 1.03, 1.05), vec3(0.78, 0.72, 0.66), vec3(1.41, 1.38, 1.20), vec3(2.49, 2.23, 1.75), vec3(1.95, 1.82, 1.66), vec3(2.25, 2.32, 2.45),
    vec3(0.96, 1.02, 1.50), vec3(0.61, 0.63, 0.92), vec3(0.99, 0.97, 1.02), vec3(1.49, 1.47, 1.51), vec3(2.05, 2.08, 2.40), vec3(2.20, 2.25, 2.50), vec3(1.37, 1.41, 1.23), vec3(0.88, 1.03, 0.96), vec3(0.62, 0.68, 0.64), vec3(0.47, 0.53, 0.47), vec3(0.41, 0.46, 0.40), vec3(0.47, 0.56, 0.50), vec3(0.84, 1.11, 0.99), vec3(1.63, 1.89, 1.63), vec3(1.47, 1.64, 1.31), vec3(1.17, 1.25, 1.21), vec3(1.32, 1.49, 1.63), vec3(1.57, 1.70, 1.82), vec3(1.15, 1.25, 1.34), vec3(1.00, 1.00, 0.99), vec3(0.74, 0.75, 0.69), vec3(0.57, 0.59, 0.55), vec3(1.01, 1.07, 0.98), vec3(1.37, 1.45, 1.35), vec3(1.63, 1.76, 1.55), vec3(1.43, 1.42, 1.15), vec3(0.98, 1.15, 0.97), vec3(1.04, 1.34, 1.16), vec3(1.15, 1.48, 1.40), vec3(1.30, 1.54, 1.51), vec3(1.51, 1.55, 1.65), vec3(1.64, 1.71, 1.72), vec3(1.96, 1.97, 1.95), vec3(1.58, 1.69, 1.90), vec3(1.19, 1.08, 1.00), vec3(0.61, 0.60, 0.49), vec3(0.84, 0.83, 0.68), vec3(1.43, 1.35, 1.20), vec3(1.73, 1.86, 1.95), vec3(1.69, 2.15, 2.50),
    vec3(0.67, 0.64, 0.73), vec3(1.13, 1.13, 1.25), vec3(2.24, 2.16, 2.00), vec3(2.07, 2.05, 2.09), vec3(1.56, 1.76, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.83, 1.73, 1.35), vec3(0.67, 0.74, 0.63), vec3(0.59, 0.62, 0.55), vec3(0.74, 0.77, 0.65), vec3(0.67, 0.68, 0.59), vec3(0.80, 0.87, 0.73), vec3(0.95, 1.08, 0.97), vec3(1.38, 1.65, 1.50), vec3(1.30, 1.53, 1.39), vec3(1.33, 1.42, 1.46), vec3(1.41, 1.50, 1.54), vec3(1.35, 1.43, 1.53), vec3(1.16, 1.38, 1.62), vec3(1.36, 1.46, 1.62), vec3(1.06, 1.02, 1.09), vec3(0.76, 0.76, 0.76), vec3(0.85, 0.88, 0.88), vec3(1.05, 1.18, 1.11), vec3(1.57, 1.70, 1.54), vec3(1.19, 1.36, 1.20), vec3(0.86, 1.03, 0.92), vec3(0.82, 1.03, 0.94), vec3(0.76, 0.94, 0.88), vec3(0.74, 0.90, 0.83), vec3(1.31, 1.33, 1.25), vec3(1.39, 1.43, 1.37), vec3(1.29, 1.37, 1.39), vec3(1.49, 1.70, 1.96), vec3(2.28, 1.81, 1.54), vec3(1.12, 0.90, 0.70), vec3(0.59, 0.63, 0.56), vec3(0.77, 0.81, 0.73), vec3(1.37, 1.50, 1.68), vec3(0.71, 0.78, 1.02),
    vec3(0.88, 0.77, 0.70), vec3(1.33, 1.14, 0.90), vec3(1.87, 1.66, 1.37), vec3(2.12, 2.16, 2.07), vec3(2.45, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.97, 1.92, 1.62), vec3(0.76, 0.77, 0.60), vec3(0.93, 0.93, 0.68), vec3(1.23, 1.25, 1.03), vec3(0.82, 0.80, 0.73), vec3(0.81, 0.83, 0.69), vec3(0.89, 0.91, 0.78), vec3(1.08, 1.13, 1.08), vec3(1.04, 1.16, 1.18), vec3(1.27, 1.29, 1.27), vec3(1.12, 1.21, 1.30), vec3(1.11, 1.22, 1.37), vec3(1.52, 1.59, 1.86), vec3(1.45, 1.53, 1.56), vec3(1.03, 1.06, 1.08), vec3(0.99, 0.96, 0.92), vec3(0.75, 0.76, 0.80), vec3(1.02, 1.08, 1.04), vec3(1.34, 1.58, 1.44), vec3(0.94, 1.27, 1.14), vec3(0.77, 0.96, 0.84), vec3(0.62, 0.76, 0.74), vec3(0.67, 0.78, 0.77), vec3(0.63, 0.73, 0.73), vec3(1.01, 1.10, 1.05), vec3(1.04, 1.13, 1.15), vec3(0.76, 0.90, 1.00), vec3(0.76, 0.99, 1.26), vec3(0.84, 0.96, 1.19), vec3(0.84, 0.93, 1.03), vec3(0.83, 0.92, 0.88), vec3(0.93, 0.95, 0.77), vec3(0.81, 0.85, 0.80), vec3(0.41, 0.52, 0.82),
    vec3(1.17, 0.96, 0.75), vec3(1.78, 1.59, 1.34), vec3(2.50, 2.40, 1.90), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.05, 1.97, 1.46), vec3(1.08, 1.22, 1.03), vec3(1.38, 1.40, 1.21), vec3(0.91, 0.95, 0.84), vec3(0.89, 0.92, 0.77), vec3(0.65, 0.66, 0.57), vec3(0.75, 0.80, 0.75), vec3(0.85, 0.98, 0.99), vec3(1.22, 1.27, 1.28), vec3(1.13, 1.22, 1.31), vec3(1.08, 1.16, 1.29), vec3(1.65, 1.46, 1.64), vec3(1.09, 1.06, 1.05), vec3(0.77, 0.76, 0.87), vec3(0.70, 0.70, 0.77), vec3(0.73, 0.77, 0.78), vec3(0.87, 0.93, 0.87), vec3(0.84, 1.02, 0.97), vec3(0.70, 0.97, 0.88), vec3(0.56, 0.74, 0.70), vec3(0.68, 0.82, 0.80), vec3(0.82, 0.90, 0.87), vec3(1.18, 1.11, 1.07), vec3(0.75, 0.85, 0.99), vec3(0.56, 0.69, 0.82), vec3(0.62, 0.67, 0.68), vec3(0.89, 0.92, 0.93), vec3(0.71, 0.84, 0.91), vec3(0.50, 0.66, 0.79), vec3(0.58, 0.75, 0.87), vec3(0.84, 0.88, 0.77), vec3(0.54, 0.54, 0.49), vec3(0.62, 0.81, 1.15),
    vec3(2.50, 2.10, 1.19), vec3(2.29, 1.64, 1.04), vec3(2.50, 2.20, 1.58), vec3(2.50, 2.47, 2.02), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.44), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.32), vec3(1.67, 1.72, 1.38), vec3(0.96, 1.01, 0.91), vec3(1.03, 1.04, 0.94), vec3(0.56, 0.56, 0.50), vec3(0.53, 0.57, 0.52), vec3(0.69, 0.74, 0.68), vec3(0.85, 0.89, 0.87), vec3(0.99, 0.99, 1.02), vec3(1.28, 1.17, 1.37), vec3(1.36, 1.30, 1.46), vec3(0.84, 0.90, 0.90), vec3(0.78, 0.82, 0.88), vec3(0.66, 0.71, 0.74), vec3(0.71, 0.74, 0.76), vec3(0.62, 0.67, 0.69), vec3(0.72, 0.84, 0.84), vec3(0.64, 0.83, 0.81), vec3(0.53, 0.67, 0.66), vec3(0.84, 0.96, 0.95), vec3(0.89, 0.99, 0.98), vec3(1.46, 1.42, 1.52), vec3(0.88, 0.91, 0.98), vec3(0.92, 1.00, 1.07), vec3(1.23, 1.24, 1.21), vec3(1.22, 1.11, 1.11), vec3(0.65, 0.65, 0.63), vec3(0.56, 0.55, 0.57), vec3(1.09, 1.17, 1.42), vec3(0.63, 0.71, 0.75), vec3(0.63, 0.75, 0.90), vec3(1.01, 1.37, 2.22),
    vec3(2.50, 2.50, 1.68), vec3(2.50, 2.27, 1.33), vec3(2.21, 1.71, 1.24), vec3(2.50, 2.37, 1.83), vec3(2.15, 1.58, 1.07), vec3(2.50, 1.95, 1.25), vec3(2.50, 2.07, 1.15), vec3(1.97, 1.48, 0.83), vec3(2.47, 2.13, 1.38), vec3(2.40, 2.36, 1.93), vec3(1.05, 1.25, 1.39), vec3(1.03, 1.06, 0.95), vec3(0.52, 0.54, 0.50), vec3(0.43, 0.46, 0.43), vec3(0.43, 0.46, 0.45), vec3(0.61, 0.66, 0.68), vec3(0.85, 0.86, 0.90), vec3(1.61, 1.33, 1.66), vec3(1.16, 1.11, 1.22), vec3(0.69, 0.82, 0.83), vec3(1.10, 1.20, 1.15), vec3(0.92, 0.97, 0.92), vec3(0.76, 0.76, 0.77), vec3(0.72, 0.75, 0.79), vec3(0.88, 0.98, 1.02), vec3(0.67, 0.80, 0.82), vec3(0.59, 0.68, 0.68), vec3(0.94, 1.06, 1.00), vec3(1.00, 1.10, 1.10), vec3(1.28, 1.34, 1.58), vec3(0.93, 1.01, 1.13), vec3(1.00, 1.08, 1.21), vec3(1.63, 1.64, 1.59), vec3(1.00, 1.01, 1.02), vec3(0.50, 0.53, 0.53), vec3(0.95, 0.96, 1.10), vec3(0.99, 1.07, 1.32), vec3(0.85, 0.85, 0.86), vec3(2.26, 2.25, 2.50), vec3(2.50, 2.50, 2.50),
    vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 1.99), vec3(1.20, 1.13, 1.14), vec3(1.69, 1.41, 1.06), vec3(1.86, 1.49, 0.94), vec3(1.80, 1.42, 0.85), vec3(1.01, 0.80, 0.46), vec3(1.68, 1.68, 1.38), vec3(1.93, 2.00, 1.72), vec3(1.09, 1.16, 1.06), vec3(0.99, 1.05, 1.00), vec3(0.92, 1.02, 1.05), vec3(0.65, 0.72, 0.73), vec3(0.66, 0.72, 0.75), vec3(0.93, 1.02, 1.08), vec3(1.04, 1.13, 1.20), vec3(1.07, 1.04, 1.19), vec3(0.88, 0.88, 0.97), vec3(0.76, 0.84, 0.88), vec3(1.00, 1.13, 1.12), vec3(0.70, 0.80, 0.79), vec3(0.73, 0.78, 0.80), vec3(0.70, 0.79, 0.83), vec3(0.63, 0.74, 0.78), vec3(0.55, 0.66, 0.69), vec3(0.72, 0.78, 0.78), vec3(0.96, 1.03, 1.05), vec3(0.95, 1.06, 1.19), vec3(1.56, 1.48, 1.67), vec3(1.35, 1.40, 1.63), vec3(1.17, 1.29, 1.50), vec3(1.36, 1.47, 1.56), vec3(1.07, 1.18, 1.18), vec3(1.22, 1.30, 1.39), vec3(1.22, 1.30, 1.47), vec3(0.78, 0.82, 0.84), vec3(0.97, 1.07, 1.44), vec3(1.61, 1.79, 2.50), vec3(2.50, 2.50, 2.50),
    vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.16, 1.07, 1.36), vec3(1.01, 0.93, 0.98), vec3(0.67, 0.66, 0.58), vec3(0.66, 0.63, 0.49), vec3(1.25, 1.28, 1.35), vec3(1.46, 1.65, 1.80), vec3(1.70, 1.85, 1.81), vec3(1.01, 1.11, 1.13), vec3(0.96, 1.11, 1.23), vec3(0.86, 0.95, 0.95), vec3(0.67, 0.72, 0.72), vec3(0.68, 0.73, 0.74), vec3(0.72, 0.81, 0.81), vec3(0.62, 0.71, 0.72), vec3(0.62, 0.66, 0.68), vec3(0.73, 0.76, 0.79), vec3(0.76, 0.85, 0.85), vec3(0.59, 0.70, 0.72), vec3(0.66, 0.79, 0.82), vec3(0.66, 0.81, 0.85), vec3(0.53, 0.68, 0.71), vec3(0.81, 0.95, 0.96), vec3(1.06, 1.17, 1.18), vec3(0.95, 1.03, 1.04), vec3(1.30, 1.37, 1.41), vec3(1.83, 1.55, 1.67), vec3(1.20, 1.06, 1.29), vec3(1.14, 1.18, 1.29), vec3(1.63, 1.74, 1.66), vec3(1.45, 1.47, 1.23), vec3(1.23, 1.11, 0.83), vec3(0.79, 0.71, 0.59), vec3(0.74, 0.82, 1.13), vec3(1.81, 1.92, 2.50), vec3(2.02, 2.39, 2.50), vec3(2.12, 2.50, 2.50),
    vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.16, 1.06, 1.58), vec3(0.76, 0.69, 0.88), vec3(1.10, 1.05, 0.95), vec3(0.67, 0.65, 0.57), vec3(1.26, 1.33, 1.44), vec3(2.37, 2.50, 2.50), vec3(2.34, 2.50, 2.50), vec3(1.76, 1.95, 2.05), vec3(1.31, 1.38, 1.33), vec3(1.31, 1.39, 1.34), vec3(0.79, 0.83, 0.79), vec3(0.59, 0.61, 0.57), vec3(0.59, 0.63, 0.58), vec3(0.65, 0.72, 0.68), vec3(0.65, 0.70, 0.70), vec3(0.71, 0.76, 0.76), vec3(0.71, 0.86, 0.83), vec3(0.66, 0.85, 0.84), vec3(0.71, 0.92, 0.90), vec3(0.70, 0.92, 0.91), vec3(0.73, 0.95, 0.89), vec3(1.11, 1.20, 1.03), vec3(1.00, 1.04, 0.92), vec3(0.88, 1.00, 0.95), vec3(0.94, 1.06, 1.03), vec3(1.19, 1.12, 1.14), vec3(1.07, 0.98, 1.03), vec3(0.76, 0.78, 0.84), vec3(0.73, 0.74, 0.66), vec3(0.99, 0.80, 0.52), vec3(1.09, 0.80, 0.51), vec3(1.30, 1.08, 1.16), vec3(2.28, 2.09, 2.50), vec3(1.84, 1.70, 1.97), vec3(1.06, 1.25, 1.15), vec3(0.76, 1.10, 1.05),
    vec3(2.50, 2.50, 2.50), vec3(1.52, 1.52, 2.04), vec3(0.71, 0.69, 0.72), vec3(2.50, 2.50, 1.06), vec3(1.49, 1.29, 1.61), vec3(2.50, 2.50, 2.50), vec3(2.19, 2.03, 1.52), vec3(1.12, 1.14, 1.02), vec3(1.95, 1.88, 1.80), vec3(2.50, 2.50, 2.50), vec3(2.07, 2.04, 1.86), vec3(1.65, 1.57, 1.47), vec3(2.50, 2.28, 1.88), vec3(1.38, 1.35, 1.28), vec3(0.70, 0.80, 0.83), vec3(0.61, 0.66, 0.62), vec3(0.71, 0.70, 0.58), vec3(0.74, 0.75, 0.64), vec3(0.72, 0.76, 0.70), vec3(0.77, 0.92, 0.87), vec3(0.83, 1.11, 1.00), vec3(0.81, 1.11, 0.99), vec3(0.79, 1.09, 0.94), vec3(0.97, 1.28, 1.09), vec3(1.12, 1.41, 1.18), vec3(1.03, 1.26, 1.04), vec3(1.03, 1.21, 0.99), vec3(1.11, 1.19, 0.99), vec3(1.17, 1.10, 0.91), vec3(0.94, 0.88, 0.75), vec3(0.73, 0.62, 0.44), vec3(0.45, 0.38, 0.30), vec3(0.38, 0.32, 0.30), vec3(0.67, 0.54, 0.42), vec3(0.96, 0.71, 0.51), vec3(1.54, 1.14, 1.08), vec3(2.50, 2.50, 2.50), vec3(1.93, 1.99, 1.93), vec3(0.96, 1.07, 0.83), vec3(0.38, 0.43, 0.37),
    vec3(2.03, 1.83, 1.56), vec3(2.50, 2.50, 2.50), vec3(2.45, 2.48, 2.50), vec3(1.14, 0.89, 0.70), vec3(0.48, 0.46, 0.65), vec3(1.20, 1.06, 1.29), vec3(2.50, 2.50, 2.30), vec3(2.05, 2.30, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.49, 2.50, 2.50), vec3(1.49, 1.50, 1.59), vec3(2.50, 2.31, 2.07), vec3(2.50, 2.50, 2.30), vec3(1.90, 1.99, 1.97), vec3(0.87, 0.99, 1.06), vec3(0.70, 0.79, 0.79), vec3(0.74, 0.80, 0.74), vec3(0.86, 0.89, 0.77), vec3(0.98, 0.96, 0.78), vec3(1.04, 1.18, 1.01), vec3(1.05, 1.32, 1.17), vec3(1.03, 1.38, 1.23), vec3(0.89, 1.25, 1.13), vec3(0.96, 1.30, 1.20), vec3(1.26, 1.56, 1.25), vec3(1.18, 1.42, 1.15), vec3(1.12, 1.35, 1.08), vec3(1.23, 1.30, 0.98), vec3(1.03, 1.02, 0.80), vec3(0.65, 0.58, 0.45), vec3(0.53, 0.46, 0.36), vec3(0.78, 0.76, 0.72), vec3(1.06, 1.00, 1.05), vec3(1.43, 1.26, 1.24), vec3(2.50, 2.50, 2.38), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.10, 2.30, 2.20), vec3(1.70, 1.87, 2.00), vec3(1.93, 2.34, 2.50),
    vec3(0.96, 0.85, 0.81), vec3(1.55, 1.43, 1.41), vec3(0.83, 0.87, 0.93), vec3(0.98, 0.83, 0.76), vec3(1.56, 1.64, 2.26), vec3(1.64, 1.73, 2.50), vec3(1.85, 1.47, 1.17), vec3(0.82, 0.76, 0.83), vec3(1.54, 1.58, 1.73), vec3(1.90, 2.05, 2.26), vec3(1.57, 1.62, 1.97), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.18, 2.17, 2.19), vec3(1.78, 1.72, 1.38), vec3(1.36, 1.29, 0.98), vec3(1.26, 1.15, 0.86), vec3(1.22, 1.08, 0.81), vec3(1.19, 1.13, 0.89), vec3(1.27, 1.30, 1.04), vec3(1.25, 1.43, 1.26), vec3(0.91, 1.14, 1.22), vec3(1.58, 1.75, 1.53), vec3(2.01, 2.18, 1.78), vec3(1.28, 1.51, 1.47), vec3(1.06, 1.16, 1.10), vec3(0.99, 0.98, 0.82), vec3(0.92, 0.92, 0.89), vec3(0.92, 0.98, 1.24), vec3(0.98, 1.00, 1.19), vec3(1.32, 1.34, 1.76), vec3(2.48, 2.37, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.95, 1.71, 1.04), vec3(0.57, 0.56, 0.39), vec3(0.44, 0.46, 0.38),
    vec3(1.76, 1.57, 1.55), vec3(1.94, 1.63, 1.55), vec3(2.41, 2.50, 2.50), vec3(2.47, 2.50, 2.50), vec3(1.75, 1.84, 2.17), vec3(1.98, 1.85, 1.98), vec3(1.37, 1.17, 0.96), vec3(0.91, 0.93, 1.14), vec3(1.48, 1.38, 1.35), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.41, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.48, 2.33, 2.08), vec3(1.29, 1.27, 1.14), vec3(1.13, 0.95, 0.66), vec3(1.26, 1.01, 0.71), vec3(1.37, 1.15, 0.84), vec3(1.15, 1.03, 0.80), vec3(1.32, 1.19, 0.88), vec3(1.66, 1.46, 1.09), vec3(1.85, 1.89, 1.84), vec3(2.50, 2.50, 2.50), vec3(2.12, 2.33, 2.24), vec3(1.75, 2.02, 2.17), vec3(2.21, 2.38, 2.41), vec3(2.03, 2.09, 2.00), vec3(2.28, 2.27, 2.38), vec3(2.50, 2.40, 2.50), vec3(2.14, 2.12, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.08), vec3(2.50, 2.50, 2.21), vec3(2.40, 2.04, 1.44), vec3(0.97, 0.99, 0.65), vec3(0.41, 0.46, 0.30),
    vec3(0.71, 0.37, 0.30), vec3(1.34, 0.91, 0.77), vec3(2.29, 2.28, 2.31), vec3(1.32, 1.37, 1.38), vec3(1.50, 1.52, 1.60), vec3(1.32, 1.15, 1.20), vec3(2.50, 2.11, 1.71), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.47, 1.84), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.44, 1.43, 1.10), vec3(0.74, 0.74, 0.62), vec3(0.83, 0.72, 0.58), vec3(1.01, 0.84, 0.68), vec3(1.06, 0.93, 0.77), vec3(0.98, 0.96, 0.90), vec3(0.92, 0.94, 0.86), vec3(1.16, 1.02, 0.79), vec3(1.49, 1.37, 1.15), vec3(1.90, 1.96, 1.96), vec3(1.71, 1.72, 1.60), vec3(2.07, 2.37, 2.50), vec3(2.05, 2.31, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.23, 1.63), vec3(1.76, 1.75, 1.54), vec3(1.25, 1.18, 1.25), vec3(2.04, 1.89, 2.50), vec3(0.88, 0.90, 0.93), vec3(0.62, 0.72, 0.72), vec3(0.56, 0.65, 0.64),
    vec3(0.82, 0.45, 0.30), vec3(0.51, 0.30, 0.30), vec3(1.45, 1.03, 0.75), vec3(2.14, 1.44, 1.15), vec3(2.50, 2.50, 2.50), vec3(1.81, 1.46, 1.45), vec3(2.50, 2.20, 2.07), vec3(2.21, 1.56, 1.27), vec3(1.94, 1.81, 1.72), vec3(2.50, 2.44, 2.22), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.50, 1.30, 0.89), vec3(0.69, 0.68, 0.43), vec3(0.65, 0.66, 0.52), vec3(0.74, 0.65, 0.53), vec3(0.68, 0.62, 0.53), vec3(0.82, 0.75, 0.67), vec3(0.69, 0.70, 0.70), vec3(0.59, 0.62, 0.67), vec3(0.84, 0.76, 0.59), vec3(1.14, 0.95, 0.63), vec3(1.25, 1.16, 1.03), vec3(1.33, 1.25, 1.06), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.26, 2.14, 1.69), vec3(2.50, 2.36, 1.72), vec3(1.98, 1.92, 2.27), vec3(1.88, 2.03, 2.50), vec3(2.35, 2.50, 2.50), vec3(1.70, 1.76, 1.68), vec3(0.90, 0.93, 0.91), vec3(0.74, 0.83, 1.19), vec3(1.09, 1.13, 2.37), vec3(1.27, 1.43, 1.84), vec3(0.56, 0.64, 0.65), vec3(0.62, 0.67, 0.67), vec3(0.90, 1.08, 1.05),
    vec3(1.14, 0.86, 0.53), vec3(0.59, 0.42, 0.30), vec3(0.73, 0.55, 0.30), vec3(1.07, 0.86, 0.67), vec3(2.50, 2.50, 2.50), vec3(2.39, 2.30, 2.41), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.11, 2.32, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(2.50, 2.50, 2.50), vec3(1.54, 1.45, 1.74), vec3(0.56, 0.54, 0.53), vec3(0.47, 0.44, 0.43), vec3(0.40, 0.36, 0.36), vec3(0.73, 0.68, 0.64), vec3(1.02, 0.95, 0.84), vec3(0.90, 0.86, 0.85), vec3(0.96, 0.86, 0.80), vec3(1.30, 0.98, 0.68), vec3(1.18, 0.78, 0.47), vec3(1.39, 1.01, 0.68), vec3(2.01, 1.64, 1.17), vec3(2.50, 2.50, 1.49), vec3(1.75, 1.60, 1.13), vec3(1.19, 1.23, 1.31), vec3(0.80, 0.97, 1.73), vec3(1.22, 1.46, 2.50), vec3(1.82, 2.21, 2.50), vec3(2.04, 2.50, 2.50), vec3(1.24, 1.57, 2.42), vec3(1.13, 1.33, 2.07), vec3(1.19, 1.26, 1.86), vec3(1.17, 1.31, 2.50), vec3(0.52, 0.56, 0.55), vec3(0.37, 0.36, 0.32), vec3(0.59, 0.56, 0.49), vec3(0.87, 0.96, 0.75),
    vec3(0.95, 0.81, 0.60), vec3(0.58, 0.50, 0.40), vec3(0.47, 0.38, 0.30), vec3(0.49, 0.37, 0.30), vec3(0.74, 0.69, 0.72), vec3(1.41, 1.20, 1.09), vec3(1.85, 1.94, 2.43), vec3(2.38, 2.50, 2.50), vec3(1.56, 2.01, 2.50), vec3(1.15, 1.40, 2.50), vec3(1.03, 0.97, 1.26), vec3(1.73, 1.67, 2.09), vec3(2.08, 2.27, 2.50), vec3(1.53, 1.81, 2.50), vec3(0.90, 1.10, 1.62), vec3(0.40, 0.43, 0.56), vec3(0.47, 0.50, 0.67), vec3(0.77, 0.75, 0.81), vec3(0.80, 0.82, 0.92), vec3(0.64, 0.65, 0.81), vec3(0.60, 0.53, 0.63), vec3(0.82, 0.63, 0.63), vec3(1.11, 0.74, 0.64), vec3(2.07, 1.44, 1.14), vec3(2.50, 2.33, 2.15), vec3(1.93, 1.77, 1.61), vec3(1.34, 1.35, 1.03), vec3(1.79, 1.90, 1.62), vec3(1.13, 1.26, 2.46), vec3(0.60, 0.71, 1.04), vec3(0.71, 0.73, 0.71), vec3(0.61, 0.61, 0.50), vec3(0.71, 0.70, 0.70), vec3(0.91, 0.96, 0.98), vec3(0.65, 0.71, 0.95), vec3(0.65, 0.67, 0.71), vec3(0.36, 0.35, 0.30), vec3(0.49, 0.46, 0.39), vec3(0.45, 0.45, 0.32), vec3(0.37, 0.41, 0.30),
    vec3(0.71, 0.61, 0.50), vec3(0.63, 0.53, 0.42), vec3(0.68, 0.51, 0.34), vec3(0.52, 0.38, 0.30), vec3(0.68, 0.54, 0.36), vec3(0.92, 0.65, 0.38), vec3(1.44, 1.10, 0.83), vec3(1.57, 1.68, 2.27), vec3(0.66, 0.67, 1.02), vec3(1.04, 1.00, 1.14), vec3(0.70, 0.65, 0.89), vec3(0.69, 0.66, 0.99), vec3(1.20, 1.16, 0.96), vec3(0.76, 0.81, 0.65), vec3(0.43, 0.53, 0.57), vec3(0.51, 0.57, 0.64), vec3(0.54, 0.57, 0.64), vec3(0.67, 0.60, 0.59), vec3(0.94, 0.87, 0.93), vec3(0.79, 0.83, 1.15), vec3(0.85, 0.78, 1.02), vec3(0.92, 0.72, 0.87), vec3(1.02, 0.69, 0.70), vec3(0.81, 0.57, 0.54), vec3(1.09, 0.94, 0.80), vec3(0.94, 1.02, 1.18), vec3(0.85, 0.90, 0.84), vec3(1.09, 1.18, 1.83), vec3(1.84, 2.30, 2.50), vec3(0.79, 0.90, 0.88), vec3(0.32, 0.31, 0.30), vec3(0.42, 0.42, 0.30), vec3(0.49, 0.46, 0.30), vec3(0.53, 0.52, 0.41), vec3(0.47, 0.45, 0.33), vec3(0.49, 0.43, 0.30), vec3(0.30, 0.30, 0.30), vec3(0.32, 0.30, 0.30), vec3(0.30, 0.30, 0.30), vec3(0.30, 0.30, 0.30),
    vec3(0.76, 0.60, 0.53), vec3(0.84, 0.76, 0.80), vec3(1.37, 1.22, 1.28), vec3(0.81, 0.87, 1.30), vec3(0.74, 0.74, 0.96), vec3(0.93, 0.82, 0.73), vec3(1.19, 1.08, 1.02), vec3(2.00, 2.15, 2.50), vec3(0.51, 0.51, 0.72), vec3(0.68, 0.64, 0.69), vec3(0.69, 0.72, 1.17), vec3(0.93, 1.02, 2.02), vec3(0.72, 0.77, 1.24), vec3(0.57, 0.66, 0.90), vec3(0.56, 0.64, 0.52), vec3(0.74, 0.67, 0.42), vec3(0.60, 0.65, 0.56), vec3(0.52, 0.66, 0.67), vec3(0.73, 0.76, 0.70), vec3(0.68, 0.67, 0.60), vec3(0.84, 0.59, 0.36), vec3(0.48, 0.33, 0.30), vec3(0.40, 0.30, 0.30), vec3(0.36, 0.30, 0.30), vec3(0.63, 0.53, 0.46), vec3(1.03, 1.11, 2.21), vec3(1.36, 1.56, 2.50), vec3(1.72, 2.15, 2.50), vec3(1.96, 2.50, 2.50), vec3(0.78, 0.95, 0.84), vec3(0.49, 0.49, 0.30), vec3(0.43, 0.40, 0.30), vec3(0.41, 0.40, 0.30), vec3(0.52, 0.57, 0.69), vec3(0.78, 0.77, 0.53), vec3(0.30, 0.30, 0.30), vec3(0.30, 0.30, 0.30), vec3(0.36, 0.33, 0.30), vec3(0.44, 0.43, 0.41), vec3(0.42, 0.45, 0.44),
    vec3(0.54, 0.42, 0.36), vec3(0.41, 0.34, 0.32), vec3(0.62, 0.49, 0.46), vec3(0.63, 0.67, 1.05), vec3(0.91, 0.95, 1.53), vec3(0.72, 0.68, 0.85), vec3(0.81, 0.80, 1.09), vec3(1.03, 1.05, 1.37), vec3(1.00, 0.96, 1.09), vec3(1.14, 1.17, 1.52), vec3(0.63, 0.82, 2.01), vec3(0.78, 0.96, 2.49), vec3(0.45, 0.45, 0.77), vec3(0.96, 1.11, 1.50), vec3(0.44, 0.44, 0.30), vec3(0.32, 0.30, 0.30), vec3(0.36, 0.45, 0.37), vec3(0.49, 0.71, 0.72), vec3(0.65, 0.72, 0.67), vec3(0.68, 0.62, 0.49), vec3(0.71, 0.54, 0.34), vec3(0.44, 0.33, 0.30), vec3(0.52, 0.37, 0.35), vec3(0.62, 0.42, 0.43), vec3(0.69, 0.58, 0.58), vec3(0.83, 0.90, 1.57), vec3(1.51, 1.72, 2.50), vec3(2.27, 2.50, 2.50), vec3(1.62, 2.38, 2.25), vec3(0.89, 1.17, 0.94), vec3(1.08, 1.16, 1.28), vec3(0.59, 0.60, 0.64), vec3(0.43, 0.49, 0.46), vec3(0.73, 0.89, 0.91), vec3(0.70, 0.70, 0.59), vec3(0.43, 0.41, 0.37), vec3(0.57, 0.53, 0.50), vec3(0.67, 0.65, 0.61), vec3(1.21, 1.37, 1.49), vec3(1.04, 1.32, 1.50)
);

vec3 lightMapRaw(vec2 P) {
    vec2 g = clamp((P - vec2(0.0, 0.0)) / vec2(26.2564, 26.6667), vec2(0.0), vec2(38.999, 23.999));
    ivec2 i = ivec2(floor(g));
    vec2 f = fract(g);
    int k = i.y * 40 + i.x;
    return mix(mix(LM[k], LM[k + 1], f.x), mix(LM[k + 40], LM[k + 41], f.x), f.y);
}

vec3 lightMap(vec2 P) {
#if LIGHTMAP && !DIAG && !SOLO_KEY
    return lightMapRaw(P);
#else
    return vec3(1.0);
#endif
}

// Flat background behind a solo component.
vec3 soloBg() {
#if SOLO_KEY
    return vec3(1.0, 0.0, 1.0);
#else
    return vec3(0.18);
#endif
}

// ---- forest components ---------------------------------------------------------------------------------------
// Each module composites itself over `col`: void <name>Layer(vec2 P, float px, inout vec3 col). env.glsl assembles
// them into vec3 environment(vec2 P, float px), linear colour before the light map, and honours SOLO and DIAG.
// COMPONENT distant forest layers (SOLO 1): the light behind the forest and the far and mid tree silhouettes.
// Owner: ForestPlate. Included first, so it also carries the SHARED HELPERS (prefix fp) used by every forest module.
//
// Reference B f01, region x 0-1024, y 0-400 (everything behind the two hero trees):
//   light field: cyan-white core around (600-720, 60-200), probe (650,110) (116,162,194), (700,130) (111,156,190);
//     violet-blue canopy light upper right (950,110) (117,152,197), (980,40) (105,137,180); mist pool over the path
//     end (560,380) (90,127,166); left of the central tree behind the ferns mid-blue (200,150) (60,81,108).
//   far depth (palest, softest, washed by the shafts): trunks at x ~590, ~650, ~745 rising from the mist into the
//     core; a thin branch lace in the core.
//   mid depth: trunks at x ~225, ~305, ~505-520, ~585, ~650, ~700 (the one behind the cat stops in the mist at
//     y ~340); a crown network around (560,70). Colour (60,78,102) at 75 %.
//   foliage: everywhere behind the hero trees above the mist, B is soft violet leaf clumps (15-40 px) with lilac /
//     pale dabs, cyan in the beams' core, a dense fine twig net around both crowns; nothing reads as a sheet.
//   material: matte, backlit, no texture beyond soft mottling; all edges soft (4-6 px), nothing clipped straight.

// ---- shared helpers (used by every forest module) ------------------------------------------------------------------
// Tapered quadratic Bezier tube (radius ra at a, rb at c).
float fpTube(vec2 p, vec2 a, vec2 b, vec2 c, float ra, float rb) {
    float d = sdQuadraticBezier(p, a, b, c);
    float t = clamp(dot(p - a, c - a) / dot(c - a, c - a), 0.0, 1.0);
    return d - mix(ra, rb, t);
}
float fpFill(float d, float w) { return 1.0 - smoothstep(-w, w, d); }
float fpSmin(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0); return mix(b, a, h) - k * h * (1.0 - h); }
// Segment frame: x = distance along a->b (px), y = signed distance across.
vec2 fpFrame(vec2 p, vec2 a, vec2 b) {
    vec2 n = normalize(b - a), pa = p - a;
    return vec2(dot(pa, n), n.x * pa.y - n.y * pa.x);
}
// Piecewise-linear curve through 6 points sorted by x, held flat beyond the ends.
float fpPl6(float x, vec2 a, vec2 b, vec2 c, vec2 d, vec2 e, vec2 f) {
    float r = a.y;
    r += (b.y - a.y) * ramp(a.x, b.x, x);
    r += (c.y - b.y) * ramp(b.x, c.x, x);
    r += (d.y - c.y) * ramp(c.x, d.x, x);
    r += (e.y - d.y) * ramp(d.x, e.x, x);
    r += (f.y - e.y) * ramp(e.x, f.x, x);
    return r;
}
float fpDot(vec2 p, vec2 c, float r) { return exp(-dot(p - c, p - c) / (r * r)); }
// Atmosphere (harness atmoHaze / ATMO_COL is the one haze; these only wrap it). Every layer is hazed ONCE, at its own
// depth (0 camera .. 1 backdrop), inside its module. fpAirT = the light that survives the air (for additive glow).
float fpAirT(float d) { return atmoHaze(vec3(1.0), d).x - atmoHaze(vec3(0.0), d).x; }
// Haze a layer that was already composited over `before` with coverage cov (exact for one mix-composited layer):
// before * (1 - cov) + atmoHaze(L, d) * cov, computed from the composite `after` without knowing L.
vec3 fpHazeOver(vec3 before, vec3 after, float cov, float d) {
    return mix(after, mix(before, ATMO_COL, cov), 1.0 - fpAirT(d));
}
// Dew: small bright beads on a cell grid of size cell, density dens.
float fpDew(vec2 p, float cell, float dens, float seed) {
    vec4 v = voronoi(p / cell + seed, 1.0);
    vec3 h = hash32(v.zw + seed);
    float r = 0.12 + 0.18 * h.z;
    return (1.0 - smoothstep(r * 0.4, r, v.x)) * step(1.0 - dens, h.x) * (0.5 + 0.5 * h.y);
}
// Moss: clumps near black between them, olive-gold where lit, fine fibres, a little dew (no "stringy" contour lines:
// they read as wood-grain swirls). s = clump size in px, lit = 0..1. Probed: crevices (14,14,10), mid (60,58,34),
// lit (118,104,60).
vec3 fpMoss(vec2 P, float s, float lit, float seed) {
    vec2 q = P / s * vec2(1.3, 0.75) + seed;                         // clumps taller than wide: hanging, stringy
    q += 0.6 * fbm(q * 0.3, 2) * vec2(1.0, -0.7);                    // uneven clump sizes
    float a = fbm(q, 3), b = fbm(q + vec2(0.0, 0.3), 2);
    float clump = smoothstep(-0.3, 0.25, a);
    float top = clamp(0.5 + 5.0 * (b - a), 0.0, 1.0);              // upper side of each clump catches the light
    lit *= 0.3 + 0.95 * smoothstep(-0.35, 0.35, fbm(P / (s * 5.0) + seed + 9.0, 2));   // lit and shaded patches
    float t = lit * clump * (0.35 + 0.65 * top);
    vec3 c = mix(rgb(14.0, 14.0, 10.0), rgb(60.0, 58.0, 34.0), smoothstep(0.0, 0.35, t));
    c = mix(c, rgb(118.0, 104.0, 60.0), smoothstep(0.35, 0.85, t));
    c *= 0.75 + 0.5 * smoothstep(-0.6, 0.6, gradientNoise(vec2(P.x * 0.5, P.y * 0.17) + seed));   // fine fibres (<= 3:1 stretch)
    c += rgb(170.0, 185.0, 210.0) * fpDew(P, s * 0.3, 0.02, seed + 1.0) * (0.2 + 0.6 * lit) * clump;
    return c;
}
// Tapered tube with burls: radius bulges with the shared noise bn (one fbm per tree, not per limb).
// Box test first: the curve lies inside the control points' hull, so outside the hull box grown by r + 24 px the
// distance to the box + 24 is a lower bound of the true distance; callers only need exact values within ~20 px.
float fpLimbExact(vec2 Q, vec2 a, vec2 b, vec2 c, float ra, float rb, float bn) {
    return fpTube(Q, a, b, c, ra, rb) - 0.25 * mix(ra, rb, 0.5) * bn;
}
float fpLimb(vec2 Q, vec2 a, vec2 b, vec2 c, float ra, float rb, float bn) {
#ifndef FP_NO_CULL
    float m = max(ra, rb) + 24.0;
    vec2 e = max(max(min(min(a, b), c) - m - Q, Q - max(max(a, b), c) - m), 0.0);
    if (e.x + e.y > 0.0) return length(e) + 24.0;
#endif
    return fpLimbExact(Q, a, b, c, ra, rb, bn);
}

// ---- distant layers -------------------------------------------------------------------------------------------------
// The light field alone (sky glow, canopy light, mist pool); defined everywhere.
vec3 dfLight(vec2 P) {
    float x = P.x, y = P.y;
    vec3 c = rgb(88.0, 116.0, 154.0);
    // bright core: a diagonal band along the shafts (u = x + 0.53 y ~ 715), brightest around y 60-220; kept moderate:
    // the last fit needed gains 0.55-0.7 there (the core read as a pale sheet)
    float u = x + 0.53 * y;
    c = mix(c, rgb(112.0, 150.0, 192.0), 0.75 * exp(-sq((u - 720.0) / 130.0) - sq((y - 140.0) / 170.0)));
    c = mix(c, rgb(118.0, 142.0, 198.0), exp(-sq((x - 950.0) / 130.0) - sq((y - 70.0) / 110.0)));     // top right (960-1024, 0-130) ~ (102,127,171); the dark canopy sits over it
    c = mix(c, rgb(128.0, 146.0, 212.0), 0.8 * exp(-sq((x - 500.0) / 55.0) - sq((y - 215.0) / 55.0)));  // violet gap (93,117,158)
    c = mix(c, rgb(92.0, 128.0, 166.0), exp(-sq((y - 372.0) / 55.0) - sq((x - 590.0) / 190.0)));
    float vio = smoothstep(-0.3, 0.5, fbm(P * vec2(0.012, 0.016) + 2.0, 3)) * ramp(300.0, 80.0, y);
    c = mix(c, c * vec3(1.08, 0.98, 1.18), vio);
    // left of the central tree the light is dimmer (probed (200,150) (60,81,108), (300,120) (50,69,90))
    return c * mix(1.0, 0.62, ramp(380.0, 300.0, x) * ramp(330.0, 220.0, y));
}

// A distant tree: trunk from its foot up out of the frame with two forks; returns an SDF.
float dfTree(vec2 Q, vec2 foot, float top, float w, float lean, float bn) {
    vec2 mid = vec2(foot.x + lean * 0.5, mix(foot.y, top, 0.5));
    vec2 head = vec2(foot.x + lean, top);
    float d = fpLimb(Q, foot, mid, head, w, 0.7 * w, bn);
    vec2 f1 = mix(foot, head, 0.55) + vec2(lean * 0.1, 0.0);
    d = fpSmin(d, fpLimb(Q, f1, f1 + vec2(-2.2 * w, -1.6 * w), f1 + vec2(-5.0 * w, -2.6 * w), 0.5 * w, 0.2 * w, bn), 3.0);
    vec2 f2 = mix(foot, head, 0.75);
    d = fpSmin(d, fpLimb(Q, f2, f2 + vec2(2.0 * w, -1.5 * w), f2 + vec2(4.5 * w, -2.0 * w), 0.45 * w, 0.18 * w, bn), 3.0);
    return d;
}

// Backlit violet foliage seen through the mist (B, zoomed 3x on x 480-860, y 40-320): soft leaf clumps 15-40 px,
// darker blue-violet in their cores, lilac where thin, with small pale dabs where the light comes through; between
// the clumps the air. Two isotropic noise scales (clumps ~25 px, dabs ~6 px) on a gently warped domain, fixed scale
// everywhere. w = an already warped position (the caller warps once for both layers). Returns colour and coverage.
vec4 dfFoliage(vec2 w, float seed) {
    float clump = fbm(w * 0.04 + seed + 1.0, 3);
    // turn 8: the dabs are a ~14 px soft brightness variation INSIDE the clumps, never separate bright flecks (the
    // 6 px dabs with a bright threshold read as confetti / brush flicks in the mist)
    float dab = fbm(w * 0.07 + seed + 2.0, 2);
    float cov = smoothstep(-0.12, 0.22, clump + 0.3 * dab);
    float core = smoothstep(0.05, 0.45, clump);
    float lit = clamp(0.5 + 0.9 * dab - 0.5 * core, 0.0, 1.0);
    vec3 c = mix(rgb(64.0, 70.0, 122.0), rgb(140.0, 132.0, 210.0), lit);
    c = mix(c, rgb(188.0, 184.0, 236.0), 0.45 * smoothstep(0.65, 1.0, lit));
    return vec4(c, cov);
}

// Combined cover of the moving mist layers drawn so far at this pixel (far fog here, then the mid fog, canopy haze
// and ground mist in mist.glsl): over the far trunks in the central clearing (fpClearing) all of them together stay
// under ~0.35 (turn 14: the layers stacked into a thick milky cloud there); each later layer only takes what is left.
float gMistCov = 0.0;
float fpClearing(vec2 P) {
    return ramp(470.0, 540.0, P.x) * ramp(880.0, 820.0, P.x) * ramp(10.0, 50.0, P.y) * ramp(370.0, 320.0, P.y);
}
// Cover a layer may still add here (1 outside the clearing).
float fpMistBudget(vec2 P) { return max(mix(1.0, 0.4, fpClearing(P)) - gMistCov, 0.0); }

void distantLayer(vec2 P, float px, inout vec3 col) {
    float x = P.x, y = P.y;
    gMistCov = 0.0;
    vec3 c = dfLight(P);
#if SOLO == 0
    // cost: skip everything here where an opaque nearer layer is drawn over it anyway, ONLY inside the opaque interior
    // of each object, inset >= ~30 px from any feathered edge (turn 10 feathers the central trunk's silhouette up to
    // 14 px and fades its foot from y ~282): the central tree's two lobes (x 392-505, y 0-100; x 395-462, y 100-200;
    // |x-405| < 20, y 0-270), the right tree's trunk, the far-left trunk, the left bank under the ferns, the right
    // bank's edge (those three are not feathered), and y > 475 (there this layer is only the plain light field anyway).
    // Only in the assembled scene, so SOLO 1 still shows the whole layer.
    if ((x > 392.0 && x < 505.0 && y > 0.0 && y < 100.0) || (x > 395.0 && x < 462.0 && y >= 100.0 && y < 200.0)
        || (abs(x - 405.0) < 20.0 && y > 0.0 && y < 270.0) || (abs(x - 882.0) < 14.0 && y > 70.0 && y < 200.0)
        || (x > 870.0 && x < 898.0 && y >= 120.0 && y < 205.0)
        || (x < 66.0 && y > 0.0 && y < 300.0) || (x < 130.0 && y > 60.0 && y < 190.0)
        || (x < 190.0 && y > 322.0) || (x > 1012.0 && y > 135.0) || y > 475.0) { col = c; return; }
#endif
    if (y < 400.0) {
        float shaftU = x + 0.53 * y;
        float core = exp(-sq((shaftU - 715.0) / 85.0));                 // the beams' core: cyan, washed
        float wash = 1.0 - 0.2 * core;                                   // turn 7: 0.35 -> 0.2 (the mid-distance read as smooth fog)
        vec2 Q = P + 8.0 * vec2(fbm(P * 0.02, 2), fbm(P * 0.02 + 3.0, 2));
        float bn = fbm(Q * 0.035 + 1.0, 2);
        // far depth: faint, very soft trees standing in the mist (feet hidden in it), mottled along their length; edges
        // ~24 px wide (user: the old 8-12 px edges framed a bright slab right of the central trunk)
        float far = fpFill(dfTree(Q, vec2(650.0, 400.0), -60.0, 17.0, -15.0, bn), 12.0);
        far = max(far, fpFill(dfTree(Q, vec2(745.0, 380.0), -40.0, 10.0, 12.0, bn), 10.0));
        far = max(far, fpFill(dfTree(Q, vec2(590.0, 400.0), -60.0, 12.0, 8.0, bn), 12.0));
        far = max(far, fpFill(dfTree(Q, vec2(700.0, 380.0), 60.0, 7.0, -10.0, bn), 10.0));
        far = max(far, fpFill(dfTree(Q, vec2(790.0, 360.0), 40.0, 8.0, 20.0, bn), 10.0));
        far = max(far, fpFill(dfTree(Q, vec2(555.0, 380.0), 90.0, 6.0, -14.0, bn), 10.0));
        far = max(far, fpFill(dfTree(Q, vec2(440.0, 360.0), 20.0, 9.0, 10.0, bn), 10.0));
        far *= wash * ramp(395.0, 330.0, y);
        c = mix(c, atmoHaze(rgb(24.0, 32.0, 48.0) * (0.8 + 0.4 * smoothstep(-0.4, 0.4, fbm(Q * 0.05 + 4.0, 2))), 0.36), 0.7 * far);   // darker (soft edges kept)
        // far foliage (depth 0.3): everywhere behind the hero trees above the mist, patchy, cyan in the beams' core
        float zone = ramp(330.0, 230.0, y + 30.0 * fbm(Q * 0.01 + 2.0, 2)) * ramp(130.0, 190.0, x);
        vec2 fw = Q + 9.0 * vec2(fbm(Q * 0.025, 2), fbm(Q * 0.025 + 3.0, 2));   // one warp for both foliage layers
        if (zone > 0.003) {
            vec4 fa = dfFoliage(fw, 0.0);
            vec3 fc = mix(fa.rgb, fa.rgb * vec3(0.85, 1.1, 1.0), core);
            c = mix(c, atmoHaze(fc, 0.3), 0.85 * fa.a * zone * mix(1.0, 0.9, core));
        }
        // FAR FOG (moving, user request "dynamic misty looping scene"): a soft translucent layer between the far trunks /
        // foliage and the mid trunks, drifting slowly LEFT (~11 px/s, features ~170 px, 2 octaves), so the mid trunks
        // stand in front of it and the far ones behind it. Density 0..1 over the field; brighter where the beams cross.
        // Only the fog's density moves (flowNoise on the shared clock); nothing geometric does.
        float fz = ramp(390.0, 300.0, y) * ramp(60.0, 120.0, x);         // turn 12: also between the left trees (x 100-380)
        if (fz > 0.003) {
            float ff = flowNoise(P / 170.0, vec2(-11.0, 0.8) / 170.0, 3.0, 2);
            float fd = smoothstep(-0.08, 0.3, ff);                         // steep: distinct wisps and clear gaps
            float cl = fpClearing(P);
            // darker than the beams in the clearing (it veils, it does not whiten), and at most ~0.16 of the clearing's
            // combined 0.35 budget
            vec3 fcol = mix(mix(rgb(100.0, 126.0, 166.0), rgb(150.0, 176.0, 212.0), core), rgb(88.0, 110.0, 148.0), cl);
            float fa = min(0.4 * fz * fd, mix(0.45, 0.2, cl) * fpMistBudget(P));   // turn 15: the mid fog moves the clearing
            c = mix(c, fcol, fa);
            gMistCov += fa;
        }
        // mid depth: trees at x ~225, ~305, ~505-520, ~585, ~650, ~700 (B: dark columns through the violet foliage,
        // the ones in the beams leaning a little), the one behind the cat stops in the mist at y ~340
        float mid = fpFill(dfTree(Q, vec2(520.0, 350.0), -60.0, 15.0, -8.0, bn), 6.0) * ramp(350.0, 300.0, y);
        mid = max(mid, fpFill(dfTree(Q, vec2(306.0, 330.0), -60.0, 11.0, -6.0, bn), 3.0) * ramp(330.0, 270.0, y));
        mid = max(mid, fpFill(dfTree(Q, vec2(232.0, 350.0), -60.0, 14.0, -12.0, bn), 4.0) * ramp(350.0, 280.0, y));
        mid = max(mid, fpFill(dfTree(Q, vec2(620.0, 330.0), 30.0, 9.0, 18.0, bn), 8.0) * ramp(330.0, 280.0, y) * 0.7);
        mid = max(mid, fpFill(dfTree(Q, vec2(612.0, 200.0), -60.0, 16.0, -10.0, bn), 10.0) * ramp(200.0, 120.0, y) * 0.85);
        mid = max(mid, 0.8 * fpFill(dfTree(Q, vec2(648.0, 345.0), -40.0, 10.0, -6.0, bn), 8.0) * ramp(345.0, 300.0, y));
        mid = max(mid, 0.7 * fpFill(dfTree(Q, vec2(694.0, 345.0), 40.0, 9.0, 34.0, bn), 8.0) * ramp(345.0, 300.0, y));
        // dark mid crown top centre: B (544-640, 32-96) averages (66,83,101), (544-608, 64-128) (76,96,119)
        mid = max(mid, 0.9 * fpFill((length((Q - vec2(585.0, 75.0)) / vec2(62.0, 52.0)) - 1.0) * 45.0 + 14.0 * fbm(Q * 0.05 + 2.0, 3), 12.0));
        mid *= 1.0 - 0.35 * (1.0 - wash);
        c = mix(c, atmoHaze(rgb(14.0, 24.0, 42.0) * (0.75 + 0.5 * smoothstep(-0.4, 0.4, fbm(Q * 0.06 + 8.0, 2))), 0.12), 0.8 * mid);   // darker than turn 6
        // canopy structure: twisting mid-depth limbs inside the foliage (zero lines of a warped noise give long
        // wandering branch silhouettes, thicker where the noise is slow). Culled below y 330 (exactly zero there).
        if (y < 330.0) {
            vec2 bq = Q + 18.0 * vec2(fbm(Q * 0.012 + 9.0, 2), fbm(Q * 0.012 + 13.0, 2));
            float lb = fbm(bq * vec2(0.018, 0.012) + 4.0, 3);
            float limbs = (1.0 - smoothstep(0.012, 0.03, abs(lb))) * smoothstep(-0.2, 0.2, fbm(bq * 0.01 + 7.0, 2))
                        * zone * ramp(330.0, 200.0, y);
            float limbs2 = 0.0;
            if (y < 260.0 && x > 150.0) {
                float lb2 = fbm(bq * vec2(0.03, 0.022) + 14.0, 3);
                limbs2 = (1.0 - smoothstep(0.03, 0.07, abs(lb2))) * smoothstep(-0.1, 0.3, fbm(bq * 0.015 + 19.0, 2))   // ~2-4 px wide
                       * ramp(150.0, 220.0, x) * ramp(260.0, 160.0, y);
            }
            // and a fine twig lace (~1-1.5 px) around the two crowns, where B is a dense dark net against the violet
            // light (x 680-1024, y 0-220 and x 150-470, y 0-130); zero lines of a finer warped noise, broken into pieces
            float tw3 = ramp(660.0, 740.0, x) * ramp(230.0, 150.0, y) + ramp(500.0, 440.0, x) * ramp(140.0, 80.0, y) * ramp(140.0, 190.0, x);
            float limbs3 = 0.0;
            if (tw3 > 0.003) {
                float lb3 = fbm(bq * 0.055 + 23.0, 3);
                limbs3 = (1.0 - smoothstep(0.015, 0.045, abs(lb3))) * smoothstep(-0.15, 0.25, fbm(bq * 0.03 + 29.0, 2)) * min(tw3, 1.0);
            }
            c = mix(c, atmoHaze(rgb(24.0, 30.0, 46.0), 0.25), 0.7 * max(max(limbs, 0.8 * limbs2), 0.65 * limbs3) * mix(1.0, wash, 0.5));
        }
        // near foliage (depth 0.2): sparser clumps in front of the mid trunks, so no trunk reads as a clean column
        if (zone > 0.003) {
            vec4 fb = dfFoliage(fw * 1.25 + 40.0, 7.0);
            float nb = fb.a * smoothstep(0.05, 0.35, fbm(Q * 0.012 + 31.0, 2));
            c = mix(c, atmoHaze(mix(fb.rgb * 0.8, fb.rgb * vec3(0.8, 1.0, 0.95), core), 0.2), 0.75 * nb * zone * mix(1.0, 0.95, core));
        }
        // dark canopy behind the right tree (x 740-1024, y 0-190): B is a dense dark-blue mass of leaves and branches
        // with violet-white light coming through small holes, not pale open sky. Clumps ~22 px, holes ~7 px.
        float cz = ramp(720.0, 820.0, x) * ramp(200.0, 110.0, y);
        if (cz > 0.003) {
            float mass = fbm(fw * 0.045 + 57.0, 3);
            float holes = fbm(fw * 0.15 + 61.0, 2);
            float dk = smoothstep(-0.3, 0.15, mass) * (1.0 - smoothstep(0.05, 0.3, holes));
            c = mix(c, atmoHaze(rgb(24.0, 30.0, 50.0), 0.18), 0.8 * dk * cz);
            c = mix(c, rgb(178.0, 170.0, 234.0), 0.45 * smoothstep(0.2, 0.45, holes) * smoothstep(-0.3, 0.2, mass) * cz);
        }
    }
    // layered misty undergrowth where the path recedes (x 380-800, y ~310-470): two soft dark masses at depths 0.4 and
    // 0.22 (no drawn leaves: the leaf dashes read as confetti), each with a soft, lumpy top edge, only faint
    // low-contrast texture, a few dim lit rims along its top, darker and more violet low down, dissolving into the
    // mist; drawn behind the far shafts, trees and roots so the shafts continue down into it. B (480-720, 250-410):
    // p10 (61-84, 71-116, 80-158), p50 (80-105, 116-138, 129-179): layered blue-violet, not a flat slab.
    if (y > 290.0 && y < 470.0 && x > 360.0 && x < 830.0) {
        float xm = ramp(370.0, 450.0, x + 20.0 * fbm(P * 0.02, 2)) * ramp(820.0, 740.0, x);
        for (int k = 0; k < 2; k++) {
            float fk = float(k);
            float top = (k == 0 ? 318.0 : 352.0) + 22.0 * fbm(vec2(x * 0.012 + 7.0 * fk, 1.0), 3) + 9.0 * fbm(vec2(x * 0.05, 3.0 + fk), 2)
                      + 4.0 * fbm(P * 0.08 + 5.0 * fk, 2);
            float cov = fpFill(top - y, 6.0) * xm;
            if (cov < 0.003) continue;
            float low = ramp(top + 10.0, top + 80.0, y);
            vec3 uc = mix(rgb(46.0, 54.0, 82.0), rgb(34.0, 32.0, 62.0), low) * (k == 0 ? 1.0 : 0.75);
            uc *= 0.85 + 0.3 * smoothstep(-0.4, 0.4, fbm(P * vec2(0.03, 0.05) + 9.0 * fk, 3));   // faint, large texture
            float rimL = ramp(10.0, 0.0, y - top) * smoothstep(0.1, 0.5, fbm(vec2(x * 0.03, 2.0 + fk), 2));
            uc = mix(uc, rgb(100.0, 104.0, 160.0), 0.35 * rimL);                                   // a few dim lit rims
            c = mix(c, atmoHaze(uc, k == 0 ? 0.4 : 0.22), cov);
        }
    }
    // turn 15 (measured: the clearing's detail contrast, std of image minus its 8x blur, was 9.5 against B's 12.6): the
    // far / mid trunks, limbs and foliage there are pushed away from the light field by 1.4x (darker trunks, brighter
    // dabs), only inside the clearing (soft mask), so they read through the mist
    float clb = fpClearing(P);
    if (clb > 0.003) { vec3 Lf = dfLight(P); c = max(Lf + (c - Lf) * (1.0 + 0.4 * clb), vec3(0.0)); }
    col = c;
}
// COMPONENT mist and light shafts (SOLO 2). Owner: ForestPlate. depth 0 = far (over the distant layers, behind the
// hero trees), depth 1 = near (the veil where the path dissolves into the mist, over the path, under the banks),
// depth 2 = ground mist over the bases of the trunk foot, banks, hill and far path (after the moss layer).
// MOTION (user request: a dynamic, misty looping scene; camera, geometry and textures stay still): only mist DENSITY,
// mist colour and shaft brightness move, through the harness's flowNoise / flowCurl (exact loop over LOOP, MIST scales
// it) and glowGain: mid fog ~16 px/s left-down with a slow curl (it also modulates the shafts), near veil ~13 px/s
// right-down, ground mist flowing toward the camera ~8-20 px/s and curling around the trunk and root feet, warm near
// the right mushrooms. At gT = 0 each field is a plain fbm of the same statistics as the old static one.
//
//   shafts: diagonal bands from upper right to lower left, direction (-0.53, 1) (x + 0.53 y constant); B's beams are
//     broad (30-60 px) and only a little brighter than the air (+5..12 levels), brightest at the top right, fading
//     below y ~450 and at the very top, broken along their length; cyan-white (112,148,188) added light.
//   near veil: the path end and the ground around the cat (x 380-760, y 360-470) sit in blue mist
//     (560,380) (90,127,166), (620,400) (93,130,166); no hard horizon: the veil thins downward over ~60 px.

void mistLayer(vec2 P, float px, float depth, inout vec3 col) {
    float x = P.x, y = P.y;
    if (depth < 0.5) {
        // beam centres measured on f01 as brightness peaks across u = x + 0.53 y (y 60-320, x 500-900):
        // u ~606, 655, 715, 775, 845, 888, each only +5..12 levels over a broad diagonal glow (u 640-790)
        // B (zoomed 3x on x 540-760, y 40-320): a few BROAD soft beams (30-60 px across) from the upper right, each only
        // a little brighter than the blue-violet air, crossing the far trunks and foliage diagonally; never a sheet.
        // Centres along u = x + 0.53 y ~ 610, 668, 740, 815; broken into long soft pieces by slow noise in the beam
        // frame (u across, y along; scales 1 : 1.5, no streaks).
        if (y > 470.0) return;                                          // beams, glow, dust and mid fog are zero below
        float u = x + 0.53 * y;
        float sh = 0.45 * exp(-sq((u - 610.0) / 26.0)) + 0.85 * exp(-sq((u - 668.0) / 34.0))
                 + 0.8 * exp(-sq((u - 740.0) / 42.0)) + 0.5 * exp(-sq((u - 815.0) / 36.0));
        sh *= ramp(470.0, 260.0, y) * ramp(-10.0, 70.0, y);
        if (sh > 0.0005) sh *= 0.25 + 0.9 * smoothstep(-0.35, 0.35, fbm(vec2(u * 0.011, y * 0.0075) + 3.0, 3));   // canopy interrupts each beam
        float glow = exp(-sq((u - 715.0) / 90.0)) * ramp(470.0, 300.0, y) * ramp(-20.0, 80.0, y);
        // MID FOG (moving): between the hero trees and around the root arches (drawn before them, after the distant
        // layers), drifting left and a little down at ~16 px/s, features ~120 px, 3 octaves, curling slowly in place.
        // Turn 12: a steep remap (distinct wisps and clear gaps, density ~0 over ~35 % of the field, not a wobbling
        // veil), up to 45 % cover, darker blue-grey off the beams and pale where a beam lights it, so the passing wisps
        // swing the local brightness both ways. One field also drives the shafts (+-45 %: a beam shows where there is
        // mist in it).
        // Turn 13 (video review: the fog in the central clearing swelled into a milky, upward-billowing plume and washed
        // the beams out): its wisps are 2:1 wider than tall (features ~160 x 80 px), drift mostly sideways (~16 px/s left,
        // ~2 px/s down) with only a small curl, cover is capped at 0.3 in the clearing (x 520-830, y 40-330) so the far
        // trunks stay readable, and the fog itself is only a little lighter inside a beam (the beams carry the light,
        // the fog no longer fills the gaps between them).
        float mfz = ramp(-10.0, 60.0, y) * ramp(460.0, 360.0, y) * ramp(260.0, 380.0, x);
        float md = 0.45;
        if (mfz > 0.003 || sh > 0.0005) {
            vec2 mq = P / vec2(160.0, 80.0);
            md = smoothstep(-0.08, 0.3, flowNoise(mq + flowCurl(mq, 5.0, 0.04), vec2(-16.0 / 160.0, 2.0 / 80.0), 5.0, 3));
        }
        sh *= 0.55 + 1.0 * md;
        if (mfz > 0.003) {
            // turn 14: the combined cover of far fog + mid fog + haze + ground mist over the far trunks in the clearing
            // stays under ~0.4 (fpMistBudget). Turn 15 (measured: the clearing had frozen, per-pixel swing median 5): the
            // mid fog is the mover there, thin wisps passing across the trunks with cover 0.05-0.3, in a light blue-grey
            // (lighter than the trunks it crosses, darker than the beams)
            float clearing = fpClearing(P);
            vec3 fogC = mix(rgb(84.0, 106.0, 146.0), rgb(128.0, 150.0, 188.0), clamp(0.6 * sh + 0.3 * glow, 0.0, 1.0));
            fogC = mix(fogC, rgb(118.0, 140.0, 180.0), clearing);
            float ma = min(mfz * mix(0.45 * md, 0.05 + 0.25 * md, clearing), 0.9 * fpMistBudget(P));
            col = mix(col, fogC, ma);
            gMistCov += ma;
        }
        // HIGH HAZE (moving, faint): drifting right across the canopy (y 0-160) at ~10 px/s, features ~200 px, 2 octaves,
        // up to 22 %, behind the hero crowns, visible in the canopy gaps and over the left forest
        float hz = ramp(170.0, 90.0, y) * ramp(100.0, 180.0, x);
        if (hz > 0.003) {
            float hd = smoothstep(-0.05, 0.35, flowNoise(P / 200.0, vec2(10.0, -1.0) / 200.0, 13.0, 2));
            float ha = min(0.22 * hz * hd, fpMistBudget(P));
            col = mix(col, mix(rgb(110.0, 132.0, 176.0), rgb(160.0, 176.0, 220.0), clamp(1.2 * sh, 0.0, 1.0) * (1.0 - 0.6 * fpClearing(P))), ha);
            gMistCov += ha;
        }
        // sparse dust motes caught in the beams (few, dim: the golden spores in lights.glsl carry the sparkle); the
        // cell lookup only where a beam is (cost; the dust is proportional to sh, so nothing visible is lost)
        float dust = 0.0;
        if (sh > 0.002) {
            vec4 dv = voronoi(P * 0.12, 1.0);
            dust = (1.0 - smoothstep(0.03, 0.1, dv.x)) * step(0.93, hash12(dv.zw)) * sh;
        }
        // the beams a little stronger than turn 2 (orchestrator: B's diagonal shafts are distinct), still broad and soft
        col += rgb(112.0, 148.0, 188.0) * (0.23 * sh + 0.05 * glow) + rgb(170.0, 190.0, 225.0) * 0.25 * dust;
    } else if (depth < 1.5) {
        // a ragged, broken top (no horizontal band where the path dissolves into the mist)
        float top = 345.0 + 30.0 * fbm(P * vec2(0.008, 0.02) + 4.0, 3) + 12.0 * fbm(P * 0.04 + 9.0, 2);
        float v = exp(-sq((x - 575.0) / 190.0)) * smoothstep(top - 10.0, top + 35.0, y) * ramp(480.0, 420.0, y + 20.0 * fbm(P * vec2(0.012, 0.03), 3));
        // B's mist where the path recedes is blue-violet and darker low down (not a flat cyan-grey), and broken
        vec3 mc = mix(rgb(96.0, 122.0, 168.0), rgb(78.0, 88.0, 138.0), ramp(380.0, 450.0, y));
        // the veil's wisps drift (moving): ~12 px/s to the right and ~6 px/s down, 2 octaves, so the path end breathes
        v *= 0.4 + 1.2 * smoothstep(-0.08, 0.3, flowNoise(P * vec2(0.01, 0.025), vec2(12.0 * 0.01, 6.0 * 0.025), 7.0, 2));
        v *= 0.55 + 0.9 * smoothstep(-0.3, 0.3, fbm(P * vec2(0.004, 0.009) + 31.0, 2));   // soft large-scale variation only
        mc *= 0.88 + 0.24 * smoothstep(-0.3, 0.3, fbm(P * 0.006 + 37.0, 2));
        col = mix(col, mc, clamp(0.35 * v, 0.0, 0.45));
    } else {
        // GROUND MIST over the bases (depth 2, drawn AFTER the trees, roots, path and banks; user feedback "fuse
        // everything, no feeling of things attached on top of the background"): low mist lies IN FRONT of the trunk
        // foot, the left bank's top edge, the hill top and the far path, so each fades into it over 30-70 px instead of
        // ending on the pool with a clean outline. Densest around y 340-430 near the pool, thinning upward and toward the
        // camera, its density varying at 60-200 px (no horizon line). Its colour is darker toward its lower part and
        // carries soft dark undergrowth shapes, so the pool is never the brightest flat band between two dark masses.
        // Turn 12: it also runs as thin wisps down the WHOLE path toward the camera (to y ~600, fading near the frame
        // bottom; the nearest foreground leaves, ferns and mushrooms are drawn after it and stay clear) and over the
        // left bank's foot; steeper remaps (distinct wisps, clear gaps) and small fast wisps (~55 px, ~30 px/s) riding on
        // the big slow ones, so the motion reads at 512 x 320.
        if (x < 130.0 || x > 990.0 || y < 170.0) return;                 // the mist is below ~0.5 % outside this box
        float prof = smoothstep(282.0, 350.0, y + 26.0 * fbm(P * vec2(0.008, 0.02) + 4.0, 3))
                   * (1.0 - smoothstep(415.0, 510.0, y + 24.0 * fbm(P * vec2(0.012, 0.02) + 9.0, 2)));
        float hx = smoothstep(285.0, 410.0, x + 30.0 * fbm(P * 0.01 + 2.0, 2)) * (1.0 - smoothstep(840.0, 975.0, x));
        // the path corridor (path.glsl's centre line and half width) and the left bank's foot beside it
        float xc = 490.0 - 0.2 * (y - 430.0), hwp = 73.0 + 0.85 * (y - 430.0);
        float pathM = (1.0 - smoothstep(0.8, 1.25, abs(x - xc) / max(hwp, 1.0))) * ramp(410.0, 455.0, y) * ramp(655.0, 620.0, y);   // to y ~620
        // Turn 13/14 (video review: the mist stopped abruptly at the banks, little reached the right tree): thin low wisps
        // spill over the left bank's top and the right hill's top (a ~70 px band from ~45 px above the traced edge to ~25
        // px below it, fading with height), around the central trunk's foot, the right tree's base and the root arches;
        // cover there up to ~0.35, lighter than the dark moss they cross
        float topL = fpPl6(x, vec2(0.0, 280.0), vec2(120.0, 288.0), vec2(210.0, 282.0), vec2(270.0, 300.0),
                           vec2(340.0, 335.0), vec2(460.0, 430.0));
        float topH = fpPl6(x, vec2(540.0, 415.0), vec2(650.0, 402.0), vec2(720.0, 404.0), vec2(780.0, 365.0),
                           vec2(850.0, 340.0), vec2(960.0, 290.0));
        float spill = max(ramp(topL - 48.0, topL - 6.0, y) * ramp(topL + 26.0, topL + 6.0, y) * ramp(140.0, 190.0, x) * ramp(480.0, 455.0, x),
                          ramp(topH - 48.0, topH - 6.0, y) * ramp(topH + 26.0, topH + 6.0, y) * ramp(525.0, 560.0, x) * ramp(985.0, 950.0, x));
        spill = max(spill, exp(-sq((x - 390.0) / 125.0) - sq((y - 302.0) / 48.0)));                  // central trunk foot
        spill = max(spill, exp(-sq((x - 310.0) / 140.0) - sq((y - 262.0) / 38.0)));                  // over the root flare / left bank top (turn 15)
        spill = max(spill, exp(-sq((x - 905.0) / 125.0) - sq((y - 218.0) / 45.0)));                  // right tree base
        spill = max(spill, 0.85 * exp(-sq((x - 800.0) / 150.0) - sq((y - 300.0) / 50.0)));           // around the root arches
        float zoneM = max(max(prof * hx, 0.75 * pathM), 0.85 * spill);
        if (zoneM < 0.003) return;                                       // cost: no flow noise where the mist cannot show
        // MOVING ground mist: it flows slowly toward the camera along the path (down-frame, ~8 px/s at the far end to
        // ~26 px/s near the camera) and curls in place around the trunk foot (420,335) and the root feet (700,345)
        float vy = mix(8.0, 26.0, ramp(380.0, 600.0, y));
        vec2 gq = P * vec2(0.006, 0.011);
        float curl = exp(-dot(P - vec2(420.0, 335.0), P - vec2(420.0, 335.0)) / 8100.0) + exp(-dot(P - vec2(700.0, 345.0), P - vec2(700.0, 345.0)) / 6400.0)
                   + exp(-dot(P - vec2(905.0, 214.0), P - vec2(905.0, 214.0)) / 6400.0);
        float var = 0.15 + 1.1 * smoothstep(-0.1, 0.3, flowNoise(gq + flowCurl(gq, 9.0, 0.15 * curl), vec2(2.0 * 0.006, vy * 0.011), 21.0, 3));
        float wsp = 0.35 + 1.0 * smoothstep(-0.05, 0.3, flowNoise(P / 55.0, vec2(8.0, 1.2 * vy + 6.0) / 55.0, 5.0, 2));   // small fast wisps
        float m = zoneM * var * wsp;
        if (m < 0.002) return;
        vec3 mc = mix(rgb(100.0, 126.0, 168.0), rgb(70.0, 84.0, 122.0), ramp(360.0, 470.0, y));
        mc = mix(mc, rgb(112.0, 130.0, 170.0), ramp(470.0, 560.0, y));       // the wisps over the near path stay pale
        float ug = smoothstep(0.1, 0.45, fbm(P * vec2(0.02, 0.035) + 51.0, 3)) * ramp(360.0, 395.0, y) * ramp(470.0, 430.0, y);
        mc = mix(mc, rgb(46.0, 56.0, 84.0), 0.45 * ug);                    // soft darker undergrowth shapes in the low mist
        // the drifting mist picks up the right mushrooms' warm light, breathing with their cap R1 (mushrooms.glsl clock)
        float mw = exp(-dot(P - vec2(835.0, 392.0), P - vec2(835.0, 392.0)) / 2500.0) * glowGain(80.0, 2.0, 0.3);
        float mainZ = clamp(1.5 * max(prof * hx, pathM), 0.0, 1.0);
        mc = mix(rgb(114.0, 138.0, 178.0), mc, mainZ);                      // the spill wisps read lighter than the moss under them
        mc = mix(mc, rgb(196.0, 170.0, 120.0), 0.22 * mw * wsp);
        float cap = 0.35 + 0.2 * mainZ;                                     // <= 0.35 where only the spill is
        col = mix(col, mc, min(clamp(0.45 * m, 0.0, cap), fpMistBudget(P)));   // and within the clearing's combined budget
    }
}
// COMPONENT hero trees (SOLO 3): central twisted tree, right gnarled tree, far-left mossy trunk. Owner: ForestPlate.
//
// Reference B f01 (all near depth, backlit by the mist):
//   central tree: two trunk lobes, x 355-460 and x 445-565 at the top (46,63,83), meeting at x 340-510 by y 200;
//     root flare to x 250 at y 190-330 with a paler foot (84,99,108); boughs up-left (380,50)-(195,5) and
//     (370,110)-(225,125), heavy bough up-right (520,70)-(670,-25); bright gap (360,132) (129,177,207), violet gap
//     (482,240) (119,148,206); bark: broad twisted ridges spiralling up, lichen-lit speckle, rim light on the right.
//     Fine branches radiate from a crown around (430,60), radius ~270, mostly up and to the sides.
//   right tree: trunk x 850-930 (58,74,94) flaring to x 830-975 at y 175-220; boughs to (720,5), (728,84), (880,-40),
//     (1060,15), (1060,48); crown network around (880,70), radius ~290, filling the top right.
//   far-left trunk: x 0-130 at the top narrowing to x 0-95 below y 200 (18,18,17), mossy, with golden-moss
//     branches across the top (40,30)-(330,5) (69,64,39) and (80,60)-(250,70).
//   material: matte bark, cool cyan rim from behind; colours near black-blue (36-60, 50-75, 68-95).

float trCentralD(vec2 Q, float bn) {
    float d = fpLimb(Q, vec2(415.0, 330.0), vec2(395.0, 180.0), vec2(405.0, -40.0), 54.0, 62.0, bn);   // left lobe
    // right lobe: x 470-570 at the top, curving down-left into x 420-480 by y 220 (traced on a 2x crop); the zone
    // x 470-560, y 150-280 right of it is B's violet backlit gap, not trunk
    d = fpSmin(d, fpLimb(Q, vec2(440.0, 300.0), vec2(470.0, 150.0), vec2(525.0, -40.0), 30.0, 56.0, bn), 14.0);
    d = fpSmin(d, (length((Q - vec2(335.0, 270.0)) / vec2(95.0, 66.0)) - 1.0) * 66.0, 22.0);       // root flare, left
    d = fpSmin(d, fpLimb(Q, vec2(520.0, 70.0), vec2(590.0, 30.0), vec2(670.0, -25.0), 26.0, 14.0, bn), 10.0);   // boughs
    d = fpSmin(d, fpLimb(Q, vec2(380.0, 50.0), vec2(300.0, 35.0), vec2(195.0, 5.0), 28.0, 14.0, bn), 10.0);
    d = fpSmin(d, fpLimb(Q, vec2(385.0, 130.0), vec2(300.0, 50.0), vec2(250.0, -50.0), 22.0, 26.0, bn), 14.0);   // top mass toward x ~220
    d = fpSmin(d, fpLimb(Q, vec2(370.0, 110.0), vec2(300.0, 95.0), vec2(225.0, 125.0), 13.0, 5.0, bn), 8.0);
    d = fpSmin(d, fpLimb(Q, vec2(300.0, 40.0), vec2(250.0, 60.0), vec2(200.0, 100.0), 10.0, 4.0, bn), 6.0);
    // two more limbs B shows leaving the crown to the upper right and drooping right (traced from dark shapes on f01)
    d = fpSmin(d, fpLimb(Q, vec2(500.0, 40.0), vec2(560.0, 10.0), vec2(640.0, -10.0), 12.0, 5.0, bn), 6.0);
    d = fpSmin(d, fpLimb(Q, vec2(470.0, 95.0), vec2(540.0, 85.0), vec2(600.0, 110.0), 9.0, 3.5, bn), 6.0);
    d = max(d, -((length((Q - vec2(360.0, 132.0)) / vec2(10.0, 42.0)) - 1.0) * 10.0));               // bright gap
    return d;
}

// Bark: B's trunks (zoomed 2x on x 300-620 and 760-1024, y 0-260) are dark, heavy and knobbly: broad rounded ridges
// that follow the limb (twist rad from vertical) and wander, split by SHORT dark fissures that break off (no long
// grain lines: those read as wood grain), the whole surface crusted with small mossy / lichen knobs (2-5 px) lit on
// their upper-right sides and dark between them, thick moss on the upper surfaces and in patches (dUp = SDF sampled
// 9 px above), lichen spots, sparse golden glints, a thin cool rim on the right edge (dRight = SDF 9 px to the right).
// Probed: body (46,63,83), fissures (18,24,34), lit ridges (80,98,118), rim (96,124,156), moss tops (60-100, 70-104, 50-70).
vec3 trBark(vec2 Q, float d, float dRight, float dUp, float twist, float seed) {
    vec2 q = rot2(twist) * Q;
    vec2 wq = vec2(fbm(q * 0.02 + seed + 2.0, 2), fbm(q * 0.02 + seed + 6.0, 2));
    vec2 fq = vec2(q.x * 0.045, q.y * 0.016) + 0.9 * wq + seed;      // ridges ~3:1 along the limb, wandering
    float f = fbm(fq, 3);
    float fr = fbm(fq + vec2(0.05, 0.0), 3);                            // the same field ~1.1 px to the right: relief
    float lump = fbm(Q * 0.035 + seed + 9.0, 3);                        // burls and bumps
    float relief = clamp(0.5 + 5.0 * (fr - f), 0.0, 1.0);              // right flank of each ridge lit
    // short fissures in the ridge valleys, broken into pieces by an isotropic mask
    float fiss = (1.0 - smoothstep(-0.32, -0.08, f)) * smoothstep(-0.2, 0.15, fbm(Q * 0.06 + seed + 11.0, 2));
    // crust of small knobs: isotropic noise, lit where it rises toward the upper right
    vec2 kq = Q * 0.3 + seed + 13.0;
    float k0 = fbm(kq, 2), k1 = fbm(kq + vec2(0.25, -0.25), 2);
    float knob = smoothstep(-0.25, 0.3, k0);
    float klit = clamp(0.5 + 4.0 * (k1 - k0), 0.0, 1.0);
    vec3 c = rgb(40.0, 54.0, 72.0) * (0.8 + 0.35 * lump);
    c = mix(c, rgb(78.0, 96.0, 116.0), 0.5 * relief * smoothstep(-0.1, 0.25, f));
    c *= 0.62 + 0.55 * knob;                                            // dark between the knobs
    c = mix(c, rgb(86.0, 100.0, 112.0), 0.35 * knob * klit);            // their lit upper-right sides
    c = mix(c, rgb(12.0, 16.0, 24.0), 0.85 * fiss);
    c *= 0.75 + 0.4 * smoothstep(-0.4, 0.4, fbm(Q * 0.015 + seed, 2));  // broad light and shade along the trunk
    // thick moss: on the upper surfaces and in patches over the bark, sitting in the furrows' shadow
    float up = smoothstep(-3.0, 4.0, dUp) * ramp(-16.0, -1.0, d) * smoothstep(-0.25, 0.25, fbm(Q * 0.03 + seed, 2));
    float patchM = smoothstep(0.1, 0.45, fbm(Q * 0.018 + seed + 17.0, 3)) * 0.75;
    vec3 moss = fpMoss(Q, 7.0, 0.65 + 0.3 * relief, seed + 3.0) * (1.0 - 0.5 * fiss);
    moss = mix(moss, dot(moss, vec3(0.3, 0.5, 0.2)) * vec3(0.85, 1.0, 1.2), 0.4);   // B's trunk moss is cool olive-grey
    c = mix(c, moss * (0.7 + 0.5 * knob), max(0.9 * up, patchM));
    vec4 sv = voronoi(Q * vec2(0.12, 0.07) + seed, 1.0);
    vec3 sh = hash32(sv.zw + seed);
    float spot = (1.0 - smoothstep(0.05, 0.25, sv.x)) * step(0.88, sh.x);
    c = mix(c, rgb(88.0, 104.0, 118.0), 0.45 * spot * (1.0 - fiss));
    c += rgb(255.0, 200.0, 110.0) * (1.0 - smoothstep(0.02, 0.1, sv.x)) * step(0.975, sh.y) * (0.5 + sh.z);   // golden glints
    c = mix(c, rgb(96.0, 124.0, 156.0), 0.45 * smoothstep(0.0, 3.0, dRight) * ramp(-7.0, -2.0, d));   // rim light
    return c;
}

// Twig spray: a connected fork tree growing from a bough end o in direction dir (radians, 0 = +x): 2 twigs, each
// forking into 2, each forking again into 2 (14 bent segments), lengths L, 0.7 L, 0.5 L, half-widths w -> 0.25 w.
// Returns an SDF (px). Culled outside 2.6 L of the origin.
float trSpray(vec2 P, vec2 o, float dir, float L, float w, float seed) {
    if (length(P - o) > 3.4 * L) return 1e3;
    float d = 1e3;
    for (int i = 0; i < 2; i++) {
        vec2 h1 = hash22(vec2(seed, float(i)));
        float a1 = dir + (float(i) - 0.5) * 0.9 + (h1.x - 0.5) * 0.4;
        vec2 u1 = vec2(cos(a1), sin(a1));
        vec2 e1 = o + u1 * L * (0.8 + 0.4 * h1.y);
        d = min(d, fpTube(P, o, mix(o, e1, 0.5) + vec2(-u1.y, u1.x) * (h1.x - 0.5) * 0.25 * L, e1, w, 0.65 * w));
        for (int k = 0; k < 2; k++) {
            vec2 h2 = hash22(vec2(seed + float(i) * 7.0, float(k) + 3.0));
            float a2 = a1 + (float(k) - 0.5) * 0.8 + (h2.x - 0.5) * 0.5;
            vec2 u2 = vec2(cos(a2), sin(a2));
            vec2 e2 = e1 + u2 * L * (0.55 + 0.3 * h2.y);
            d = min(d, fpTube(P, e1, mix(e1, e2, 0.5) + vec2(-u2.y, u2.x) * (h2.y - 0.5) * 0.2 * L, e2, 0.6 * w, 0.4 * w));
            for (int m = 0; m < 2; m++) {
                vec2 h3 = hash22(vec2(seed + float(i) * 7.0 + float(k) * 3.0, float(m) + 9.0));
                float a3 = a2 + (float(m) - 0.5) * 0.9 + (h3.x - 0.5) * 0.6;
                vec2 e3 = e2 + vec2(cos(a3), sin(a3)) * L * (0.35 + 0.3 * h3.y);
                d = min(d, fpTube(P, e2, mix(e2, e3, 0.5), e3, 0.4 * w, 0.25 * w));
                for (int q = 0; q < 2; q++) {                                  // finest twigs, ~1 px
                    vec2 h4 = hash22(vec2(seed + float(i) * 13.0 + float(k) * 5.0 + float(m) * 2.0, float(q) + 21.0));
                    float a4 = a3 + (float(q) - 0.5) * 1.0 + (h4.x - 0.5) * 0.7;
                    vec2 e4 = e3 + vec2(cos(a4), sin(a4)) * L * (0.25 + 0.3 * h4.y);
                    d = min(d, sdSegment(P, e3, e4) - 0.22 * w);
                }
            }
        }
    }
    return d;
}

// Many small twig sprays growing off a bough a -> b -> c at irregular intervals (n of them): each leaves the bough at
// 50-100 deg from it, alternately to either side, with a droop bias; reach ~25-45 px, 0.9-1.3 px thick. This is the
// dense, mostly small lace B shows along every limb. Returns an SDF (px); culled outside the bough's box.
float trBoughSprays(vec2 P, vec2 a, vec2 b, vec2 c, int n, float seed) {
    vec2 lo = min(min(a, b), c) - 60.0, hi = max(max(a, b), c) + 60.0;
    if (P.x < lo.x || P.y < lo.y || P.x > hi.x || P.y > hi.y) return 1e3;
    float d = 1e3;
    for (int k = 0; k < 12; k++) {
        if (k >= n) break;
        vec3 h = hash32(vec2(seed, float(k) + 0.5));
        float t = (float(k) + 0.2 + 0.6 * h.x) / float(n);
        vec2 o = mix(mix(a, b, t), mix(b, c, t), t);
        if (dot(P - o, P - o) > 3600.0) continue;                   // beyond any spray's reach (3.4 x 16 px < 60 px)
        vec2 T = mix(b - a, c - b, t);
        float side = (k - 2 * (k / 2)) == 0 ? 1.0 : -1.0;
        float dir = atan(T.y, T.x) + side * (0.9 + 0.8 * h.y);
        dir += 0.35 * sign(cos(dir)) * (0.5 + 0.5 * h.z);          // droop a little toward screen-down
        d = min(d, trSpray(P, o, dir, 9.0 + 7.0 * h.z, 0.9 + 0.4 * h.y, seed * 3.1 + float(k)));
    }
    return d;
}

// Distance (px) from the central tree's silhouette for treesLayer's soft occlusion in the mist beside it (seam A).
float trCentralDist = 1e3;

vec4 trCentral(vec2 P) {
    trCentralDist = 1e3;
    if (P.x < 120.0 || P.x > 720.0 || P.y > 380.0) return vec4(0.0);
    vec2 Q = P + 12.0 * vec2(fbm(P * 0.02, 2), fbm(P * 0.02 + 4.0, 2));
    float bn = fbm(Q * 0.035 + 21.0, 2);
    // ragged, mossy outline (seam A, user feedback: no clean continuous curve): small raggedness, moss clumps and
    // burls bulging past the edge (up to 7 px at ~30 px), and a fine clumpy fringe (~4 px)
    float rough = 4.0 * fbm(P * 0.09 + 3.0, 2) - 7.0 * smoothstep(0.15, 0.6, fbm(P * 0.035 + 11.0, 2))
                + 2.5 * fbm(P * 0.25 + 17.0, 2);
    float d = trCentralD(Q, bn) + rough;
    trCentralDist = d;
    // forking twig sprays at the bough ends and along the upper boughs (dir in radians, y down); every spray and bough
    // set reaches at most y ~197, so the whole block is skipped below y 200 (cost only, no visible change)
    float ds = 1e3;
    if (P.y < 200.0) {
    ds = trSpray(P, vec2(205.0, 0.0), -2.85, 26.0, 2.2, 1.0);
    ds = min(ds, trSpray(P, vec2(228.0, 122.0), 2.94, 22.0, 1.8, 2.0));
    ds = min(ds, trSpray(P, vec2(205.0, 98.0), 2.5, 18.0, 1.6, 3.0));
    ds = min(ds, trSpray(P, vec2(655.0, -18.0), -0.6, 24.0, 2.0, 4.0));
    ds = min(ds, trSpray(P, vec2(300.0, 28.0), -1.8, 22.0, 2.0, 5.0));
    ds = min(ds, trSpray(P, vec2(590.0, 22.0), -1.3, 22.0, 2.0, 6.0));
    ds = min(ds, trSpray(P, vec2(262.0, 66.0), 2.6, 18.0, 1.6, 7.0));
    // more sprays growing off the boughs at intervals (reaching up, sideways or drooping; each forks at 25-50 deg),
    // so the lace comes from the boughs themselves, not from points in the sky
    ds = min(ds, trSpray(P, vec2(340.0, 40.0), -1.95, 18.0, 1.5, 31.0));
    ds = min(ds, trSpray(P, vec2(262.0, 24.0), -2.25, 16.0, 1.4, 32.0));
    ds = min(ds, trSpray(P, vec2(318.0, 50.0), 2.3, 16.0, 1.3, 33.0));
    ds = min(ds, trSpray(P, vec2(330.0, 78.0), -2.6, 15.0, 1.3, 34.0));
    ds = min(ds, trSpray(P, vec2(298.0, 100.0), 2.25, 17.0, 1.4, 35.0));
    ds = min(ds, trSpray(P, vec2(252.0, 114.0), 2.75, 15.0, 1.3, 36.0));
    ds = min(ds, trSpray(P, vec2(560.0, 50.0), -1.35, 18.0, 1.5, 37.0));
    ds = min(ds, trSpray(P, vec2(622.0, 14.0), -0.95, 17.0, 1.4, 38.0));
    ds = min(ds, trSpray(P, vec2(604.0, 30.0), 0.45, 16.0, 1.3, 39.0));
    ds = min(ds, trSpray(P, vec2(540.0, 62.0), 1.2, 14.0, 1.2, 40.0));
    // dense small sprays all along every bough (B's lace)
    ds = min(ds, trBoughSprays(P, vec2(520.0, 70.0), vec2(590.0, 30.0), vec2(670.0, -25.0), 8, 61.0));
    ds = min(ds, trBoughSprays(P, vec2(380.0, 50.0), vec2(300.0, 35.0), vec2(195.0, 5.0), 9, 62.0));
    ds = min(ds, trBoughSprays(P, vec2(385.0, 130.0), vec2(300.0, 50.0), vec2(250.0, -50.0), 8, 63.0));
    ds = min(ds, trBoughSprays(P, vec2(370.0, 110.0), vec2(300.0, 95.0), vec2(225.0, 125.0), 7, 64.0));
    ds = min(ds, trBoughSprays(P, vec2(500.0, 40.0), vec2(560.0, 10.0), vec2(640.0, -10.0), 7, 65.0));
    ds = min(ds, trBoughSprays(P, vec2(470.0, 95.0), vec2(540.0, 85.0), vec2(600.0, 110.0), 6, 66.0));
    }
    float net = fpFill(ds, 0.6);
    // hanging moss strands under the boughs, at irregular spacing (noise zero crossings) and lengths 6-28 px; only
    // where they can exist (outside the tree, above y 240), so the two extra tree-SDF samples are skipped elsewhere
    float hang = 0.0;
    if (P.y < 240.0 && d >= 0.0) {
        float hn = gradientNoise(vec2(Q.x * 0.18, 1.3)) + 0.3 * gradientNoise(vec2(Q.x * 0.5, 4.1));
        float len = 8.0 + 30.0 * smoothstep(-0.3, 0.5, fbm(vec2(Q.x * 0.05, 2.0), 2));
        float above = trCentralD(Q - vec2(0.0, len), bn) + rough;
        hang = step(above, 0.0) * ramp(-10.0, 140.0, P.y) * ramp(240.0, 150.0, P.y)
             * (1.0 - smoothstep(0.04, 0.1, abs(hn))) * (0.4 + 0.6 * ramp(len, 0.0, d));
    }
    // edge softness varies 2-14 px along the silhouette (a mid-distance trunk seen through moving mist), and the foot
    // fades into the ground mist over ~40-60 px with a noise-broken line (seam B: it ended on a horizontal cut at
    // y ~330-350)
    float ew = mix(1.0, 7.0, smoothstep(-0.2, 0.45, fbm(P * 0.018 + 31.0, 2)));
    float footFade = ramp(368.0 + 18.0 * fbm(P * vec2(0.025, 0.02) + 7.0, 2), 300.0 + 18.0 * fbm(P * 0.03 + 9.0, 2), P.y);
    float a = max(max(fpFill(d, ew) * footFade, net), 0.8 * hang);
    if (a < 0.001) return vec4(0.0);
    float dr = trCentralD(Q + vec2(9.0, 0.0), bn) + rough;
    float du = trCentralD(Q - vec2(0.0, 9.0), bn) + rough;
    float twist = 0.15 + 0.3 * fbm(Q * 0.004 + 2.0, 2) - 0.6 * ramp(120.0, 30.0, P.y) * clamp((P.x - 430.0) / 80.0, -1.0, 1.0);
    vec3 c = trBark(Q, d, dr, du, twist, 21.0);
    // root flare (from y ~165 down): B (probed 15 px means over x 250-475, y 190-340) is all cool blue-grey mossy bark,
    // (45-90, 60-110, 75-135), not olive: big root lobes lit on their tops (dUp in trBark), lichen speckle, and a dark
    // cave-like hollow around (300-375, 205-270) (41,51,63) with a darker band under the lobes at y ~250-265
    float foot = ramp(165.0, 215.0, P.y + 25.0 * fbm(P * 0.03 + 5.0, 2)) * ramp(450.0, 385.0, P.x);
    float form = clamp(0.6 + 0.6 * smoothstep(-0.4, 0.4, fbm(P * 0.02 + 7.0, 2)) - 0.3 * ramp(280.0, 340.0, P.y), 0.3, 1.2);
    float lich = smoothstep(0.1, 0.5, fbm(P * 0.12 + 13.0, 2));
    vec3 fm = mix(c, rgb(52.0, 66.0, 82.0) * (0.8 + 0.4 * fbm(P * 0.05 + 3.0, 2)), 0.45);
    fm = mix(fm, rgb(88.0, 104.0, 122.0), 0.3 * lich);                           // lichen / frosted moss speckle
    c = mix(c, fm * form, 0.92 * foot);
    float hol = fpFill((length((P - vec2(322.0, 240.0)) / vec2(55.0, 34.0)) - 1.0) * 34.0 + 12.0 * fbm(P * 0.045 + 23.0, 3), 9.0);
    c = mix(c, rgb(22.0, 28.0, 38.0), 0.8 * hol * foot);
    // lit mound only where B shows it, (416-480, 160-256) ~ (75,95,125); before, it veiled the whole lower trunk
    c = mix(c, rgb(80.0, 100.0, 124.0), 0.3 * ramp(150.0, 190.0, P.y) * ramp(270.0, 235.0, P.y) * ramp(395.0, 425.0, P.x) * ramp(500.0, 470.0, P.x));
    c *= 1.0 - 0.3 * exp(-sq((P.x - 435.0) / 45.0) - sq((P.y - 130.0) / 70.0));   // B's trunk middle (400-470, 60-200) is darker
    c *= 0.62 + 0.38 * ramp(360.0, 470.0, P.x + 0.3 * P.y);                       // B's central trunk: dark left side
    c = mix(c, rgb(58.0, 76.0, 100.0), max(net, hang) * (1.0 - fpFill(d, 2.0)));                     // branches, strands (backlit)
    // light exchange at the silhouette (seam A): within ~16 px of the edge the dark bark lifts toward the mist, and
    // irregular mist wisps lie over the edge (0.1-0.45, broken by noise), so the edge is never one clean outline
    float edgeIn = ramp(-16.0, 0.0, d + 5.0 * fbm(P * 0.05 + 43.0, 2));
    float wisp = smoothstep(-0.1, 0.4, fbm(P * vec2(0.03, 0.05) + 41.0, 2));
    c = mix(c, rgb(98.0, 122.0, 168.0), (0.08 + 0.37 * wisp) * edgeIn);
    // and toward the foot the bark takes the low mist's colour (it stands in it)
    c = mix(c, rgb(86.0, 108.0, 150.0), 0.35 * ramp(290.0, 350.0, P.y));
    return vec4(c, a);
}

// Right tree, traced on a 2x crop of (600,0)-(1024,260) and a 4x crop of (800,0)-(1024,150): trunk x 850-905 at
// y 60-150 (centre ~877), wider (x 845-930) toward the root base at y ~210; it splits near y 60-100 into: a long
// bough up-left (865,92)-(790,70)-(650,30) forking at (740,55) toward (700,0); a lower bough left
// (862,100)-(790,88)-(728,92) with a fork to (740,120); a leader (878,70)-(880,30)-(870,-40) (x 860-900 at the top);
// an upper-left bough (858,60)-(820,40)-(800,-20); a bough up-right (895,70)-(915,20)-(960,-10); a bough right
// (900,100)-(950,70)-(1060,25) with forks up at (990,45) and down at (1000,50). B stays bright at (830-860,10-45),
// (980,40)-(1000,90) above the right bough and (930-1000,90-150) below it.
float trRightD(vec2 Q, float bn) {
    float d = fpLimb(Q, vec2(888.0, 215.0), vec2(885.0, 140.0), vec2(877.0, 60.0), 40.0, 26.0, bn);
    d = fpSmin(d, (length((Q - vec2(905.0, 200.0)) / vec2(70.0, 24.0)) - 1.0) * 24.0, 14.0);
    d = fpSmin(d, fpLimb(Q, vec2(865.0, 92.0), vec2(790.0, 70.0), vec2(650.0, 30.0), 16.0, 6.0, bn), 8.0);
    d = fpSmin(d, fpLimb(Q, vec2(740.0, 55.0), vec2(720.0, 30.0), vec2(700.0, -10.0), 7.0, 3.0, bn), 3.0);
    d = fpSmin(d, fpLimb(Q, vec2(862.0, 100.0), vec2(790.0, 88.0), vec2(728.0, 92.0), 14.0, 5.0, bn), 6.0);
    d = fpSmin(d, fpLimb(Q, vec2(780.0, 90.0), vec2(760.0, 105.0), vec2(740.0, 122.0), 6.0, 3.0, bn), 3.0);
    d = fpSmin(d, fpLimb(Q, vec2(878.0, 70.0), vec2(880.0, 30.0), vec2(870.0, -40.0), 22.0, 18.0, bn), 6.0);
    d = fpSmin(d, fpLimb(Q, vec2(858.0, 60.0), vec2(820.0, 40.0), vec2(800.0, -20.0), 12.0, 7.0, bn), 6.0);
    d = fpSmin(d, fpLimb(Q, vec2(895.0, 70.0), vec2(915.0, 20.0), vec2(960.0, -10.0), 14.0, 9.0, bn), 6.0);
    d = fpSmin(d, fpLimb(Q, vec2(900.0, 100.0), vec2(950.0, 70.0), vec2(1060.0, 25.0), 14.0, 7.0, bn), 6.0);
    d = fpSmin(d, fpLimb(Q, vec2(990.0, 45.0), vec2(1008.0, 20.0), vec2(1030.0, -5.0), 5.0, 3.0, bn), 3.0);
    d = fpSmin(d, fpLimb(Q, vec2(1000.0, 50.0), vec2(1020.0, 75.0), vec2(1045.0, 90.0), 5.0, 3.0, bn), 3.0);
    // a limb B shows leaving the trunk down-left toward the root arches (traced from dark shapes on f01)
    d = fpSmin(d, fpLimb(Q, vec2(840.0, 115.0), vec2(770.0, 118.0), vec2(712.0, 152.0), 10.0, 4.0, bn), 6.0);
    return d;
}

vec4 trRight(vec2 P) {
    if (P.x < 590.0 || P.y > 375.0) return vec4(0.0);
    vec2 Q = P + 10.0 * vec2(fbm(P * 0.025, 2), fbm(P * 0.025 + 7.0, 2));
    float bn = fbm(Q * 0.035 + 41.0, 2);
    float rough = 3.0 * fbm(P * 0.09 + 8.0, 2);
    float d = trRightD(Q, bn) + rough;
    // forking twig sprays at the bough ends and along the boughs (dir in radians, y down); they all end above y ~212,
    // so the block is skipped below y 215 (cost only, no visible change)
    float ds = 1e3;
    if (P.y < 215.0) {
    ds = trSpray(P, vec2(652.0, 30.0), -2.85, 26.0, 2.2, 11.0);
    ds = min(ds, trSpray(P, vec2(705.0, 34.0), -1.6, 22.0, 1.6, 22.0));
    ds = min(ds, trSpray(P, vec2(1028.0, -4.0), -1.2, 20.0, 1.5, 23.0));
    ds = min(ds, trSpray(P, vec2(1042.0, 90.0), 0.5, 18.0, 1.4, 24.0));
    ds = min(ds, trSpray(P, vec2(770.0, 64.0), -2.1, 18.0, 1.4, 25.0));
    ds = min(ds, trSpray(P, vec2(690.0, 60.0), 2.6, 18.0, 1.5, 26.0));
    ds = min(ds, trSpray(P, vec2(770.0, 92.0), -2.0, 18.0, 1.5, 27.0));
    ds = min(ds, trSpray(P, vec2(702.0, -8.0), -1.95, 22.0, 1.8, 12.0));
    ds = min(ds, trSpray(P, vec2(730.0, 92.0), 3.04, 22.0, 2.0, 13.0));
    ds = min(ds, trSpray(P, vec2(742.0, 121.0), 2.2, 16.0, 1.6, 14.0));
    ds = min(ds, trSpray(P, vec2(958.0, -8.0), -0.8, 22.0, 1.8, 15.0));
    ds = min(ds, trSpray(P, vec2(1050.0, 30.0), -0.3, 24.0, 1.8, 16.0));
    ds = min(ds, trSpray(P, vec2(1038.0, 119.0), 0.46, 18.0, 1.6, 17.0));
    ds = min(ds, trSpray(P, vec2(800.0, 44.0), -1.77, 22.0, 2.0, 18.0));
    ds = min(ds, trSpray(P, vec2(818.0, 38.0), -2.4, 20.0, 1.8, 19.0));
    ds = min(ds, trSpray(P, vec2(960.0, 66.0), -0.9, 18.0, 1.5, 20.0));
    ds = min(ds, trSpray(P, vec2(760.0, 34.0), -2.3, 20.0, 1.8, 21.0));
    // dense small sprays all along every bough (B's lace)
    ds = min(ds, trBoughSprays(P, vec2(865.0, 92.0), vec2(790.0, 70.0), vec2(650.0, 30.0), 11, 71.0));
    ds = min(ds, trBoughSprays(P, vec2(862.0, 100.0), vec2(790.0, 88.0), vec2(728.0, 92.0), 8, 72.0));
    ds = min(ds, trBoughSprays(P, vec2(858.0, 60.0), vec2(820.0, 40.0), vec2(800.0, -20.0), 6, 73.0));
    ds = min(ds, trBoughSprays(P, vec2(895.0, 70.0), vec2(915.0, 20.0), vec2(960.0, -10.0), 6, 74.0));
    ds = min(ds, trBoughSprays(P, vec2(900.0, 100.0), vec2(950.0, 70.0), vec2(1060.0, 25.0), 9, 75.0));
    ds = min(ds, trBoughSprays(P, vec2(878.0, 70.0), vec2(880.0, 30.0), vec2(870.0, -40.0), 6, 76.0));
    ds = min(ds, trBoughSprays(P, vec2(840.0, 115.0), vec2(770.0, 118.0), vec2(712.0, 152.0), 7, 77.0));
    }
    float lace = fpFill(ds, 0.6);
    // hanging moss strands, irregular spacing (noise zero crossings) and lengths 6-32 px; the extra tree-SDF sample
    // only where a strand can exist (outside the tree, above y 200)
    float hang = 0.0;
    if (P.y < 200.0 && d >= 0.0) {
        float hn = gradientNoise(vec2(Q.x * 0.18, 7.3)) + 0.3 * gradientNoise(vec2(Q.x * 0.5, 2.9));
        float len = 8.0 + 34.0 * smoothstep(-0.3, 0.5, fbm(vec2(Q.x * 0.05, 5.0), 2));
        float above = trRightD(Q - vec2(0.0, len), bn) + rough;
        hang = step(above, 0.0) * ramp(200.0, 160.0, P.y)
             * (1.0 - smoothstep(0.04, 0.1, abs(hn))) * (0.4 + 0.6 * ramp(len, 0.0, d));
    }
    float a = max(max(fpFill(d, 2.0), lace), 0.8 * hang);
    if (a < 0.001) return vec4(0.0);
    float dr = trRightD(Q + vec2(9.0, 0.0), bn) + rough;
    float du = trRightD(Q - vec2(0.0, 9.0), bn) + rough;
    float twist = -0.25 + 0.35 * fbm(Q * 0.004 + 5.0, 2) + 0.7 * ramp(110.0, 30.0, P.y) * clamp((P.x - 885.0) / 70.0, -1.0, 1.0);
    vec3 c = trBark(Q, d, dr, du, twist, 41.0);
    c = mix(c, rgb(58.0, 76.0, 100.0), max(lace, hang) * (1.0 - fpFill(d, 2.0)));                    // twigs, strands (backlit)
    c = mix(c, rgb(96.0, 116.0, 146.0), 0.2 * ramp(130.0, 200.0, P.y));   // lower trunk in the mist: B (832-930,160-200) (89,106,133)
    // light wrap: thin (B's boughs stay dark against the violet canopy; a wide wrap read as a pale, smooth tree)
    c = mix(c, rgb(110.0, 132.0, 180.0), 0.12 * ramp(-6.0, 0.0, d) * fpFill(d, 2.0));
    return vec4(c, a);
}

// Far-left dark mossy trunk and the golden-moss branches across the top left.
vec4 trLeft(vec2 P) {
    float x = P.x, y = P.y;
    if (x > 360.0 || y > 380.0) return vec4(0.0);
    float n = fbm(P * 0.03, 3);
    // B: the near-black mossy trunk fills x 0-~165 behind the fern down to y ~250 (the old ~92-125 px left a pale blue
    // patch behind the fronds), narrowing to ~92 below
    float tr = fpFill(x - (92.0 + 70.0 * ramp(275.0, 175.0, y) + 20.0 * ramp(60.0, 0.0, y) + 16.0 * n), 10.0) * ramp(380.0, 340.0, y);
    float br = fpFill(fpTube(P, vec2(40.0, 30.0), vec2(170.0, 15.0), vec2(330.0, 5.0), 30.0, 10.0) + 10.0 * n, 4.0);
    br = max(br, 0.8 * fpFill(fpTube(P, vec2(80.0, 60.0), vec2(170.0, 55.0), vec2(250.0, 70.0), 12.0, 5.0) + 6.0 * n, 3.0));
    // B: a near-black mossy mass behind the fern across the top-left (x 0-200, y 0-120), not open sky
    float mass = fpFill((length((P - vec2(85.0, 55.0)) / vec2(125.0, 68.0)) - 1.0) * 68.0 + 16.0 * fbm(P * 0.04 + 3.0, 3), 6.0);
    tr = max(tr, mass);
    float a = max(tr, br);
    if (a < 0.001) return vec4(0.0);
    // trunk: dark, dimly lit moss (B (0-100,160-240) ~ (58,63,63)); branches: blue-grey with golden moss (B (64-352,0-32) ~ (56,64,69))
    vec3 mt = mix(rgb(26.0, 28.0, 26.0), fpMoss(P, 9.0, 0.35, 3.0), 0.8) * mix(0.55, 1.0, ramp(20.0, 150.0, y));   // B (0-64,0-64) ~ (24,24,23)
    vec3 mb = mix(rgb(62.0, 72.0, 80.0), fpMoss(P, 9.0, 0.7 + 0.3 * ramp(90.0, 20.0, y) * ramp(40.0, 140.0, x), 5.0), 0.45);
    // exposure: the last light-map fit needed ~0.5x on the trunk at x 0-80, y 150-240 (gains clipped at 0.3) but more
    // than 1 just above it (y ~100) and on the boughs: darken only that stretch of the trunk
    mt *= 1.0 - 0.5 * ramp(120.0, 150.0, y) * ramp(110.0, 80.0, x);
    mt *= 1.0 - 0.45 * ramp(75.0, 35.0, y) * ramp(100.0, 70.0, x);    // the top-left corner also clipped at 0.3
    mb *= 1.0 - 0.5 * ramp(90.0, 40.0, y) * ramp(120.0, 70.0, x);     // (its boughs there too)
    return vec4(mix(mt, mb, br / max(a, 1e-3)), a);
}

void treesLayer(vec2 P, float px, inout vec3 col) {
    // one haze (atmoHaze), once per tree: hero trees stand at depth ~0.02 (B's trunks are darker than the air
    // colour, so a larger depth would lift them toward ATMO_COL and flatten them); the crowns toward the top of the
    // frame sit deeper in the backlit air, up to depth 0.165 (= the 28 % air mix B's upper crowns show).
    float up = ramp(130.0, 0.0, P.y);
    vec4 t = trCentral(P);
    // light exchange, bright side of seam A: a soft occlusion in the mist beside the trunk (15-40 px, max 14 %, broken)
    col *= 1.0 - 0.14 * ramp(40.0, 0.0, trCentralDist) * (1.0 - t.a) * (0.6 + 0.4 * smoothstep(-0.3, 0.3, fbm(P * 0.03 + 61.0, 2)));
    col = mix(col, atmoHaze(t.rgb, 0.02 + 0.145 * up * ramp(420.0, 340.0, P.x)), t.a);
    t = trRight(P);
    col = mix(col, atmoHaze(t.rgb, 0.02 + 0.07 * up), t.a);
    t = trLeft(P);
    col = mix(col, atmoHaze(t.rgb, 0.01), t.a);
}
// COMPONENT arching roots of the right tree (SOLO 4). Owner: ForestPlate.
//
// Reference B f01, traced on a 3x crop of (620,150)-(1000,380):
//   (a) centre lines (warped like the right tree so they meet its base):
//       upper arch A (farther): left foot (728,322) rising to the crest (810,205)-(860,198), then (910,205) to the
//         trunk base (955,230); body ~32-36 px; bright mist gap under it (800-860, 225-280).
//       lower arch B (nearer): left foot (680,345) rising through (730,285) to (800,282), along (870,280) to
//         (925,268); body ~24 px.
//       low arm C: (700,312) down to (640,342), ~16 px.
//   (b) top surface: lumpy moss catching warm light (90-120, 95-110, 70-80), uneven bumps 3-6 px.
//   (c) underside: dark blue-black body (26-40, 34-50, 46-64); a curtain of hanging moss/rootlets 20-60 px long
//       merges into a dark mass just below the root, then separates into uneven strands, so each arch reads 50-90 px
//       deep.
//   (d) a row of small golden lights along each crest (lights.glsl, rtCrestLights).
//   (e) the farther arch A is veiled by blue mist (~25 %) relative to B.

// Exact distances (no box cull): the rootlet curtain samples these up to ~100 px below the roots.
// Re-traced (turn 6, 2x crop of x 660-920, y 170-330): arch A's left foot comes down further left, at ~(728,322), and
// the arch is ~32-36 px thick; B's arches are darker and heavier than the old 24-26 px tubes.
float rtArchA(vec2 Q, float bn) {
    float d = fpLimbExact(Q, vec2(728.0, 322.0), vec2(752.0, 232.0), vec2(840.0, 213.0), 15.0, 17.0, bn);
    return fpSmin(d, fpLimbExact(Q, vec2(840.0, 213.0), vec2(905.0, 207.0), vec2(964.0, 240.0), 17.0, 19.0, bn), 7.0);
}
float rtArchB(vec2 Q, float bn) {
    float d = fpLimbExact(Q, vec2(678.0, 350.0), vec2(718.0, 288.0), vec2(775.0, 283.0), 13.0, 14.0, bn);
    d = fpSmin(d, fpLimbExact(Q, vec2(775.0, 283.0), vec2(840.0, 290.0), vec2(918.0, 302.0), 14.0, 16.0, bn), 6.0);
    return fpSmin(d, fpLimbExact(Q, vec2(712.0, 306.0), vec2(675.0, 318.0), vec2(638.0, 344.0), 8.0, 5.0, bn), 5.0);
}
float rtRootsD(vec2 Q, float bn) { return min(rtArchA(Q, bn), rtArchB(Q, bn)); }
vec2 rtWarp(vec2 P) { return P + 10.0 * vec2(fbm(P * 0.025, 2), fbm(P * 0.025 + 7.0, 2)); }   // the right tree's warp

// One arch: colour in rgb, coverage in a. sdf = its SDF; dUp = SDF 8 px above (top surface where > 0); dMass = SDF
// 20 px above (the dark mass merging just under the root); dAbove = SDF (distance + 4) px straight above (the root is
// directly above this pixel when < 0). Curtain: hanging clumps ~13 px wide, thick at the root and narrowing, lengths
// 15-85 px (cfc = position across the clump -0.5..0.5, L = its length), with fine wisps continuing past them.
vec4 rtArch(vec2 Q, float sdf, float dUp, float dMass, float dAbove, float cfc, float L, float wisp, float bn, float seed) {
    float top = smoothstep(-4.0, 4.0, dUp);
    float bump = 4.0 * smoothstep(-0.2, 0.5, fbm(Q * vec2(0.12, 0.2) + seed, 2)) * top;   // lumpy moss top
    // knots and burls all along the outline (B's arches are knotted, not smooth tubes): bulges ~15-25 px, up to 5 px
    float knot = 5.0 * smoothstep(0.1, 0.55, fbm(Q * 0.05 + seed + 4.0, 2)) - 2.0 * smoothstep(0.1, 0.5, fbm(Q * 0.09 + seed + 8.0, 2));
    float d = sdf - bump - knot;
    float fill = fpFill(d, 2.2);
    float below = max(d, 0.0);
    float under = 1.0 - smoothstep(-2.0, 0.0, dAbove);
    float mass = 1.0 - smoothstep(-6.0, 3.0 + 8.0 * fbm(Q * 0.06 + seed, 2), dMass);
    float t = below / L;
    float w = 0.42 * (1.0 - 0.75 * t);
    float clump = (1.0 - smoothstep(w - 0.1, w + 0.04, abs(cfc))) * step(t, 1.0);
    float wispy = wisp * step(below, 1.4 * L + 10.0) * (1.0 - 0.5 * t);
    float hang = under * max(clump, 0.7 * wispy);
    float curtain = max(mass, hang);
    float a = fill + (1.0 - fill) * 0.95 * curtain;
    if (a < 0.001) return vec4(0.0);
    vec3 c = trBark(Q, d, -10.0, -10.0, 1.45, seed);                    // fibres along the root
    c = mix(c, rgb(24.0, 32.0, 44.0), 0.6 * (1.0 - top));              // dark underside
    vec3 moss = mix(fpMoss(Q, 7.0, 1.0, seed + 2.0), rgb(96.0, 104.0, 82.0), 0.2);   // clumps: lit tops, shadowed sides
    c = mix(c, moss, 0.85 * top * ramp(-18.0, -4.0, sdf));
    vec3 cc = mix(rgb(16.0, 22.0, 32.0), rgb(54.0, 68.0, 88.0), smoothstep(0.2, 1.1, t) * (1.0 - mass));   // misty tips
    return vec4(mix(cc, c, fill), a);
}

void rootsLayer(vec2 P, float px, inout vec3 col) {
    if (P.x < 620.0 || P.x > 1000.0 || P.y < 160.0 || P.y > 440.0) return;
    vec2 Q = rtWarp(P);
    float bn = fbm(Q * 0.035 + 41.0, 2);
    // hanging clumps and fine wisps at IRREGULAR spacing: the cell coordinate is warped by a slow noise (spacing varies
    // ~2x, monotonic), clumps are present only where a slow mask allows (they gather in groups), and a few are very long
    float cx = Q.x / 9.0 + 2.2 * fbm(vec2(Q.x * 0.018, 3.0), 2) + 0.3 * sin(Q.y * 0.05) + 0.5 * bn;
    float hc = hash11(floor(cx) + 5.0), hp = hash11(floor(cx) + 17.0);
    float present = step(hp, 0.35 + 0.55 * smoothstep(-0.3, 0.3, fbm(vec2(Q.x * 0.012, 7.0), 2)));
    float L = (16.0 + 90.0 * hc * hc + 40.0 * step(0.92, hash11(floor(cx) + 29.0))) * present + 0.01;
    float cfc = (fract(cx) - 0.5) / (0.6 + 0.7 * hash11(floor(cx) + 41.0));   // clump widths vary per clump
    float hx = Q.x * 0.45 + 2.5 * fbm(vec2(Q.x * 0.04, 1.0), 2) + 0.45 * sin(Q.y * 0.1 + Q.x * 0.03) + 0.6 * bn;
    float wisp = (1.0 - smoothstep(0.25, 0.55, abs(fract(hx) - 0.5) * 2.0)) * step(0.45, hash11(floor(hx) + 9.0));
    // farther arch A first, veiled by more mist, then the nearer arch B over it, itself softly veiled
    float sa = rtArchA(Q, bn);
    // B keeps a bright gap under arch A around (820-865, 240-275), probed (840,250) (129,161,209): shorter curtain there
    vec4 A = rtArch(Q, sa, rtArchA(Q - vec2(0.0, 8.0), bn), rtArchA(Q - vec2(0.0, 20.0), bn),
                    rtArchA(Q - vec2(0.0, max(sa, 0.0) + 4.0), bn), cfc, L * (1.0 - 0.55 * exp(-sq((Q.x - 842.0) / 32.0))), wisp, bn, 61.0);
    A.rgb = atmoHaze(A.rgb * 0.65, 0.14);  // the farther arch: B's bodies are darker and heavier than a stronger air mix gave
    col = mix(col, A.rgb, A.a);
    float sb = rtArchB(Q, bn);
    vec4 B = rtArch(Q, sb, rtArchB(Q - vec2(0.0, 8.0), bn), rtArchB(Q - vec2(0.0, 20.0), bn),
                    rtArchB(Q - vec2(0.0, max(sb, 0.0) + 4.0), bn), cfc, 0.9 * L, wisp, bn, 71.0);
    B.rgb = atmoHaze(B.rgb * 0.65, 0.08);  // the nearer arch, darker too
    col = mix(col, B.rgb, B.a);
}
// COMPONENT path and soil (SOLO 5). Owner: ForestCode. Prefix pa.
//
// Reference B f01 (2x crop of x 300-700, y 380-640; 3x of x 340-640, y 380-520 and x 330-680, y 500-640; 5x nearest
// of x 360-560, y 470-560; per-row statistics over x 380-600; colours probed 3x3):
//   The path runs from the mist at the far end (x ~470-560, y ~420) down to the bottom of the frame, between the
//   left bank (edge ~ x 460 - 0.55 (y - 430)) and the right mound (edge ~ x 548 + 0.45 (y - 450)); it is drawn
//   under the banks across the whole width below the horizon (y 415) so no edge shows.
//   Surface (5x nearest crop): not smooth soil but a dense litter of crumpled flat leaves, strongly foreshortened
//     into horizontal flakes 15-60 px wide and 4-15 px tall: violet-grey bodies (70,66,96)-(92,88,120), lilac-silver
//     lit crests (150,150,175)-(200,200,225), near-black crevices between them (30,28,36)-(51,51,60); scattered
//     tan / peach pebbles and clods (150,128,104), olive-gold moss lumps and twigs (114,97,79)-(110,100,60) lying
//     along the path, a few pale grey-lilac leaves (170,165,190) and saturated violet petals; very many 1 px
//     white-blue dew sparkles. Row contrast (luminance std) 30-43, about 1.5x the previous render's.
//   Far end y 420-470: misty grey-blue (93,116,132) median, bright frosted crests (139,164,179)-(180,204,222), the
//     litter small; it dissolves into the mist above y ~450 (soft, noisy fade).
//   Middle y 470-580: the litter at full contrast, a lit band around (550,520), denser dark leaves on the left half.
//   Near y 580-640: out of focus, violet-blue / olive blur (35,37,39)-(85,80,109) with soft highlights.
//   Edges: both banks send ragged moss tongues (olive tufts with lit tips and dew points) into the path at several
//     scales; there is no straight edge anywhere.
//   Material: wet and glossy (the mist reflected on crests, more toward the far end), foreshortened: everything is
//   laid out on the ground plane of the shader's camera, so sizes shrink and flatten with distance.
//   Traced: palette, lit band, density zones, fade line, contrast per row. Procedural: every leaf, clod, twig,
//   petal, tongue and glint.
//   INFERRED (not observed in B): the cat covered x 440-532, y 340-446 of f01. Below the horizon the path there is
//   the same ground-plane litter and frosted sheen continued under the far mist fade (y 415-470); above it, the
//   distant / mist layers. Nothing cat-like is drawn; it is a plausible continuation only.

// Ground-plane coordinates of a pixel below the horizon: (X, Z) in He, plus the pixel footprint (dX, dZ).
// The shader's fixed camera (shader.glsl, SPEC.md), repeated because the scene harness has no camera:
// principal point (512, 415), focal 371 px, height 0.347 He.
const vec3 PA_CAM = vec3(512.0, 415.0, 371.0);
const float PA_H = 0.347;
vec4 paGround(vec2 P) {
    float dy = max(P.y - PA_CAM.y, 2.0);
    float Z = PA_H * PA_CAM.z / dy;
    float X = (P.x - PA_CAM.x) * Z / PA_CAM.z;
    return vec4(X, Z, Z / PA_CAM.z, Z * Z / (PA_H * PA_CAM.z));
}

// Crumpled fallen leaves on the ground, world cell size cell (He), density dens. Returns (coverage, across -1..1,
// along -1..1, tint hash) of the topmost leaf; soft = footprint in cell units; crk = its crumple facet shading
// (-1..1, from a noise in the leaf's own frame, so the creases turn with the leaf).
vec4 paLeaves(vec2 g, float cell, float dens, float soft, float seed, out float crk) {
    vec2 p = g / cell, ip = floor(p);
    vec4 r = vec4(0.0);
    float best = -1.0;
    crk = 0.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 id = ip + vec2(float(i), float(j));
        vec4 h = hash44(vec4(id, seed, 7.0));
        if (h.w > dens) continue;
        float an = 6.2832 * h.z;
        vec2 q = p - id - 0.5 - (h.xy - 0.5) * 0.9;                     // strong jitter: no rows
        q = vec2(cos(an) * q.x + sin(an) * q.y, -sin(an) * q.x + cos(an) * q.y);
        float L = 0.22 + 0.6 * h.x, W = L * (0.3 + 0.25 * h.y);          // sizes vary ~3.7x
        float u = clamp(q.x / L, -1.0, 1.0);
        float hw = W * sqrt(max(1.0 - u * u, 0.0)) * (1.0 - 0.3 * u);
        hw *= 0.8 + 0.25 * gradientNoise(q * 9.0 + h.xy * 40.0);          // crinkled, torn margin
        float d = max(abs(q.y) - hw, abs(q.x) - L);
        float cov = 1.0 - smoothstep(-soft, soft, d);
        if (cov > 0.01 && h.w > best) {
            best = h.w;
            r = vec4(cov, q.y / max(hw, 0.02), q.x / L, fract(h.w * 17.0 + h.y));
            crk = gradientNoise(q * vec2(5.0, 11.0) + h.zx * 30.0);
        }
    }
    return r;
}

// Soil height in world space (He): clods and lumps at two cell scales (so their sizes vary ~5x, no repeating unit),
// gravel, broad undulation.
float paH(vec2 g) {
    vec4 v1 = voronoi(g * 3.0 + 3.0, 1.0), v2 = voronoi(g * 10.0 + 7.0, 1.0);
    float c1 = (1.0 - smoothstep(0.0, 0.85, v1.x)) * (0.2 + 0.8 * hash12(v1.zw));
    float c2 = (1.0 - smoothstep(0.0, 0.75, v2.x)) * (0.1 + 0.9 * hash12(v2.zw + 3.0));
    return 0.55 * max(c1, 0.75 * c2) + 0.25 * fbm(g * 28.0 + 5.0, 2) + 0.35 * fbm(g * 3.5, 2);
}

// Low moss tufts in screen space (they stand up, so they are not foreshortened like the litter): olive cushions with
// lit tips, dark gaps, frost toward the far end and dew points. s = tuft size (px).
vec3 paMoss(vec2 P, float s, float lit, float frost) {
    float t = fbm(P / s * vec2(1.0, 1.6) + 41.0, 3) + 0.35 * gradientNoise(vec2(P.x * 0.45, P.y * 0.15) / s * 4.0);
    float tip = smoothstep(0.05, 0.45, t);
    vec3 c = mix(rgb(22.0, 22.0, 14.0), rgb(66.0, 62.0, 34.0), smoothstep(-0.35, 0.1, t));
    c = mix(c, rgb(128.0, 118.0, 62.0) * lit, tip);
    c = mix(c, rgb(118.0, 130.0, 140.0), frost * tip * 0.6);
    c += rgb(170.0, 188.0, 215.0) * fpDew(P, 0.6 * s + 1.5, 0.15, 41.0) * tip;
    return c;
}

void pathLayer(vec2 P, float px, inout vec3 col) {
    if (P.y < 400.0) return;
    vec4 G = paGround(P);
    vec2 g = G.xy;
    float fp = 0.6 * (G.z + G.w);                                   // pixel footprint, He
    float dof = ramp(575.0, 640.0, P.y);                             // near defocus
    float far = ramp(500.0, 430.0, P.y);
    float sharp = 1.0 - dof;
    // soil relief: clods, gravel, undulation; lit from the far end and the upper right (the mist light)
    float e = max(1.5 * fp, 0.003);
    float h0 = paH(g), hx = (paH(g + vec2(e, 0.0)) - h0) / e, hz = (paH(g + vec2(0.0, e)) - h0) / e;
    float lit = clamp(0.5 + 0.2 * (-0.35 * hx - 0.8 * hz), 0.0, 1.0);
    // moss tongues creeping in from both ragged edges, at several scales, plus patches inside
    // B's path is wider than the old one: left edge ~ x 430 at y 430, ~335 at y 520, ~300 at y 600
    float xc = 490.0 - 0.2 * (P.y - 430.0), hwp = 73.0 + 0.85 * (P.y - 430.0);
    float rag = 0.5 * fbm(g * vec2(4.0, 2.5) + 13.0, 3) + 0.3 * fbm(P * vec2(0.03, 0.06) + 3.0, 2)
              + 0.2 * fbm(P * 0.08 + 9.0, 2);                                      // ragged at three scales
    float tongue = smoothstep(0.82, 0.98, abs(P.x - xc) / hwp + rag);
    tongue = max(tongue, 0.9 * smoothstep(0.42, 0.55, fbm(g * 5.0 + 21.0, 3)));
    // wet sheen mask (screen space, see below) and lit tops: also needed by the sparkles over the tongues
    float wet = smoothstep(0.0, 0.4, fbm(P * vec2(0.05, 0.07) + 7.0, 3));
    float tops = smoothstep(0.55, 0.9, lit);
    // cost: where a moss tongue fully replaces the ground (tongue = 1, in focus) the soil and litter below it cannot
    // show; skip them (exactly no visible change: c is overwritten by the tongue moss there)
    vec3 c = vec3(0.0);
    if (!(tongue > 0.999 && dof < 0.001)) {
    float m = smoothstep(-0.4, 0.4, fbm(g * vec2(5.0, 3.5) + 2.0, 3));
    // B: warm brown / olive soil (the grey-violet version read flat)
    c = mix(rgb(18.0, 15.0, 12.0), rgb(84.0, 70.0, 56.0), lit * (0.7 + 0.3 * m));
    c = mix(c, rgb(78.0, 74.0, 48.0), 0.3 * smoothstep(0.2, 0.6, fbm(g * 6.0 + 9.0, 2)));         // olive patches
    c *= 0.3 + 0.7 * smoothstep(-0.1, 0.55, h0);                                                   // deep dark cavities (B p10 ~42)
    // tan / peach pebbles and clods on the tops
    float pb = smoothstep(0.55, 0.75, h0) * smoothstep(0.3, 0.5, fbm(g * 7.0 + 19.0, 2));
    c = mix(c, rgb(150.0, 128.0, 104.0) * (0.6 + 0.6 * lit), 0.7 * pb * sharp);
    // the litter: two sparse overlapping layers of crumpled flat leaves (the larger, paler ones and small dark ones),
    // strongly jittered and varied in size, over the clods: no woven mat
    float dens = 0.3 + 0.15 * ramp(30.0, -60.0, P.x - (470.0 + 0.4 * (P.y - 470.0)));
    float crk;
    for (int k = 0; k < 2; k++) {
        float fk = float(k);
        float cell = k == 0 ? 0.17 : 0.08;
        // litter in a ground frame with depth compressed 2x: the full foreshortening (~3.5:1 at mid path) turned every
        // leaf into a long horizontal flake and the path read as rippling water; B's litter reads ~1.5-2:1
        vec4 L = paLeaves(vec2(g.x, 0.5 * g.y) + 0.37 * fk, cell, dens * (k == 0 ? 0.8 : 1.2), fp / cell + 0.04 + 0.25 * dof, 3.0 + 2.0 * fk, crk);
        if (L.x < 0.003) continue;
        // body: violet-grey, a few brown / olive; the large ones often pale and curled; crumple facets lit or shaded
        vec3 lc = mix(rgb(56.0, 50.0, 54.0), rgb(104.0, 94.0, 108.0), L.w);       // grey-brown with a violet cast (saturated violet read as confetti)
        lc = mix(lc, rgb(86.0, 70.0, 56.0), step(0.88, L.w));
        lc = mix(lc, rgb(96.0, 90.0, 58.0), step(0.8, L.w) * step(L.w, 0.88));
        lc = mix(lc, rgb(150.0, 146.0, 172.0), (k == 0 ? step(0.8, fract(L.w * 7.0)) : 0.0) * (1.0 - 0.5 * far));   // a few pale curled leaves
        float fac = smoothstep(-0.25, 0.35, crk * 1.6);
        lc *= mix(0.55, 1.25, fac * sharp + 0.5 * dof);
        // lilac-silver lit crests on the raised crumples (no midrib groove, no lit rim line along the margin)
        float crest = smoothstep(0.55, 0.85, crk);
        lc = mix(lc, rgb(150.0, 150.0, 172.0), 0.45 * crest * sharp);
        c *= 1.0 - 0.45 * smoothstep(0.0, 0.5, L.x) * (1.0 - L.x);                                   // contact shade
        c = mix(c, lc, L.x * 0.95);
    }
    // saturated violet petals, small
    vec4 pt = voronoi(g / 0.05 + 17.0, 1.0);
    float petal = (1.0 - smoothstep(0.12, 0.2 + 2.0 * fp / 0.05, pt.x)) * step(0.97, hash12(pt.zw + 2.0)) * sharp;   // rare (B: a few)
    c = mix(c, rgb(110.0, 90.0, 160.0) * (0.8 + 0.4 * hash12(pt.zw)), 0.6 * petal);
    // olive-gold moss lumps, and short twigs at random angles (one per cell at most, sparse; no rows)
    vec4 tv = voronoi(g / 0.12 + 31.0, 1.0);
    vec3 th = hash32(tv.zw + 9.0);
    vec2 tl = g / 0.12 + 31.0 - (tv.zw + hash22(tv.zw));
    vec2 tdir = vec2(cos(6.2832 * th.x), sin(6.2832 * th.x));
    float tw = (1.0 - smoothstep(0.03, 0.07 + fp / 0.12, sdSegment(tl, -0.35 * tdir, 0.35 * tdir))) * step(0.78, th.y);
    float lump = smoothstep(0.35, 0.6, fbm(g * 9.0 + 51.0, 3));
    c = mix(c, rgb(112.0, 98.0, 62.0) * (0.7 + 0.5 * lit), 0.75 * max(tw, lump * 0.8) * sharp);
    // wet sheen: the mist reflected on the tops facing it. Sampled in SCREEN space at a small, nearly isotropic scale
    // and gated by the lit tops: the old world-space sheen was stretched ~3.5:1 by the foreshortening into long
    // smooth horizontal bands, and the path read as water.
    float band = exp(-sq((P.x - (520.0 + 0.6 * (P.y - 470.0))) / 45.0)) * ramp(470.0, 520.0, P.y) * ramp(580.0, 525.0, P.y);
    c = mix(c, rgb(150.0, 164.0, 186.0), clamp((0.05 + 0.3 * far + 0.25 * band) * wet * tops, 0.0, 0.6));
    // B's path is not uniformly lit: broad dapples of light and shade (screen space, 1.6:1, never long bands), warm
    // highlights where the golden lights and the mound's glow fall, cool silver ones in the mist light
    float dap = smoothstep(-0.35, 0.4, fbm(P * vec2(0.012, 0.019) + 31.0, 3));
    c *= 0.6 + 0.75 * dap;
    float warmZ = smoothstep(0.1, 0.5, fbm(P * vec2(0.016, 0.024) + 41.0, 2)) * (1.0 - far);
    c = mix(c, c * vec3(1.3, 1.05, 0.72), 0.55 * warmZ * tops * dap);
    }
    if (tongue > 0.003) {
        // dark moss lips that stay dark right up to the far end (B keeps them on both sides of the path end); two fixed
        // tuft sizes blended by distance (a size varying with y would rescale the noise into stripes)
        float lt = 0.6 + 0.35 * lit;
        vec3 mc = mix(paMoss(P, 3.5, lt, 0.3 * far), paMoss(P, 8.0, lt, 0.3 * far), ramp(440.0, 560.0, P.y));
        c *= 1.0 - 0.35 * smoothstep(0.0, 0.5, tongue) * (1.0 - tongue);                             // tongue shadow
        c = mix(c, mc, tongue * (1.0 - 0.6 * dof));
    }
    // dew sparkles: many 1 px white-blue points on crests and the wet sheen
    vec4 sp = voronoi(P / 3.2 + 11.0, 1.0);
    float gl = (1.0 - smoothstep(0.05, 0.22, sp.x)) * step(0.72, hash12(sp.zw)) * sharp;
    c += rgb(200.0, 208.0, 240.0) * gl * (0.25 + 0.5 * wet + 0.4 * tops) * (1.0 - 0.6 * tongue);
    // value contrast at 2-20 px (B: a granular surface, strong small highlights, deep dark gaps): clods ~10 px in
    // screen space and fine grit, both isotropic, dark pits and lit grains; fading with the near defocus and the far end
    float grit = fbm(P * 0.32 + 61.0, 2), clod = smoothstep(-0.3, 0.3, fbm(P * 0.1 + 67.0, 2));
    float gw = sharp * (1.0 - 0.6 * far) * (1.0 - tongue);
    c *= mix(1.0, (0.45 + 0.9 * clod) * (0.7 + 0.6 * smoothstep(-0.3, 0.3, grit)), gw);
    c += rgb(176.0, 164.0, 140.0) * 0.35 * smoothstep(0.3, 0.55, grit) * clod * tops * gw;   // small warm highlights on lit grains
    // B's strongly lit centre strip (x ~480-600, y 470-560): the wet litter there catches the mist light as many small
    // pale violet-white highlights on the lit grains, over a generally lighter ground; not a smooth sheen
    float strip = exp(-sq((P.x - (540.0 + 0.3 * (P.y - 515.0))) / 55.0) - sq((P.y - 515.0) / 48.0)) * sharp * (1.0 - tongue);
    c *= 1.0 + 0.45 * strip;
    c = mix(c, rgb(196.0, 192.0, 226.0), 0.6 * strip * smoothstep(0.15, 0.45, grit) * (0.4 + 0.6 * tops));
    // seams C and E (user feedback: the path's edges read as cut lines against the banks): within ~30 px of each bank
    // edge the ground is a darker damp band (contact shade of the moss, wet soil), broken by noise, so the bank and its
    // blade fringe (moss.glsl) sit IN the ground. The edges are the banks' base lines (moss.glsl) plus their mean offset.
    float eL = fpPl6(P.y, vec2(380.0, 470.0), vec2(430.0, 440.0), vec2(480.0, 370.0), vec2(530.0, 330.0),
                     vec2(590.0, 305.0), vec2(640.0, 292.0)) + 14.0;
    float eR = 548.0 + 0.45 * (P.y - 450.0) - 6.0;
    float damp = max(ramp(34.0, 0.0, P.x - eL), ramp(34.0, 0.0, eR - P.x)) * ramp(410.0, 450.0, P.y);
    damp *= 0.55 + 0.45 * smoothstep(-0.3, 0.3, fbm(P * 0.035 + 71.0, 2));
    c *= 1.0 - 0.38 * damp;
    // near defocus: broad violet-blue / olive blur with soft highlights
    float nb = fbm(P * vec2(0.02, 0.05) + 3.0, 3);
    vec3 soft3 = mix(rgb(34.0, 36.0, 42.0), rgb(80.0, 76.0, 104.0), smoothstep(-0.3, 0.4, nb));
    soft3 = mix(soft3, rgb(70.0, 66.0, 40.0), 0.5 * smoothstep(0.1, 0.5, fbm(P * 0.025 + 8.0, 2)));
    soft3 += rgb(60.0, 60.0, 80.0) * smoothstep(0.35, 0.6, fbm(P * 0.04 + 1.0, 2));
    c = mix(c, soft3, 0.6 * dof);
    // the one haze, at the ground's own distance: depth ~0.005 at the frame bottom to 0.24 at the far end; near the
    // camera almost none (even 0.03 lifted B's near-black crevices to ~(17,24,35) before the map: the near ground's
    // p10 read 47 against B's 35)
    // exposure: the last light-map fit needed ~1.85x on the path (x 380-640, y 420-520); applied here, before the haze
    c = atmoHaze(c * mix(1.85, 1.1, dof), clamp(0.03 * G.y - 0.012, 0.0, 0.24));
    // dissolve softly into the mist at the far end (a long, broken fade, not a cut at the mist pool)
    float fade = smoothstep(408.0, 498.0, P.y + 28.0 * fbm(P * vec2(0.012, 0.03), 3));
    col = mix(col, c, fade);
}
// COMPONENT moss banks and mounds (SOLO 6). Owner: ForestCode. Prefix ms.
//
// Reference B f01 (3x crops of x 150-470, y 250-480 and x 560-900, y 330-580; colours probed 3x3):
//   LEFT BANK under the ferns and mushrooms, top edge (0,280) (120,288) (210,282) (270,300) (340,335) (460,430),
//     right edge along the path, x ~ 460 - 0.55 (y - 430) below that. Near-black crevices (11,11,9) at (60,380),
//     dark olive (31,29,20)-(53,52,40), lit olive-gold cushions (67,62,37)-(105,106,80), brightest at the mushroom
//     foot. Toward the central tree foot (x 230-460, y 300-440) it fades into blue mist-lit undergrowth with small
//     leaves (105,125,136), (85,110,139), (72,78,89).
//   RIGHT BANK + HILL behind the right mushrooms: top (540,415) (650,402) (720,404) (780,365) (850,340) (960,290),
//     rising to the right bank whose edge runs (1060,60) (1000,120) (980,175) (950,215) (910,300) (880,340): dark
//     (30,31,32)-(49,51,58), moss-lit rim along the top edge (62,64,65), dew-frosted grey-green near the path end.
//   YELLOW MOUND (the brightest moss, nearer the camera), top edge (560,462) (600,445) (650,455) (700,468)
//     (790,480) (850,515): cushions lit yellow-olive (135,124,52) at (700,500), (76,68,32) in shade, silver-blue
//     dew frosting on the upper surfaces (82,88,90)-(127,136,140), dark (44-49) crevices, its foot (y > 550)
//     out of focus and near black (22,22,18) with violet blur.
//   Material: dense fibrous cushions, each lit on its upper side by the warm back light; fine hair-like fibres;
//   strands hanging from overhangs; tiny dew points that sparkle on the lit tops. Cushions get smaller with
//   distance (toward the path end) and bluer with mist.
//   Per-region percentiles of B (p10 / p50 / p90): mound (27,28,29) / (81,76,49) / (169,169,118); hill (40,46,56) /
//     (65,80,94) / (80,129,162); left bank (35,34,27) / (85,77,76) / (104,141,184). The previous render was much
//     flatter (p10 56-70, p90 97-131); the voronoi-cushion attempt after it read as reptile scales (cell outlines),
//     so the texture is now a soft height field with no cells and no outlines (msMoss).
//   Traced: bank outlines, lit zones, mound cushion lobes, palette. Procedural: the height-field moss, the lumpy top
//   edges and overhanging clumps of the banks, their contact shade on the path, the misty undergrowth behind the hill
//   (a soft dark mass, hazed), the blue mist tint toward the tree foot, hanging strands, the broken mist pool.
//   Haze: one atmoHaze per region at small depths (left bank 0.006, mound 0.006, hill 0.025): B's moss is darker than
//   the air colour, so more haze would lift its hollows above B. The mist pool is now confined to the path end.

// Moss texture as a soft height field, never a cell net (B's moss has no outlines). s = typical clump size (px),
// lit = 0..1+ light, frost = 0..1 silver dew frosting, seed.
//   big lumps (~4 s, 60-150 px) from domain-warped fbm + mid clumps whose size drifts 3x across the surface
//   (smooth bumps of fbm at a locally varying scale) + fine grain; shaded by the slope toward the upper-right light
//   (one extra sample along the light direction, wrapped), darkened in broad low-frequency hollows; fine upright /
//   stringy fibre noise on top; sparse tiny dew points and gold glints on the lit tops.
// B: p10 (27,28,29) hollows, p50 (81,76,49) olive, p90 (169,169,118) lit golden-green tufts, p98 dew (167,198,211).
// Mid clumps of two fixed sizes (0.6 s and 1.5 s) blended by a slow mask: their size varies ~3x across the surface
// without rescaling the coordinates (a spatially varying scale factor makes concentric "fingerprint" rings).
float msHF(vec2 P, float s, vec2 warp, float km, float seed) {
    float big = fbm(P / (4.0 * s) + warp + seed, 3);
    float m1 = fbm(P / (0.45 * s) + 2.0 * warp + seed + 3.0, 3), m2 = fbm(P / (1.8 * s) + warp + seed + 13.0, 3);   // 4x size range
    float mid = smoothstep(-0.3, 0.5, mix(m1, m2, km));
    return 0.55 * big + 0.35 * mid + 0.1 * fbm(P / (0.3 * s) + seed + 7.0, 2);
}
// Golden stringy strands in msMoss: on (1) only for the left bank near the mushrooms; on the right hill they read as
// hard bright streaks. Set by the caller around its msMoss call.
float msStr = 0.0;
// Fibre strength (0.3 = the banks' soft tufts; 1.0 = B's stringy upright mound moss) and the lit-tuft colour; set by
// the caller around its msMoss call (the mound: stringy and yellow-green, not orange-gold blotches).
float msFib = 0.3;
vec3 msLitCol = vec3(0.48, 0.34, 0.027);   // = rgb(184, 158, 46)
// Scale on msMoss's sparkle points (0..1 per pixel); the left bank sets a clustered mask (its even white specks read
// as speckle); 1 elsewhere.
float msPtK = 1.0;
// Nearness defocus (0..1): fades the 1-3 px fibre detail (the 10 px+ clumps stay); the left bank sets it below y 480
// (user: a little blur on the front objects, shallow depth of field); 0 elsewhere.
float msBlur = 0.0;
vec3 msMoss(vec2 P, float s, float lit, float frost, float seed) {
    vec2 w1 = P / (4.0 * s);
    vec2 warp = 0.7 * vec2(fbm(w1 * 0.7 + seed, 2), fbm(w1 * 0.7 + seed + 5.0, 2));
    float km = smoothstep(-0.3, 0.3, fbm(P / (6.0 * s) + seed + 11.0, 2));
    float h = msHF(P, s, warp, km, seed);
    float e = max(0.12 * s, 1.5);
    float dl = (msHF(P + e * vec2(0.5, -0.85), s, warp, km, seed) - h) / e * s;   // slope toward the light
    float shade = clamp(0.45 + 0.9 * dl, 0.0, 1.0);
    float hb = smoothstep(-0.25, 0.55, h);                                  // tops vs low parts
    float hollow = smoothstep(-0.5, 0.1, fbm(P / (5.0 * s) + seed + 21.0, 2) + 0.6 * h);   // broad dark hollows
    // fine fibres: short tufts, two fixed lean directions (+-20 deg from upright) blended by a patch mask and broken
    // into tufts by a clump mask, so no single direction runs across a bank (that read as corduroy)
    float fx = P.x + 2.0 * fbm(P * 0.03 + seed, 2) + 7.0 * fbm(vec2(P.x * 0.02, P.y * 0.008) + seed * 2.3, 2);
    vec2 fa = mat2(0.94, 0.34, -0.34, 0.94) * P, fb = mat2(0.94, -0.34, 0.34, 0.94) * P;
    float fib = mix(gradientNoise(vec2(fa.x * 0.45, fa.y * 0.16) + seed * 3.0), gradientNoise(vec2(fb.x * 0.4, fb.y * 0.14) + seed * 5.0),
                    smoothstep(-0.2, 0.2, fbm(P * 0.03 + seed + 31.0, 2)));
    fib *= smoothstep(-0.3, 0.3, fbm(P * 0.09 + seed + 37.0, 2)) * (1.0 - msBlur);
    float t = lit * (0.15 + 0.85 * shade) * (0.3 + 0.7 * hb) * hollow * (1.0 - 0.5 * msFib + msFib * fib);
    // saturated gold-olive on the lit tops, deeper hollows (B: richer golden highlights, deeper shadows)
    vec3 c = mix(rgb(6.0, 6.0, 4.0), rgb(36.0, 32.0, 17.0), smoothstep(0.0, 0.3, t));
    c = mix(c, rgb(84.0, 74.0, 28.0), smoothstep(0.3, 0.65, t));
    c = mix(c, msLitCol, smoothstep(0.65, 1.1, t));                              // lit tufts
    // golden stringy strands hanging over the lit parts
    float str = 1.0 - smoothstep(0.0, 0.05, abs(fbm(vec2(fx * 0.06, P.y * 0.022) + seed * 1.3, 2)));
    c = mix(c, rgb(150.0, 128.0, 64.0), 0.2 * msStr * str * clamp(lit - 0.4, 0.0, 1.0) * hb);   // faint (they read as wires)
    // silver-blue dew frosting on the lit tops; sparse tiny dew points and gold glints
    float fr = frost * shade * hb * smoothstep(-0.2, 0.3, fbm(P * 0.05 + seed * 2.0, 2));
    c = mix(c, rgb(118.0, 130.0, 140.0) * (0.85 + 0.3 * fib), 0.5 * fr);
    vec4 sp = voronoi(P / 4.5 + seed * 7.0, 1.0);
    vec2 hs = hash22(sp.zw + seed);
    float pt = (1.0 - smoothstep(0.0, 0.16, sp.x)) * step(0.9, hs.x) * hb * shade * msPtK;
    c += mix(rgb(175.0, 196.0, 220.0), rgb(200.0, 170.0, 90.0), step(0.6, hs.y)) * pt * (0.3 + 0.5 * lit + 0.3 * frost);
    // exposure: the last light-map fit needed ~2.2-2.4x on every moss region (base far darker than B); applied here
    // so the map only nudges
    return c * 2.2;
}

// Mist at the path end: blue veil over the far moss, only right where the path meets the mist (x 430-700, y 340-430);
// the hill and the right bank keep their dark, contrasty values as in B.
vec3 msMist(vec2 P, vec3 c) {
    float m = exp(-sq((P.x - 540.0) / 120.0) - sq((P.y - 372.0) / 45.0));
    m *= 0.55 + 0.9 * smoothstep(-0.4, 0.4, fbm(P * vec2(0.012, 0.03) + 17.0, 3));   // broken, drifting veil, no band
    return mix(c, rgb(84.0, 102.0, 152.0), clamp(0.5 * m, 0.0, 0.6));
}

// Grass blades and thin moss tufts standing up from an edge (seams C, D, E; user feedback: no clean outline where a
// bank or the hill meets the mist / path). Two jittered sets of thin blades with different cell sizes and offsets
// (no rows), each rooted at a random point in its cell, 4-30 px long, leaning and curving a little at random,
// tapering to its tip. Returns coverage; tip = 0 root .. 1 tip of the topmost blade. Callers gate it to a band.
float msBlades(vec2 P, float seed, out float tip) {
    float cov = 0.0;
    tip = 0.0;
    for (int k = 0; k < 2; k++) {
        float fk = float(k);
        vec2 cs = vec2(3.6 + 1.9 * fk, 13.0 + 9.0 * fk);
        vec2 off = vec2(0.37, 0.71) * fk + seed;
        vec2 id = floor(P / cs + off);
        for (int j = 0; j < 3; j++) {                                  // the blade may be rooted up to 2 cells below
            vec2 cid = id + vec2(0.0, float(j));
            vec3 h = hash32(cid + 13.7 * fk + seed);
            vec3 h2 = hash32(cid + 41.0 + seed);
            if (h2.z > 0.8) continue;                                  // empty cell
            vec2 R = (cid - off + vec2(0.2 + 0.6 * h.x, 0.3 + 0.6 * h.y)) * cs;
            float L = min(4.0 + 26.0 * h.z * sqrt(h.z), 2.2 * cs.y);
            float s = R.y - P.y;
            float t = s / L;
            float bx = R.x + (h2.x - 0.5) * 0.6 * s + 0.25 * L * (h2.y - 0.5) * t * t;
            float w = mix(0.8, 0.25, clamp(t, 0.0, 1.0));
            float b = (1.0 - smoothstep(w - 0.5, w + 0.6, abs(P.x - bx))) * ramp(-0.08, 0.02, t) * ramp(1.0, 0.85, t);
            if (b > cov) { cov = b; tip = clamp(t, 0.0, 1.0); }
        }
    }
    return cov;
}

// Left bank (coverage in a). Its path-side edge breaks into clumps that overhang the path; shadow = the contact
// shade those clumps throw on the path just outside the edge, and the soft occlusion in the mist above its top edge.
vec4 msLeftBank(vec2 P, out float shadow) {
    float x = P.x, y = P.y;
    shadow = 0.0;
    if (x > 610.0 || y < 200.0) return vec4(0.0);                      // wide enough for the edge noise and the spill
    float n = fbm(P * 0.04 + 2.0, 3);
    // top edge: the traced line broken by lumps of 2-3 sizes that rise above it, and a hairy fringe of upright tufts
    float top = fpPl6(x, vec2(0.0, 280.0), vec2(120.0, 288.0), vec2(210.0, 282.0), vec2(270.0, 300.0),
                      vec2(340.0, 335.0), vec2(460.0, 430.0)) + 12.0 * n
              - 16.0 * smoothstep(-0.1, 0.5, fbm(vec2(x * 0.022, 3.0), 3)) - 7.0 * smoothstep(0.0, 0.5, fbm(vec2(x * 0.07, 9.0), 2))
              - 26.0 * smoothstep(-0.1, 0.5, fbm(vec2(x * 0.015, 7.0), 2)) * ramp(280.0, 340.0, x)   // big lumps: no straight run to the path
              - 6.0 * smoothstep(0.1, 0.7, gradientNoise(vec2(x * 0.3, 5.0))) - 3.0 * smoothstep(0.2, 0.8, gradientNoise(vec2(x * 0.8, 2.0)));
    float right = fpPl6(y, vec2(380.0, 470.0), vec2(430.0, 440.0), vec2(480.0, 370.0), vec2(530.0, 330.0),
                        vec2(590.0, 305.0), vec2(640.0, 292.0)) + 28.0 * fbm(P * 0.012 + 6.0, 2)
                + 18.0 * smoothstep(-0.1, 0.5, fbm(vec2(y * 0.032, 9.0), 2))                   // lips: lumpy cushions bulging into the path (B)
                + 14.0 * fbm(P * vec2(0.05, 0.12) + 2.0, 3) + 12.0 * fbm(P * 0.045 + 21.0, 2)
                + 28.0 * smoothstep(0.0, 0.5, fbm(P * vec2(0.03, 0.05) + 4.0, 3));          // big bays and overhanging clumps
    // the bank does not end in a line: loose moss clumps and debris spill up to ~28 px onto the path
    // edges ~10 px soft (the 5 px edge read as a hard straight diagonal against the path)
    float spill = (1.0 - fpFill(x - right, 5.0)) * fpFill(x - right - 28.0 * smoothstep(-0.2, 0.5, fbm(P * 0.02 + 17.0, 2)), 5.0)
                * smoothstep(0.3, 0.55, fbm(P * 0.07 + 12.0, 3));
    float a = fpFill(top - y, 3.0) * max(fpFill(x - right, 5.0), spill);
    shadow = (1.0 - a) * fpFill(x - right - 7.0, 6.0) * smoothstep(top - 3.0, top + 3.0, y);
    // seam C, light exchange on the bright side: a soft occlusion in the mist above the top edge toward the path end
    // (x 300-480), 15-40 px, broken
    shadow = max(shadow, 0.5 * (1.0 - a) * ramp(top - 38.0 - 10.0 * fbm(P * 0.04 + 5.0, 2), top, y) * (1.0 - smoothstep(top - 2.0, top + 4.0, y))
                               * ramp(290.0, 360.0, x));
    // seam C, fringe: grass blades and thin tufts of varied height standing up from the top edge (x > 280, densest by the
    // path end) and crossing the path-side edge, in clusters (slow mask), dark with rim-lit tips
    float btip;
    float bl = msBlades(P, 3.0, btip);
    float hmax = 8.0 + 22.0 * smoothstep(-0.3, 0.4, fbm(vec2(x * 0.02, 4.0), 2));
    float gTop = ramp(top - hmax, top - 2.0, y) * (1.0 - smoothstep(top + 2.0, top + 10.0, y)) * ramp(280.0, 360.0, x);
    float gSide = smoothstep(right - 14.0, right - 4.0, x) * (1.0 - smoothstep(right + 2.0, right + 6.0 + 12.0 * hmax / 30.0, x))
                * ramp(top + 4.0, top + 20.0, y);
    // user (turn 12): the front objects looked detached; a shallow depth of field on the near bank: below y ~470 its
    // 1-3 px detail (fibres, dew points, thin blades, strands) fades / widens progressively, the 10 px+ forms stay
    float nearB = 0.85 * ramp(470.0, 600.0, y);
    float fr = bl * max(gTop, gSide) * smoothstep(-0.25, 0.3, fbm(P * 0.03 + 91.0, 2)) * (1.0 - 0.6 * nearB);
    float aAll = a + fr - a * fr;
    if (aAll < 0.003) return vec4(0.0);
    vec3 tipC = mix(rgb(120.0, 140.0, 178.0), rgb(150.0, 140.0, 92.0), smoothstep(0.0, 0.3, fbm(P * 0.05 + 33.0, 2)));   // mist-lit or gold-lit tips
    vec3 bladeC = atmoHaze(mix(rgb(18.0, 20.0, 14.0), tipC, 0.55 * smoothstep(0.5, 1.0, btip)), 0.006);
    if (a < 0.003) return vec4(bladeC, aAll);
    // lit zones: the mushroom foot and the bank top catch the light; the far-left under the trunk is dark; the clump
    // lips along the path edge are lit
    // B's left bank is mostly 25-70 with golden highlights: a low base light, the lit zones carry the gold
    float lit = 0.55 + 0.85 * exp(-sq((x - 130.0) / 110.0) - sq((y - 380.0) / 70.0)) + 0.12 * ramp(18.0, 0.0, y - top)
              + 0.3 * ramp(-22.0, -4.0, x - right);
    lit *= 1.0 - 0.6 * ramp(110.0, 30.0, x) * ramp(330.0, 370.0, y);
    lit *= 1.0 - 0.4 * ramp(330.0, 290.0, y) * ramp(260.0, 180.0, x);                    // dark under the ferns
    lit *= 1.0 - 0.25 * ramp(340.0, 400.0, y) * ramp(150.0, 200.0, x) * ramp(340.0, 300.0, x);   // darker lower third (B)
    // broad form (B: dark hollows and lit lumps 40-120 px across, not an even felt): a slow noise, two octaves; turn 10
    // stronger (the bank read as an even sponge carpet)
    float form = smoothstep(-0.35, 0.35, fbm(P * 0.011 + 71.0, 3) + 0.4 * fbm(P * 0.03 + 73.0, 2));
    lit *= 0.15 + 1.3 * form;
    // ONE clump size for the whole bank: a scale that varies with position (it was 30 -> 15 px across x) rescales the
    // noise coordinates and turns into parallel stripes far from the origin (the "diagonal dabs")
    float s = 22.0;
    // the bank body reads dark with warm gold-olive lit clumps (the cool lift of the last round made it look dusty);
    // the light map may clip high here again: the eye takes priority
    msStr = 1.0;
    msLitCol = rgb(150.0, 136.0, 78.0);                                // golden-olive, not the saturated yellow-green glow
    msPtK = smoothstep(0.15, 0.45, fbm(P * 0.025 + 95.0, 2)) * (1.0 - nearB);   // dew sparkles in clusters, a third as many
    msBlur = nearB;
    vec3 c = msMoss(P, s, lit, 0.15, 5.0) * 1.35 * mix(vec3(1.0), vec3(1.15, 1.1, 0.95), ramp(180.0, 260.0, x));   // less frost: the bank read grey-dusty
    msStr = 0.0;
    msPtK = 1.0;
    msBlur = 0.0;
    msLitCol = rgb(184.0, 158.0, 46.0);
    // turn 10 (B p10 20-53 against the render's 36-59): deep near-black hollows 20-60 px across, irregular
    float hol = smoothstep(-0.05, 0.4, fbm(P * 0.02 + 61.0, 3) + 0.25 * fbm(P * 0.07 + 63.0, 2));
    c *= 1.0 - 0.75 * hol;
    // stringy golden fibres catching the light: thin wavy ridges of a stretched noise in two lean directions (+-37 deg,
    // chosen per patch), broken into short pieces by a sparse mask, only on the lit moss outside the hollows
    float sGate = (1.0 - hol) * clamp(lit - 0.3, 0.0, 1.0);
    if (sGate > 0.01) {                                                 // cost: only on the lit moss
        vec2 sw = P + 5.0 * vec2(fbm(P * 0.03 + 81.0, 2), fbm(P * 0.03 + 83.0, 2));
        vec2 d1 = mat2(0.8, 0.6, -0.6, 0.8) * sw, d2 = mat2(0.8, -0.6, 0.6, 0.8) * sw;
        float rid = mix(1.0 - abs(gradientNoise(vec2(d1.x * 0.03, d1.y * 0.16) + 87.0)),
                        1.0 - abs(gradientNoise(vec2(d2.x * 0.03, d2.y * 0.16) + 91.0)), smoothstep(-0.15, 0.15, fbm(P * 0.015 + 85.0, 2)));
        // near the camera the thin ridge widens and dims (defocused) instead of staying a 1-2 px line
        float strand = mix(sq(sq(sq(rid))), 0.45 * sq(sq(rid)), nearB) * smoothstep(0.25, 0.55, fbm(P * 0.05 + 89.0, 2)) * sGate;
        c = mix(c, rgb(150.0, 124.0, 62.0) * 1.6, 0.45 * strand);
    }
    // only the upper, far part of the bank toward the central tree foot recedes into the mist and turns blue (B
    // (200-330,300-380): p10 (43,56,70), p50 (65,86,116)); turn 10: the blue reaches further down and left (B is
    // blue-grey at x 240-330, y 360-420 where the render was yellow-olive); below y ~430 it stays dark olive-brown
    float veil = ramp(210.0, 330.0, x + 0.5 * (430.0 - y)) * ramp(450.0, 380.0, y);
    float lum = dot(c, vec3(0.3, 0.55, 0.15));
    c = mix(c, rgb(30.0, 44.0, 64.0) + lum * vec3(0.9, 1.25, 1.8), 0.7 * veil);
    // light wrap where the bank meets bright mist (seam C: its top edge toward the tree foot and the path end, its path
    // edge near the far end): the outer ~25 px lift toward the mist, broken by noise; a thin silver-gold rim on top
    float dTop = y - top, dRight = right - x;
    float wn = 8.0 * fbm(P * 0.04 + 23.0, 2);
    float wrap = max(ramp(25.0, 0.0, dTop + wn) * ramp(280.0, 360.0, x), ramp(25.0, 0.0, dRight + wn) * ramp(470.0, 400.0, y));
    c = mix(c, rgb(98.0, 120.0, 164.0), 0.32 * wrap * (0.6 + 0.4 * smoothstep(-0.3, 0.3, fbm(P * 0.03 + 29.0, 2))));
    c += rgb(160.0, 150.0, 110.0) * 0.2 * ramp(3.0, 0.0, dTop) * smoothstep(-0.2, 0.3, fbm(vec2(x * 0.05, 1.0), 2));
    // B: dew sparkles on the bank below the mushrooms (x 20-240, y 380-470) sit on the lit moss tufts in clusters, not
    // as an even spray of white specks over the whole bank (turn 9 crop check): sparser and only on the lit parts
    // turn 11: the bank still read evenly speckled: half the density, tighter clusters
    float dz = exp(-sq((x - 125.0) / 115.0) - sq((y - 425.0) / 45.0)) * smoothstep(0.03, 0.1, dot(c, vec3(0.3, 0.55, 0.15)))
             * smoothstep(0.1, 0.4, fbm(P * 0.03 + 87.0, 2));
    dz *= 1.0 - nearB;
    if (dz > 0.002) c += rgb(196.0, 210.0, 238.0) * (fpDew(P, 3.0, 0.05, 77.0) + 0.6 * fpDew(P, 5.5, 0.03, 81.0)) * dz;   // cost: cell lookups only where they show
    c = msMist(P, atmoHaze(c, 0.006));                                 // the one haze (left bank, depth 0.006: even 0.02 set a floor of ~(17,24,35) on the crevices), then the mist pool
    c = (c * a * (1.0 - fr) + bladeC * fr) / max(aAll, 1e-3);           // the bank under its blade fringe (premultiplied)
    return vec4(c, aAll);
}

// One moss cushion over c: ellipse at cen with radii r, a fluffy edge, lit top, undercut foot.
void msLobe(vec2 P, inout vec3 c, vec2 cen, vec2 r, float lit, float frost, float seed) {
    vec2 v = (P - cen) / r;
    float d = length(v) + 0.14 * fbm(P * 0.09 + seed, 2) + 0.06 * gradientNoise(vec2(P.x * 0.6, P.y * 0.1) + seed);
    float a = 1.0 - smoothstep(0.82, 1.02, d);
    if (a < 0.003) return;
    float shade = clamp(0.55 - 0.65 * v.y + 0.2 * v.x, 0.0, 1.0);
    vec3 lc = msMoss(P, 16.0, 1.35 * lit * (0.3 + 0.9 * shade), frost * smoothstep(0.4, 0.95, shade), seed);
    lc *= 0.5 + 0.5 * ramp(1.0, 0.25, v.y);
    c = mix(c, lc, a);
}

// Right bank, hill behind the right mushrooms, and the yellow mound in front of them. shadow = the soft occlusion
// in the mist just above the hill's top edge (seam D, bright side).
vec4 msRight(vec2 P, out float shadow) {
    shadow = 0.0;
    float x = P.x, y = P.y;
    if (x < 520.0) return vec4(0.0);
    float n = fbm(P * 0.03 + 9.0, 3);
    float bankX = fpPl6(y, vec2(60.0, 1060.0), vec2(120.0, 1000.0), vec2(175.0, 980.0), vec2(215.0, 950.0),
                        vec2(300.0, 910.0), vec2(340.0, 880.0));
    float bank = fpFill(bankX + 12.0 * n - x, 4.0) * ramp(30.0, 70.0, y);
    float hillTop = fpPl6(x, vec2(540.0, 415.0), vec2(650.0, 402.0), vec2(720.0, 404.0), vec2(780.0, 365.0),
                          vec2(850.0, 340.0), vec2(960.0, 290.0)) + 8.0 * n
                  - 12.0 * smoothstep(-0.1, 0.5, fbm(vec2(x * 0.03, 5.0), 3)) - 6.0 * smoothstep(0.0, 0.5, fbm(vec2(x * 0.09, 2.0), 2));
    float left = 548.0 + 0.45 * (y - 450.0) + 18.0 * fbm(P * 0.03 + 1.0, 2) + 16.0 * fbm(P * vec2(0.05, 0.14) + 7.0, 3)
               - 18.0 * smoothstep(-0.1, 0.5, fbm(vec2(y * 0.032, 4.0), 2));                    // lumpy lips bulging into the path
    // the hill's top edge is ~9 px soft (seam D: a 6 px edge read as a cut-out against the pool)
    float hill = fpFill(hillTop - y, 4.5) * fpFill(left - x, 6.0);
    float hillA = max(bank, hill);
    // misty undergrowth behind the hill at the path end (B (560-760, 330-420): dewy plants, small leaves and stalks
    // half lost in the mist), so the hill top is not a straight edge against flat mist
    float ugTop = 338.0 + 22.0 * fbm(vec2(x * 0.02, 1.0), 3) + 9.0 * fbm(vec2(x * 0.09, 4.0), 2);
    float ugA = fpFill(ugTop - y, 5.0) * ramp(505.0, 575.0, x + 20.0 * fbm(P * 0.03, 2)) * ramp(830.0, 770.0, x) * 0.85;
    float a = max(hillA, ugA);
    // seam D, bright side: soft occlusion in the mist above the hill top (15-40 px, broken)
    shadow = 0.45 * (1.0 - hill) * ramp(hillTop - 40.0 - 10.0 * fbm(P * 0.04 + 15.0, 2), hillTop, y)
           * (1.0 - smoothstep(hillTop - 2.0, hillTop + 4.0, y)) * ramp(525.0, 575.0, x) * ramp(930.0, 880.0, x);
    // seams D and E, fringe: grass blades and thin tufts (4-30 px, clustered, dark with mist- or gold-lit tips) standing
    // up from the hill's top edge (x 530-900, densest along the path end) and along its path-side edge
    float btip;
    float bl = msBlades(P, 7.0, btip);
    float hmax = 8.0 + 22.0 * smoothstep(-0.3, 0.4, fbm(vec2(x * 0.02, 9.0), 2));
    float gTop = ramp(hillTop - hmax, hillTop - 2.0, y) * (1.0 - smoothstep(hillTop + 2.0, hillTop + 10.0, y))
               * ramp(525.0, 560.0, x) * ramp(930.0, 880.0, x);
    float gSide = smoothstep(left - 6.0 - 12.0 * hmax / 30.0, left - 2.0, x) * (1.0 - smoothstep(left + 4.0, left + 14.0, x))
                * ramp(hillTop + 4.0, hillTop + 20.0, y);
    float fr = bl * max(gTop, gSide) * smoothstep(-0.25, 0.3, fbm(P * 0.03 + 97.0, 2));
    float aAll = a + fr - a * fr;
    if (aAll < 0.003) return vec4(0.0);
    vec3 tipC = mix(rgb(120.0, 140.0, 178.0), rgb(150.0, 140.0, 92.0), smoothstep(0.0, 0.3, fbm(P * 0.05 + 37.0, 2)));
    vec3 bladeC = atmoHaze(mix(rgb(18.0, 20.0, 16.0), tipC, 0.55 * smoothstep(0.5, 1.0, btip)), 0.025);
    if (a < 0.003) return vec4(bladeC, aAll);
    // a soft dark mass with faint large texture (no drawn leaves), dissolving into the mist
    vec3 ugC = mix(rgb(34.0, 40.0, 54.0), rgb(62.0, 70.0, 94.0), smoothstep(-0.4, 0.4, fbm(P * vec2(0.03, 0.05) + 13.0, 3)));
    ugC = atmoHaze(ugC, 0.12 + 0.12 * ramp(420.0, 340.0, y));             // the one haze: deeper toward its top
    // hill / bank: the same soft tufted moss as the left bank (user feedback: no straight parallel lines anywhere; the
    // frosted-grass strands and the axis-aligned exposure band are gone), dark, lit along the top edge
    float rim = ramp(16.0, 0.0, y - hillTop) * smoothstep(-4.0, 0.0, y - hillTop);
    float lit = 0.55 + 0.35 * smoothstep(-0.2, 0.4, fbm(P * 0.02 + 2.0, 2)) + 0.6 * rim;   // the right hill clamped at the map's 2.5
    float frost = 0.1 + 0.25 * ramp(395.0, 430.0, y) * ramp(780.0, 700.0, x);
    // constant clump size (a size varying with y, as before, made the long horizontal stripes on the hill)
    vec3 c = msMoss(P, 20.0, lit, frost, 13.0);
    // the right bank (x > 760) is darker and violet-tinted in B (p50 (85,80,109), p90 (131,132,178): violet leaves
    // and frosted dew in the moss), and its top edges carry a line of bright dew beads
    float vt = ramp(740.0, 840.0, x);
    c = mix(c, c * vec3(0.85, 0.88, 1.3) + rgb(8.0, 6.0, 20.0), 0.45 * vt);   // dark moss, a little violet-tinted
    // B's violet plant beyond the near leaves (x 780-1024, y 290-430) suggested only as a subtle violet tint in the dark
    // moss: clumps (~12 px, isotropic, lit toward the upper right) darken the moss in their gaps and tint it violet
    // only on their lit sides, plus a few dim glints (turn 3's own violet / olive colours read as camouflage patches)
    float fz = ramp(770.0, 840.0, x + 20.0 * fbm(P * 0.02 + 8.0, 2)) * ramp(440.0, 400.0, y) * ramp(240.0, 300.0, y);
    if (fz > 0.003) {
        vec2 fq = P + 6.0 * vec2(fbm(P * 0.04 + 3.0, 2), fbm(P * 0.04 + 7.0, 2));
        float cl = fbm(fq * 0.08 + 41.0, 3), clL = fbm((fq + vec2(1.5, -1.5)) * 0.08 + 41.0, 3);
        float body = smoothstep(-0.15, 0.3, cl);
        float lt = clamp(0.5 + 6.0 * (clL - cl), 0.0, 1.0);
        vec3 tint = c * mix(vec3(0.72, 0.7, 0.82), vec3(1.0, 0.96, 1.22), body * lt);
        tint += rgb(170.0, 180.0, 220.0) * fpDew(P, 7.0, 0.05, 61.0) * body * lt * 0.4;
        c = mix(c, tint, 0.8 * fz);
    }
    float dH = (y > hillTop - 2.0 && bank < 0.5) ? abs(y - hillTop) : 1e3;  // below the hill's visible top edge
    float dB = bank > 0.5 ? abs(x - bankX - 12.0 * n) : 1e3;                 // inside the bank, from its left edge
    float edgeD = min(dH, dB);
    c += rgb(180.0, 196.0, 228.0) * fpDew(P, 3.2, 0.25, 23.0) * ramp(10.0, 0.0, edgeD) * 0.7 * smoothstep(-0.1, 0.3, fbm(P * 0.03 + 4.0, 2));
    // the yellow mound (nearer): its own top edge and lit cushions
    float mTop = fpPl6(x, vec2(560.0, 462.0), vec2(600.0, 445.0), vec2(650.0, 455.0), vec2(700.0, 468.0),
                       vec2(790.0, 480.0), vec2(850.0, 515.0)) + 7.0 * fbm(P * 0.06 + 3.0, 2);
    float mound = fpFill(mTop - y, 2.5) * ramp(560.0, 590.0, x + 20.0 * fbm(P * 0.03, 2));
    // light wrap (seam D): the hill's top ~25 px lift toward the mist behind it, broken by noise
    c = mix(c, rgb(98.0, 120.0, 166.0), 0.38 * ramp(25.0, 0.0, dH + 8.0 * fbm(P * 0.04 + 27.0, 2)) * (0.6 + 0.4 * smoothstep(-0.3, 0.3, fbm(P * 0.03 + 31.0, 2))));
    c = atmoHaze(c, 0.025);                                            // hill / right bank behind the mound: depth 0.025
    if (mound > 0.003) {
        // B's mound (2x crop of x 600-860, y 430-640): stringy upright moss, yellow-green where lit (p90 (169,169,118)),
        // dark between the strands; the old orange-gold blotches read as camouflage
        msFib = 1.0;
        msLitCol = rgb(158.0, 160.0, 74.0);
        float yel = exp(-sq((x - 705.0) / 60.0) - sq((y - 505.0) / 30.0)) + 0.5 * exp(-sq((x - 640.0) / 25.0) - sq((y - 478.0) / 18.0))
                  + 0.4 * exp(-sq((x - 790.0) / 30.0) - sq((y - 500.0) / 20.0));
        float mrim = ramp(14.0, 0.0, y - mTop);
        vec3 mc = msMoss(P, 28.0, 1.0 + 1.6 * clamp(yel, 0.0, 1.0) + 0.35 * mrim, 0.35 + 0.4 * mrim, 17.0);   // B's brightest warm moss
        // distinct cushions, back (higher) to front (lower): lit tops, undercut feet, frosted crowns
        msLobe(P, mc, vec2(615.0, 468.0), vec2(30.0, 17.0), 0.7, 0.6, 21.0);
        msLobe(P, mc, vec2(652.0, 476.0), vec2(34.0, 20.0), 0.9, 0.6, 22.0);
        msLobe(P, mc, vec2(800.0, 506.0), vec2(36.0, 22.0), 0.7, 0.5, 23.0);
        msLobe(P, mc, vec2(758.0, 500.0), vec2(40.0, 22.0), 0.85, 0.5, 24.0);
        msLobe(P, mc, vec2(702.0, 503.0), vec2(56.0, 30.0), 1.35, 0.45, 25.0);
        msLobe(P, mc, vec2(850.0, 532.0), vec2(40.0, 24.0), 0.6, 0.4, 26.0);
        msLobe(P, mc, vec2(655.0, 528.0), vec2(42.0, 22.0), 0.75, 0.35, 27.0);
        msLobe(P, mc, vec2(745.0, 545.0), vec2(52.0, 24.0), 0.8, 0.35, 28.0);
        // out-of-focus near-black foot
        float foot = ramp(540.0, 590.0, y + 15.0 * fbm(P * 0.03 + 1.0, 2));
        vec3 fc = mix(rgb(30.0, 30.0, 24.0), rgb(88.0, 82.0, 52.0), smoothstep(-0.1, 0.4, fbm(P * vec2(0.025, 0.04) + 12.0, 3)));
        fc = mix(fc, rgb(74.0, 70.0, 120.0), 0.45 * smoothstep(-0.2, 0.4, fbm(P * 0.02 + 33.0, 2)));   // B's violet blur (blue clipped at 2.5)
        mc = mix(mc, fc, foot);
        c = mix(c, atmoHaze(mc, 0.006), mound);                        // the mound, nearer: depth 0.006
        msFib = 0.3;
        msLitCol = rgb(184.0, 158.0, 46.0);
    }
    c = (hillA * c + (1.0 - hillA) * ugA * ugC) / a;                  // hill (and mound) over the undergrowth
    c = msMist(P, c);
    c = (c * a * (1.0 - fr) + bladeC * fr) / max(aAll, 1e-3);           // under its blade fringe (premultiplied)
    return vec4(c, aAll);
}

void mossLayer(vec2 P, float px, inout vec3 col) {
    float shadow;
    vec4 m = msLeftBank(P, shadow);
    col *= 1.0 - 0.45 * shadow;                                        // contact shade of the overhanging clumps on the path
    col = mix(col, m.rgb, m.a);
    float shadowR;
    m = msRight(P, shadowR);
    col *= 1.0 - shadowR;                                              // soft occlusion in the mist above the hill top
    col = mix(col, m.rgb, m.a);
}
// COMPONENT ferns (SOLO 7). Owner: ForestNear. Prefix fn.
//
// Reference B f01 (crops 3-4x of x 0-320, y 60-340 and x 600-800, y 330-450; colours probed 3x3):
//   UPPER-LEFT FERN (olive-gold, dew-beaded), x 0-200, y 65-180: arching fronds seen from below and the side.
//     F1 rachis (-20,88) -> (90,62) -> (195,140): long pinnae (to ~42 px) hang down-right from the lower side, short
//        ones (~14 px) rise up-right from the upper side; tip drooping at (190,135) over the blue background.
//     F2 under it, rachis (-25,116) -> (45,118) -> (105,180), pinnae ~35 px down-right.
//     colours: pinnae (79,81,66)-(105,109,88), lit edges (136,139,114), gold rim; gaps near black (18-29).
//   LOWER-LEFT FERN (silver-blue, heavily beaded), x 20-320, y 180-310:
//     F4 big frond rachis (25,186) -> (150,196) -> (258,292), pinnae to ~45 px down-right, silver (113,127,129) to
//        (167,182,174), (152,174,187) where backlit; dew beads everywhere (bright white-blue points ~2 px).
//     F5 olive-gold frond on the right, rachis (175,238) -> (262,250) -> (320,305), pinnae ~25 px, (107,114,107).
//     F6 small backlit golden sprig at the top (170,196) -> (206,183) -> (248,206), (102,110,93) with gold rims.
//     F7 olive frond behind at the left edge, rachis (-20,192) -> (35,212) -> (75,276), darker (58,59,54)-(85,98,97).
//     F8 olive frond lower centre (95,240) -> (130,250) -> (160,300), (85,84,65)-(72,75,67).
//   RIGHT, by the path end, x 640-745, y 350-435: a small upright dark fern (735,432) -> (728,356) with short
//     horizontal pinnae (100,111,114) and a few arching dark stalks (650-712, 367-412).
//   Structure: each pinna is a narrow lanceolate blade, cut into rounded pinnules swept toward the pinna tip (no
//   drawn midvein: it read as a clean comb); pinnae taper toward both ends of the frond, are irregular in length,
//   some broken or missing, and droop under their weight. Rim light: a faint lift on the upper edge (gold on olive
//   fronds, silver on the lower ones); fine dew covers the whole blade. Colours grey-olive / silver, darker than before.
//   Traced: rachis curves, pinna lengths and directions, palettes. Procedural: pinnules, irregularity, dew.

// Palette of a frond: dark body, lit body, rim light, dew strength.
// top = 0..1: the frond is lit along its upper edge (the blade bases by the rachis), as B's top olive frond.
struct FnPal { vec3 dark; vec3 lit; vec3 rim; float dew; float top; };
// Depth of the left fern mass on the near bank (the one haze, atmoHaze, applied per fragment of fern, once).
const float fnDepth = 0.05;
// Soft mask of the fern mass (0..1), so the leaflets' self-shadow never darkens the open mist around it; set by
// fernsLayer before the fronds are drawn.
float fnMass = 0.0;
// Soft dew sparkle: a small gaussian dot (radius 0.7-1.1 px, ~1.5-2 px across) on a jittered cell grid of size cell,
// density dens (share of cells), random brightness. Static.
float fnSoftDew(vec2 p, float cell, float dens, float seed) {
    vec4 v = voronoi(p / cell + seed, 1.0);
    vec3 h = hash32(v.zw + seed);
    float d = v.x * cell, r = 0.7 + 0.4 * h.z;
    return exp(-d * d / (r * r)) * step(1.0 - dens, h.x) * (0.5 + 0.5 * h.y);
}

// One frond along the quadratic rachis a -> b -> c. n pinna pairs; lenLo / lenUp = max pinna length on the main /
// minor side (px); the main side is to the right of the rachis direction when flip = 1 (below a left-to-right
// rachis), to the left when flip = -1; angLo / angUp = angle from the rachis tangent (radians); droop = px the tip of
// a full pinna sags; pw = pinna half width (px); soft = edge softness (px, larger = out of focus); the pinnae are
// pulled toward the screen direction gdir by gk (0..1) as they hang (main side fully, minor side a quarter).
void fnFrond(vec2 P, inout vec3 col, vec2 a, vec2 b, vec2 c, int n, float lenLo, float lenUp, float angLo,
             float angUp, float droop, float pw, float soft, float flip, vec2 gdir, float gk, FnPal pal, float seed) {
    // bounding box cull
    vec2 lo = min(min(a, b), c) - vec2(lenLo + droop + 10.0), hi = max(max(a, b), c) + vec2(lenLo + droop + 10.0);
    if (P.x < lo.x || P.y < lo.y || P.x > hi.x || P.y > hi.y) return;
    // turn 10 (user: "plastic palm leaves"): B's pinnae (4x crop x 0-220, y 50-200) are BROAD blades ~10-14 px wide,
    // parallel-sided to near the tip, cut into short rounded pinnules (~4-6 px) swept toward the pinna tip, packed edge
    // to edge with dark gaps; each pinnule darker at the pinna's centre and lit toward its outer margin, dew sparkles on
    // the pinnule tips. So: fewer, wider, shorter blades with deep pinnule lobes, two-tone shading per pinnule, and a
    // soft occlusion around every blade (the dark gaps between overlapping pinnae and fronds).
    int ne = int(float(n) * 1.3 + 0.5);
    float fn = float(ne), pwe = 0.62 * pw;                     // turn 11: 0.75 read a little fat
    // the rachis itself
    float dr = sdQuadraticBezier(P, a, b, c);
    float sr = clamp(dot(P - a, c - a) / dot(c - a, c - a), 0.0, 1.0);
    float rw = mix(1.6, 0.5, sr);
    float rc = 1.0 - smoothstep(rw - 0.4 * soft, rw + 0.4 * soft + 0.3, dr);
    col = mix(col, atmoHaze(mix(pal.dark, pal.lit, 0.3), fnDepth), rc * 0.4);   // the rachis mostly hidden, as in B
    // self-shadow between whole fronds only: a broad soft shade around the rachis on whatever lies under this frond
    // (inside the fern mass), never per leaflet
    col *= 1.0 - 0.25 * fnMass * exp(-sq(dr / (0.5 * lenLo + 4.0)));
    for (int i = 0; i < 2 * ne; i++) {
        float side = float(i - 2 * (i / 2));                    // 0 = lower side, 1 = upper side
        float k = float(i / 2);
        float s = (k + 0.5 + 0.5 * side) / (fn + 0.5);            // alternate pinnae
        vec4 h = hash44(vec4(k, side, seed, 3.0));
        vec2 base = mix(mix(a, b, s), mix(b, c, s), s);
        vec2 T = normalize((b - a) * (1.0 - s) + (c - b) * s);
        vec2 N = vec2(-T.y, T.x) * flip * (side > 0.5 ? -1.0 : 1.0);
        float ang = mix(angLo, angUp, side) + 0.4 * (h.x - 0.5);              // irregular, overlapping (no clean comb)
        float taper = pow(sin(3.14159 * clamp(0.25 + 0.65 * s, 0.0, 1.0)), 0.6) * (1.0 - 0.25 * s);
        float L = mix(lenLo, lenUp, side) * taper * (0.55 + 0.35 * h.y);  // turn 11: smaller fronds than B's still
        L *= h.z < 0.15 ? 0.45 + 0.3 * h.x : 1.0;                    // broken / short pinnae
        if (h.w < 0.04 || L < 2.0) continue;                     // and the odd missing one
        vec2 dir = normalize(mix(T * cos(ang) + N * sin(ang), normalize(gdir), gk * (side > 0.5 ? 0.25 : 1.0)));
        vec2 tip = base + dir * L + vec2(0.0, droop * (L / max(lenLo, 1.0)) * (0.3 + 1.4 * fract(h.x * 7.31)));
        vec2 m = 0.5 * (base + tip);
        float Lt = length(tip - base);
        if (length(P - m) > 0.5 * Lt + pwe + soft + 10.0) continue;
        vec2 f = fpFrame(P, base, tip);
        float t = f.x / Lt;
        if (t < -0.05 || t > 1.05) continue;
        float sg = sign(dir.x + 1e-3);
        float bend = -0.05 * Lt * sg;                            // a sagging pinna arches above its chord
        float y = f.y - bend * 4.0 * t * (1.0 - t);             // across, measured from the curved midvein
        float W = pwe * (0.6 + 0.4 * taper) * pow(max(1.0 - t, 0.0), 0.4) * smoothstep(-0.03, 0.12, t);
        // pinnules: rounded lobes ~1.1 W long along the blade, swept toward the tip (deeper at the margin)
        float np = max(Lt / (1.1 * pwe + 1.2), 2.0);
        float q = t * np - 0.6 * abs(y) / max(W, 0.8) + 3.0 * h.x;
        float ph = fract(q);
        float lobe = 0.5 + 0.5 * sqrt(max(1.0 - sq(2.0 * ph - 1.0), 0.0));
        float wl = W * lobe;
        // turn 12 (user: the fern looked detached, the crispest thing in the frame): every edge ~2.3 px soft on the
        // front olive fronds and ~3 px on the ones farther back (pal.top < 1): a gentle depth of field
        float sf = 1.9 + 0.5 * soft + 0.6 * (1.0 - pal.top);
        float tin = ramp(1.05, 1.0, t) * ramp(-0.05, 0.0, t);
        float cov = (1.0 - smoothstep(wl - 0.5 * sf, wl + 0.5 * sf + 0.25, abs(y))) * tin;
        // occlusion on whatever lies beneath this blade, just outside its outline (soft, 3-5 px): the dark gaps between
        // packed pinnae and overlapping fronds; weaker outside the fern mass so it never rims the blades against the mist
        float occ = (1.0 - smoothstep(wl, wl + 2.5 + 1.5 * sf, abs(y))) * ramp(1.2, 1.0, t) * ramp(-0.1, 0.0, t);
        col *= 1.0 - 0.45 * occ * (1.0 - cov) * (0.35 + 0.65 * fnMass);
        if (cov < 0.003) continue;
        // two-tone pinnules: dark toward the blade's centre and the notches between pinnules, lit toward the outer margin
        // and the upper side; each pinnule its own tone; darker at the blade's base (inside the frond)
        float up = clamp(-y * sg / max(wl, 0.5), -1.0, 1.0);
        float ar = clamp(abs(y) / max(wl, 0.5), 0.0, 1.0);
        float hp = hash22(vec2(floor(q) + 13.0 * k, seed + 5.0 * side)).x;
        // turn 11: stronger two-tone (the blades still read pale and even): darker body, light only toward the outer
        // margin of the upper side; a frond with pal.top is lit along its upper edge (the blade bases by the rachis)
        float lit = clamp(-0.05 + 0.35 * ar + 0.3 * max(up, 0.0) * ar + 0.25 * (h.y - 0.5) + 0.25 * (hp - 0.5) + 0.15 * t
                          + pal.top * 0.45 * ramp(0.4, 0.0, t), 0.0, 1.0);
        vec3 pc = mix(pal.dark, pal.lit, 0.1 + 0.82 * lit);                // turn 12: internal contrast a little lower
        pc *= 1.0 - 0.4 * (1.0 - lobe) * smoothstep(0.25, 0.8, abs(y) / max(W, 0.8));   // dark notches between pinnules
        pc *= mix(0.65 + 0.35 * smoothstep(0.0, 0.3, t), 1.0, pal.top);
        pc += pal.rim * 0.1 * step(0.0, up) * ramp(wl - 1.0 - 0.5 * sf, wl, abs(y)) * lobe;   // faint warm lift on upper pinnule tips
        // dew: small SOFT sparkles (gaussian ~1.5-2 px, turn 12; they were crisp points) mostly on the pinnule tips (outer
        // margin), random, clustered by a slow mask; a sparser set of beads on the blade
        float dcl = smoothstep(-0.15, 0.35, fbm(P * 0.025 + seed * 3.1, 2));
        float tipM = smoothstep(0.45, 0.85, ar) * lobe;
        pc += rgb(214.0, 224.0, 240.0) * 1.3 * fnSoftDew(P, 4.5, 0.45 * pal.dew * dcl * tipM, seed + 40.0);
        pc += rgb(190.0, 205.0, 230.0) * 0.8 * fnSoftDew(P, 7.0, 0.12 * pal.dew * dcl, seed + 44.0);
        // exposure: the light-map fit clips at ~0.5x on x 0-80, y 150-240 (twice): the fronds there are darker in B
        pc *= 1.0 - 0.45 * ramp(100.0, 70.0, P.x) * ramp(140.0, 165.0, P.y) * ramp(260.0, 235.0, P.y);
        pc *= 1.0 - 0.5 * ramp(110.0, 75.0, P.x) * ramp(95.0, 70.0, P.y);    // top-left corner: clipped at 0.3 too
        // light wrap (turn 12): within ~6 px of the blade's edge, ~20 % of what lies behind it (where that is bright mist)
        vec3 pcH = atmoHaze(pc, fnDepth);
        float wrapW = 0.2 * ramp(wl - 6.0, wl, abs(y)) * smoothstep(0.03, 0.12, dot(col, vec3(0.3, 0.55, 0.15)));
        col = mix(col, mix(pcH, col, wrapW), cov * 0.97);
    }
}

void fernsLayer(vec2 P, float px, inout vec3 col) {
    if (P.x > 360.0 || P.y < 40.0 || P.y > 370.0) return;
    // B's fern mass: the upper fronds olive-gold, the lower fronds silver-blue with bright dew, near black between the
    // fronds (a broad soft darkening of the mass interior plus each blade's occlusion)
    // turn 11: the gaps behind the fern (x 0-200, y 60-260) still read grey-blue in places: the first lobe of the mass
    // covers the trunk side (x 0-150, y 60-220) more fully and the interior is darkened 0.5 -> 0.7
    fnMass = clamp(exp(-sq((P.x - 70.0) / 110.0) - sq((P.y - 140.0) / 75.0)) + exp(-sq((P.x - 130.0) / 125.0) - sq((P.y - 245.0) / 55.0)), 0.0, 1.0);
    col *= 1.0 - 0.7 * smoothstep(0.35, 0.9, fnMass);                      // the dark interior of the mass (B: near black)
    // turn 10/11: darker, richer two-tone palettes; the top olive fronds lit along their upper edge (top = 1), the lower
    // fronds darker blue-silver whose silver comes from dew
    FnPal olive = FnPal(rgb(18.0, 19.0, 8.0), rgb(118.0, 112.0, 44.0), rgb(226.0, 180.0, 90.0), 0.8, 1.0);   // olive-gold
    FnPal oliveDk = FnPal(rgb(12.0, 14.0, 9.0), rgb(56.0, 58.0, 36.0), rgb(140.0, 130.0, 90.0), 0.6, 0.0);
    FnPal silver = FnPal(rgb(14.0, 20.0, 28.0), rgb(80.0, 100.0, 116.0), rgb(186.0, 204.0, 222.0), 1.8, 0.0);  // dark blue-grey, dew-frosted
    FnPal gold = FnPal(rgb(30.0, 30.0, 14.0), rgb(112.0, 102.0, 46.0), rgb(214.0, 176.0, 90.0), 0.6, 0.5);
    vec2 hang = vec2(0.75, 0.65);
    // back to front: dark olive fronds behind (with the gap fillers), the big olive-gold arch, the silver fronds below
    fnFrond(P, col, vec2(-20.0, 72.0), vec2(25.0, 58.0), vec2(70.0, 66.0), 7, 45.0, 10.0, 1.0, 0.9, 4.0,
            5.0, 1.5, 1.0, hang, 0.5, oliveDk, 9.0);
    fnFrond(P, col, vec2(90.0, 96.0), vec2(125.0, 100.0), vec2(158.0, 150.0), 8, 38.0, 10.0, 0.9, 0.9, 4.0,
            6.0, 1.4, 1.0, hang, 0.5, oliveDk, 13.0);
    fnFrond(P, col, vec2(-25.0, 228.0), vec2(5.0, 238.0), vec2(38.0, 292.0), 8, 44.0, 10.0, 0.9, 0.9, 4.0,
            6.5, 1.6, 1.0, vec2(0.5, 0.85), 0.55, oliveDk, 14.0);
    fnFrond(P, col, vec2(-20.0, 200.0), vec2(15.0, 215.0), vec2(45.0, 285.0), 10, 65.0, 14.0, 0.9, 0.9, 6.0,
            8.0, 1.8, -1.0, vec2(0.6, 0.8), 0.6, oliveDk, 7.0);
    fnFrond(P, col, vec2(80.0, 235.0), vec2(110.0, 248.0), vec2(128.0, 292.0), 7, 32.0, 8.0, 1.0, 0.9, 4.0,
            4.5, 1.3, 1.0, vec2(0.3, 1.0), 0.5, oliveDk, 8.0);
    fnFrond(P, col, vec2(215.0, 230.0), vec2(213.0, 205.0), vec2(226.0, 182.0), 8, 14.0, 14.0, 1.1, 1.1, 0.0,
            3.0, 1.0, 1.0, vec2(1.0, 0.0), 0.0, gold, 6.0);
    fnFrond(P, col, vec2(228.0, 262.0), vec2(282.0, 268.0), vec2(322.0, 318.0), 10, 32.0, 12.0, 0.9, 0.9, 4.0,
            4.5, 1.4, 1.0, vec2(0.5, 0.85), 0.5, gold, 5.0);
    // turn 7: three more fronds traced on a 3x grid crop of B (x 0-270, y 30-330) so the mass overlaps as densely:
    // an olive frond under the main arch (B's pinnae at x 0-110, y 80-140), a silver one in the lower mass (x 30-180,
    // y 225-290), a small golden sprig at (176-244, 186-210)
    fnFrond(P, col, vec2(-15.0, 130.0), vec2(40.0, 118.0), vec2(110.0, 160.0), 9, 34.0, 10.0, 0.95, 0.85, 5.0,
            6.0, 1.1, 1.0, hang, 0.5, olive, 21.0);
    fnFrond(P, col, vec2(176.0, 206.0), vec2(205.0, 190.0), vec2(244.0, 200.0), 7, 13.0, 9.0, 1.0, 1.0, 1.0,
            3.0, 1.0, 1.0, vec2(0.6, 0.8), 0.2, gold, 22.0);
    fnFrond(P, col, vec2(55.0, 80.0), vec2(115.0, 86.0), vec2(162.0, 136.0), 10, 46.0, 12.0, 0.9, 0.8, 5.0,
            7.0, 0.9, 1.0, hang, 0.5, olive, 12.0);
    fnFrond(P, col, vec2(-22.0, 205.0), vec2(8.0, 120.0), vec2(92.0, 64.0), 15, 96.0, 14.0, 1.45, 0.8, 8.0,
            9.0, 0.8, 1.0, vec2(0.9, 0.42), 0.45, olive, 1.0);
    fnFrond(P, col, vec2(100.0, 70.0), vec2(160.0, 76.0), vec2(196.0, 138.0), 11, 44.0, 12.0, 0.9, 0.8, 4.0,
            7.0, 0.8, 1.0, vec2(0.7, 0.7), 0.5, olive, 11.0);
    fnFrond(P, col, vec2(40.0, 232.0), vec2(110.0, 240.0), vec2(175.0, 290.0), 11, 36.0, 12.0, 0.85, 0.8, 4.0,
            6.5, 1.1, 1.0, vec2(0.55, 0.85), 0.6, silver, 23.0);
    fnFrond(P, col, vec2(150.0, 212.0), vec2(205.0, 222.0), vec2(245.0, 278.0), 12, 52.0, 14.0, 0.85, 0.8, 4.0,
            7.0, 0.9, 1.0, vec2(0.55, 0.85), 0.6, silver, 3.0);
    fnFrond(P, col, vec2(148.0, 212.0), vec2(154.0, 255.0), vec2(148.0, 302.0), 9, 18.0, 18.0, 0.9, 0.9, 2.0,
            4.5, 1.0, 1.0, vec2(0.0, 1.0), 0.3, silver, 10.0);
    fnFrond(P, col, vec2(18.0, 183.0), vec2(95.0, 182.0), vec2(158.0, 222.0), 15, 62.0, 18.0, 0.8, 0.8, 4.0,
            7.5, 0.9, 1.0, vec2(0.55, 0.85), 0.65, silver, 4.0);
}
// COMPONENT near leaf types (SOLO 8). Owner: ForestNear. Prefix lv.
//
// Reference B f01 (crops 2-3x of x 0-330, y 360-640 and x 740-1024, y 250-640; a violet-ness mask
// (b - r > 18, b - g > 12) traced the right leaves; colours probed 3x3):
//   LOWER-LEFT NEAR SLOPE (x -30..345, y 370-670): out of focus (blur ~5-8 px). Turn 10: no longer a fern-frond
//     "spray" (two ribbons that read as a frosted pipe): a blurred fan of 8 broad leaves lying on a lumpy dark moss
//     slope, with bokeh; see the block comment above lvMassLeaf for what B shows and the probed values.
//   LEFT PATH EDGE (x 250-345, y 440-595): B shows dark moss with only a few dim violet-grey leaf shapes half sunk in
//     it; the crisp violet leaves and the petal rosette drawn there read as stickers (user feedback) and were deleted.
//   RIGHT VIOLET PLANT (x 740-1024+, y 255-640): see the block comment above lvPlantLeaf. Traced (base -> tip, half
//   width): Lc (893,413) -> (772,478) 24; La (1028,392) -> (912,374) 24; Lb (1042,420) -> (990,396) 16; Ld
//   (1032,470) -> (952,586) 45; Le (1045,604) -> (888,640) 30; upper (1045,276) -> (975,268), (1045,336) -> (982,325),
//   (1000,332) -> (950,318), (968,336) -> (903,352), (925,350) -> (882,361); olive (978,442) -> (872,427); Lf (792,586)
//   -> (742,580) blurred. Stems: inferred from B's dark verticals at x ~900, ~935, ~985 (y 420-520).
//   Traced: outlines, positions, palette. Procedural: fold, sheen, dew.

// Leaf from base to tip, half width wid, midrib bend (fraction of length, + = toward screen-left of the axis),
// soft = edge softness (px). Returns coverage; uv = (along 0..1, across -1..1); edge = 0..1 near the outline.
// lvCrinkle scales the fine margin wobble (its finest term has a ~5 px period: on the big defocused leaves it read
// as a saw-toothed edge, so they set it to 0 and keep only the slow waves).
float lvCrinkle = 1.0;
// Extra edge softness (px) for lvMassLeaf, set per pixel by lvLowerLeft (more defocus toward the bank edge).
float lvSoftAdd = 0.0;
float lvLeaf(vec2 P, vec2 base, vec2 tip, float wid, float bend, float soft, out vec2 uv, out float edge) {
    vec2 f = fpFrame(P, base, tip);
    float L = length(tip - base);
    float u = f.x / L;
    float uc = clamp(u, 0.0, 1.0);
    float y = f.y - bend * L * 4.0 * uc * (1.0 - uc);
    float hw = wid * pow(sin(3.14159 * uc), 0.7) * (1.0 - 0.3 * uc) + wid * 0.25 * exp(-sq((uc - 0.06) / 0.07));
    hw *= 0.9 + 0.05 * sin(f.x * 0.18 + base.x) + lvCrinkle * (0.03 * sin(f.x * 0.5 + base.y)          // wavy, crinkled margin
        + 0.08 * gradientNoise(vec2(f.x * 0.22, sign(y) * 3.0) + base * 0.1));
    float d = max(abs(y) - hw, max(-f.x, f.x - L));
    uv = vec2(u, y / max(hw, 0.5));
    edge = ramp(-3.0 - soft, 0.0, d);
    return 1.0 - smoothstep(-soft, soft, d);
}

// RIGHT-EDGE DEFOCUSED LEAF MASS (x 860-1024, y 350-640). B's nearest plant: large heart-shaped leaves, cupped and
// crinkled, dark violet-grey with strong soft glossy wet patches, overlapping in clusters, most of them partly hidden,
// cropped by the frame, blurred ~6-10 px, with soft dew bokeh of varied size and dark soft gaps between them.
// User verdict on the previous pass (12 in-focus lavender leaves on wire stems, white bead dew, an olive leaf): clip
// art, rejected and deleted. The mid-distance part of the plant (x 780-1024, y 250-420) is now only a dark
// violet-olive clumpy texture on the hill (moss.glsl), not separate leaves.
// Probed (old fit): bodies (80-90, 77-84, 100-115), glossy patches (150-180, 150-170, 210-225).

// One defocused leaf over col: dark violet-grey body, darker toward the petiole and the lower half, one or two soft
// glossy patches (placed per leaf by hash), a broad soft shadow on whatever lies beneath (dark gaps between leaves).
void lvNearLeaf(vec2 P, inout vec3 col, inout float cov, vec2 base, vec2 tip, float wid, float bend, float soft,
                float tone, float seed) {
    vec2 lo = min(base, tip) - wid - 2.0 * soft - 20.0, hi = max(base, tip) + wid + 2.0 * soft + 20.0;
    if (P.x < lo.x || P.y < lo.y || P.x > hi.x || P.y > hi.y) return;
    vec2 uv, uvS;
    float e, eS;
    float aS = lvLeaf(P + vec2(7.0, -9.0), base, tip, wid * 1.05, bend, soft + 8.0, uvS, eS);
    float a = lvLeaf(P, base, tip, wid, bend, soft, uv, e);
    col *= 1.0 - 0.5 * aS * (1.0 - a);
    if (a < 0.003) return;
    float up = sign(base.x - tip.x + 1e-3);                              // +1: uv.y > 0 is the screen-upper half
    float n = fbm(P * 0.02 + seed, 2);
    float cup = smoothstep(-0.6, 0.5, uv.y * up) * (0.6 + 0.4 * ramp(0.0, 0.4, uv.x));   // cupped: upper half catches light
    // lavender-grey as B (probed 80-130 across the bodies), a little desaturated: the last pass read too dark (the
    // right hill block sat 9-14 levels low after the map)
    vec3 c = mix(rgb(58.0, 55.0, 78.0), rgb(124.0, 118.0, 162.0), clamp(0.15 + 0.7 * cup + 0.3 * n, 0.0, 1.0));
    vec3 h = hash32(vec2(seed, 7.0));
    vec2 g1 = vec2(0.35 + 0.35 * h.x, (0.15 + 0.5 * h.y) * up), g2 = vec2(0.2 + 0.6 * h.z, (h.x - 0.6) * up);
    float gl = exp(-sq((uv.x - g1.x) / (0.16 + 0.1 * h.z)) - sq((uv.y - g1.y) / 0.32))
             + 0.6 * step(0.4, h.y) * exp(-sq((uv.x - g2.x) / 0.12) - sq((uv.y - g2.y) / 0.25));
    c = mix(c, rgb(158.0, 158.0, 214.0), 0.6 * clamp(gl, 0.0, 1.0) * (0.7 + 0.5 * n));
    col = mix(col, c * tone, a);
    cov = max(cov, a);
}

// Soft dew bokeh for the defocused leaves: discs r 2-8 px (mostly small), soft edge, slightly brighter rim.
vec4 lvSoftBokeh(vec2 P, float seed) {
    float cell = 15.0;
    vec4 v = voronoi(P / cell + seed, 1.0);
    vec3 h = hash32(v.zw + seed);
    if (h.x > 0.4) return vec4(0.0);
    float r = 2.0 + 6.0 * h.z * h.z, d = v.x * cell;
    float disc = 1.0 - smoothstep(r - 1.8, r + 1.2, d);
    float rim = smoothstep(r - 3.0, r - 0.5, d);
    vec3 bc = h.y < 0.6 ? rgb(150.0, 170.0, 220.0) : (h.y < 0.9 ? rgb(170.0, 150.0, 225.0) : rgb(210.0, 214.0, 236.0));
    return vec4(bc * (0.75 + 0.25 * rim), disc * (0.35 + 0.4 * h.y));
}

void lvRight(vec2 P, inout vec3 col, inout float cov) {
    if (P.x < 720.0 || P.y < 330.0) return;
    float lc = 0.0;
    lvCrinkle = 0.0;                                  // smooth margins: the fine wobble read as saw teeth when blurred
    // back to front; bases off the right / bottom edge so the frame crops them
    lvNearLeaf(P, col, lc, vec2(1080.0, 372.0), vec2(955.0, 392.0), 32.0, 0.06, 4.0, 0.85, 1.0);
    lvNearLeaf(P, col, lc, vec2(1070.0, 444.0), vec2(978.0, 428.0), 26.0, -0.05, 4.5, 0.9, 2.0);
    lvNearLeaf(P, col, lc, vec2(1075.0, 560.0), vec2(995.0, 628.0), 36.0, 0.05, 5.0, 0.8, 3.0);
    lvNearLeaf(P, col, lc, vec2(1040.0, 470.0), vec2(950.0, 592.0), 46.0, 0.07, 4.5, 1.0, 4.0);
    lvNearLeaf(P, col, lc, vec2(830.0, 612.0), vec2(744.0, 582.0), 18.0, 0.04, 4.5, 0.85, 5.0);
    lvNearLeaf(P, col, lc, vec2(1050.0, 610.0), vec2(878.0, 648.0), 34.0, 0.03, 5.5, 0.9, 6.0);
    if (lc > 0.003) {
        vec4 bk = lvSoftBokeh(P, 33.0);
        col = mix(col, bk.rgb, bk.a * lc);
    }
    cov = max(cov, lc);
    lvCrinkle = 1.0;
}

// LOWER-LEFT NEAR SLOPE, turn 10 (user: the old pair of "spray fronds" read as a frosted pipe lying on black: a pale
// blue diagonal ribbon with parallel edges and an even sprinkle of white dots). B (3x crop x 0-360, y 360-640) shows
// no band: a continuous out-of-focus mossy slope with a blurred fan of broad blue-green / silver leaves LYING on it,
// pointing down-right from the top-left corner, overlapping, brightest around (10-180, 405-540), dark gaps between
// them, breaking into the moss on every side; soft cyan-white bokeh discs of very different sizes, clustered on the
// wet leaves, a few warm; below and right dark blurred moss lumps with golden-olive glints.
// Probed (B, 7x7): leaves (96,117,131) at (80,445), (143,170,186) at (110,515), (98,157,191) at (160,540); gaps and
// moss (16,16,14) at (140,420), (23,22,17) at (200,575), (19,19,15) at (30,520), olive (41,41,38) at (100,620),
// (75,71,47) at (250,500); lilac leaf (92,92,124) at (20,380).
// Traced (base -> tip, half width): see lvLowerLeft. Procedural: sheen, outline breakup, moss lumps, bokeh.

// One blurred leaf of the near mass lying on the slope. Pw = the warped position (irregular, noise-shaped outline;
// the same warp for every leaf so the blur stays consistent). A broad soft contact shade (offset down-right) darkens
// whatever it lies on; the body is dark toward the petiole and its lower half, lit along its upper half toward the tip,
// with one broad soft wet sheen patch (no rim); its outline erodes into the moss in patches.
// wet = where bokeh dew clusters (lit upper half and sheen x coverage).
void lvMassLeaf(vec2 P, vec2 Pw, inout vec3 c, inout float lm, inout float wet, vec2 base, vec2 tip, float wid,
                float soft, vec3 dk, vec3 lt, float seed) {
    soft += lvSoftAdd;
    vec2 lo = min(base, tip) - wid - 2.0 * soft - 20.0, hi = max(base, tip) + wid + 2.0 * soft + 20.0;
    if (P.x < lo.x || P.y < lo.y || P.x > hi.x || P.y > hi.y) return;
    vec3 h = hash32(vec2(seed, 3.0));
    float bend = 0.25 * (h.z - 0.5);                                     // each leaflet its own curve
    vec2 uv, uvS;
    float e, eS;
    float aS = lvLeaf(Pw - vec2(5.0, 7.0), base, tip, wid * 1.1, bend, soft + 7.0, uvS, eS);
    c *= 1.0 - 0.5 * aS;
    float a = lvLeaf(Pw, base, tip, wid, bend, soft, uv, e);
    if (a < 0.003) return;
    float n = fbm(P * 0.03 + seed, 2);
    a *= 1.0 - 0.8 * e * smoothstep(-0.05, 0.35, fbm(P * 0.045 + seed + 9.0, 2));   // outline breaks into the moss
    float up = sign(base.x - tip.x + 1e-3);                              // uv.y * up > 0: the screen-upper half
    float upper = smoothstep(-0.8, 0.7, uv.y * up);
    float lit = clamp(0.12 + 0.5 * upper * (0.4 + 0.6 * clamp(uv.x, 0.0, 1.0)) + 0.45 * n, 0.0, 1.0);
    vec3 lc = mix(dk, lt, lit);
    vec2 g = vec2(0.3 + 0.4 * h.x, 0.1 + 0.4 * h.y);
    float gl = exp(-sq((uv.x - g.x) / (0.2 + 0.1 * h.z)) - sq((uv.y * up - g.y) / 0.5));
    lc = mix(lc, lt * 1.35, 0.5 * gl * smoothstep(-0.3, 0.3, n + 0.15));
    lc *= 0.6 + 0.4 * smoothstep(0.0, 0.3, uv.x);                        // darker toward the petiole, under the mass
    c = mix(c, lc, a);
    lm = max(lm, a);
    wet = max(wet, a * clamp(0.35 * upper + gl, 0.0, 1.0));
}

// Light weight of a leaflet of the near clump from its middle point: the upper clump (30-200, 410-520) is the brightest,
// silver-cyan; leaflets away from it are dimmer (B).
float lvClumpK(float x, float y) {
    return 0.6 + 0.55 * exp(-sq((x - 115.0) / 100.0) - sq((y - 465.0) / 55.0));
}

// Bokeh: soft defocused discs, one per jittered cell (searched over the 3 x 3 neighbourhood, so no disc is cut by a
// cell border), radius rLo..rHi (mostly small, a few large), brightness varied, no rim. A disc shows where the mask at
// the pixel exceeds its own rank (soft), so discs cluster where mask is high. Cyan-white, white, a few warm (B).
vec4 lvBokehField(vec2 P, float cell, float rLo, float rHi, float mask, float seed) {
    vec2 id = floor(P / cell);
    vec4 r = vec4(0.0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 cid = id + vec2(float(i), float(j));
            vec4 h = hash44(vec4(cid, seed, 1.0));
            float vis = smoothstep(h.x - 0.12, h.x + 0.12, mask);
            if (vis < 0.003) continue;
            vec2 ctr = (cid + 0.15 + 0.7 * h.yz) * cell;
            float big = h.w * h.w * h.w;
            float rad = mix(rLo, rHi, big);
            float disc = (1.0 - smoothstep(rad - 0.8 - 0.3 * rad, rad + 0.8, length(P - ctr))) * vis;
            if (disc <= r.a) continue;
            float k = fract(h.y * 7.13 + h.z * 3.71), br = 0.55 + 0.5 * fract(h.x * 5.37 + h.w * 2.9);
            vec3 bc = k < 0.6 ? rgb(140.0, 182.0, 220.0) : (k < 0.92 ? rgb(198.0, 214.0, 236.0) : rgb(214.0, 190.0, 140.0));
            r = vec4(bc * br, disc);
        }
    }
    return r;
}

// The out-of-focus lower-left slope (x 0-345, y 380-640): dark lumpy blurred moss below the bank edge, the blurred leaf
// fan lying on it, bokeh on the wet leaves.
void lvLowerLeft(vec2 P, inout vec3 col, inout float cov) {
    if (P.x > 360.0 || P.y < 340.0) return;
    float edgeY = fpPl6(P.x, vec2(0.0, 400.0), vec2(70.0, 410.0), vec2(130.0, 450.0), vec2(190.0, 490.0),
                        vec2(240.0, 530.0), vec2(340.0, 605.0)) + 10.0 * fbm(P * 0.02 + 4.0, 2);
    float a = smoothstep(-8.0, 8.0, P.y - edgeY);
    // ground: blurred moss LUMPS (15-40 px, soft, the defocus of the leaves), near black in the hollows, dark olive on
    // the lumps, lit golden-olive on their upper-right sides, brighter toward the bank edge at the upper right
    float g = ramp(40.0, 300.0, P.x + 0.45 * (560.0 - P.y));
    vec2 hq = P * 0.026;
    float hN = fbm(hq + 3.0, 3), hL = fbm(hq + vec2(0.1, -0.1) + 3.0, 3);
    float lump = smoothstep(-0.35, 0.35, hN + 0.3 * fbm(P * 0.06 + 13.0, 2));
    float slope = clamp(0.5 + 6.0 * (hL - hN), 0.0, 1.0);                // lit on the upper-right side of each lump
    vec3 gc = mix(rgb(10.0, 10.0, 8.0), rgb(38.0, 36.0, 22.0), lump);
    gc = mix(gc, rgb(74.0, 70.0, 38.0), lump * slope * (0.35 + 0.65 * g));
    gc *= 1.0 - 0.55 * smoothstep(0.0, 0.45, fbm(P * 0.011 + 23.0, 2)) * (1.0 - 0.6 * g);   // large dark hollows
    // exposure from the last light-map fit (base vs B): x 120-345, y 480-640 needed ~2.1x, the bottom-left corner ~0.85x
    gc *= mix(0.4, 2.6, sqrt(g));
    // golden-olive glints: a few soft blurred highlights on the lit lumps
    vec4 gb = lvBokehField(P, 24.0, 2.5, 6.0, 0.3 * lump * slope * (0.3 + 0.7 * g), 29.0);
    gc = mix(gc, gb.rgb * vec3(0.95, 0.85, 0.5), 0.45 * gb.a);
    // next to the bank edge the moss comes into focus: a few fine dew points on the lit tufts
    float foc = ramp(40.0, 5.0, P.y - edgeY);
    gc += rgb(170.0, 188.0, 215.0) * fpDew(P, 5.0, 0.07, 9.0) * foc * lump * 0.7 * (1.0 - 0.85 * ramp(470.0, 600.0, P.y));
    vec3 c = mix(col, gc, a);
    // the blurred leaf clump, traced on the 3x crop of B, back (dim, low) to front (bright, top); one warp for all.
    // Turn 11 (orchestrator: 5-6 long parallel blades read as a row of feathers): many SHORT broad leaflets (25-80 px,
    // widths 11-22 px) at varied angles (from slightly rising to steeply down), overlapping; the bright silver-cyan and
    // the bokeh concentrated on the upper clump around (30-200, 410-520) (clump weight at each leaflet's middle)
    vec2 Pw = P + 6.0 * vec2(fbm(P * 0.022 + 51.0, 2), fbm(P * 0.022 + 57.0, 2));
    float lm = 0.0, wet = 0.0;
    lvCrinkle = 0.0;
    // turn 12 (user: a little blur, the front objects looked detached): ~2 px more edge softness on the leaflets toward
    // the bank (the clump's upper / right side, within ~40 px of the bank edge), so the clump melts into the moss
    lvSoftAdd = 2.0 * ramp(40.0, 0.0, P.y - edgeY);
    vec3 dk = rgb(24.0, 32.0, 40.0), lt = rgb(96.0, 122.0, 140.0), cy = rgb(80.0, 128.0, 158.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(-25.0, 612.0), vec2(80.0, 646.0), 18.0, 8.0, dk * 0.7, lt * 0.4, 1.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(110.0, 552.0), vec2(170.0, 610.0), 15.0, 7.0, dk * 0.8, lt * 0.45, 2.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(-20.0, 455.0), vec2(48.0, 522.0), 19.0, 6.0, dk * 0.8, lt * 0.6, 3.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(110.0, 505.0), vec2(222.0, 560.0), 16.0, 5.0, dk, cy * lvClumpK(165.0, 532.0), 4.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(120.0, 520.0), vec2(150.0, 566.0), 12.0, 5.0, dk, lt * lvClumpK(135.0, 543.0), 9.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(0.0, 482.0), vec2(42.0, 500.0), 12.0, 5.0, dk, cy * lvClumpK(21.0, 491.0), 10.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(40.0, 470.0), vec2(118.0, 500.0), 18.0, 5.0, dk, lt * lvClumpK(79.0, 485.0), 5.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(60.0, 482.0), vec2(84.0, 528.0), 12.0, 5.0, dk, cy * lvClumpK(72.0, 505.0), 11.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(170.0, 505.0), vec2(214.0, 522.0), 11.0, 5.0, dk, lt * lvClumpK(192.0, 513.0), 12.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(95.0, 490.0), vec2(168.0, 540.0), 15.0, 5.0, dk, lt * 1.1 * lvClumpK(131.0, 515.0), 13.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(150.0, 470.0), vec2(184.0, 514.0), 11.0, 5.0, dk, cy * lvClumpK(167.0, 492.0), 14.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(90.0, 445.0), vec2(150.0, 490.0), 14.0, 5.0, dk, lt * lvClumpK(120.0, 467.0), 6.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(130.0, 455.0), vec2(182.0, 468.0), 12.0, 5.0, dk, lt * 0.9 * lvClumpK(156.0, 461.0), 15.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(10.0, 430.0), vec2(48.0, 472.0), 13.0, 5.0, dk, cy * lvClumpK(29.0, 451.0), 16.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(35.0, 425.0), vec2(105.0, 440.0), 16.0, 5.0, dk, lt * 1.1 * lvClumpK(70.0, 432.0), 17.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(60.0, 416.0), vec2(108.0, 406.0), 12.0, 5.0, dk, lt * lvClumpK(84.0, 411.0), 18.0);
    lvMassLeaf(P, Pw, c, lm, wet, vec2(-25.0, 405.0), vec2(60.0, 445.0), 22.0, 5.5, dk, lt * lvClumpK(18.0, 425.0), 7.0);
    // the violet-grey leaf at the top-left corner: darker, a faint sheen (it read as a pale smooth capsule)
    lvMassLeaf(P, Pw, c, lm, wet, vec2(-32.0, 368.0), vec2(46.0, 393.0), 15.0, 5.0, rgb(38.0, 36.0, 54.0),
               rgb(98.0, 96.0, 132.0), 8.0);
    lvCrinkle = 1.0;
    lvSoftAdd = 0.0;
    // bokeh dew: large soft discs clustered on the wet leaves (r 1.5-7 px), a sparse set of small ones on their lit tops
    float clumpP = exp(-sq((P.x - 115.0) / 100.0) - sq((P.y - 465.0) / 55.0));
    vec4 bk = lvBokehField(P, 17.0, 1.5, 7.0, 0.65 * smoothstep(0.05, 0.5, wet) * (0.25 + 0.9 * clumpP), 7.0);
    c = mix(c, bk.rgb, 0.85 * bk.a);
    bk = lvBokehField(P, 9.0, 1.0, 2.6, 0.45 * smoothstep(0.2, 0.7, wet) * (0.2 + 0.9 * clumpP), 19.0);
    c = mix(c, bk.rgb * 1.1, 0.8 * bk.a);
    col = c;
    cov = max(cov, max(a, lm));
}

vec4 lvAll(vec2 P, vec3 col) {
    float cov = 0.0;
    lvLowerLeft(P, col, cov);
    // the right violet plant: stems and leaves standing in front of the moss (not buried in it), with contact shade
    lvRight(P, col, cov);
    return vec4(col, cov);
}

void leavesLayer(vec2 P, float px, inout vec3 col) {
    // the one haze for the near leaves (depth 0.008: 0.025 put a floor under their darks), exact for their composite
    vec4 r = lvAll(P, col);
    col = fpHazeOver(col, r.rgb, r.a, 0.008);
}
// COMPONENT mushrooms: caps, stems, glow (SOLO 9). Owner: ForestNear. Prefix mu.
//
// Reference B f01 (crops at 6x and 8x, colours probed 3x3 on the reference):
//   LEFT GROUP on the moss bank under the ferns, x 85-200, y 284-385; six translucent glowing caps, lit from inside:
//     M1 big umbrella, rim (95,306)-(156,316) (tilted ~9 deg, right side low), crown (125,286); rx 31, dome 24.
//        top lilac-grey (131,132,178) left, (140,142,154) right; lower-left rim deep violet (100,90,129); the inner
//        glow is warm cream just above the rim, left of centre (125,309) (228,211,184), (135,312) (209,195,179).
//        Stem pale lilac (139,133,137), 7-8 px wide, from the cap centre down and curving left to (112,350), lost in
//        the moss there.
//     M2 small, rim (88,325)-(112,327), crown (100,315); pale (159,157,175).
//     M3 small, rim (123,343)-(148,345), crown (135,331); glowing core (135,338) (204,195,194).
//     M4 broad flat umbrella, rim (143,333)-(192,343), crown (167,323); top violet (143,141,181)-(149,145,199), rim
//        (185,338) saturated blue-violet (112,128,189); underside warm (165,340) (171,149,119). Stem (165,342) to
//        (158,368), 8 px; warm glowing foot (159,362) (229,215,191).
//     M5 small bright cap (163-183, 362-377), (173,370) (221,212,201); M6 a flat side-on cap behind it (170-198,
//        356-366), brownish (138,126,111).
//   RIGHT GROUP at the far end of the right bank, x 795-870, y 370-412, smaller and bluer:
//     R1 rim (835,384)-(867,384), crown (851,372): blue-lilac top (175,165,177), warm under (153,134,116);
//        golden stems (851,386)-(850,402) (92,83,75 shaded / 195,174,153 lit).
//     R2 conical, rim (812,392)-(834,392), crown (823,383); cyan-blue (137,181,213); pale blue stem (117,144,178).
//     R3 rim (797,401)-(818,401), crown (807,392); (149,161,183); golden stem (808,400)-(805,410) (202,178,144).
//     R4 rim (829,399)-(841,399), crown (835,392); (164,163,172).
//   Material (C crops (150-420, 580-860) for detail): thin translucent caps glowing from inside, brightest just
//   above the gills and along the lower rim; the rim edge is a saturated violet line; fine radial striations and a
//   few white dew specks on top; gills seen from below as warm radial lines converging on the stem; stems
//   translucent, paler at the edges (backlit), warm toward the foot. Soft halo of their light on the moss.
//   Edges soft (about 1 px at B's resolution). Shape and placement are traced; striations, gills, specks procedural.

float muSoft = 0.55;   // edge softness in px: the far right group is a little out of focus

// Cap of an umbrella / dome mushroom. c = centre of the rim line, rx = half width, h = dome height, ud = depth of the
// underside belly below the rim line, tilt = rim slope (radians, positive = right side lower on screen).
// Colours: top, rim (violet edge), glow (warm interior). Returns colour and coverage; halo = soft light around it.
vec4 muCap(vec2 P, vec2 c, float rx, float h, float ud, float tilt, float pointy, vec3 top, vec3 rimC, vec3 glow,
           float gx, float seed, out float halo) {
    // glow breathing (loop-periodic, exactly 1 at gT = 0): turn 14, the inner glow and its spill swing ~+-30-50 %
    // (amp 0.3; +-15-25 % was not perceptible at 1 s sampling), the shell ~+-20 %; left group 1 cycle per loop, right
    // group 2, each cap on its own phase. The warm glow colours were lowered so the bright phase is not flattened by
    // the highlight roll-off.
    float gg = glowGain(seed * 7.0 + 3.0, seed > 10.0 ? 2.0 : 1.0, 0.3);
    glow *= gg;
    vec2 d = P - c;
    float cs = cos(tilt), sn = sin(tilt);
    vec2 q = vec2(cs * d.x + sn * d.y, -sn * d.x + cs * d.y);   // q.x along the rim, q.y down
    float u = q.x / rx, v = -q.y;                                 // v up, px
    float au = abs(u);
    float w = max(1.0 - au * au, 0.0);
    float ht = h * mix(pow(w, 0.55), w, pointy) * (1.0 + 0.04 * sin(u * 9.0 + seed));   // dome, slightly lumpy
    float vb = -ud * pow(w, 0.7);                                                         // underside belly
    float sd = max(max(v - ht, vb - v), (au - 1.0) * rx);
    float a = fpFill(sd, muSoft);
    float e = length(vec2(u, (v - 0.35 * h) / (0.9 * h + ud)));
    // their light falls on the stem and the moss just BELOW the cap (B): no round halo disc around the dome
    float below = 1.0 - smoothstep(-0.6 * h, 0.15 * h, v);
    // the spill on the moss below: its reach grows and shrinks with the glow
    halo = exp(-sq(max(e - 0.9, 0.0)) * 60.0 / (gg * gg)) * (1.0 - a) * gg * below;
    halo += 2.0 * (gg - 1.0) * exp(-sq(max(e - 0.9, 0.0)) * 14.0 / (gg * gg)) * (1.0 - a) * below;   // breathing spill on the moss below
    if (a < 0.002) return vec4(0.0);
    float t = clamp((v - vb) / max(ht - vb, 0.5), 0.0, 1.0);    // 0 underside .. 1 crown
    // B (3x crop of x 80-205, y 275-385): the caps are pale, glassy lilac-white shells, not saturated blue discs; the
    // gill ribs show through the shell as soft radial streaks, a broad glossy highlight sits high on the crown, the
    // warm inner light fills the lower half, and the moss behind shows faintly through the thin shell
    vec3 col = mix(top, rimC, smoothstep(0.55, 1.0, au) * (0.5 + 0.5 * (1.0 - t)));
    col = mix(col, col * vec3(0.92, 0.92, 1.08), 0.5);                          // a little blue-violet, no more
    col *= 0.85 + 0.15 * t;
    col *= 1.0 - 0.15 * exp(-sq((u - 0.25) / 0.35) - sq((t - 0.6) / 0.25));      // a little deeper right of the crown
    // gill ribs seen through the shell: soft radial streaks from the crown, stronger low on the cap
    float ang = atan(u, (v + 0.6 * h) / h);
    float rib = smoothstep(0.2, 1.0, sin(ang * 22.0 + 2.0 * sin(seed)) + 0.3 * sin(ang * 51.0 + seed));
    col *= 1.0 - 0.16 * rib * (0.4 + 0.6 * (1.0 - t));
    col += glow * 0.12 * (1.0 - rib) * (1.0 - t);                               // light leaking between the ribs
    // inner glow: a warm band across the lower half of the cap (light inside), strongest around gx
    float g = exp(-sq((t - 0.25) / 0.3)) * (0.3 + 0.7 * exp(-sq((u - gx) / 0.5))) * ramp(1.0, 0.75, au);
    col = mix(col, glow, 0.7 * g);                                                // lit warm from inside
    // broad glossy pale highlight high on the crown, left of centre
    col += vec3(0.42, 0.42, 0.5) * exp(-sq((u + 0.25) / 0.32) - sq((t - 0.78) / 0.2));
    // underside: gills as warm radial lines converging on the stem top
    if (v < 0.0) {
        float gl = 0.5 + 0.5 * cos(atan(q.x, ud * 1.2 + q.y + 1.0) * 34.0);
        vec3 under = mix(glow * 0.85, glow, gl) * (0.75 + 0.25 * w);
        col = mix(col, under, ramp(0.0, -1.2, v) * 0.85);
    }
    // bright sharp lower rim (the lit edge of the umbrella) and a thin saturated violet outline
    col += glow * 1.1 * exp(-sq((v - 0.3) / 0.55)) * w;                           // crisp bright lower rim
    col = mix(col, rimC * 1.15, 0.35 * ramp(-1.6, 0.0, sd) * (0.4 + 0.6 * au));
    // glass shell: a pale lilac line along the dome's outline
    col = mix(col, rgb(170.0, 172.0, 214.0), 0.15 * ramp(-1.1, -0.1, sd) * step(0.5, v) * (1.0 - ramp(0.8, 1.0, au)));   // faint, no bright outline
    // dew specks
    col += vec3(0.9, 0.9, 1.0) * fpDew(q, 2.2, 0.05, seed) * 0.5 * step(0.0, v);
    // the shell is thin: a little of what is behind shows through, more toward the crown
    col *= mix(1.0, gg, 0.65);                                                  // the shell breathes ~+-20 %
    return vec4(col, a * mix(0.9, 0.72, t));                                   // thin shell: the moss shows through the crown
}

// Translucent stem along a quadratic curve a -> b -> e, radii ra (top) and rb (foot); dissolves into the moss over
// the last fade px. Colour top -> foot, edges brighter (backlit), a faint lit core line.
vec4 muStem(vec2 P, vec2 a, vec2 b, vec2 e, float ra, float rb, float fade, vec3 cTop, vec3 cFoot) {
    float d0 = sdQuadraticBezier(P, a, b, e);
    float s = clamp(dot(P - a, e - a) / dot(e - a, e - a), 0.0, 1.0);
    float r = mix(ra, rb, s) * (1.0 + 0.25 * ramp(0.75, 1.0, s));           // slight bulb at the foot
    float cov = fpFill(d0 - r, 0.6);
    if (cov < 0.002) return vec4(0.0);
    float x = clamp(d0 / max(r, 0.5), 0.0, 1.0);
    float sgn = sign((e.x - a.x) * (P.y - a.y) - (e.y - a.y) * (P.x - a.x));   // which side of the stem
    vec3 col = mix(cTop, cFoot, smoothstep(0.1, 1.0, s));
    col *= 0.85 + 0.18 * x * x;                                                  // backlit edges
    col *= 0.66 + 0.34 * smoothstep(-0.7, 0.7, -sgn * x);                        // shaded left side, lit right (not flat white)
    col += cTop * 0.22 * exp(-sq((x - 0.55) / 0.22)) * step(0.0, -sgn);        // side highlight (right)
    col *= 0.95 + 0.10 * gradientNoise(vec2(x * 3.0 + 7.0, P.y * 0.12 + P.x * 0.03));   // lengthwise fibres
    cov *= ramp(e.y + 1.0, e.y - fade, P.y);
    return vec4(col, cov * 0.95);
}

// Depth of the group being drawn: the one haze (atmoHaze) is applied to each cap / stem as it is composited, and
// the glow spilled on the moss is dimmed by the same air (fpAirT). Set by mushroomsLayer.
float muDepth = 0.06;
void muOver(inout vec3 col, vec4 m) { col = mix(col, atmoHaze(m.rgb, muDepth), m.a); }
// Contact shade where a stem enters the moss: a soft flat ellipse under the foot (restrained, max 35 %).
void muFoot(inout vec3 col, vec2 P, vec2 f, float r) {
    vec2 d = (P - f) / vec2(2.2 * r, r);
    col *= 1.0 - 0.35 * exp(-dot(d, d));
}

// Left group (x 85-200, y 284-385), back to front.
void muLeftGroup(vec2 P, inout vec3 col) {
    vec3 lil = rgb(150.0, 150.0, 198.0), vio = rgb(112.0, 106.0, 168.0), warm = rgb(232.0, 214.0, 186.0) * 0.82;   // pale glassy lilac (B); glow lowered for headroom
    float h1, h2, h3, h4, h5, h6;
    vec4 m;
    // stems first (behind their caps), after the contact shade of their feet
    muFoot(col, P, vec2(111.0, 352.0), 4.0);
    muFoot(col, P, vec2(104.0, 342.0), 3.0);
    muFoot(col, P, vec2(137.0, 357.0), 3.0);
    muFoot(col, P, vec2(158.0, 370.0), 4.0);
    muFoot(col, P, vec2(173.0, 386.0), 3.0);
    // stems: thinner, gently curved, mid lilac-grey (they read too white and straight), warm only at the glowing foot
    muOver(col, muStem(P, vec2(124.0, 312.0), vec2(127.0, 336.0), vec2(111.0, 352.0), 2.9, 2.4, 8.0,
                       rgb(126.0, 120.0, 132.0), rgb(122.0, 114.0, 116.0)));
    muOver(col, muStem(P, vec2(101.0, 326.0), vec2(98.0, 334.0), vec2(104.0, 342.0), 1.8, 1.5, 6.0,
                       rgb(126.0, 124.0, 138.0), rgb(116.0, 112.0, 118.0)));
    muOver(col, muStem(P, vec2(136.0, 344.0), vec2(139.0, 351.0), vec2(137.0, 357.0), 1.8, 1.7, 5.0,
                       rgb(136.0, 130.0, 140.0), rgb(124.0, 116.0, 112.0)));
    muOver(col, muStem(P, vec2(166.0, 340.0), vec2(160.0, 356.0), vec2(158.0, 370.0), 2.7, 2.5, 6.0,
                       rgb(134.0, 126.0, 130.0), rgb(210.0, 196.0, 172.0)));
    muOver(col, muStem(P, vec2(174.0, 374.0), vec2(176.0, 380.0), vec2(173.0, 386.0), 1.8, 1.7, 5.0,
                       rgb(168.0, 160.0, 156.0), rgb(142.0, 134.0, 126.0)));
    // M6 flat, side-on, behind M5
    m = muCap(P, vec2(184.0, 364.5), 14.0, 6.0, 1.5, 0.1, 0.4, rgb(150.0, 140.0, 130.0), rgb(120.0, 110.0, 120.0),
              rgb(190.0, 175.0, 150.0), 0.0, 6.0, h6);
    muOver(col, m);
    // M2 small, left
    m = muCap(P, vec2(100.0, 326.0), 12.5, 10.5, 2.0, 0.08, 0.2, rgb(156.0, 154.0, 176.0), vio,
              rgb(200.0, 192.0, 190.0), -0.1, 2.0, h2);
    muOver(col, m);
    // M1 big umbrella
    m = muCap(P, vec2(125.5, 310.5), 31.5, 25.0, 4.0, 0.18, 0.3, lil, vio, warm, -0.15, 1.0, h1);
    muOver(col, m);
    // M3 small, centre
    m = muCap(P, vec2(135.5, 344.0), 13.0, 12.0, 2.5, 0.08, 0.15, rgb(158.0, 152.0, 168.0), rgb(110.0, 104.0, 150.0),
              rgb(214.0, 204.0, 200.0), 0.0, 3.0, h3);
    muOver(col, m);
    // M4 broad, right
    m = muCap(P, vec2(167.5, 338.5), 25.5, 15.0, 4.0, 0.2, 0.0, rgb(150.0, 150.0, 206.0), rgb(112.0, 124.0, 200.0),
              rgb(190.0, 162.0, 124.0), -0.1, 4.0, h4);
    muOver(col, m);
    // M5 small bright, bottom right
    m = muCap(P, vec2(172.5, 373.0), 11.0, 15.0, 2.0, 0.05, 0.3, rgb(172.0, 168.0, 182.0), rgb(130.0, 128.0, 168.0),
              rgb(214.0, 204.0, 192.0), 0.0, 5.0, h5);
    muOver(col, m);
    float halo = 0.9 * h1 + 0.5 * h4 + 0.35 * (h2 + h3 + h5);
    // their light on the moss around them, shaped by the receiving surface: it multiplies the moss's own colour (lit
    // tufts catch it, hollows stay dark), plus only a faint additive veil (no round bloom disc)
    col = max(col + col * vec3(1.0, 0.95, 1.15) * 1.8 * fpAirT(muDepth) * halo + rgb(170.0, 160.0, 190.0) * 0.04 * halo, vec3(0.0));
}

// Right group (x 795-870, y 370-412): small blue caps over warm golden stems.
void muRightGroup(vec2 P, inout vec3 col) {
    vec3 gold = rgb(205.0, 176.0, 135.0);
    float h1, h2, h3, h4;
    vec4 m;
    muSoft = 1.1;
    // a tangle of thin golden stalks and threads under the caps (B: glowing gold below R1 and R3)
    float tg = 1e4;
    tg = min(tg, sdQuadraticBezier(P, vec2(848.0, 387.0), vec2(845.0, 393.0), vec2(847.0, 400.0)));
    tg = min(tg, sdQuadraticBezier(P, vec2(854.0, 387.0), vec2(857.0, 393.0), vec2(855.0, 399.0)));
    tg = min(tg, sdQuadraticBezier(P, vec2(851.0, 390.0), vec2(853.0, 396.0), vec2(850.0, 402.0)));
    tg = min(tg, sdQuadraticBezier(P, vec2(806.0, 402.0), vec2(803.0, 406.0), vec2(805.0, 410.0)));
    tg = min(tg, sdQuadraticBezier(P, vec2(809.0, 402.0), vec2(811.0, 406.0), vec2(809.0, 410.0)));
    tg = min(tg, sdQuadraticBezier(P, vec2(835.0, 400.0), vec2(833.0, 404.0), vec2(834.0, 407.0)));
    muFoot(col, P, vec2(850.0, 401.0), 3.0);
    muFoot(col, P, vec2(823.0, 405.0), 2.5);
    muFoot(col, P, vec2(806.0, 411.0), 2.5);
    muFoot(col, P, vec2(836.0, 408.0), 2.0);
    col = mix(col, atmoHaze(gold * 1.1, muDepth), 0.8 * (1.0 - smoothstep(0.3, 0.9, tg)));
    col += gold * 0.08 * fpAirT(muDepth) * exp(-tg * tg / 6.0);
    // R1's tuft of three golden stalks
    muOver(col, muStem(P, vec2(851.0, 385.0), vec2(849.0, 392.0), vec2(850.0, 400.0), 1.7, 1.5, 4.0, rgb(196.0, 170.0, 130.0), gold));
    muOver(col, muStem(P, vec2(856.0, 385.0), vec2(859.0, 391.0), vec2(858.0, 398.0), 1.1, 1.0, 4.0, rgb(180.0, 156.0, 120.0), gold));
    muOver(col, muStem(P, vec2(846.0, 386.0), vec2(843.0, 392.0), vec2(844.0, 399.0), 1.0, 0.9, 4.0, rgb(170.0, 150.0, 118.0), gold));
    muOver(col, muStem(P, vec2(823.0, 392.0), vec2(822.0, 398.0), vec2(823.0, 404.0), 1.7, 1.6, 3.0, rgb(120.0, 146.0, 180.0), gold));
    muOver(col, muStem(P, vec2(807.0, 400.0), vec2(806.0, 405.0), vec2(806.0, 410.0), 1.8, 1.7, 3.0, rgb(200.0, 176.0, 146.0), gold));
    muOver(col, muStem(P, vec2(835.0, 399.0), vec2(835.0, 403.0), vec2(836.0, 407.0), 1.3, 1.2, 3.0, rgb(190.0, 170.0, 140.0), gold));
    m = muCap(P, vec2(851.5, 385.0), 16.5, 11.0, 2.0, 0.0, 0.2, rgb(150.0, 146.0, 176.0), rgb(92.0, 100.0, 160.0),
              rgb(170.0, 142.0, 110.0), 0.15, 11.0, h1);
    muOver(col, m);
    m = muCap(P, vec2(834.5, 399.5), 6.5, 6.5, 1.0, 0.0, 0.4, rgb(150.0, 148.0, 166.0), rgb(110.0, 115.0, 165.0),
              rgb(190.0, 172.0, 150.0), 0.0, 14.0, h4);
    muOver(col, m);
    m = muCap(P, vec2(822.5, 393.0), 11.0, 8.5, 1.2, 0.0, 0.85, rgb(126.0, 168.0, 208.0), rgb(90.0, 118.0, 196.0),
              rgb(160.0, 160.0, 172.0), 0.0, 12.0, h2);
    muOver(col, m);
    m = muCap(P, vec2(807.5, 401.0), 10.5, 8.0, 1.2, 0.05, 0.5, rgb(136.0, 148.0, 180.0), rgb(90.0, 106.0, 186.0),
              rgb(190.0, 170.0, 148.0), 0.0, 13.0, h3);
    muOver(col, m);
    muSoft = 0.55;
    float hr = h1 + 0.6 * (h2 + h3 + h4);
    col = max(col + col * vec3(1.0, 1.0, 1.2) * 0.9 * fpAirT(muDepth) * hr + rgb(150.0, 160.0, 200.0) * 0.02 * hr, vec3(0.0));
}

void mushroomsLayer(vec2 P, float px, inout vec3 col) {
    muDepth = 0.06;                                    // left group, on the near bank
    if (P.x > 65.0 && P.x < 225.0 && P.y > 255.0 && P.y < 400.0) muLeftGroup(P, col);
    muDepth = 0.05;                                    // right group, on the hill (0.04) at the far end of the right bank
    if (P.x > 775.0 && P.x < 890.0 && P.y > 355.0 && P.y < 425.0) muRightGroup(P, col);
}
// COMPONENT lights (SOLO 10): golden lights on the trunks, root-crest lights, warm bokeh, glowing golden root threads
// and the drifting spores. Owner: ForestPlate.
// MOTION (lights glow; the mist drifts in mist.glsl / distant.glsl): every light twinkles on its own clock (harness glowGain:
// swing about +-15-30 %, 1-3 whole cycles per LOOP, exactly 1.0 at gT = 0 so the gT = 0 frame is the static
// reference state the light map is fitted to), with a small warm spill on the bark / moss next to it that breathes
// with it. Spores drift on closed loops (< 2 px per 0.25 s) and twinkle with whole cycles per LOOP.
//
// Reference B f01:
//   56 small warm blobs on the trunks and canopy, measured as connected warm pixels (R > 110, R - B > 25, area 2-30)
//     above y 360 (list FP_FLIES: x, y, relative size); peak ~ (255,205,110); plus sparse faint static motes over the
//     trunks (x > 150, y < 380).
//   warm bokeh discs: (33,296), (81,339), (125,370), (159,341) by the left mushrooms; (837,562), (906,572), (870,540),
//     (765,560) low right; (505,624) path bottom; colour (235,195,125), radius 5-9 px, soft.
//   golden root threads at the far left, brightest (33,296) (172,138,79): fine, dim moss fibres catching light, broken
//     into short glints clustered low on the left (x 0-120, y 300-400), along five curves from (4,248) to (244,420).
//   material: emissive, additive.

const vec3 FP_FLIES[56] = vec3[56](
    vec3(910.0, 288.0, 1.00), vec3(379.0, 236.0, 1.00), vec3(505.0, 66.0, 1.00), vec3(361.0, 195.0, 1.00),
    vec3(436.0, 200.0, 0.95), vec3(442.0, 81.0, 0.70), vec3(408.0, 84.0, 0.70), vec3(359.0, 228.0, 0.60),
    vec3(419.0, 79.0, 0.50), vec3(871.0, 172.0, 0.35), vec3(992.0, 239.0, 0.35), vec3(880.0, 168.0, 0.30),
    vec3(769.0, 268.0, 0.25), vec3(677.0, 339.0, 0.25), vec3(447.0, 81.0, 0.20), vec3(362.0, 231.0, 0.20),
    vec3(900.0, 297.0, 0.20), vec3(238.0, 239.0, 0.15), vec3(378.0, 74.0, 0.15), vec3(729.0, 302.0, 0.15),
    vec3(920.0, 93.0, 0.45), vec3(300.0, 170.0, 0.30), vec3(417.0, 54.0, 0.25), vec3(345.0, 24.0, 0.20),
    vec3(923.0, 297.0, 0.70), vec3(280.0, 226.0, 0.15), vec3(123.0, 14.0, 0.90), vec3(140.0, 194.0, 0.50),
    vec3(892.0, 303.0, 0.25), vec3(903.0, 158.0, 0.15), vec3(271.0, 205.0, 0.15), vec3(879.0, 296.0, 0.15),
    vec3(935.0, 101.0, 0.45), vec3(930.0, 87.0, 0.15), vec3(394.0, 56.0, 0.20), vec3(555.0, 4.0, 0.15),
    vec3(475.0, 80.0, 0.15), vec3(483.0, 79.0, 0.15), vec3(300.0, 173.0, 0.15), vec3(940.0, 321.0, 0.30),
    vec3(882.0, 319.0, 0.40), vec3(258.0, 49.0, 0.40), vec3(940.0, 99.0, 0.25), vec3(927.0, 91.0, 0.15),
    vec3(915.0, 164.0, 0.15), vec3(127.0, 171.0, 1.00), vec3(976.0, 293.0, 0.30), vec3(927.0, 99.0, 0.25),
    vec3(416.0, 52.0, 0.15), vec3(356.0, 54.0, 0.15), vec3(929.0, 86.0, 0.15), vec3(661.0, 336.0, 0.15),
    vec3(129.0, 42.0, 0.45), vec3(135.0, 67.0, 0.55), vec3(945.0, 312.0, 0.20), vec3(152.0, 109.0, 1.00));

// Trunk lights; spill accumulates a warm light amount for the surfaces next to each light.
vec3 lgFlies(vec2 P, float px, inout float spill) {
    if (P.y > 390.0) return vec3(0.0);
    float s = 0.0;
    for (int i = 0; i < 56; i++) {
        vec2 d = P - FP_FLIES[i].xy;
        if (abs(d.x) > 16.0 || abs(d.y) > 16.0) continue;
        float fi = float(i), z = FP_FLIES[i].z;
        float tw = glowGain(fi + 0.5, 1.0 + floor(3.0 * hash11(fi + 40.0)), 0.35 + 0.1 * hash11(fi + 80.0));   // turn 15: ~+-50 %, core and glow together
        float dd = dot(d, d);
        float r = 0.7 + 0.8 * z + 0.35 * px;                             // bright core
        // core (lowered for headroom so its swing is not flattened by the highlight roll-off) plus a soft 6-10 px warm
        // glow around each light that breathes with it (turn 15: the cores alone were too small to read as twinkling)
        s += tw * ((0.62 + 0.55 * z) * exp(-dd / (r * r)) + 0.06 * z * exp(-dd / 9.0) + 0.07 * (0.4 + z) * exp(-dd / 50.0));
        spill += tw * (0.35 + 0.9 * z) * exp(-dd / 48.0);                // fades to < 1 % before the 16 px cull box
    }
    vec4 v = voronoi(P * 0.08, 1.0);
    vec3 h = hash32(v.zw + 11.0);
    float m = (1.0 - smoothstep(0.03, 0.12, v.x)) * step(0.9, h.x) * ramp(380.0, 300.0, P.y) * ramp(150.0, 250.0, P.x);
    m *= glowGain(h.z * 97.0, 1.0 + floor(3.0 * h.y), 0.15);
    return rgb(255.0, 205.0, 110.0) * (s + 0.3 * m * h.y);
}

const vec4 FP_BOKEH[9] = vec4[9](
    vec4(33.0, 296.0, 3.5, 0.55), vec4(81.0, 339.0, 3.0, 0.5), vec4(125.0, 370.0, 3.0, 0.55), vec4(159.0, 341.0, 3.0, 0.4),   // small and dim (B; the 6-7 px ones read as lens flares)
    vec4(837.0, 562.0, 9.0, 1.0), vec4(906.0, 572.0, 9.0, 1.0), vec4(870.0, 540.0, 7.0, 0.8), vec4(765.0, 560.0, 5.0, 0.5),
    vec4(505.0, 624.0, 6.0, 0.5));
vec3 lgBokeh(vec2 P) {
    float g = 0.0;
    for (int i = 0; i < 9; i++) {
        vec2 d = P - FP_BOKEH[i].xy;
        if (abs(d.x) > 30.0 || abs(d.y) > 30.0) continue;
        g += FP_BOKEH[i].w * fpDot(P, FP_BOKEH[i].xy, FP_BOKEH[i].z) * glowGain(float(i) + 200.0, 1.0 + floor(3.0 * hash11(float(i) + 210.0)), 0.3);
    }
    return rgb(235.0, 195.0, 125.0) * g;
}

vec3 lgThreads(vec2 P) {
    if (P.x > 260.0 || P.y < 230.0 || P.y > 460.0) return vec3(0.0);
    // B: bright tangled golden strands around (20-220, 240-420); ten curves, each wavy (a small noise warp), crossing
    vec2 W = P + 4.0 * vec2(fbm(P * 0.05 + 3.0, 2), fbm(P * 0.05 + 8.0, 2));
    float d = sdQuadraticBezier(W, vec2(4.0, 248.0), vec2(26.0, 292.0), vec2(46.0, 338.0));
    d = min(d, sdQuadraticBezier(W, vec2(18.0, 300.0), vec2(90.0, 328.0), vec2(170.0, 402.0)));
    d = min(d, sdQuadraticBezier(W, vec2(38.0, 332.0), vec2(118.0, 372.0), vec2(212.0, 446.0)));
    d = min(d, sdQuadraticBezier(W, vec2(86.0, 350.0), vec2(160.0, 388.0), vec2(244.0, 420.0)));
    d = min(d, sdQuadraticBezier(W, vec2(0.0, 270.0), vec2(40.0, 300.0), vec2(70.0, 360.0)));
    d = min(d, sdQuadraticBezier(W, vec2(10.0, 260.0), vec2(70.0, 250.0), vec2(120.0, 300.0)));
    d = min(d, sdQuadraticBezier(W, vec2(60.0, 280.0), vec2(104.0, 330.0), vec2(92.0, 392.0)));
    d = min(d, sdQuadraticBezier(W, vec2(118.0, 322.0), vec2(150.0, 298.0), vec2(204.0, 342.0)));
    d = min(d, sdQuadraticBezier(W, vec2(30.0, 362.0), vec2(82.0, 380.0), vec2(140.0, 424.0)));
    d = min(d, sdQuadraticBezier(W, vec2(150.0, 352.0), vec2(192.0, 372.0), vec2(222.0, 412.0)));
    // User / orchestrator verdict: the threads read as bright, uniformly thick yellow wires criss-crossing the left bank.
    // B's golden strands are fine moss fibres catching light: mostly dim, broken into short glints, clustered low on
    // the left (x 0-120, y 300-400). So: only short pieces survive (a high threshold on a fine noise along the curves),
    // a third of the old brightness, a softer core, and a weight that fades away from that cluster.
    float brk = smoothstep(0.2, 0.45, fbm(P * 0.11 + 5.0, 2)) * smoothstep(-0.1, 0.3, fbm(P * 0.035 + 17.0, 2));
    float zone = exp(-sq((P.x - 55.0) / 85.0) - sq((P.y - 345.0) / 60.0));
    // shimmer: each stretch of thread breathes on its own phase (smooth noise phase, 1 cycle per loop)
    float ph = 6.2831853 * (0.5 + fbm(P * 0.03 + 2.0, 2));
    float tw = 1.0 + GLOW * 0.2 * (sin(6.2831853 * gT / LOOP + ph) - sin(ph));
    return rgb(220.0, 178.0, 96.0) * brk * zone * tw * (exp(-d * d / 1.2) * 0.55 + exp(-d * d / 8.0) * 0.03);
}

// Golden lights on the root-arch crests, as in B: irregular clusters of 2-5 (sizes and brightness varied, many tiny
// and soft, warm halos merging), 7 clusters along the upper arch A, 4 on the right half of the lower arch B.
vec2 lgBez(vec2 a, vec2 b, vec2 c, float t) { return mix(mix(a, b, t), mix(b, c, t), t); }
vec2 lgCrest(int arch, float t) {
    if (arch == 0) return t < 0.35 ? lgBez(vec2(728.0, 322.0), vec2(752.0, 232.0), vec2(840.0, 213.0), 0.55 + 0.45 * t / 0.35)
                                   : lgBez(vec2(840.0, 213.0), vec2(905.0, 207.0), vec2(964.0, 240.0), (t - 0.35) / 0.65);
    return t < 0.4 ? lgBez(vec2(678.0, 350.0), vec2(718.0, 288.0), vec2(775.0, 283.0), 0.45 + 0.55 * t / 0.4)
                   : lgBez(vec2(775.0, 283.0), vec2(840.0, 290.0), vec2(918.0, 302.0), (t - 0.4) / 0.6);
}
vec3 rtCrestLights(vec2 P, float px, inout float spill) {
    if (P.x < 690.0 || P.x > 990.0 || P.y < 170.0 || P.y > 330.0) return vec3(0.0);
    float s = 0.0;
    for (int k = 0; k < 11; k++) {
        float fk = float(k);
        vec3 hk = hash32(vec2(fk, 29.0));
        int arch = k < 7 ? 0 : 1;
        float t = arch == 0 ? 0.12 + 0.125 * fk + 0.06 * (hk.x - 0.5) : 0.55 + 0.12 * (fk - 7.0) + 0.05 * (hk.x - 0.5);
        vec2 c = lgCrest(arch, t) + vec2(0.0, arch == 0 ? -17.0 : -15.0);   // on the crest of the thicker arches (turn 6)
        c -= 10.0 * vec2(fbm(c * 0.025, 2), fbm(c * 0.025 + 7.0, 2));   // undo the roots' warp (approximately)
        vec2 dc = P - c;
        float dd = dot(dc, dc);
        if (dd > 900.0) continue;
        float twc = glowGain(fk + 300.0, 1.0 + floor(2.0 * hk.x), 0.3);    // the cluster breathes together (turn 15: stronger)...
        s += 0.08 * (0.5 + hk.y) * twc * exp(-dd / 60.0);                // ...with a soft ~8 px warm glow that breathes with it
        spill += (0.4 + 0.6 * hk.y) * twc * exp(-dd / 160.0);           // warm light on the moss around it
        int n = 2 + int(hk.z * 3.99);
        for (int i = 0; i < 5; i++) {
            if (i >= n) break;
            vec3 h = hash32(vec2(fk * 5.0 + float(i), 31.0));
            vec2 o = c + vec2((h.x - 0.5) * 16.0, (h.y - 0.5) * 6.0 - 2.0 * h.z);
            if (h.z < 0.12) continue;                                     // hidden behind moss
            vec2 d = P - o;
            float r = 0.5 + 1.6 * h.z * h.z + 0.3 * px;
            float tw = twc * glowGain(fk * 5.0 + float(i) + 320.0, 1.0 + floor(3.0 * h.y), 0.3);   // ...each light on its own clock
            s += (0.3 + 0.9 * h.y) * tw * (exp(-dot(d, d) / (r * r)) + 0.05 * exp(-dot(d, d) / 40.0));
        }
    }
    return rgb(255.0, 205.0, 115.0) * s;
}

// Spores: sparse tiny warm pinpoints (a few pale cyan), concentrated where B has them: in the light shafts and
// around the lit trunks and root crests, almost none over the dark banks and the foreground. Three sheets with
// different cell sizes (41 / 57 / 73 px), each rotated differently, so no lattice lines up; a cell holds a mote only
// with probability 0.04 + 0.4 x the mask (about a quarter of the previous count overall). Most are ~1 px and dim, a
// few larger and brighter. Each drifts on a closed loop (one turn per LOOP, under 1 px per 0.25 s) and twinkles with
// 1-3 whole cycles per LOOP; at gT = 0 every mote is at rest. Each pixel reads only its own cell, so home (0.35-0.65
// of the cell) + drift (2a <= 4 px) + 3 x radius (<= 4.4 px) stays inside the cell (clearance >= 14 px): no pop.
float lgSporeMask(vec2 P) {
    float shafts = exp(-sq((P.x + 0.53 * P.y - 740.0) / 120.0)) * ramp(480.0, 260.0, P.y);
    float trunks = exp(-sq((P.x - 420.0) / 130.0) - sq((P.y - 140.0) / 130.0)) + exp(-sq((P.x - 900.0) / 100.0) - sq((P.y - 200.0) / 120.0));
    float crests = exp(-sq((P.x - 840.0) / 120.0) - sq((P.y - 260.0) / 50.0));
    return clamp(shafts + 0.8 * trunks + 0.7 * crests, 0.0, 1.0);
}
vec3 lgSpores(vec2 P) {
    vec3 acc = vec3(0.0);
    float w = 6.2831853 * gT / LOOP;
    for (int k = 0; k < 3; k++) {
        float fk = float(k);
        float cell = 41.0 + 16.0 * fk;
        float an = 0.37 + 0.84 * fk, ca = cos(an), sa = sin(an);
        vec2 q = mat2(ca, sa, -sa, ca) * P;
        vec2 g = q / cell + fk * 13.7, id = floor(g);
        // the mask is read once per cell, at its centre, so a mote is never cut by the density threshold
        vec2 pc = mat2(ca, -sa, sa, ca) * ((id + 0.5 - fk * 13.7) * cell);
        vec3 h = hash32(id + fk * 71.0);
        if (h.z > 0.04 + 0.4 * lgSporeMask(pc)) continue;
        vec3 h2 = hash32(id + 19.0 + fk * 3.0);
        float a = 0.8 + 1.2 * h2.z, p1 = 6.2831853 * h.x, p2 = 6.2831853 * h.y;
        float dir = h2.y < 0.5 ? 1.0 : -1.0;
        vec2 drift = GLOW * a * vec2(sin(w + p1) - sin(p1), cos(dir * w + p2) - cos(p2));
        vec2 dl = (g - id - (0.35 + 0.3 * h.xy)) * cell - drift;
        float big = h2.x * h2.x * h2.x;
        float r = 0.55 + 0.9 * big;
        float tw = (0.35 + 0.9 * big) * glowGain(h2.x * 113.0 + fk, 1.0 + floor(3.0 * h2.y), 0.12);
        acc += exp(-dot(dl, dl) / (r * r)) * tw * mix(vec3(1.0, 0.72, 0.30), vec3(0.55, 0.90, 1.0), step(0.85, fract(h2.x * 7.7)));
    }
    return acc;
}

// Emissive light is added after its host surface was hazed, so it is dimmed by the same air the host sits in
// (fpAirT at the host depth: trunk lights 0.1, root crests 0.2, root threads 0.05, warm bokeh 0.02, spores 0.1);
// nothing here mixes toward the air colour, so there is no second haze. The warm spill multiplies only the surface
// part of the hazed colour (col minus the air it already holds), so it lights bark and moss, not the air.
void lightsLayer(vec2 P, float px, inout vec3 col) {
    float spill = 0.0, spillC = 0.0;
    vec3 e = fpAirT(0.1) * lgFlies(P, px, spill) + fpAirT(0.02) * lgBokeh(P) + fpAirT(0.05) * lgThreads(P)
           + fpAirT(0.2) * rtCrestLights(P, px, spillC);
    vec3 airF = ATMO_COL * (1.0 - fpAirT(0.1)), airC = ATMO_COL * (1.0 - fpAirT(0.2));
    vec3 warm = vec3(1.0, 0.72, 0.38) * 0.35;
    col += max(col - airF, 0.0) * warm * min(spill, 2.0) + max(col - airC, 0.0) * warm * min(spillC, 2.0);
    col += e + 0.55 * fpAirT(0.1) * lgSpores(P);
}
// ethereal-forest (still camera, forest only), forest assembly (SOLO 0). Owner: ForestPlate.
// Composites the forest modules back to front; returns linear colour before the light map.
// Reference pixels P (1024 x 640, y down); every module is defined at least 30 px past the frame.
//
//   SOLO 1-10 draws one component alone, in place, over soloBg(): 1 distant, 2 mist + shafts, 3 trees, 4 roots,
//   5 path, 6 moss, 7 ferns, 8 near leaves, 9 mushrooms, 10 lights + spores. DIAG drops the mist veil and shafts.
//   Depth order: distant -> far mist + shafts -> trees -> roots -> path -> near mist veil -> moss -> ground mist over
//   the bases (mist depth 2) -> ferns -> mushrooms -> near leaves -> lights + spores -> vignette.
//   Light map (scene/meta.json): 40 x 25 gains fitted to f01 at gT = 0; the old cat box (x 440-532, y 340-446) and
//   the mushroom groups are masked out of the fit. Everything finer than its ~26 px cells is procedural.
//   INFERRED: B never shows the region behind the cat (x 440-532, y 340-446); what is drawn there (far path, mist
//   pool, mid-tree feet fading into it) is a plausible continuation, not observed.
//   Motion: the lights glow (lights.glsl, mushrooms.glsl) and the ATMOSPHERE drifts (far fog in distant.glsl, mid fog
//   + shaft shimmer, near veil and ground mist in mist.glsl), all on flowNoise / flowCurl / glowGain over the shared
//   loop clock; geometry and textures are static.
//   ATMOSPHERE: one haze, the harness's atmoHaze / ATMO_COL, applied ONCE per layer INSIDE each module (never here):
//   far trees 0.45, mid-ground undergrowth layers 0.4 / 0.22, mid trees 0.145, far / near foliage 0.3 / 0.2, root
//   arch A 0.2 / B 0.12, hill / right bank 0.025, right mushrooms 0.05, path 0.005 (bottom) -> 0.24 (far end) by ground
//   distance, mound 0.006, left bank 0.006, left mushrooms 0.06, left ferns 0.05, hero trees 0.02 (crowns up to 0.165
//   central / 0.09 right), near leaves 0.008 (near layers: even 0.02-0.03 lifted black to ~(17,24,35)); emissive
//   lights are dimmed by the air at their host's depth (fpAirT), never mixed toward ATMO_COL. The backlit backdrop
//   (light field, canopy masses, mid limbs) and the mist / shafts ARE the air and are not hazed again.
//   These depths are smaller than a "physical" layout would give because the curve saturates fast and B's mid-ground
//   objects (hero trunks, roots, banks) are darker than ATMO_COL: larger depths would wash them out above B.

vec3 environment(vec2 P, float px) {
#if SOLO != 0
    vec3 col = soloBg();
#if SOLO == 1
    distantLayer(P, px, col);
#elif SOLO == 2
    mistLayer(P, px, 0.0, col);
    mistLayer(P, px, 1.0, col);
    mistLayer(P, px, 2.0, col);
#elif SOLO == 3
    treesLayer(P, px, col);
#elif SOLO == 4
    rootsLayer(P, px, col);
#elif SOLO == 5
    pathLayer(P, px, col);
#elif SOLO == 6
    mossLayer(P, px, col);
#elif SOLO == 7
    fernsLayer(P, px, col);
#elif SOLO == 8
    leavesLayer(P, px, col);
#elif SOLO == 9
    mushroomsLayer(P, px, col);
#elif SOLO == 10
    lightsLayer(P, px, col);
#endif                                                  // any other id: soloBg() alone
    return col;
#else
    vec3 col = vec3(0.0);
    distantLayer(P, px, col);
#if !DIAG
    mistLayer(P, px, 0.0, col);
#endif
    treesLayer(P, px, col);
    rootsLayer(P, px, col);
    pathLayer(P, px, col);
#if !DIAG
    mistLayer(P, px, 1.0, col);
#endif
    mossLayer(P, px, col);
#if !DIAG
    mistLayer(P, px, 2.0, col);                                        // ground mist over the bases (user: no cut-outs)
#endif
    fernsLayer(P, px, col);
    mushroomsLayer(P, px, col);
    leavesLayer(P, px, col);
    lightsLayer(P, px, col);
    vec2 e = (P - vec2(512.0, 320.0)) / vec2(512.0, 320.0);
    col *= 1.0 - 0.3 * smoothstep(0.6, 1.6, dot(e, e));                // darker frame corners
    // exposure: the base read 7-10 levels dark before the map (turn 5: mean (72,82,95) against B's (79,91,105), fit
    // gain mean 1.39); a global lift (multiplicative, so the darks stay dark) plus more on the near ground, which lost
    // its haze floor
    col *= 1.27 * mix(vec3(1.06, 1.1, 1.1), vec3(1.25, 1.32, 1.3), ramp(330.0, 450.0, P.y));
    return col;
#endif
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    // Reference pixel of this fragment. A square canvas is the measurement harness (the repo's tools render
    // square): the 16:10 frame is squeezed onto it, exactly as the tools squeeze the reference. Any other canvas
    // shows the frame aspect-correct, fitted inside it; outside the frame is black.
    vec2 res = iResolution.xy;
    float px = REF / res.y;
    vec2 P = vec2(fragCoord.x / res.x * REFW, (1.0 - fragCoord.y / res.y) * REF);
    if (abs(res.x / res.y - 1.0) >= 0.01) {
        px = max(REFW / res.x, REF / res.y);
        P = vec2((fragCoord.x - 0.5 * res.x) * px + 0.5 * REFW, (0.5 * res.y - fragCoord.y) * px + 0.5 * REF);
    }

    float T = FREEZE_TIME >= 0.0 ? FREEZE_TIME : mod(iTime, LOOP);
#if GIF_STEPPED
    T = floor(T / DT) * DT;
#endif
    gT = T;

    vec3 col = environment(P, px) * lightMap(P);

    // finish: ease highlights into white, encode once, dither; black outside the 16:10 frame
#if !SOLO_KEY
    col = min(col, vec3(0.7)) + 0.3 * (1.0 - exp(-max(col - 0.7, 0.0) / 0.3));
#endif
    col *= step(0.0, P.x) * step(P.x, REFW) * step(0.0, P.y) * step(P.y, REF);
#if SOLO_KEY
    col = linearToSrgb(clamp(col, 0.0, 1.0));
#else
    col = linearToSrgb(clamp(col, 0.0, 1.0)) + ditherTPDF(fragCoord, 0);   // fixed grain: it must not reshuffle per frame
#endif
    fragColor = vec4(col, 1.0);
}
