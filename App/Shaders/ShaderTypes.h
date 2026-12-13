#ifndef NX_SHADER_TYPES_H
#define NX_SHADER_TYPES_H

// Floats only, so the memory layout is identical in Swift, Metal and C++.
typedef struct NXParams {
    float exposure, brightness, contrast, saturation, vibrance;
    float temperature, tint, highlights, shadows, whites, blacks;
    float gamma, hue, sharpness, denoise;
    float redX, redY, blueX, blueY, redRadial, blueRadial;   // display pixels
    float compareMode;     // 0 off, 1 vertical divider, 2 horizontal divider, 3 original
    float divider;         // 0...1
    float stereo;          // 0 mono, 1 side by side, 2 top and bottom
    float eye;             // 0 left, 1 right
    float rotation;        // clockwise quarter turns
    float texelWidth, texelHeight;
    float viewportWidth, viewportHeight;
    float lensCenterX, lensCenterY, lensHalfWidth;
    float pattern;         // 0 video, 1 colour bars, 2 grey steps, 3 grid
} NXParams;

#endif
