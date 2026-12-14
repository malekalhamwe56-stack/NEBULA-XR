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
    float useLUT;          // 1 when texture 1 holds a colour table
    float lutSize;
    float clarity;         // local contrast, -1...1
    float deblock;
    float grain;
    float vignette;
    float halation;
    float time;            // seconds, moves the grain
    float faceDetail;
    float faceCount;       // face rectangles below, in picture coordinates 0...1
    float face0X, face0Y, face0W, face0H;
    float face1X, face1Y, face1W, face1H;
    float face2X, face2Y, face2W, face2H;
    float shiftX, shiftY;  // stabiliser correction, fraction of the stored frame
    float zoom;            // 0 means none; otherwise enlarges about the centre
    float curvature;       // 0 flat ... 1
    float ambient;         // glow strength for the surround pass
    float screenX, screenY, screenW, screenH;  // picture rectangle, in pixels of one eye's surface
} NXParams;

#endif
