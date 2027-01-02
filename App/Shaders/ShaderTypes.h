#ifndef NX_SHADER_TYPES_H
#define NX_SHADER_TYPES_H

// Floats only, so the memory layout is identical in Swift, Metal and C++.
typedef struct NXParams {
    float exposure, brightness, contrast, saturation, vibrance;
    float temperature, tint, highlights, shadows, whites, blacks;
    float gamma, hue, sharpness, denoise;
    float redX, redY, blueX, blueY;   // display pixels
    float compareMode;     // 0 off, 1 vertical divider, 2 horizontal divider, 3 original
    float divider;         // 0...1
    float stereo;          // 0 mono, 1 side by side, 2 top and bottom
    float eye;             // 0 left, 1 right
    float rotation;        // clockwise quarter turns
    float texelWidth, texelHeight;
    float viewportWidth, viewportHeight;
    float lensCenterX, lensCenterY, lensHalfWidth;
    float pattern;         // 0 video, 1 colour bars, 2 grey steps, 3 grid, 7 thin lines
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
    float depth3D;         // 0 off; otherwise strength of the 2D-to-3D shift, texture 2 holds depth
    float lensEdge, lensStart;   // rim correction; lensEdge 0 is off
    float roundBlend;      // softness between the radial values of the squares, 0: each keeps to itself
    float hasRounds;       // 1: red and blue have radial values, 2: green as well, see nx_radial
    float hasOwn;          // the same for the radial values around the middle of each square, see nx_around
    float hideColour;      // 1: no red, 2: no blue, while the other one is being set
    float lensTall;        // half the height of the picture in half screen widths
    float ringEnd1, ringEnd2, ringEnd3;   // where the circles end, in half screen widths from the middle
    float ring1, ring2, ring3, ring4;     // how much counts in each circle and outside
    float ringStep;        // half the width of the soft step between two circles
    float lensAtX, lensAtY;      // the middle of the lens on the picture, in half screen widths
    float cellBlend, cellQuiet, hasCells;   // the squares, see nx_cells
    float hasSliders;      // 1: the sliders for the whole glasses are on, see nx_sliders
    float fringeDark, fringeBright;   // share on dark colours, and the brightness that counts as bright
} NXParams;

// The room or sphere around the viewer.
typedef struct NXSpace {
    float mode;          // 1 theatre, 2 sphere 360, 3 sphere 180
    float environment;   // 0 black, 1 cinema, 2 stars, 3 sunset, 4 deep space, 5 sea
    float yaw, pitch;    // radians; positive looks right and up
    float tanHalfFov;    // horizontal
    float viewAspect;    // width / height of one eye
    float screenAngle;   // radians the screen spans
    float screenAspect;  // picture width / height
    float curve;         // 0 flat ... 1 wrapped around the viewer
    float lift;          // height of the screen centre at distance 1
    float time;
} NXSpace;

#endif
