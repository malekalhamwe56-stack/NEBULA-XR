#ifndef NX_COLOR_MATH_H
#define NX_COLOR_MATH_H

#include "ShaderTypes.h"

// Used by Video.metal and by the CPU tests in Verification/.
#ifdef __METAL_VERSION__
#define NX_F2(x, y) float2(x, y)
#define NX_F3(x, y, z) float3(x, y, z)
#define NX_F4(x, y, z, w) float4(x, y, z, w)
#else
#define NX_F2(x, y) (float2){(x), (y)}
#define NX_F3(x, y, z) (float3){(x), (y), (z)}
#define NX_F4(x, y, z, w) (float4){(x), (y), (z), (w)}
#endif

static inline float nx_luma(float3 c) {
    return 0.2126f * c.r + 0.7152f * c.g + 0.0722f * c.b;
}

static inline float nx_smooth(float from, float to, float x) {
    float t = clamp((x - from) / (to - from), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

// Pseudo-random 0...1 for film grain.
static inline float nx_hash(float x, float y) {
    float v = sin(x * 12.9898f + y * 78.233f) * 43758.5453f;
    return v - floor(v);
}

// How strongly a picture point belongs to one face rectangle (soft edge).
static inline float nx_face(float2 s, float x, float y, float w, float h) {
    if (w <= 0.0f || h <= 0.0f) { return 0.0f; }
    float dx = abs(s.x - (x + w * 0.5f)) / (w * 0.6f);
    float dy = abs(s.y - (y + h * 0.5f)) / (h * 0.6f);
    return 1.0f - nx_smooth(0.7f, 1.2f, max(dx, dy));
}

static inline float nx_faces(float2 s, NXParams p) {
    float weight = 0.0f;
    if (p.faceCount > 0.5f) { weight = nx_face(s, p.face0X, p.face0Y, p.face0W, p.face0H); }
    if (p.faceCount > 1.5f) { weight = max(weight, nx_face(s, p.face1X, p.face1Y, p.face1W, p.face1H)); }
    if (p.faceCount > 2.5f) { weight = max(weight, nx_face(s, p.face2X, p.face2Y, p.face2W, p.face2H)); }
    return weight;
}

// Smooths the visible steps of an 8x8 block codec where the two sides are already similar.
static inline float3 nx_deblock(float3 c, float3 before, float3 after, float position, float strength) {
    float inBlock = position - 8.0f * floor(position / 8.0f);
    if (inBlock >= 1.0f && inBlock < 7.0f) { return c; }
    float step = abs(nx_luma(before - after));
    float k = strength * (1.0f - nx_smooth(0.05f, 0.15f, step)) * 0.75f;
    float3 average = (before + after + c + c) * 0.25f;
    return mix(c, average, NX_F3(k, k, k));
}

// Height of a curved screen relative to a flat one, at horizontal position x (0...1).
static inline float nx_curve_height(float x, float curvature) {
    float d = 2.0f * x - 1.0f;
    return 1.0f - 0.14f * curvature * (1.0f - d * d);
}

// 1 at the centre, falling smoothly to 0 a quarter of the range away.
static inline float nx_bump(float x, float centre) {
    float t = clamp(abs(x - centre) / 0.25f, 0.0f, 1.0f);
    return 1.0f - t * t * (3.0f - 2.0f * t);
}

static inline float3 nx_grade(float3 c, NXParams p) {
    if (p.exposure != 0.0f || p.temperature != 0.0f || p.tint != 0.0f) {
        float3 linear = pow(max(c, NX_F3(0.0f, 0.0f, 0.0f)), NX_F3(2.2f, 2.2f, 2.2f));
        float3 gain = NX_F3(1.0f + 0.25f * p.temperature, 1.0f - 0.2f * p.tint, 1.0f - 0.25f * p.temperature);
        linear = linear * gain * (pow(2.0f, p.exposure) / nx_luma(gain));
        c = pow(linear, NX_F3(1.0f / 2.2f, 1.0f / 2.2f, 1.0f / 2.2f));
    }

    // Amplitudes are small enough that a grey ramp never reverses.
    float y = clamp(nx_luma(c), 0.0f, 1.0f);
    float low = 1.0f - y;
    float lift = 0.12f * p.shadows * nx_bump(y, 0.25f)
               + 0.12f * p.highlights * nx_bump(y, 0.75f)
               + 0.08f * p.blacks * low * low * low
               + 0.08f * p.whites * y * y * y;
    c = c + (lift + 0.25f * p.brightness);

    if (p.contrast != 0.0f) {
        c = (c - 0.5f) * (1.0f + p.contrast) + 0.5f;
    }
    if (p.gamma != 1.0f) {
        float power = 1.0f / p.gamma;
        c = pow(max(c, NX_F3(0.0f, 0.0f, 0.0f)), NX_F3(power, power, power));
    }

    float grey = nx_luma(c);
    float spread = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    float amount = p.saturation * (1.0f + p.vibrance * (1.0f - clamp(spread, 0.0f, 1.0f)));
    c = (c - grey) * amount + grey;

    if (p.hue != 0.0f) {
        // Rotate the colour-difference plane; luma is unchanged.
        float angle = p.hue * 0.01745329252f;
        float cb = c.b - grey;
        float cr = c.r - grey;
        float r = grey + cr * cos(angle) - cb * sin(angle);
        float b = grey + cr * sin(angle) + cb * cos(angle);
        float g = (grey - 0.2126f * r - 0.0722f * b) / 0.7152f;
        c = NX_F3(r, g, b);
    }
    return clamp(c, NX_F3(0.0f, 0.0f, 0.0f), NX_F3(1.0f, 1.0f, 1.0f));
}

// Edge-preserving 3x3 filter. n is row-major, n[4] is the centre.
static inline float3 nx_denoise(const thread float3 *n, float strength) {
    float3 centre = n[4];
    float sigma = 0.02f + 0.10f * strength;
    float3 sum = NX_F3(0.0f, 0.0f, 0.0f);
    float total = 0.0f;
    for (int i = 0; i < 9; ++i) {
        float closeness = (i == 4) ? 1.0f : ((i % 2 == 1) ? 0.75f : 0.55f);
        float3 d = n[i] - centre;
        float w = closeness * exp(-(d.r * d.r + d.g * d.g + d.b * d.b) / (2.0f * sigma * sigma));
        sum += n[i] * w;
        total += w;
    }
    float blend = clamp(strength * 1.5f, 0.0f, 1.0f);
    return mix(centre, sum / total, NX_F3(blend, blend, blend));
}

// Adaptive unsharp mask. The result stays inside the local range, so there are no halos.
static inline float3 nx_sharpen(float3 centre, float3 up, float3 left, float3 right, float3 down, float strength) {
    float3 low = min(centre, min(min(up, down), min(left, right)));
    float3 high = max(centre, max(max(up, down), max(left, right)));
    float3 blur = (up + down + left + right) * 0.25f;
    float contrast = clamp((nx_luma(high - low) - 0.2f) / 0.6f, 0.0f, 1.0f);
    float3 out = centre + (centre - blur) * (strength * 1.5f * (1.0f - 0.7f * contrast));
    return max(low, min(high, out));
}

// Position in the upright picture -> position in the stored frame, for one eye.
static inline float2 nx_source_uv(float2 uv, NXParams p) {
    float2 s = uv;
    if (p.stereo == 1.0f) { s.x = s.x * 0.5f + 0.5f * p.eye; }
    if (p.stereo == 2.0f) { s.y = s.y * 0.5f + 0.5f * p.eye; }
    if (p.rotation == 1.0f) { return NX_F2(s.y, 1.0f - s.x); }
    if (p.rotation == 2.0f) { return NX_F2(1.0f - s.x, 1.0f - s.y); }
    if (p.rotation == 3.0f) { return NX_F2(1.0f - s.y, s.x); }
    return s;
}

// How much further from the centre to read the picture, so a lens that bends its rim shows
// straight lines. radius is in half screen widths; the middle, up to start, is untouched.
static inline float nx_lens_scale(float radius, float edge, float start) {
    float t = max(radius - start, 0.0f) / (1.147f - start);
    return 1.0f + edge * t * t;
}

// One triangle's part: red and blue amounts at this distance, and its weight.
static inline float3 nx_side(float along, float far, float blend, float share, float blueIn, float blueEdge,
                             float redIn, float redEdge, float middle) {
    float t = clamp(1.0f - (far - along) / (max(blend, 0.01f) * far), 0.0f, 1.0f);
    float weight = t * t * (3.0f - 2.0f * t);
    float at = min(far, 1.0f);
    float inside = at / middle, beyond = (at - middle) / (1.0f - middle);
    float red = at < middle ? redEdge * share + (redIn - redEdge * share) * inside : redIn + (redEdge - redIn) * beyond;
    float blue = at < middle ? blueEdge * share + (blueIn - blueEdge * share) * inside : blueIn + (blueEdge - blueIn) * beyond;
    return NX_F3(red * weight, blue * weight, weight);
}

// The way outwards at a place, and how many pixels red and blue move along it. The place is in half screen
// widths from the middle, y downwards. Four triangles meet in the middle; each has its own amounts.
static inline float4 nx_spread(float2 q, NXParams p) {
    float dx = q.x - p.lensAtX - p.fringeX, dy = q.y - p.lensAtY - p.fringeY;
    float up = -dy / (0.625f + p.fringeY), right = dx / (1.0f - p.fringeX);
    float down = dy / (0.625f - p.fringeY), left = -dx / (1.0f + p.fringeX);
    float far = max(max(up, down), max(left, right));
    float away = sqrt(dx * dx + dy * dy);
    if (far <= 0.0001f || away <= 0.0001f) { return NX_F4(0.0f, 0.0f, 0.0f, 0.0f); }
    float3 sum = nx_side(up, far, p.fringeBlend, p.fringeMiddle, p.topBlueIn, p.topBlueEdge, p.topRedIn, p.topRedEdge, p.topMiddle)
        + nx_side(right, far, p.fringeBlend, p.fringeMiddle, p.rightBlueIn, p.rightBlueEdge, p.rightRedIn, p.rightRedEdge, p.rightMiddle)
        + nx_side(down, far, p.fringeBlend, p.fringeMiddle, p.bottomBlueIn, p.bottomBlueEdge, p.bottomRedIn, p.bottomRedEdge, p.bottomMiddle)
        + nx_side(left, far, p.fringeBlend, p.fringeMiddle, p.leftBlueIn, p.leftBlueEdge, p.leftRedIn, p.leftRedEdge, p.leftMiddle);
    return NX_F4(dx / away, dy / away, sum.x / sum.z, sum.y / sum.z);
}

static inline float nx_step_between(float place, float first, float blend) {
    float t = clamp((place - first - 0.5f) / max(blend, 0.01f) + 0.5f, 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

// What the 20 squares add: blue right and down, red right and down. They belong to the lens, so they
// move with it, and fade out around its middle.
static inline float4 nx_cells(float2 q, constant float4 *cells, NXParams p) {
    float x = q.x - p.lensAtX, y = q.y - p.lensAtY;
    float across = clamp((x + 1.0f) * 2.5f - 0.5f, 0.0f, 4.0f);
    float down = clamp((y / 0.625f + 1.0f) * 2.0f - 0.5f, 0.0f, 3.0f);
    float column = min(floor(across), 3.0f), row = min(floor(down), 2.0f);
    float right = nx_step_between(across, column, p.cellBlend), below = nx_step_between(down, row, p.cellBlend);
    int at = int(row) * 5 + int(column);
    float4 upper = cells[at] * (1.0f - right) + cells[at + 1] * right;
    float4 lower = cells[at + 5] * (1.0f - right) + cells[at + 6] * right;
    float near = min(sqrt(x * x + y * y) / max(p.cellQuiet, 0.001f), 1.0f);
    return (upper * (1.0f - below) + lower * below) * (near * near * (3.0f - 2.0f * near));
}

// How much of the colour correction counts at this brightness: bright things show fringes, dark ones do not.
static inline float nx_bright(float brightness, NXParams p) {
    float t = clamp((brightness - 0.2f * p.fringeBright) / (0.8f * max(p.fringeBright, 0.05f)), 0.0f, 1.0f);
    return p.fringeDark + (1.0f - p.fringeDark) * t * t * (3.0f - 2.0f * t);
}

static inline bool nx_has_spread(NXParams p) {
    return p.topBlueIn != 0.0f || p.topBlueEdge != 0.0f || p.topRedIn != 0.0f || p.topRedEdge != 0.0f
        || p.rightBlueIn != 0.0f || p.rightBlueEdge != 0.0f || p.rightRedIn != 0.0f || p.rightRedEdge != 0.0f
        || p.bottomBlueIn != 0.0f || p.bottomBlueEdge != 0.0f || p.bottomRedIn != 0.0f || p.bottomRedEdge != 0.0f
        || p.leftBlueIn != 0.0f || p.leftBlueEdge != 0.0f || p.leftRedIn != 0.0f || p.leftRedEdge != 0.0f;
}

// Calibration patterns, drawn in exact display pixels around the lens centre.
static inline float3 nx_pattern(float2 pixel, NXParams p) {
    float u = clamp((pixel.x - p.lensCenterX) / (p.lensHalfWidth * 2.0f) + 0.5f, 0.0f, 0.999f);
    if (p.pattern == 1.0f) {
        int bar = int(u * 8.0f);
        float r = (bar == 0 || bar == 1 || bar == 4 || bar == 5) ? 0.75f : 0.0f;
        float g = (bar < 4) ? 0.75f : 0.0f;
        float b = (bar % 2 == 0) ? 0.75f : 0.0f;
        return NX_F3(r, g, b);
    }
    if (p.pattern == 2.0f) {
        float shade = floor(u * 11.0f) / 10.0f;
        return NX_F3(shade, shade, shade);
    }
    if (p.pattern == 4.0f) {
        // One disc in the middle of each square, for measuring with a camera. The first is the largest and
        // the last of the top row the second largest. Read by FringeMeter.swift.
        float x = (pixel.x - p.lensCenterX) / p.lensHalfWidth, y = (pixel.y - p.lensCenterY) / p.lensHalfWidth;
        float column = clamp(floor((x + 1.0f) * 2.5f), 0.0f, 4.0f);
        float row = clamp(floor((y / 0.625f + 1.0f) * 2.0f), 0.0f, 3.0f);
        float dx = x - ((column + 0.5f) / 2.5f - 1.0f), dy = y - ((row + 0.5f) / 2.0f - 1.0f) * 0.625f;
        float radius = row > 0.5f ? 0.021f : column < 0.5f ? 0.036f : column > 3.5f ? 0.028f : 0.021f;
        float cover = clamp((radius - sqrt(dx * dx + dy * dy)) * p.lensHalfWidth + 0.5f, 0.0f, 1.0f);
        return NX_F3(cover, cover, cover);
    }
    // Lines with soft borders, so that a move of a part of a pixel shows.
    float dx = abs(pixel.x - floor(p.lensCenterX) - 0.5f);
    float dy = abs(pixel.y - floor(p.lensCenterY) - 0.5f);
    dx = dx - floor(dx / 80.0f) * 80.0f;
    dy = dy - floor(dy / 80.0f) * 80.0f;
    // Wide enough to stay white inside when red and blue move; from thin lines only green would be left.
    float thick = 7.0f;
    float nearest = min(min(dx, 80.0f - dx), min(dy, 80.0f - dy));
    float value = clamp((thick + 1.0f) * 0.5f - nearest, 0.0f, 1.0f);
    return NX_F3(value, value, value);
}

#endif
