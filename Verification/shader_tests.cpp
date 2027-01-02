// Runs the real Video.metal source on the CPU. See run_shader_tests.sh.
#include <cmath>
#include <cstdio>
#include <vector>

#include "Video.metal"

using namespace metal;

static int failures = 0;
static int checks = 0;

static void expect(bool ok, const char *what) {
    ++checks;
    if (!ok) {
        ++failures;
        std::printf("FAIL: %s\n", what);
    }
}

static bool near(float a, float b, float tolerance = 0.002f) { return std::fabs(a - b) <= tolerance; }

static NXParams neutral(int w, int h) {
    NXParams p = {};
    p.saturation = 1;
    p.gamma = 1;
    p.divider = 0.5f;
    p.texelWidth = 1.0f / w;
    p.texelHeight = 1.0f / h;
    p.viewportWidth = w;
    p.viewportHeight = h;
    p.lensCenterX = w / 2.0f;
    p.lensCenterY = h / 2.0f;
    p.lensHalfWidth = w / 2.0f;
    p.fringeBright = 0.6f;
    p.lensTall = 0.625f;
    p.ringEnd1 = 0.2f; p.ringEnd2 = 0.42f; p.ringEnd3 = 0.69f; p.ringStep = 0.06f;
    p.ring1 = 0; p.ring2 = 0.3f; p.ring3 = 0.5f; p.ring4 = 1;
    return p;
}

struct Image {
    int w, h;
    std::vector<float4> px;
    Image(int w, int h) : w(w), h(h), px(w * h, (float4){0, 0, 0, 1}) {}
    float4 &at(int x, int y) { return px[y * w + x]; }
    texture2d<float> texture() const { return {w, h, px.data()}; }
};

static texture3d<float> currentTable = {0, nullptr};
static float4 currentCells[106] = {};

// The same radial blue, red and green in every square, or only in those of one side: -1 left, 1 right.
static void radialValues(NXParams &p, float blue, float red, float green, int side = 0) {
    for (int i = 0; i < 20; ++i) {
        bool on = side == 0 || (side < 0 ? i % 5 < 2 : i % 5 > 2);
        float4 value = on ? (float4){red, green, blue, 0} : (float4){0, 0, 0, 0};
        currentCells[20 + i * 2] = value;
        currentCells[21 + i * 2] = value;
    }
    p.hasRounds = green != 0 ? 2 : blue != 0 || red != 0 ? 1 : 0;
}
static texture2d<float> currentDepth = {0, 0, nullptr};

// Renders like the GPU would with a viewport the size of the output.
static Image render(const Image &in, NXParams p, int w, int h) {
    Image out(w, h);
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            NXVertexOut v;
            v.position = (float4){x + 0.5f, y + 0.5f, 0, 1};
            v.uv = (float2){(x + 0.5f) / w, (y + 0.5f) / h};
            out.at(x, y) = nx_fragment(v, in.texture(), currentTable, currentDepth, p, currentCells);
        }
    }
    return out;
}

static Image gradient(int w, int h) {
    Image img(w, h);
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x)
            img.at(x, y) = (float4){(x + 0.5f) / w, (y + 0.5f) / h, 0.25f, 1};
    return img;
}

static float3 grey(float v) { return (float3){v, v, v}; }

int main() {
    const int W = 16, H = 8;
    Image source = gradient(W, H);

    // Vertex shader covers the viewport with uv (0,0) at the top left.
    NXVertexOut top = nx_vertex(2);
    expect(near(top.position.x, -1) && near(top.position.y, 3) && near(top.uv.y, -1), "vertex: top corner");
    NXVertexOut origin = nx_vertex(0);
    expect(near(origin.position.y, -1) && near(origin.uv.y, 1), "vertex: bottom left is uv (0,1)");

    {   // Neutral settings are an exact pass-through.
        Image out = render(source, neutral(W, H), W, H);
        bool same = true;
        for (int i = 0; i < W * H; ++i)
            same = same && near(out.px[i].r, source.px[i].r) && near(out.px[i].g, source.px[i].g)
                        && near(out.px[i].b, source.px[i].b);
        expect(same, "neutral pass-through");
    }
    {
        NXParams p = neutral(W, H);
        p.exposure = 1;
        float out = nx_grade(grey(0.4f), p).r;
        expect(near(std::pow(out, 2.2f), 2 * std::pow(0.4f, 2.2f)), "exposure +1 doubles linear light");
        p = neutral(W, H);
        p.contrast = 0.5f;
        expect(near(nx_grade(grey(0.5f), p).r, 0.5f) && nx_grade(grey(0.7f), p).r > 0.7f, "contrast pivots at mid grey");
        p = neutral(W, H);
        p.saturation = 0;
        float3 c = nx_grade((float3){0.8f, 0.2f, 0.1f}, p);
        expect(near(c.r, c.g) && near(c.g, c.b) && near(c.r, nx_luma((float3){0.8f, 0.2f, 0.1f})), "saturation 0 keeps luma");
        p = neutral(W, H);
        p.hue = 90;
        float3 in = (float3){0.6f, 0.45f, 0.4f};
        expect(near(nx_luma(nx_grade(in, p)), nx_luma(in)), "hue rotation keeps luma");
        p.hue = 180;
        expect(nx_grade(in, p).r < nx_grade(in, p).b, "hue 180 swaps warm for cool");
        p = neutral(W, H);
        p.temperature = 1;
        float3 warm = nx_grade(grey(0.5f), p);
        expect(warm.r > warm.g && warm.g > warm.b, "warm temperature");
        p = neutral(W, H);
        p.blacks = -1;
        expect(nx_grade(grey(0.05f), p).r < 0.01f && near(nx_grade(grey(1.0f), p).r, 1), "blacks move the floor only");
        p = neutral(W, H);
        p.vibrance = 1;
        float3 dull = (float3){0.55f, 0.5f, 0.45f}, rich = (float3){0.9f, 0.3f, 0.1f};
        float dullGain = (nx_grade(dull, p).r - nx_grade(dull, p).b) / (dull.r - dull.b);
        float3 r = nx_grade(rich, p);
        expect(dullGain > 1.8f && (r.r - r.b) / (rich.r - rich.b) < dullGain, "vibrance favours dull colours");
    }
    {   // A grey ramp never reverses, for every extreme combination of tone controls.
        bool monotonic = true;
        for (int bits = 0; bits < 16; ++bits) {
            NXParams p = neutral(W, H);
            p.shadows = bits & 1 ? 1 : -1;
            p.highlights = bits & 2 ? 1 : -1;
            p.blacks = bits & 4 ? 1 : -1;
            p.whites = bits & 8 ? 1 : -1;
            float last = -1;
            for (int i = 0; i <= 1000; ++i) {
                float v = nx_grade(grey(i / 1000.0f), p).r;
                if (v < last - 1e-5f) monotonic = false;
                last = v;
            }
        }
        expect(monotonic, "tone controls stay monotonic");
    }
    {   // Denoise flattens noise and keeps a hard edge.
        float3 n[9];
        for (int i = 0; i < 9; ++i) n[i] = grey(0.5f);
        n[4] = grey(0.56f);
        expect(nx_denoise(n, 0.8f).r < 0.53f, "denoise reduces a speck");
        for (int i = 0; i < 9; ++i) n[i] = grey(i % 3 == 0 ? 0.1f : 0.9f);
        expect(near(nx_denoise(n, 1.0f).r, 0.9f, 0.001f), "denoise keeps an edge");
    }
    {   // Sharpen steepens a soft edge without overshoot.
        float3 out = nx_sharpen(grey(0.3f), grey(0.3f), grey(0.2f), grey(0.7f), grey(0.3f), 1);
        expect(out.r < 0.3f && out.r >= 0.2f, "sharpen steepens, no halo");
        expect(near(nx_sharpen(grey(0.5f), grey(0.5f), grey(0.5f), grey(0.5f), grey(0.5f), 1).r, 0.5f), "sharpen flat");
    }
    {   // Compare modes.
        NXParams p = neutral(W, H);
        p.saturation = 0;
        p.compareMode = 1;
        Image out = render(source, p, W, H);
        expect(near(out.at(2, 3).r, source.at(2, 3).r), "vertical split: left is original");
        expect(near(out.at(13, 3).r, out.at(13, 3).g), "vertical split: right is processed");
        p.compareMode = 2;
        out = render(source, p, W, H);
        expect(near(out.at(3, 1).r, source.at(3, 1).r) && near(out.at(3, 6).r, out.at(3, 6).g), "horizontal split");
        p.compareMode = 3;
        out = render(source, p, W, H);
        expect(near(out.at(13, 3).r, source.at(13, 3).r), "original mode");
    }
    {   // Stereo layouts.
        NXParams p = neutral(W, H);
        p.stereo = 1;
        p.eye = 1;
        float2 s = nx_source_uv((float2){0.5f, 0.5f}, p);
        expect(near(s.x, 0.75f) && near(s.y, 0.5f), "side by side, right eye");
        p.stereo = 2;
        p.eye = 0;
        s = nx_source_uv((float2){0.5f, 0.5f}, p);
        expect(near(s.x, 0.5f) && near(s.y, 0.25f), "top and bottom, left eye");
    }
    {   // Rotation: after 90 degrees clockwise the display's top left is the source's bottom left.
        NXParams p = neutral(W, H);
        p.rotation = 1;
        float2 s = nx_source_uv((float2){0, 0}, p);
        expect(near(s.x, 0) && near(s.y, 1), "rotation 90");
        p.rotation = 3;
        s = nx_source_uv((float2){0, 0}, p);
        expect(near(s.x, 1) && near(s.y, 0), "rotation 270");
        p.rotation = 2;
        s = nx_source_uv((float2){0, 0}, p);
        expect(near(s.x, 1) && near(s.y, 1), "rotation 180");
    }
    {   // Channel correction moves red right by one pixel; green and blue stay put.
        NXParams p = neutral(W, H);
        p.redX = 1;
        p.fringeDark = 1;   // the full amount for every brightness
        Image out = render(source, p, W, H);
        expect(near(out.at(8, 3).r, source.at(7, 3).r), "red shifted one pixel");
        expect(near(out.at(8, 3).g, source.at(8, 3).g) && near(out.at(8, 3).b, source.at(8, 3).b), "green and blue unmoved");
    }
    {   // Patterns.
        NXParams p = neutral(800, 600);
        p.pattern = 3;
        expect(near(nx_pattern((float2){400.5f, 17.5f}, p).r, 1), "grid: centre line");
        expect(near(nx_pattern((float2){441.5f, 341.5f}, p).r, 0), "grid: between lines");
        p.pattern = 4;
        {
            NXParams d = p;
            d.lensCenterX = 960; d.lensCenterY = 600; d.lensHalfWidth = 960;
            bool good = true;
            for (int i = 0; i < 20; ++i) {
                float x = (i % 5 + 0.5f) * 384, y = (i / 5 + 0.5f) * 300, r = i == 0 ? 34.56f : i == 4 ? 26.88f : 20.16f;
                good = good && nx_pattern((float2){x, y}, d).g == 1 && nx_pattern((float2){x + r - 1, y}, d).g > 0.9f
                    && nx_pattern((float2){x, y + r + 1}, d).g == 0;
            }
            expect(good, "one disc in every square, for the camera");
        }
        p.pattern = 2;
        expect(near(nx_pattern((float2){1, 1}, p).r, 0) && near(nx_pattern((float2){799, 1}, p).r, 1), "grey steps");
        p.pattern = 1;
        float3 first = nx_pattern((float2){1, 1}, p), last = nx_pattern((float2){799, 1}, p);
        expect(near(first.r, 0.75f) && near(first.b, 0.75f) && near(last.r + last.g + last.b, 0), "colour bars");
    }

    {   // A colour table is applied after grading.
        std::vector<float4> invert;
        for (int b = 0; b < 2; ++b)
            for (int g = 0; g < 2; ++g)
                for (int r = 0; r < 2; ++r) invert.push_back((float4){1.0f - r, 1.0f - g, 1.0f - b, 1});
        currentTable = {2, invert.data()};
        NXParams p = neutral(W, H);
        p.useLUT = 1;
        p.lutSize = 2;
        Image out = render(source, p, W, H);
        expect(near(out.at(3, 2).r, 1 - source.at(3, 2).r) && near(out.at(3, 2).b, 0.75f), "lookup table inverts");
        currentTable = {0, nullptr};
    }
    {   // Curved screen: the centre loses height, the sides keep it.
        NXParams p = neutral(W, H);
        p.curvature = 1;
        Image out = render(source, p, W, H);
        expect(near(out.at(8, 0).g, 0) && out.at(0, 0).g > 0.0f, "curved screen bows");
    }
    {   // Vignette darkens corners and leaves the middle.
        NXParams p = neutral(W, H);
        p.vignette = 1;
        Image out = render(source, p, W, H);
        expect(out.at(0, 0).b < source.at(0, 0).b * 0.6f && near(out.at(8, 4).b, 0.25f), "vignette");
    }
    {   // Grain is zero-mean noise that changes with time.
        Image flat(64, 64);
        for (auto &px : flat.px) px = (float4){0.5f, 0.5f, 0.5f, 1};
        NXParams p = neutral(64, 64);
        p.grain = 1;
        Image a = render(flat, p, 64, 64);
        p.time = 1;
        Image b = render(flat, p, 64, 64);
        float mean = 0;
        int changed = 0;
        for (size_t i = 0; i < a.px.size(); ++i) {
            mean += a.px[i].r / a.px.size();
            if (!near(a.px[i].r, b.px[i].r)) ++changed;
        }
        expect(near(mean, 0.5f, 0.01f) && changed > 2000, "grain is balanced and moves");
    }
    {   // Clarity raises local contrast around a step.
        Image step(400, 4);
        for (int y = 0; y < 4; ++y)
            for (int x = 0; x < 400; ++x) {
                float v = x < 200 ? 0.4f : 0.6f;
                step.at(x, y) = (float4){v, v, v, 1};
            }
        NXParams p = neutral(400, 4);
        p.clarity = 1;
        Image out = render(step, p, 400, 4);
        expect(out.at(199, 2).r < 0.39f && out.at(200, 2).r > 0.61f && near(out.at(50, 2).r, 0.4f), "clarity");
    }
    {   // Deblock softens a small step on a block edge only.
        float3 edge = nx_deblock(grey(0.50f), grey(0.50f), grey(0.53f), 8.5f, 1);
        float3 inside = nx_deblock(grey(0.50f), grey(0.50f), grey(0.53f), 4.5f, 1);
        float3 real = nx_deblock(grey(0.2f), grey(0.2f), grey(0.8f), 8.5f, 1);
        expect(edge.r > 0.502f && near(inside.r, 0.5f) && near(real.r, 0.2f), "deblock");
    }
    {   // Face weighting.
        NXParams p = neutral(W, H);
        p.faceCount = 1;
        p.face0X = 0.4f; p.face0Y = 0.4f; p.face0W = 0.2f; p.face0H = 0.2f;
        expect(nx_faces((float2){0.5f, 0.5f}, p) > 0.99f && nx_faces((float2){0.9f, 0.9f}, p) < 0.01f, "face area");
    }
    {   // Ambient glow: coloured near the picture, black inside it and fading with distance.
        Image red(8, 8);
        for (auto &px : red.px) px = (float4){0.8f, 0.1f, 0.1f, 1};
        NXParams p = neutral(100, 100);
        p.ambient = 1;
        p.screenX = 25; p.screenY = 25; p.screenW = 50; p.screenH = 50;
        auto at = [&](float x, float y) {
            NXVertexOut v;
            v.position = (float4){x, y, 0, 1};
            v.uv = (float2){x / 100, y / 100};
            return nx_ambient(v, red.texture(), p);
        };
        expect(near(at(50, 50).r, 0), "no glow under the picture");
        expect(at(22, 50).r > at(2, 50).r && at(22, 50).r > 0.3f && at(22, 50).g < at(22, 50).r, "glow fades");
    }
    {   // Theatre and sphere geometry.
        NXSpace s = {};
        s.mode = 1;
        s.screenAngle = 1.2f;
        s.tanHalfFov = tan(0.6f);
        s.viewAspect = s.screenAspect = 16.0f / 9.0f;
        float3 ahead = nx_ray((float2){0.5f, 0.5f}, s);
        expect(near(ahead.x, 0) && near(ahead.y, 0) && near(ahead.z, -1), "centre ray points ahead");
        bool same = true;
        for (float u = 0.05f; u < 1; u += 0.15f)
            for (float v = 0.05f; v < 1; v += 0.15f) {
                float2 at = nx_screen_uv(nx_ray((float2){u, v}, s), s);
                same = same && near(at.x, u) && near(at.y, v);
            }
        expect(same, "a screen as wide as the view maps one to one");
        s.curve = 1;
        expect(near(nx_screen_uv(nx_ray((float2){0.0f, 0.5f}, s), s).x, 0) && near(nx_screen_uv(nx_ray((float2){1.0f, 0.5f}, s), s).x, 1),
               "curved screen keeps its edges");
        s.curve = 0;
        s.yaw = 0.3f;
        expect(nx_screen_uv(nx_ray((float2){0.5f, 0.5f}, s), s).x > 0.6f, "looking right moves along the picture");
        s.yaw = 0;
        s.pitch = 0.2f;
        expect(nx_screen_uv(nx_ray((float2){0.5f, 0.5f}, s), s).y < 0.4f, "looking up moves up the picture");
        s.pitch = 0;
        s.yaw = 3.14159265f;
        expect(nx_screen_uv(nx_ray((float2){0.5f, 0.5f}, s), s).x < 0, "no screen behind the viewer");

        s.yaw = 1.5707963f;
        float2 right = nx_sphere_uv(nx_ray((float2){0.5f, 0.5f}, s), 0);
        expect(near(right.x, 0.75f) && near(right.y, 0.5f), "360 to the right");
        s.yaw = 0;
        s.pitch = 0.7853982f;
        expect(near(nx_sphere_uv(nx_ray((float2){0.5f, 0.5f}, s), 0).y, 0.25f), "360 upwards");
        s.pitch = 0;
        s.yaw = 3.0f;
        float2 behind = nx_sphere_uv(nx_ray((float2){0.5f, 0.5f}, s), 1);
        expect(behind.x > 1 || behind.x < 0, "180 video ends at the sides");
    }
    {   // The theatre draws the picture on the screen and a room around it.
        Image red(16, 16);
        for (auto &px : red.px) px = (float4){0.8f, 0.1f, 0.1f, 1};
        NXParams p = neutral(16, 16);
        NXSpace s = {};
        s.mode = 1;
        s.screenAngle = 0.9f;
        s.tanHalfFov = tan(0.8f);
        s.viewAspect = s.screenAspect = 1.7777f;
        float4 table = {0, 0, 0, 1};
        texture3d<float> empty{1, &table};
        auto at = [&](float u, float v) {
            NXVertexOut out;
            out.position = (float4){u * 100, v * 100, 0, 1};
            out.uv = (float2){u, v};
            return nx_theatre(out, red.texture(), empty, p, s, currentCells);
        };
        expect(near(at(0.5f, 0.5f).r, 0.8f), "picture on the screen");
        expect(near(at(0.02f, 0.05f).r, 0), "black room stays black");
        s.environment = 1;
        float4 floorLight = at(0.5f, 0.95f);
        expect(floorLight.r > 0.03f && floorLight.r > floorLight.b, "screen light colours the cinema floor");
        bool sane = true;
        for (int kind = 0; kind <= 5; ++kind) {
            s.environment = float(kind);
            for (float u = 0; u <= 1; u += 0.05f)
                for (float v = 0; v <= 1; v += 0.05f) {
                    float4 c = at(u, v);
                    sane = sane && c.r >= 0 && c.r <= 1 && c.g >= 0 && c.g <= 1 && c.b >= 0 && c.b <= 1;
                }
        }
        expect(sane, "every environment stays in range");
    }
    {   // 2D to 3D: a near object moves in opposite directions for the two eyes; far stays put.
        Image pic(64, 8);
        for (int y = 0; y < 8; ++y)
            for (int x = 0; x < 64; ++x) {
                float v = x / 63.0f;
                pic.at(x, y) = (float4){v, v, v, 1};
            }
        std::vector<float4> close(64 * 8, (float4){1, 1, 1, 1}), far(64 * 8, (float4){0.35f, 0.35f, 0.35f, 1});
        NXParams p = neutral(64, 8);
        p.depth3D = 1;
        currentDepth = {64, 8, close.data()};
        p.eye = 0;
        Image left = render(pic, p, 64, 8);
        p.eye = 1;
        Image right = render(pic, p, 64, 8);
        currentDepth = {64, 8, far.data()};
        Image flat = render(pic, p, 64, 8);
        currentDepth = {0, 0, nullptr};
        // The ramp gets brighter to the right. Near things lie further right for the left eye, so it sees a darker value here.
        expect(left.at(32, 4).r < pic.at(32, 4).r - 0.01f && right.at(32, 4).r > pic.at(32, 4).r + 0.01f, "near shifts per eye");
        expect(near(flat.at(32, 4).r, pic.at(32, 4).r), "far does not shift");
    }
    {   // Rim correction: the middle is untouched, the sides move inwards by the same amount.
        Image pic(128, 72);
        for (int y = 0; y < 72; ++y)
            for (int x = 0; x < 128; ++x) {
                float v = x / 127.0f;
                pic.at(x, y) = (float4){v, v, v, 1};
            }
        NXParams p = neutral(128, 72);
        p.lensCenterX = 64;
        p.lensCenterY = 36;
        p.lensHalfWidth = 64;
        p.lensStart = 0.55f;
        p.lensEdge = 0.13f;
        Image bent = render(pic, p, 128, 72);
        expect(near(bent.at(64, 36).r, pic.at(64, 36).r) && near(bent.at(90, 36).r, pic.at(90, 36).r), "middle is untouched");
        expect(bent.at(118, 36).r > pic.at(118, 36).r + 0.005f && bent.at(9, 36).r < pic.at(9, 36).r - 0.005f, "sides are pulled in");
        Image white(128, 72);
        for (auto &pixel : white.px) pixel = (float4){1, 1, 1, 1};
        p.lensEdge = 0;
        radialValues(p, -3, 0, 0, -1);
        Image less = render(white, p, 128, 72);
        expect(less.at(0, 36).b == 0 && less.at(0, 36).g > 0.9f && less.at(127, 36).b > 0.9f && less.at(64, 36).b > 0.9f
               && less.at(100, 0).b > 0.9f && less.at(100, 71).b > 0.9f, "blue ends inside the left border only");
        NXParams k = neutral(128, 72);
        k.roundBlend = 0.4f; k.hasRounds = 2; k.ring1 = 0.1f; k.ring4 = 0.9f;
        for (int i = 0; i < 20; ++i) {
            auto v = [&](int n) { return ((i * 7 + n * 3) % 11 - 5) * 0.25f; };
            currentCells[20 + i * 2] = (float4){v(1), v(2), v(0), 0};
            currentCells[21 + i * 2] = (float4){v(4), v(5), v(3), 0};
        }
        const float known[][8] = {
            {0.9000f, 0.1000f, -0.6750f, 0.0000f, 1.1250f, -1.1250f, -0.4500f, 0.6750f},
            {-0.8000f, -0.5000f, -0.4500f, 0.2250f, -1.1250f, -0.9000f, -0.2250f, 0.9000f},
            {0.0000f, 0.5000f, -0.5000f, -0.1250f, 0.5000f, 0.6250f, -0.3750f, 0.2500f},
            {0.2000f, -0.3600f, -0.0874f, 0.1766f, 0.1292f, -0.2772f, 0.0075f, -0.0399f},
            {0.6200f, 0.0500f, -0.2238f, 0.1512f, 0.3411f, -0.4475f, -0.0988f, 0.1033f},
            {0.0500f, 0.0200f, 0.1116f, -0.0884f, 0.0366f, 0.0616f, -0.0647f, -0.0134f},
            {-1.0000f, 0.6250f, 0.9000f, -0.9000f, 0.2250f, 0.4500f, 1.1250f, -0.2250f},
            {1.4000f, -0.9000f, 0.9000f, -0.9000f, 0.2250f, 0.4500f, 1.1250f, -0.2250f},
            {0.1700f, 0.3100f, 0.0781f, -0.1227f, 0.1509f, 0.2259f, -0.1827f, 0.0009f},
        };
        bool same = true;
        for (auto &row : known) {
            float3 side = nx_radial((float2){row[0], row[1]}, currentCells, k, 0), tall = nx_radial((float2){row[0], row[1]}, currentCells, k, 1);
            const float got[6] = {side.x, side.y, side.z, tall.x, tall.y, tall.z};
            for (int i = 0; i < 6; ++i) { same = same && std::fabs(got[i] - row[2 + i]) < 0.002f; }
        }
        // The same step in bright and in dark colours: only the bright one is corrected.
        for (int dark = 0; dark < 2; ++dark) {
            Image step(128, 72);
            for (int y = 0; y < 72; ++y) for (int x = 0; x < 128; ++x) { float v = (x < 110 ? 1.0f : 0.0f) * (dark ? 0.1f : 1.0f); step.at(x, y) = (float4){v, v, v, 1}; }
            NXParams e = neutral(128, 72);
            e.lensCenterX = 64; e.lensCenterY = 36; e.lensHalfWidth = 64;
            radialValues(e, -6, 0, 0, 1);
            Image got = render(step, e, 128, 72);
            float change = got.at(108, 36).g - got.at(108, 36).b;
            expect(dark ? change < 0.002f : change > 0.9f, dark ? "dark colours stay" : "bright colours are corrected");
        }
        {
            NXParams c = neutral(128, 72);
            c.cellBlend = 0.6f; c.cellQuiet = 0.3f; c.hasCells = 1;
            for (int i = 0; i < 20; ++i) {
                currentCells[i] = (float4){((i * 7) % 11 - 5) * 0.5f, ((i * 7 + 3) % 11 - 5) * 0.5f,
                                           ((i * 7 + 6) % 11 - 5) * 0.5f, ((i * 7 + 9) % 11 - 5) * 0.5f};
            }
            const float squares[][6] = {
                {-1.0000f, -0.6250f, -2.5000f, -1.0000f, 0.5000f, 2.0000f},
                {0.9000f, 0.1000f, 2.5000f, -1.5000f, 0.0000f, 1.5000f},
                {-0.3500f, 0.3000f, -2.0994f, -0.5994f, 0.9006f, 0.1973f},
                {0.1000f, 0.0500f, 0.2576f, 0.7273f, -0.4913f, -0.0508f},
                {0.0000f, 0.0000f, 0.0000f, 0.0000f, -0.0000f, -0.0000f},
                {0.5500f, -0.5000f, 2.0888f, -0.7805f, -0.4112f, 1.0888f},
                {1.4000f, 0.9000f, -2.0000f, -0.5000f, 1.0000f, 2.5000f},
            };
            bool right = true;
            for (int moved = 0; moved < 2; ++moved) {
                c.lensAtX = moved * 0.7f; c.lensAtY = moved * -0.2f;
                for (auto &row : squares) {
                    float4 got = nx_cells((float2){row[0] + c.lensAtX, row[1] + c.lensAtY}, currentCells, c);
                    right = right && std::fabs(got.x - row[2]) < 0.002f && std::fabs(got.y - row[3]) < 0.002f
                        && std::fabs(got.z - row[4]) < 0.002f && std::fabs(got.w - row[5]) < 0.002f;
                }
            }
            expect(right, "squares give the known amounts and move with the lens");
            for (auto &cell : currentCells) { cell = (float4){0, 0, 0, 0}; }
            NXParams e = neutral(128, 72);
            e.lensCenterX = 64; e.lensCenterY = 36; e.lensHalfWidth = 64;
            radialValues(e, -6, 0, 0, 1);
            float resting = render(white, e, 128, 72).at(126, 36).b;
            e.lensAtX = 1;
            expect(resting == 0 && render(white, e, 128, 72).at(126, 36).b > 0.9f, "nothing where the middle of the lens is");
        }
        {   // A white button on a clear ground, over something else.
            Image button(128, 72);
            for (int y = 0; y < 72; ++y) for (int x = 0; x < 128; ++x) button.at(x, y) = x >= 100 && x < 110 ? (float4){1, 1, 1, 1} : (float4){0, 0, 0, 0};
            NXParams o = neutral(128, 72);
            o.lensCenterX = 64; o.lensCenterY = 36; o.lensHalfWidth = 64;
            o.cellBlend = 0.6f; o.cellQuiet = 0.1f; o.hasCells = 1;
            for (auto &cell : currentCells) { cell = (float4){3, 0, -2, 0}; }
            auto look = [&](int x) {
                NXVertexOut v; v.position = (float4){x + 0.5f, 36.5f, 0, 1}; v.uv = (float2){(x + 0.5f) / 128, 36.5f / 72};
                return nx_overlay(v, button.texture(), o, currentCells);
            };
            float4 right = look(111), left = look(98), middle = look(105), far = look(80);
            expect(right.z > 0.9f && right.y < 0.01f && right.x < 0.01f && right.w > 0.9f && left.x > 0.9f && left.z < 0.01f
                   && middle.x > 0.9f && middle.y > 0.9f && middle.z > 0.9f && far.w == 0, "bars over a picture are corrected and stay clear around");
            for (auto &cell : currentCells) { cell = (float4){0, 0, 0, 0}; }
        }
        {   // Green alone: outwards at the right, so a white border at x = 100 turns green beside it.
            Image step(128, 72);
            for (int y = 0; y < 72; ++y) for (int x = 0; x < 128; ++x) { float v = x < 100 ? 1.0f : 0.0f; step.at(x, y) = (float4){v, v, v, 1}; }
            NXParams g = neutral(128, 72);
            g.lensCenterX = 64; g.lensCenterY = 36; g.lensHalfWidth = 64;
            radialValues(g, 0, 0, 6, 1);
            Image got = render(step, g, 128, 72);
            expect(got.at(101, 36).g > 0.9f && got.at(101, 36).r < 0.01f && got.at(101, 36).b < 0.01f && got.at(90, 36).g > 0.99f, "green moves by itself");
        }
        {
            NXParams h = neutral(128, 72);
            h.hideColour = 1;
            float4 noRed = render(white, h, 128, 72).at(64, 36);
            h.hideColour = 2;
            float4 noBlue = render(white, h, 128, 72).at(64, 36);
            expect(noRed.r == 0 && noRed.g > 0.9f && noRed.b > 0.9f && noBlue.b == 0 && noBlue.g > 0.9f && noBlue.r > 0.9f,
                   "one colour can be left out while the other is set");
        }
        {
            NXParams o = k;
            o.lensTall = 0.625f; o.lensAtX = 0; o.lensAtY = 0; o.hasOwn = 2;
            for (int i = 0; i < 20; ++i) {
                auto v = [&](int n) { return ((i * 5 + n * 3) % 9 - 4) * 0.25f; };
                currentCells[60 + i * 2] = (float4){v(1), v(2), v(0), 0};
                currentCells[61 + i * 2] = (float4){v(4), v(5), v(3), 0};
            }
            const float around[][8] = {
                {0.9500f, 0.1000f, -0.6618f, 0.0000f, 0.6618f, 0.3176f, -0.0000f, -0.3176f},
                {-0.8000f, -0.5000f, 0.0000f, -0.0000f, 0.0000f, 0.0588f, -0.1176f, 0.2353f},
                {0.1000f, 0.5000f, 0.4412f, -0.4412f, 0.0000f, 0.1765f, -0.1765f, 0.0000f},
                {0.2500f, -0.3600f, 0.8824f, 0.2206f, -0.4412f, -0.8188f, -0.2047f, 0.4094f},
                {0.6200f, 0.0500f, 0.5556f, -0.0000f, -0.5556f, 0.6000f, -0.0000f, -0.6000f},
                {0.0500f, 0.0200f, -0.2941f, -0.0735f, 0.1471f, 0.9418f, 0.2354f, -0.4709f},
                {-1.0000f, 0.6250f, -0.5000f, 1.0000f, 0.2500f, 0.5000f, -1.0000f, -0.2500f},
                {1.4000f, -0.9000f, 0.2500f, 1.0000f, -0.5000f, -0.2500f, -1.0000f, 0.5000f},
                {0.1700f, 0.3100f, -0.3332f, -0.4405f, 0.3095f, -0.0317f, -0.0079f, 0.0159f},
                {-0.4500f, 0.0030f, -0.0526f, -0.0364f, 0.1680f, -0.0000f, -0.0337f, 0.0337f},
            };
            bool all = true;
            for (auto &row : around) {
                float3 side = nx_around((float2){row[0], row[1]}, currentCells, o, 0), up = nx_around((float2){row[0], row[1]}, currentCells, o, 1);
                const float got[] = {side.x, side.y, side.z, up.x, up.y, up.z};
                for (int i = 0; i < 6; ++i) { all = all && fabsf(got[i] - row[i + 2]) < 0.003f; }
            }
            expect(all, "each square moves its colours around its own middle");
        }
        {   // The sliders for the whole glasses move the colours exactly as chromaPixel in BeastPlay's ChromaShader.metal.
            for (auto &cell : currentCells) { cell = (float4){0, 0, 0, 0}; }
            // Blue right and down, red right and down: everywhere, top, right, bottom, left. Then radial blue and red.
            const float4 set[6] = {{0.3f, -0.7f, 1.1f, -0.2f}, {2.0f, -3.5f, 0.6f, 1.9f}, {-4.1f, 0.8f, 5.2f, -1.3f},
                                   {0.9f, 2.4f, -6.0f, 3.3f}, {6.0f, -0.4f, -2.2f, 0.7f}, {-4.0f, 2.8f, 0, 0}};
            for (int i = 0; i < 6; ++i) { currentCells[100 + i] = set[i]; }
            NXParams s = neutral(1920, 1200);
            s.hasSliders = 1;
            s.fringeDark = 1;
            bool equal = true;
            for (int y = 0; y < 1200; y += 7) for (int x = 0; x < 1920; x += 7) {
                float2 position = {x + 0.5f, y + 0.5f};
                float2 fromCentre = {(position.x - 960) / 960, (position.y - 600) / 960};
                float2 place = {(position.x - 960) / 960, (position.y - 600) / 600};
                float4 side = {max(-place.y, 0.0f), max(place.y, 0.0f), max(-place.x, 0.0f), max(place.x, 0.0f)};  // top, bottom, left, right
                float2 blue = set[0].xy + fromCentre * set[5].x + set[1].xy * side.x + set[3].xy * side.y + set[4].xy * side.z + set[2].xy * side.w;
                float2 red = set[0].zw + fromCentre * set[5].y + set[1].zw * side.x + set[3].zw * side.y + set[4].zw * side.z + set[2].zw * side.w;
                NXMoves to = {{9, 9}, {9, 9}, {9, 9}};
                equal = nx_moves(position, s, currentCells, to) && equal && near(to.red.x, red.x) && near(to.red.y, red.y)
                    && near(to.blue.x, blue.x) && near(to.blue.y, blue.y) && to.green.x == 0 && to.green.y == 0;
            }
            expect(equal, "the sliders move the colours as BeastPlay does");
            // The same numbers are in FringeSlidersTests.swift.
            const float known[][6] = {
                {0.0000f, 0.0000f, 0.3000f, -0.7000f, 1.1000f, -0.2000f},
                {1.0000f, 0.0000f, -7.8000f, 0.1000f, 9.1000f, -1.5000f},
                {-1.0000f, 0.0000f, 10.3000f, -1.1000f, -3.9000f, 0.5000f},
                {0.0000f, -0.6250f, 2.3000f, -1.7000f, 1.7000f, -0.0500f},
                {0.5000f, 0.3125f, -3.3000f, -0.3500f, 2.1000f, 1.6750f},
                {-0.2500f, -0.1250f, 3.2000f, -1.0000f, -0.0300f, 0.0050f},
            };
            s.lensAtX = 0.2f; s.lensAtY = -0.1f;
            bool right = true;
            for (auto &row : known) {
                float4 got = nx_sliders((float2){row[0] + 0.2f, row[1] - 0.1f}, currentCells, s);
                right = right && near(got.x, row[2]) && near(got.y, row[3]) && near(got.z, row[4]) && near(got.w, row[5]);
            }
            expect(right, "the sliders give the known amounts and move with the lens");
            s.hasSliders = 0;
            NXMoves none = {{0, 0}, {0, 0}, {0, 0}};
            expect(!nx_moves((float2){10, 10}, s, currentCells, none), "nothing moves while the sliders are off");

            // The owner's values: at the right edge dark grey turns into red outside and blue inside, in the middle nothing.
            for (auto &cell : currentCells) { cell = (float4){0, 0, 0, 0}; }
            currentCells[105] = (float4){-4.0f, 2.8f, 0, 0};
            Image bars(1920, 4);
            for (int y = 0; y < 4; ++y) for (int x = 0; x < 1920; ++x) {
                float v = (x >= 1880 && x < 1900) || (x >= 950 && x < 970) ? 0.1f : 0.0f;
                bars.at(x, y) = (float4){v, v, v, 1};
            }
            NXParams o = neutral(1920, 4);
            o.hasSliders = 1;
            o.fringeDark = 1;
            Image got = render(bars, o, 1920, 4);
            expect(near(got.at(1901, 2).r, 0.1f) && near(got.at(1901, 2).g, 0) && near(got.at(1901, 2).b, 0)
                   && near(got.at(1877, 2).b, 0.1f) && near(got.at(1877, 2).g, 0) && near(got.at(1877, 2).r, 0)
                   && near(got.at(960, 2).r, 0.1f) && near(got.at(960, 2).b, 0.1f) && near(got.at(972, 2).r, 0),
                   "dark colours move as far as bright ones");
            for (auto &cell : currentCells) { cell = (float4){0, 0, 0, 0}; }

            NXParams lines = neutral(1920, 1200);
            lines.pattern = 7;
            bool thin = true;
            for (int y = 0; y < 1200; y += 11) for (int x = 0; x < 1920; ++x) {
                int mx = ((x - 960) % 120 + 120) % 120, my = ((y - 600) % 120 + 120) % 120;
                thin = thin && near(nx_pattern((float2){x + 0.5f, y + 0.5f}, lines).x, mx < 2 || my < 2 ? 1.0f : 0.0f);
            }
            expect(thin, "the thin lines lie where BeastPlay draws them");
        }
        expect(same, "radial values of the squares give the known amounts");
        expect(bent.at(127, 0).r == 0, "corners outside the picture are black");
    }
    std::printf("%d of %d shader checks passed\n", checks - failures, checks);
    return failures == 0 ? 0 : 1;
}
