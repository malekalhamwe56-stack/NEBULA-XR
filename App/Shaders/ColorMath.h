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

static inline float nx_ring_step(float distance, float end, float half_) {
    float t = clamp((distance - end + half_) / (2.0f * half_), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

// How much of the radial values counts at this distance from the middle, by its circle.
static inline float nx_ring(float distance, NXParams p) {
    float half_ = max(p.ringStep, 0.0005f);
    return p.ring1 + (p.ring2 - p.ring1) * nx_ring_step(distance, p.ringEnd1, half_)
        + (p.ring3 - p.ring2) * nx_ring_step(distance, p.ringEnd2, half_)
        + (p.ring4 - p.ring3) * nx_ring_step(distance, p.ringEnd3, half_);
}

static inline float nx_step_between(float place, float first, float blend) {
    float t = clamp((place - first - 0.5f) / max(blend, 0.01f) + 0.5f, 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

// How many pixels red, green and blue move outwards at a place, sideways (0) or up and down (1): what its circle
// lets through of the values of its square. They follow the 20 squares themselves in the list.
static inline float3 nx_radial(float2 q, constant float4 *cells, NXParams p, int tall) {
    float x = q.x - p.lensAtX, y = q.y - p.lensAtY;
    float across = clamp((x + 1.0f) * 2.5f - 0.5f, 0.0f, 4.0f);
    float down = clamp((y / p.lensTall + 1.0f) * 2.0f - 0.5f, 0.0f, 3.0f);
    float column = min(floor(across), 3.0f), row = min(floor(down), 2.0f);
    float right = nx_step_between(across, column, p.roundBlend), below = nx_step_between(down, row, p.roundBlend);
    int at = 20 + (int(row) * 5 + int(column)) * 2 + tall;
    float4 upper = cells[at] * (1.0f - right) + cells[at + 2] * right;
    float4 lower = cells[at + 10] * (1.0f - right) + cells[at + 12] * right;
    float4 all = (upper * (1.0f - below) + lower * below) * nx_ring(sqrt(x * x + y * y), p);
    return NX_F3(all.x, all.y, all.z);
}

// What the 20 squares add: blue right and down, red right and down. They belong to the lens, so they
// move with it, and fade out around its middle.
static inline float4 nx_cells(float2 q, constant float4 *cells, NXParams p) {
    float x = q.x - p.lensAtX, y = q.y - p.lensAtY;
    float across = clamp((x + 1.0f) * 2.5f - 0.5f, 0.0f, 4.0f);
    float down = clamp((y / p.lensTall + 1.0f) * 2.0f - 0.5f, 0.0f, 3.0f);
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

// How far a place is moved away from the middle of its square, -1...1. Nothing in the middle, all of it near the
// border, and nothing again right on it, so that two squares do not tear the picture. At the screen's edge it stays.
static inline float nx_wave(float place, float square, float count) {
    float from = clamp((place - square) * 2.0f - 1.0f, -1.0f, 1.0f);
    float away = abs(from), t = clamp((1.0f - away) / 0.15f, 0.0f, 1.0f);
    bool edge = from < 0.0f ? square < 0.5f : square > count - 1.5f;
    return (from < 0.0f ? -1.0f : 1.0f) * min(away / 0.85f, 1.0f) * (edge ? 1.0f : t * t * (3.0f - 2.0f * t));
}

// How many pixels red, green and blue move to the right (0) or down (1) around the middle of each square.
// These values come last in the list.
static inline float3 nx_around(float2 q, constant float4 *cells, NXParams p, int tall) {
    float u = (q.x - p.lensAtX + 1.0f) * 2.5f, v = ((q.y - p.lensAtY) / p.lensTall + 1.0f) * 2.0f;
    float4 all;
    if (tall == 0) {
        float column = clamp(floor(u), 0.0f, 4.0f), down = clamp(v - 0.5f, 0.0f, 3.0f), row = min(floor(down), 2.0f);
        float share = nx_step_between(down, row, 0.1f);
        int at = 60 + (int(row) * 5 + int(column)) * 2;
        all = (cells[at] * (1.0f - share) + cells[at + 10] * share) * nx_wave(u, column, 5.0f);
    } else {
        float row = clamp(floor(v), 0.0f, 3.0f), across = clamp(u - 0.5f, 0.0f, 4.0f), column = min(floor(across), 3.0f);
        float share = nx_step_between(across, column, 0.1f);
        int at = 61 + (int(row) * 5 + int(column)) * 2;
        all = (cells[at] * (1.0f - share) + cells[at + 2] * share) * nx_wave(v, row, 4.0f);
    }
    return NX_F3(all.x, all.y, all.z);
}

// The sliders for the whole glasses, as in BeastPlay: blue right and down, red right and down. One move for everything,
// one for each side (top, right, bottom, left) that grows from nothing in the middle, and one outwards.
// These values come last in the list.
static inline float4 nx_sliders(float2 q, constant float4 *cells, NXParams p) {
    float x = q.x - p.lensAtX, y = q.y - p.lensAtY, down = y / p.lensTall;
    float4 sum = cells[100] + cells[101] * max(-down, 0.0f) + cells[102] * max(x, 0.0f)
        + cells[103] * max(down, 0.0f) + cells[104] * max(-x, 0.0f);
    float blue = cells[105].x, red = cells[105].y;
    return sum + NX_F4(x * blue, y * blue, x * red, y * red);
}

static inline bool nx_has_green(NXParams p) { return p.hasRounds > 1.5f || p.hasOwn > 1.5f; }

// Leaves out red or blue, so that only the colour being set is seen beside green.
static inline float3 nx_shown(float3 c, NXParams p) {
    return NX_F3(p.hideColour == 1.0f ? 0.0f : c.x, c.y, p.hideColour == 2.0f ? 0.0f : c.z);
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
        float row = clamp(floor((y / p.lensTall + 1.0f) * 2.0f), 0.0f, 3.0f);
        float dx = x - ((column + 0.5f) / 2.5f - 1.0f), dy = y - ((row + 0.5f) / 2.0f - 1.0f) * p.lensTall;
        float radius = row > 0.5f ? 0.021f : column < 0.5f ? 0.036f : column > 3.5f ? 0.028f : 0.021f;
        float cover = clamp((radius - sqrt(dx * dx + dy * dy)) * p.lensHalfWidth + 0.5f, 0.0f, 1.0f);
        return NX_F3(cover, cover, cover);
    }
    if (p.pattern == 7.0f) {
        // The thin lines of BeastPlay: 2 pixels wide, every 120 pixels. They split into colours easily.
        float x = pixel.x - floor(p.lensCenterX) - 1.0f, y = pixel.y - floor(p.lensCenterY) - 1.0f;
        float fromLine = min(abs(x - 120.0f * floor(x / 120.0f + 0.5f)), abs(y - 120.0f * floor(y / 120.0f + 0.5f)));
        float line = clamp(1.5f - fromLine, 0.0f, 1.0f);
        return NX_F3(line, line, line);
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
