#include <metal_stdlib>
using namespace metal;
#include "ColorMath.h"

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

static float4 nx_opaque(float3 c) {
    return NX_F4(c.r, c.g, c.b, 1.0f);
}

fragment float4 nx_fragment(NXVertexOut in [[stage_in]],
                            texture2d<float> source [[texture(0)]],
                            constant NXParams &u [[buffer(0)]]) {
    NXParams p = u;
    float2 uv = in.uv;
    float2 pixel = in.position.xy;

    int mode = int(p.compareMode);
    if (mode == 1 && abs((uv.x - p.divider) * p.viewportWidth) < 1.0f) {
        return NX_F4(0.6f, 0.6f, 0.6f, 1.0f);
    }
    if (mode == 2 && abs((uv.y - p.divider) * p.viewportHeight) < 1.0f) {
        return NX_F4(0.6f, 0.6f, 0.6f, 1.0f);
    }
    bool original = mode == 3 || (mode == 1 && uv.x < p.divider) || (mode == 2 && uv.y < p.divider);

    float2 fromCentre = NX_F2((pixel.x - p.lensCenterX) / p.lensHalfWidth,
                              (pixel.y - p.lensCenterY) / p.lensHalfWidth);
    float2 redShift = NX_F2(p.redX, p.redY) + fromCentre * p.redRadial;
    float2 blueShift = NX_F2(p.blueX, p.blueY) + fromCentre * p.blueRadial;
    bool shifted = !original && (p.redX != 0.0f || p.redY != 0.0f || p.blueX != 0.0f
        || p.blueY != 0.0f || p.redRadial != 0.0f || p.blueRadial != 0.0f);

    if (p.pattern > 0.5f) {
        float3 c = nx_pattern(pixel, p);
        if (original) { return nx_opaque(c); }
        c = nx_grade(c, p);
        if (shifted) {
            c.r = nx_grade(nx_pattern(pixel - redShift, p), p).r;
            c.b = nx_grade(nx_pattern(pixel - blueShift, p), p).b;
        }
        return nx_opaque(c);
    }

    float2 base = nx_source_uv(uv, p);
    float3 c = nx_read(source, base);
    if (original) { return nx_opaque(c); }

    if (p.sharpness > 0.0f || p.denoise > 0.0f) {
        float3 n[9];
        for (int j = -1; j <= 1; ++j) {
            for (int i = -1; i <= 1; ++i) {
                float2 offset = NX_F2(float(i) * p.texelWidth, float(j) * p.texelHeight);
                n[(j + 1) * 3 + i + 1] = nx_read(source, base + offset);
            }
        }
        if (p.denoise > 0.0f) { c = nx_denoise(n, p.denoise); }
        if (p.sharpness > 0.0f) { c = nx_sharpen(c, n[1], n[3], n[5], n[7], p.sharpness); }
    }
    c = nx_grade(c, p);

    if (shifted) {
        float2 perPixel = NX_F2(1.0f / p.viewportWidth, 1.0f / p.viewportHeight);
        c.r = nx_grade(nx_read(source, nx_source_uv(uv - redShift * perPixel, p)), p).r;
        c.b = nx_grade(nx_read(source, nx_source_uv(uv - blueShift * perPixel, p)), p).b;
    }
    return nx_opaque(c);
}
