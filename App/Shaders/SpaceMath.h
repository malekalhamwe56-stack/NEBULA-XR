#ifndef NX_SPACE_MATH_H
#define NX_SPACE_MATH_H

#include "ColorMath.h"

#define NX_PI 3.14159265f

// Unit view direction for a point of one eye's view. x right, y up, -z ahead.
static inline float3 nx_ray(float2 uv, NXSpace s) {
    float x = (uv.x - 0.5f) * 2.0f * s.tanHalfFov;
    float y = (0.5f - uv.y) * 2.0f * s.tanHalfFov / s.viewAspect;
    float z = -1.0f;
    float y1 = y * cos(s.pitch) - z * sin(s.pitch);
    float z1 = y * sin(s.pitch) + z * cos(s.pitch);
    float x2 = x * cos(s.yaw) - z1 * sin(s.yaw);
    float z2 = x * sin(s.yaw) + z1 * cos(s.yaw);
    float scale = 1.0f / sqrt(x2 * x2 + y1 * y1 + z2 * z2);
    return NX_F3(x2 * scale, y1 * scale, z2 * scale);
}

// Picture coordinates where the ray meets the screen; outside 0...1 is a miss.
static inline float2 nx_screen_uv(float3 d, NXSpace s) {
    if (d.z > -0.05f) { return NX_F2(-1.0f, -1.0f); }
    float halfWidth = tan(s.screenAngle * 0.5f);
    float tall = 2.0f * halfWidth / s.screenAspect;
    float flatU = (d.x / -d.z) / (2.0f * halfWidth) + 0.5f;
    float flatV = 0.5f - (d.y / -d.z - s.lift) / tall;
    float level = sqrt(d.x * d.x + d.z * d.z);
    float curvedU = atan2(d.x, -d.z) / s.screenAngle + 0.5f;
    float curvedV = 0.5f - (d.y / level - s.lift) / tall;
    return NX_F2(flatU + (curvedU - flatU) * s.curve, flatV + (curvedV - flatV) * s.curve);
}

// Equirectangular coordinates. front = 1 for a 180 degree video, 0 for 360.
static inline float2 nx_sphere_uv(float3 d, float front) {
    float longitude = atan2(d.x, -d.z);
    float latitude = asin(clamp(d.y, -1.0f, 1.0f));
    float span = front > 0.5f ? NX_PI : 2.0f * NX_PI;
    return NX_F2(longitude / span + 0.5f, 0.5f - latitude / NX_PI);
}

static inline float nx_stars(float longitude, float latitude, float density) {
    float x = floor(longitude * 220.0f);
    float y = floor(latitude * 220.0f);
    float seed = nx_hash(x, y);
    return seed > 1.0f - density ? 0.35f + 0.65f * nx_hash(y, x) : 0.0f;
}

// Everything around the screen. All of it is drawn by formula, not from images.
static inline float3 nx_room(float3 d, NXSpace s, float3 glow) {
    int kind = int(s.environment);
    float longitude = atan2(d.x, -d.z);
    float latitude = asin(clamp(d.y, -1.0f, 1.0f));
    if (kind == 1) {
        if (d.y < -0.12f) {
            float distance = 0.34f / -d.y;
            float x = d.x * distance;
            float z = d.z * distance;
            float reach = 1.0f / (1.0f + (x * x + (z + 1.0f) * (z + 1.0f)) * 1.5f);
            float row = z * 5.0f - floor(z * 5.0f);
            float seat = x * 6.0f - floor(x * 6.0f);
            float aisle = x > -0.14f && x < 0.14f ? 1.0f : 0.0f;
            if (aisle < 0.5f && row < 0.42f && seat > 0.1f && seat < 0.9f && z > -0.85f && distance < 4.0f) {
                return NX_F3(0.05f, 0.008f, 0.01f) + glow * (0.16f * reach * (1.0f - row));
            }
            return NX_F3(0.012f, 0.01f, 0.012f) + glow * (0.22f * reach);
        }
        float wall = longitude > 0.0f ? longitude : -longitude;
        float3 c = NX_F3(0.014f, 0.012f, 0.018f) + glow * (0.07f / (1.0f + wall * wall * 2.0f));
        // Aisle lamps along the side walls.
        float along = wall * 6.0f - floor(wall * 6.0f);
        if (wall > 0.9f && along > 0.44f && along < 0.5f && latitude > 0.06f && latitude < 0.1f) {
            c = NX_F3(0.35f, 0.2f, 0.08f);
        }
        return c;
    }
    if (kind == 2 || kind == 4 || kind == 5) {
        float up = clamp(d.y, 0.0f, 1.0f);
        float3 c = NX_F3(0.012f, 0.02f, 0.05f) * (1.0f - up * 0.6f);
        if (kind == 4) {
            // Soft clouds of colour.
            float a = sin(longitude * 2.3f + 1.0f) * sin(latitude * 3.1f + 0.4f);
            float b = sin(longitude * 4.7f - 2.0f) * sin(latitude * 5.3f + 2.1f);
            float cloud = clamp(a + 0.6f * b, 0.0f, 1.0f);
            float other = clamp(b - 0.4f * a, 0.0f, 1.0f);
            c = NX_F3(0.008f, 0.006f, 0.02f) + NX_F3(0.09f, 0.02f, 0.14f) * (cloud * cloud)
                + NX_F3(0.01f, 0.07f, 0.11f) * (other * other);
        }
        if (kind != 4 && d.y < -0.02f) {
            if (kind == 5) { return NX_F3(0.006f, 0.016f, 0.03f) + glow * (0.03f / (1.0f - d.y * 3.0f)); }
            return NX_F3(0.008f, 0.01f, 0.014f) + glow * 0.02f;
        }
        float star = nx_stars(longitude, latitude, kind == 4 ? 0.006f : 0.003f);
        return c + NX_F3(star, star, star);
    }
    if (kind == 3) {
        float ridge = 0.03f + 0.035f * sin(longitude * 7.0f) + 0.02f * sin(longitude * 17.0f + 1.3f);
        if (latitude < ridge) { return NX_F3(0.028f, 0.012f, 0.035f) + glow * 0.03f; }
        float up = clamp(latitude * 1.6f, 0.0f, 1.0f);
        float3 low = NX_F3(0.45f, 0.17f, 0.07f);
        float3 high = NX_F3(0.04f, 0.03f, 0.13f);
        return low + (high - low) * nx_smooth(0.0f, 1.0f, up);
    }
    return NX_F3(0.0f, 0.0f, 0.0f);
}

#endif
