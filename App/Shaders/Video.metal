#include <metal_stdlib>
using namespace metal;
#include "ColorMath.h"
#include "SpaceMath.h"

struct NXVertexOut {
    float4 position [[position]];
    float2 uv;
};

// One triangle that covers the whole viewport.
vertex NXVertexOut nx_vertex(uint vid [[vertex_id]]) {
    float x = float((vid << 1) & 2);
    float y = float(vid & 2);
    NXVertexOut out;
    out.position = NX_F4(x * 2.0f - 1.0f, y * 2.0f - 1.0f, 0.0f, 1.0f);
    out.uv = NX_F2(x, 1.0f - y);
    return out;
}

static float3 nx_read(texture2d<float> source, float2 uv) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    return source.sample(linearSampler, uv).rgb;
}

static sampler nx_depth_sampler() {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    return linearSampler;
}

static float4 nx_opaque(float3 c) {
    return NX_F4(c.r, c.g, c.b, 1.0f);
}

// Mean of eight samples on a ring, for effects wider than 3x3.
static float3 nx_ring(texture2d<float> source, float2 base, float rx, float ry) {
    float3 sum = nx_read(source, base + NX_F2(rx, 0.0f)) + nx_read(source, base - NX_F2(rx, 0.0f))
        + nx_read(source, base + NX_F2(0.0f, ry)) + nx_read(source, base - NX_F2(0.0f, ry));
    float dx = rx * 0.7071f;
    float dy = ry * 0.7071f;
    sum += nx_read(source, base + NX_F2(dx, dy)) + nx_read(source, base - NX_F2(dx, dy))
        + nx_read(source, base + NX_F2(dx, -dy)) + nx_read(source, base - NX_F2(dx, -dy));
    return sum * 0.125f;
}

static float3 nx_lookup(texture3d<float> table, float3 c, float size) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float3 at = c * ((size - 1.0f) / size) + 0.5f / size;
    return table.sample(linearSampler, at).rgb;
}

// How far, in display pixels, the rim correction moves the point that is read.
static float2 nx_lens_move(float2 pixel, NXParams p) {
    if (p.lensEdge == 0.0f) { return NX_F2(0.0f, 0.0f); }
    float2 away = NX_F2(pixel.x - p.lensCenterX, pixel.y - p.lensCenterY);
    return away * (nx_lens_scale(length(away) / p.lensHalfWidth, p.lensEdge, p.lensStart) - 1.0f);
}

// Where the three colours go at this place on the glasses, in display pixels. False when nothing moves.
struct NXMoves { float2 red; float2 green; float2 blue; };

static bool nx_moves(float2 pixel, NXParams p, constant float4 *cells, thread NXMoves &to) {
    bool round = p.hasRounds > 0.5f, squares = p.hasCells > 0.5f, own = p.hasOwn > 0.5f, sliders = p.hasSliders > 0.5f;
    if (!round && !squares && !own && !sliders && p.redX == 0.0f && p.redY == 0.0f && p.blueX == 0.0f && p.blueY == 0.0f) { return false; }
    float2 fromCentre = NX_F2((pixel.x - p.lensCenterX) / p.lensHalfWidth, (pixel.y - p.lensCenterY) / p.lensHalfWidth);
    float x = fromCentre.x - p.lensAtX, y = fromCentre.y - p.lensAtY;
    float away = max(sqrt(x * x + y * y), 0.0001f);
    float2 out = NX_F2(x / away, y / away);
    float3 far = round ? nx_radial(fromCentre, cells, p, 0) : NX_F3(0.0f, 0.0f, 0.0f);
    float3 tall = round ? nx_radial(fromCentre, cells, p, 1) : NX_F3(0.0f, 0.0f, 0.0f);
    float4 more = squares ? nx_cells(fromCentre, cells, p) : NX_F4(0.0f, 0.0f, 0.0f, 0.0f);
    to.red = NX_F2(p.redX + out.x * far.x + more.z, p.redY + out.y * tall.x + more.w);
    to.green = NX_F2(out.x * far.y, out.y * tall.y);
    to.blue = NX_F2(p.blueX + out.x * far.z + more.x, p.blueY + out.y * tall.z + more.y);
    if (own) {
        float3 side = nx_around(fromCentre, cells, p, 0), up = nx_around(fromCentre, cells, p, 1);
        to.red += NX_F2(side.x, up.x);
        to.green += NX_F2(side.y, up.y);
        to.blue += NX_F2(side.z, up.z);
    }
    if (sliders) {
        float4 whole = nx_sliders(fromCentre, cells, p);
        to.red += NX_F2(whole.z, whole.w);
        to.blue += NX_F2(whole.x, whole.y);
    }
    return true;
}

static float4 nx_read_clear(texture2d<float> source, float2 uv) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    return source.sample(linearSampler, uv);
}

// Buttons and bars that lie over something else: only the lens is corrected, and what is clear stays clear.
fragment float4 nx_overlay(NXVertexOut in [[stage_in]],
                           texture2d<float> source [[texture(0)]],
                           constant NXParams &u [[buffer(0)]],
                           constant float4 *cells [[buffer(2)]]) {
    NXParams p = u;
    float2 uv = in.uv;
    float2 pixel = in.position.xy;
    if (p.lensEdge != 0.0f) {
        float2 moved = nx_lens_move(pixel, p);
        pixel += moved;
        uv += NX_F2(moved.x / p.viewportWidth, moved.y / p.viewportHeight);
    }
    float4 c = nx_read_clear(source, uv);
    NXMoves to = {NX_F2(0.0f, 0.0f), NX_F2(0.0f, 0.0f), NX_F2(0.0f, 0.0f)};
    if (nx_moves(pixel, p, cells, to)) {
        float2 perPixel = NX_F2(1.0f / p.viewportWidth, 1.0f / p.viewportHeight);
        float4 red = nx_read_clear(source, uv - to.red * perPixel);
        float4 blue = nx_read_clear(source, uv - to.blue * perPixel);
        float4 green = nx_read_clear(source, uv - to.green * perPixel);
        float most = max(max(nx_luma(NX_F3(c.x, c.y, c.z)), nx_luma(NX_F3(red.x, red.y, red.z))),
                         nx_luma(NX_F3(blue.x, blue.y, blue.z)));
        float share = nx_bright(max(most, nx_luma(NX_F3(green.x, green.y, green.z))), p);
        c.x += (red.x - c.x) * share;
        c.y += (green.y - c.y) * share;
        c.z += (blue.z - c.z) * share;
        c.w = max(c.w, max(c.y, max(c.x, c.z)));   // colours never go beyond their cover
    }
    float3 seen = nx_shown(NX_F3(c.x, c.y, c.z), p);
    return NX_F4(seen.x, seen.y, seen.z, c.w);
}

fragment float4 nx_fragment(NXVertexOut in [[stage_in]],
                            texture2d<float> source [[texture(0)]],
                            texture3d<float> table [[texture(1)]],
                            texture2d<float> depth [[texture(2)]],
                            constant NXParams &u [[buffer(0)]],
                            constant float4 *cells [[buffer(2)]]) {
    NXParams p = u;
    float2 uv = in.uv;
    float2 pixel = in.position.xy;
    if (p.lensEdge != 0.0f) {
        float2 moved = nx_lens_move(pixel, p);
        pixel += moved;
        uv += NX_F2(moved.x / p.viewportWidth, moved.y / p.viewportHeight);
        if (p.pattern < 0.5f && (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f)) {
            discard_fragment();   // keeps the glow, or black, behind the picture
            return NX_F4(0.0f, 0.0f, 0.0f, 1.0f);
        }
    }

    int mode = int(p.compareMode);
    if (mode == 1 && abs((uv.x - p.divider) * p.viewportWidth) < 1.0f) {
        return NX_F4(0.6f, 0.6f, 0.6f, 1.0f);
    }
    if (mode == 2 && abs((uv.y - p.divider) * p.viewportHeight) < 1.0f) {
        return NX_F4(0.6f, 0.6f, 0.6f, 1.0f);
    }
    bool original = mode == 3 || (mode == 1 && uv.x < p.divider) || (mode == 2 && uv.y < p.divider);

    NXMoves to = {NX_F2(0.0f, 0.0f), NX_F2(0.0f, 0.0f), NX_F2(0.0f, 0.0f)};
    bool shifted = !original && nx_moves(pixel, p, cells, to);

    if (p.pattern > 0.5f) {
        float3 c = nx_pattern(pixel, p);
        if (original) { return nx_opaque(c); }
        c = nx_grade(c, p);
        if (shifted) {
            float3 red = nx_pattern(pixel - to.red, p), blue = nx_pattern(pixel - to.blue, p);
            float3 green = nx_pattern(pixel - to.green, p);
            float most = max(max(nx_luma(nx_pattern(pixel, p)), max(nx_luma(red), nx_luma(blue))),
                             max(nx_luma(nx_pattern(pixel + to.red, p)), nx_luma(nx_pattern(pixel + to.blue, p))));
            float share = nx_bright(max(most, nx_luma(green)), p);
            c.g += (nx_grade(green, p).g - c.g) * share;
            c.r += (nx_grade(red, p).r - c.r) * share;
            c.b += (nx_grade(blue, p).b - c.b) * share;
        }
        return nx_opaque(nx_shown(c, p));
    }

    if (p.curvature > 0.0f) {
        uv.y = 0.5f + (uv.y - 0.5f) / nx_curve_height(uv.x, p.curvature);
        if (uv.y < 0.0f || uv.y > 1.0f) { return NX_F4(0.0f, 0.0f, 0.0f, 1.0f); }
    }
    if (p.zoom > 1.0f) {
        uv.x = 0.5f + (uv.x - 0.5f) / p.zoom;
        uv.y = 0.5f + (uv.y - 0.5f) / p.zoom;
    }
    if (p.depth3D > 0.0f) {
        // Near things (high values) shift towards the nose, far things away, a little per eye.
        float closeness = depth.sample(nx_depth_sampler(), nx_source_uv(uv, p)).r;
        float shift = (closeness - 0.35f) * p.depth3D * 0.025f;
        uv.x += p.eye < 0.5f ? -shift : shift;
    }
    float2 base = nx_source_uv(uv, p);
    base.x += p.shiftX;
    base.y += p.shiftY;
    float3 c = nx_read(source, base);
    if (original) { return nx_opaque(c); }

    float face = p.faceDetail > 0.0f ? nx_faces(uv, p) * p.faceDetail : 0.0f;
    float sharpness = min(p.sharpness + 0.6f * face, 1.0f);
    float denoise = min(p.denoise + 0.2f * face, 1.0f);

    if (sharpness > 0.0f || denoise > 0.0f || p.deblock > 0.0f) {
        float3 n[9];
        for (int j = -1; j <= 1; ++j) {
            for (int i = -1; i <= 1; ++i) {
                float2 offset = NX_F2(float(i) * p.texelWidth, float(j) * p.texelHeight);
                n[(j + 1) * 3 + i + 1] = nx_read(source, base + offset);
            }
        }
        if (p.deblock > 0.0f) {
            c = nx_deblock(c, n[3], n[5], base.x / p.texelWidth, p.deblock);
            c = nx_deblock(c, n[1], n[7], base.y / p.texelHeight, p.deblock);
            n[4] = c;
        }
        if (denoise > 0.0f) { c = nx_denoise(n, denoise); }
        if (sharpness > 0.0f) { c = nx_sharpen(c, n[1], n[3], n[5], n[7], sharpness); }
    }
    float wide = 0.012f;
    float tall = wide * p.texelHeight / p.texelWidth;
    if (p.clarity != 0.0f) {
        float local = nx_luma(nx_ring(source, base, wide, tall));
        c = c + (nx_luma(c) - local) * (0.8f * p.clarity);
        c = clamp(c, NX_F3(0.0f, 0.0f, 0.0f), NX_F3(1.0f, 1.0f, 1.0f));
    }
    c = nx_grade(c, p);
    if (p.useLUT > 0.5f) { c = nx_lookup(table, c, p.lutSize); }

    if (shifted) {
        float2 perPixel = NX_F2(1.0f / p.viewportWidth, 1.0f / p.viewportHeight);
        float3 red = nx_read(source, nx_source_uv(uv - to.red * perPixel, p));
        float3 blue = nx_read(source, nx_source_uv(uv - to.blue * perPixel, p));
        bool greens = nx_has_green(p);
        float3 green = greens ? nx_read(source, nx_source_uv(uv - to.green * perPixel, p)) : NX_F3(0.0f, 0.0f, 0.0f);
        // The brightest thing within reach counts, so that the dark side of a bright edge is corrected as well.
        float most = max(max(nx_luma(nx_read(source, base)), max(nx_luma(red), nx_luma(blue))),
                         max(nx_luma(nx_read(source, nx_source_uv(uv + to.red * perPixel, p))),
                             nx_luma(nx_read(source, nx_source_uv(uv + to.blue * perPixel, p)))));
        float share = nx_bright(max(most, nx_luma(green)), p);
        if (greens) {
            green = nx_grade(green, p);
            if (p.useLUT > 0.5f) { green = nx_lookup(table, green, p.lutSize); }
            float2 at = uv - to.green * perPixel;
            bool off = at.x < 0.0f || at.x > 1.0f || at.y < 0.0f || at.y > 1.0f;
            c.g += ((off ? 0.0f : green.g) - c.g) * share;
        }
        red = nx_grade(red, p);
        blue = nx_grade(blue, p);
        if (p.useLUT > 0.5f) {
            red = nx_lookup(table, red, p.lutSize);
            blue = nx_lookup(table, blue, p.lutSize);
        }
        // Past the picture's border there is no light of that colour.
        float2 redAt = uv - to.red * perPixel;
        float2 blueAt = uv - to.blue * perPixel;
        bool redOff = redAt.x < 0.0f || redAt.x > 1.0f || redAt.y < 0.0f || redAt.y > 1.0f;
        bool blueOff = blueAt.x < 0.0f || blueAt.x > 1.0f || blueAt.y < 0.0f || blueAt.y > 1.0f;
        c.r += ((redOff ? 0.0f : red.r) - c.r) * share;
        c.b += ((blueOff ? 0.0f : blue.b) - c.b) * share;
    }
    if (p.halation > 0.0f) {
        float3 around = nx_ring(source, base, wide, tall);
        float glow = max(nx_luma(around) - 0.6f, 0.0f) * p.halation;
        c = c + NX_F3(0.9f, 0.35f, 0.15f) * glow;
    }
    if (p.vignette > 0.0f) {
        float dx = uv.x - 0.5f;
        float dy = uv.y - 0.5f;
        c = c * (1.0f - 0.8f * p.vignette * nx_smooth(0.15f, 0.5f, dx * dx + dy * dy));
    }
    if (p.grain > 0.0f) {
        float frame = floor(p.time * 24.0f);
        float noise = nx_hash(floor(pixel.x) + frame * 17.0f, floor(pixel.y) + frame * 29.0f) - 0.5f;
        c = c + noise * (0.14f * p.grain * (1.0f - 0.6f * clamp(nx_luma(c), 0.0f, 1.0f)));
    }
    return nx_opaque(nx_shown(clamp(c, NX_F3(0.0f, 0.0f, 0.0f), NX_F3(1.0f, 1.0f, 1.0f)), p));
}

// The glow around the screen, coloured by the nearest picture edge. The picture is drawn over it.
fragment float4 nx_ambient(NXVertexOut in [[stage_in]],
                           texture2d<float> source [[texture(0)]],
                           constant NXParams &u [[buffer(0)]]) {
    NXParams p = u;
    // lensCentre minus half a surface is this eye's left edge.
    float x = in.position.x - (p.lensCenterX - p.lensHalfWidth);
    float y = in.position.y;
    float nearX = clamp(x, p.screenX, p.screenX + p.screenW);
    float nearY = clamp(y, p.screenY, p.screenY + p.screenH);
    float dx = x - nearX;
    float dy = y - nearY;
    float distance = sqrt(dx * dx + dy * dy);
    if (distance <= 0.0f || p.screenW <= 0.0f || p.screenH <= 0.0f) {
        return NX_F4(0.0f, 0.0f, 0.0f, 1.0f);
    }
    float2 uv = NX_F2(clamp((nearX - p.screenX) / p.screenW, 0.04f, 0.96f),
                      clamp((nearY - p.screenY) / p.screenH, 0.04f, 0.96f));
    float3 c = nx_ring(source, nx_source_uv(uv, p), 0.04f, 0.06f);
    float falloff = exp(-distance / (p.screenH * 0.22f + 1.0f));
    return nx_opaque(nx_shown(c * (0.85f * p.ambient * falloff), p));
}

// The enhanced colour of one point of the picture, for the room and sphere views.
static float3 nx_picture(texture2d<float> source, texture3d<float> table, float2 uv, NXParams p) {
    float2 base = nx_source_uv(uv, p);
    float3 c = nx_read(source, base);
    if (p.sharpness > 0.0f) {
        c = nx_sharpen(c, nx_read(source, base - NX_F2(0.0f, p.texelHeight)),
                       nx_read(source, base - NX_F2(p.texelWidth, 0.0f)),
                       nx_read(source, base + NX_F2(p.texelWidth, 0.0f)),
                       nx_read(source, base + NX_F2(0.0f, p.texelHeight)), p.sharpness);
    }
    c = nx_grade(c, p);
    if (p.useLUT > 0.5f) { c = nx_lookup(table, c, p.lutSize); }
    return c;
}

static bool nx_on_picture(float2 uv) {
    return uv.x >= 0.0f && uv.x <= 1.0f && uv.y >= 0.0f && uv.y <= 1.0f;
}

// The room or the sphere in one direction.
static float4 nx_space_at(float2 at, texture2d<float> source, texture3d<float> table, NXParams p, NXSpace s) {
    float3 ray = nx_ray(at, s);

    if (s.mode > 1.5f) {
        float2 uv = nx_sphere_uv(ray, s.mode > 2.5f ? 1.0f : 0.0f);
        if (!nx_on_picture(uv)) { return NX_F4(0.0f, 0.0f, 0.0f, 1.0f); }
        return nx_opaque(nx_picture(source, table, uv, p));
    }

    float2 uv = nx_screen_uv(ray, s);
    if (nx_on_picture(uv)) { return nx_opaque(nx_picture(source, table, uv, p)); }

    // The light the screen throws on the room.
    float3 glow = (nx_read(source, nx_source_uv(NX_F2(0.25f, 0.3f), p)) + nx_read(source, nx_source_uv(NX_F2(0.75f, 0.3f), p))
        + nx_read(source, nx_source_uv(NX_F2(0.5f, 0.5f), p)) + nx_read(source, nx_source_uv(NX_F2(0.25f, 0.7f), p))
        + nx_read(source, nx_source_uv(NX_F2(0.75f, 0.7f), p))) * 0.2f;
    float3 c = nx_room(ray, s, glow);
    if (int(s.environment) == 5 && ray.y < -0.02f) {
        // The sea mirrors the screen, broken by ripples.
        float3 mirrored = NX_F3(ray.x + 0.012f * sin(ray.y * 260.0f + s.time * 1.7f), -ray.y - 0.04f, ray.z);
        float2 at = nx_screen_uv(mirrored, s);
        if (nx_on_picture(at)) { c = c + nx_read(source, nx_source_uv(at, p)) * 0.3f; }
    }
    return nx_opaque(clamp(c, NX_F3(0.0f, 0.0f, 0.0f), NX_F3(1.0f, 1.0f, 1.0f)));
}

fragment float4 nx_theatre(NXVertexOut in [[stage_in]],
                           texture2d<float> source [[texture(0)]],
                           texture3d<float> table [[texture(1)]],
                           constant NXParams &u [[buffer(0)]],
                           constant NXSpace &v [[buffer(1)]],
                           constant float4 *cells [[buffer(2)]]) {
    NXParams p = u;
    NXSpace s = v;
    float2 moved = nx_lens_move(in.position.xy, p);
    float2 pixel = in.position.xy + moved;
    float2 perPixel = NX_F2(1.0f / p.viewportWidth, 1.0f / p.viewportHeight);
    float2 uv = in.uv + moved * perPixel;
    float4 c = nx_space_at(uv, source, table, p, s);
    NXMoves to = {NX_F2(0.0f, 0.0f), NX_F2(0.0f, 0.0f), NX_F2(0.0f, 0.0f)};
    if (nx_moves(pixel, p, cells, to)) {
        float4 red = nx_space_at(uv - to.red * perPixel, source, table, p, s);
        float4 blue = nx_space_at(uv - to.blue * perPixel, source, table, p, s);
        float4 green = nx_has_green(p) ? nx_space_at(uv - to.green * perPixel, source, table, p, s) : c;
        float most = max(max(nx_luma(NX_F3(c.x, c.y, c.z)), nx_luma(NX_F3(red.x, red.y, red.z))),
                         nx_luma(NX_F3(blue.x, blue.y, blue.z)));
        float share = nx_bright(max(most, nx_luma(NX_F3(green.x, green.y, green.z))), p);
        c.x += (red.x - c.x) * share;
        c.y += (green.y - c.y) * share;
        c.z += (blue.z - c.z) * share;
    }
    float3 seen = nx_shown(NX_F3(c.x, c.y, c.z), p);
    return NX_F4(seen.x, seen.y, seen.z, c.w);
}
