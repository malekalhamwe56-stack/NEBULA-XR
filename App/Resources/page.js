// Added to every web page and frame, in the page's own world. It restyles and enhances videos.
// Frames are drawn from the video straight to the GPU; nothing is stored or sent anywhere.
// Protected (encrypted) videos are left untouched.
(() => {
  if (window.__nx) return;
  const none = { external: false, fill: false, css: "", look: "", upscale: false, maxEdge: 1920,
    sharpness: 0, denoise: 0, deblock: 0, clarity: 0, vignette: 0, grain: 0, halation: 0,
    compare: 0, divider: 0.5, original: false,
    lensEdge: 0, lensStart: 0.55, fringe: [], cells: [], hide: 0, lensSpan: 1, lensX: 0, lensY: 0,
    stereo: 0, stereoSize: 1, screenW: 1920, screenH: 1200 };
  // Colour correction for each side of the glasses.
  const spreads = () => nx.state.fringe.length === 20 && nx.state.fringe.some((n, i) => (i === 7 || i > 16) && n !== 0);
  const evenly = new Float32Array(20).fill(0.5);
  const noCells = new Float32Array(424);
  const cellNumbers = () => nx.state.cells.length === 424 ? new Float32Array(nx.state.cells) : noCells;
  const fringeNumbers = () => nx.state.fringe.length === 20 ? new Float32Array(nx.state.fringe) : evenly;
  // Two pictures side by side, one per eye, for glasses in 3D mode.
  const in3D = () => nx.state.stereo > 0 && nx.state.fill && nx.state.external;
  const nx = window.__nx = { state: Object.assign({}, none, window.__nxInitial || {}) };
  const post = (m) => { try { webkit.messageHandlers.nebula.postMessage(m); } catch (e) {} };
  if (window !== window.top) post({ kind: "frame" });
  // Pages and the players inside their frames tell each other only which video is the main one, and
  // pass on play, pause, skip, mute and speed. Clicks and typing never travel this way.
  const toParent = (m) => { if (window !== window.top) window.parent.postMessage(m, "*"); };

  // On the glasses a page's own full screen would open on the iPhone instead,
  // so it becomes our full-screen video mode there.
  const wrap = (proto, name, message) => {
    const original = proto && proto[name];
    if (!original) return;
    proto[name] = function () {
      if (nx.state.external) {
        // The player the site wanted to enlarge, with its own buttons.
        if (message === "fill" && this instanceof Element) { nx.asked = this; toParent({ nxAsk: true }); }
        post({ kind: message });
        return Promise.resolve();
      }
      return original.apply(this, arguments);
    };
  };
  for (const n of ["requestFullscreen", "webkitRequestFullscreen", "webkitRequestFullScreen"]) wrap(Element.prototype, n, "fill");
  for (const n of ["webkitEnterFullscreen", "webkitEnterFullScreen"]) wrap(HTMLVideoElement.prototype, n, "fill");
  for (const n of ["exitFullscreen", "webkitExitFullscreen"]) wrap(Document.prototype, n, "unfill");

  const supported = (proto, name) => {
    const original = Object.getOwnPropertyDescriptor(proto, name);
    try {
      Object.defineProperty(proto, name, { configurable: true, get() {
        if (nx.state.external) return true;
        return original && original.get ? original.get.call(this) : false;
      } });
    } catch (e) {}
  };
  // While a player fills the glasses the site is told it is in full screen, so it lays out its buttons for that.
  let shown = null;
  for (const name of ["fullscreenElement", "webkitFullscreenElement", "webkitCurrentFullScreenElement"]) {
    const original = Object.getOwnPropertyDescriptor(Document.prototype, name);
    try {
      Object.defineProperty(Document.prototype, name, { configurable: true, get() {
        return shown || (original && original.get ? original.get.call(this) : null);
      } });
    } catch (e) {}
  }
  const tell = (element) => {
    const target = element && element.isConnected ? element : document;
    for (const name of ["fullscreenchange", "webkitfullscreenchange"]) target.dispatchEvent(new Event(name, { bubbles: true }));
    window.dispatchEvent(new Event("resize"));
  };
  supported(Document.prototype, "fullscreenEnabled");
  supported(Document.prototype, "webkitFullscreenEnabled");
  supported(HTMLVideoElement.prototype, "webkitSupportsFullscreen");

  const markProtected = (e) => { if (e.target && e.target.setAttribute) e.target.setAttribute("data-nx-drm", ""); };
  document.addEventListener("encrypted", markProtected, true);
  document.addEventListener("webkitneedkey", markProtected, true);
  const isProtected = (v) => v.hasAttribute("data-nx-drm") || !!v.mediaKeys || !!v.webkitKeys;

  const visible = (e) => {
    const r = e.getBoundingClientRect();
    return r.width < 2 || r.height < 2 || getComputedStyle(e).visibility === "hidden" ? 0 : r.width * r.height;
  };
  // Size counts most; a playing video with sound is worth more than a silent preview or advert.
  const worth = (area, playing, muted) => area * (playing ? 2 : 1) * (muted ? 1 : 1.5);
  const inFrames = new Map();   // window of a frame -> what its main video is like
  const best = (list) => list.reduce((a, b) => (b.score > (a ? a.score : 0) ? b : a), null);
  const videos = () => [...document.querySelectorAll("video")]
    .map((e) => ({ e, score: worth(visible(e), !e.paused && !e.ended, e.muted || e.volume === 0) }));
  const frames = () => [...document.querySelectorAll("iframe")].map((e) => {
    const known = inFrames.get(e.contentWindow);
    return { e, score: known ? worth(visible(e), known.playing, known.muted) : 0 };
  });
  let filled = null;
  // The video that fills the screen stays the chosen one; an advert that starts later cannot take over.
  const locked = () => (nx.state.fill && filled && filled.video.isConnected ? filled.video : null);
  nx.video = () => {
    const now = locked();
    if (now) return now.tagName === "VIDEO" ? now : null;
    const found = best(videos());
    return found ? found.e : null;
  };
  // The player to enlarge: the one whose button was used, else the most prominent. A player inside
  // a frame fills the screen by filling its frame.
  const fillTarget = () => {
    const now = locked();
    if (now) return now;
    const asked = nx.asked && nx.asked.isConnected ? nx.asked : null;
    if (asked) {
      if (/^(VIDEO|IFRAME)$/.test(asked.tagName)) return asked;
      const inside = [...asked.querySelectorAll("video, iframe")].map((e) => ({ e, score: visible(e) }));
      const own = best(inside.filter((x) => x.e.tagName === "VIDEO")) || best(inside);
      if (own) return own.e;
    }
    const found = best([...videos(), ...frames()]);
    if (found) return found.e;
    const any = best([...document.querySelectorAll("iframe")].map((e) => ({ e, score: visible(e) })));
    return any ? any.e : null;
  };

  // ---- GPU enhancement -------------------------------------------------

  const vertex = `#version 300 es
    out vec2 uv; void main() { vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
    uv = p; gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }`;
  const head = `#version 300 es
    precision highp float; precision highp sampler3D; in vec2 uv; out vec4 o;
    uniform sampler2D src; uniform vec2 size;
    // Leaves out red (1) or blue (2) while the other one is being set.
    uniform float hide;
    vec3 seen(vec3 c) { return vec3(hide == 1.0 ? 0.0 : c.r, c.g, hide == 2.0 ? 0.0 : c.b); }
    // The softness of the radial values, the share on dark colours, the brightness that counts as
    // bright, the middle of the lens, and the softness, the quiet part and the use of the 20 squares, the
    // height of the picture, and the circles: three borders, four shares and the step between them. Then the use
    // of the radial values, around the lens and around each square, and of the sliders for the whole glasses.
    uniform float fringe[20];
    // The way outwards, and how far red and blue go along it. The same as nx_radial in ColorMath.h.
    float ringStep(float at, int k) { return smoothstep(0.0, 1.0, (at - fringe[k] + fringe[16]) / (2.0 * fringe[16])); }
    // How much counts in the circle at this distance from the middle. The same as nx_ring in ColorMath.h.
    float ring(float at) { return fringe[12] + (fringe[13] - fringe[12]) * ringStep(at, 9)
      + (fringe[14] - fringe[13]) * ringStep(at, 10) + (fringe[15] - fringe[14]) * ringStep(at, 11); }
    // Blue right and down, red right and down, for each square. The same as nx_cells in ColorMath.h.
    uniform vec4 cells[106];
    float between(float place, float first) {
      return smoothstep(0.0, 1.0, (place - first - 0.5) / max(fringe[5], 0.01) + 0.5); }
    vec4 squares(vec2 q) {
      vec2 at = q - vec2(fringe[3], fringe[4]);
      float across = clamp((at.x + 1.0) * 2.5 - 0.5, 0.0, 4.0), down = clamp((at.y / fringe[8] + 1.0) * 2.0 - 0.5, 0.0, 3.0);
      float column = min(floor(across), 3.0), row = min(floor(down), 2.0), right = between(across, column);
      int k = int(row) * 5 + int(column);
      return mix(mix(cells[k], cells[k + 1], right), mix(cells[k + 5], cells[k + 6], right), between(down, row))
        * smoothstep(0.0, max(fringe[6], 0.001), length(at)); }
    float apart(float place, float first) {
      return smoothstep(0.0, 1.0, (place - first - 0.5) / max(fringe[0], 0.01) + 0.5); }
    // Red, green and blue outwards, sideways with 0 and up and down with 1. The same as nx_radial in ColorMath.h.
    vec3 radial(vec2 d, int tall) {
      float across = clamp((d.x + 1.0) * 2.5 - 0.5, 0.0, 4.0), down = clamp((d.y / fringe[8] + 1.0) * 2.0 - 0.5, 0.0, 3.0);
      float column = min(floor(across), 3.0), row = min(floor(down), 2.0), right = apart(across, column);
      int k = 20 + (int(row) * 5 + int(column)) * 2 + tall;
      return mix(mix(cells[k], cells[k + 2], right), mix(cells[k + 10], cells[k + 12], right), apart(down, row)).rgb * ring(length(d)); }
    // Around the middle of each square, to the right with 0 and down with 1. The same as nx_around in ColorMath.h.
    float narrow(float place, float first) { return smoothstep(0.0, 1.0, (place - first - 0.5) / 0.1 + 0.5); }
    float wave(float place, float square, float count) {
      float from = clamp((place - square) * 2.0 - 1.0, -1.0, 1.0), way = abs(from);
      bool edge = from < 0.0 ? square < 0.5 : square > count - 1.5;
      return (from < 0.0 ? -1.0 : 1.0) * min(way / 0.85, 1.0) * (edge ? 1.0 : smoothstep(0.0, 1.0, (1.0 - way) / 0.15)); }
    vec3 around(vec2 d, int tall) {
      float u = (d.x + 1.0) * 2.5, v = (d.y / fringe[8] + 1.0) * 2.0;
      if (tall == 0) {
        float column = clamp(floor(u), 0.0, 4.0), down = clamp(v - 0.5, 0.0, 3.0), row = min(floor(down), 2.0);
        int k = 60 + (int(row) * 5 + int(column)) * 2;
        return mix(cells[k], cells[k + 10], narrow(down, row)).rgb * wave(u, column, 5.0); }
      float row = clamp(floor(v), 0.0, 3.0), across = clamp(u - 0.5, 0.0, 4.0), column = min(floor(across), 3.0);
      int k = 61 + (int(row) * 5 + int(column)) * 2;
      return mix(cells[k], cells[k + 2], narrow(across, column)).rgb * wave(v, row, 4.0); }
    // The sliders for the whole glasses: blue right and down, red right and down. The same as nx_sliders in ColorMath.h.
    vec4 sliders(vec2 d) {
      float down = d.y / fringe[8];
      return cells[100] + cells[101] * max(-down, 0.0) + cells[102] * max(d.x, 0.0) + cells[103] * max(down, 0.0)
        + cells[104] * max(-d.x, 0.0) + vec4(d * cells[105].x, d * cells[105].y); }
    // Where red and blue go, in display pixels.
    void moves(vec2 q, out vec2 red, out vec2 green, out vec2 blue) {
      vec2 d = q - vec2(fringe[3], fringe[4]), away = d / max(length(d), 0.0001);
      vec3 far = radial(d, 0), tall = radial(d, 1); vec4 more = fringe[7] > 0.5 ? squares(q) : vec4(0.0);
      red = away * vec2(far.r, tall.r) + more.zw; green = away * vec2(far.g, tall.g); blue = away * vec2(far.b, tall.b) + more.xy;
      if (fringe[18] > 0.5) {
        vec3 side = around(d, 0), up = around(d, 1);
        red += vec2(side.r, up.r); green += vec2(side.g, up.g); blue += vec2(side.b, up.b); }
      if (fringe[19] > 0.5) { vec4 whole = sliders(d); red += whole.zw; blue += whole.xy; } }
    float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
    // The brightest thing within reach decides, so the dark side of a bright edge is corrected as well.
    float share(vec3 a, vec3 b, vec3 c, vec3 d, vec3 e) {
      float most = max(max(max(luma(a), luma(b)), max(luma(c), luma(d))), luma(e));
      float t = clamp((most - 0.2 * fringe[2]) / (0.8 * max(fringe[2], 0.05)), 0.0, 1.0);
      return fringe[1] + (1.0 - fringe[1]) * t * t * (3.0 - 2.0 * t); }`;

  // Noise reduction and compression repair, at the video's own resolution.
  const cleanSource = head + `
    uniform float denoise, deblock;
    vec3 at(ivec2 p) { return texelFetch(src, clamp(p, ivec2(0), ivec2(size) - 1), 0).rgb; }
    vec3 block(vec3 c, vec3 a, vec3 b, float pos) {
      float i = mod(pos, 8.0); if (i >= 1.0 && i < 7.0) return c;
      float k = deblock * (1.0 - smoothstep(0.05, 0.15, abs(luma(a - b)))) * 0.75;
      return mix(c, (a + b + 2.0 * c) * 0.25, k); }
    void main() {
      ivec2 p = ivec2(uv * size); vec3 c = at(p);
      if (deblock > 0.0) {
        c = block(c, at(p - ivec2(1, 0)), at(p + ivec2(1, 0)), float(p.x));
        c = block(c, at(p - ivec2(0, 1)), at(p + ivec2(0, 1)), float(p.y)); }
      if (denoise > 0.0) {
        float s = 0.02 + 0.10 * denoise, total = 1.0; vec3 sum = c;
        for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
          if (i == 0 && j == 0) continue;
          vec3 n = at(p + ivec2(i, j)), d = n - c;
          float w = exp(-float(i * i + j * j) / 4.0) * exp(-dot(d, d) / (2.0 * s * s));
          sum += n * w; total += w; }
        c = mix(c, sum / total, min(denoise * 1.5, 1.0)); }
      o = vec4(c, 1.0); }`;

  // Edge-directed enlargement: the filter is turned to run along edges and narrowed across them,
  // so slanted lines stay smooth and crisp. Limited to the local range, so it adds no halos.
  // The kernel polynomial is the one published with AMD FidelityFX FSR 1 (MIT licence).
  const upscaleSource = head + `
    vec3 at(ivec2 p) { return texelFetch(src, clamp(p, ivec2(0), ivec2(size) - 1), 0).rgb; }
    void main() {
      vec2 pos = uv * size - 0.5, f = fract(pos); ivec2 b = ivec2(floor(pos));
      vec3 t[16]; float l[16];
      for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) {
        t[j * 4 + i] = at(b + ivec2(i - 1, j - 1)); l[j * 4 + i] = luma(t[j * 4 + i]); }
      vec2 g = vec2(0.0);
      for (int j = 1; j < 3; j++) for (int i = 1; i < 3; i++) {
        float w = (i == 1 ? 1.0 - f.x : f.x) * (j == 1 ? 1.0 - f.y : f.y); int k = j * 4 + i;
        g += w * vec2(l[k + 1] - l[k - 1], l[k + 4] - l[k - 4]); }
      float strength = length(g), edge = smoothstep(0.02, 0.22, strength);
      vec2 dir = strength > 1e-4 ? g / strength : vec2(1.0, 0.0);
      vec2 stretch = vec2(1.0 + 0.25 * edge, 1.0 - 0.4 * edge);
      vec3 sum = vec3(0.0); float total = 0.0;
      for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) {
        vec2 d = vec2(float(i - 1), float(j - 1)) - f;
        vec2 r = vec2(dot(d, dir), dot(d, vec2(-dir.y, dir.x))) * stretch;
        float x = min(dot(r, r), 4.0), a = 0.4 * x - 1.0, w = 0.25 * x - 1.0;
        float k = (1.5625 * a * a - 0.5625) * w * w;
        sum += t[j * 4 + i] * k; total += k; }
      vec3 lo = min(min(t[5], t[6]), min(t[9], t[10])), hi = max(max(t[5], t[6]), max(t[9], t[10]));
      o = vec4(clamp(sum / total, lo, hi), 1.0); }`;

  const finishSource = head + `
    uniform sampler2D plain; uniform sampler3D look; uniform bool hasLook;
    uniform float sharpness, clarity, vignette, grain, halation, time, divider, scale; uniform int compare;
    uniform float lensEdge, lensStart, lensWidth; uniform bool spreads; uniform vec2 lensCentre, lensBox;
    vec3 at(vec2 p) { return texture(src, p).rgb; }
    bool outside(vec2 p) { return p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0; }
    vec3 ring(vec2 p, vec2 r) { vec2 d = r * 0.7071;
      return (at(p + vec2(r.x, 0.0)) + at(p - vec2(r.x, 0.0)) + at(p + vec2(0.0, r.y)) + at(p - vec2(0.0, r.y))
        + at(p + d) + at(p - d) + at(p + vec2(d.x, -d.y)) + at(p + vec2(-d.x, d.y))) * 0.125; }
    void main() {
      vec2 p = vec2(uv.x, 1.0 - uv.y), px = 1.0 / size;
      // Rim correction, the same as in the cinema: q is the place on the glasses in half screen widths.
      vec2 q = (p - 0.5) * lensBox + lensCentre;
      if (lensEdge != 0.0) {
        float t = max(length(q) - lensStart, 0.0) / (1.147 - lensStart);
        q *= 1.0 + lensEdge * t * t; p = (q - lensCentre) / lensBox + 0.5;
        if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) { o = vec4(0.0, 0.0, 0.0, 1.0); return; } }
      float side = compare == 2 ? p.y : p.x, span = compare == 2 ? size.y : size.x;
      if (compare == 3 || (compare > 0 && side < divider)) { o = vec4(texture(plain, p).rgb, 1.0); return; }
      if (compare > 0 && abs(side - divider) * span < 1.5) { o = vec4(1.0); return; }
      vec3 c = at(p);
      if (sharpness > 0.0) {
        vec3 a = at(p + vec2(px.x, 0.0)), b = at(p - vec2(px.x, 0.0)), d = at(p + vec2(0.0, px.y)), e = at(p - vec2(0.0, px.y));
        vec3 wide = ring(p, px * max(scale, 1.0) * 1.5);
        vec3 lo = min(c, min(min(a, b), min(d, e))), hi = max(c, max(max(a, b), max(d, e)));
        float busy = clamp((luma(hi - lo) - 0.25) / 0.6, 0.0, 1.0);
        vec3 fine = c - (a + b + d + e) * 0.25, medium = c - wide;
        vec3 room = (hi - lo) * 0.35 * sharpness + 0.012 * sharpness;
        c = clamp(c + (fine * 1.6 + medium * 0.9) * sharpness * (1.0 - 0.6 * busy), lo - room, hi + room);
        c = clamp(c, 0.0, 1.0); }
      vec2 far = vec2(0.012, 0.012 * size.x / size.y);
      if (clarity != 0.0) c = clamp(c + (luma(c) - luma(ring(p, far))) * 0.8 * clarity, 0.0, 1.0);
      vec2 red = vec2(0.0), green = vec2(0.0), blue = vec2(0.0); if (spreads) moves(q, red, green, blue);
      float part = 0.0; vec2 one = 2.0 / (lensWidth * lensBox);
      if (spreads) {
        vec3 here = at(p), r = at(p - one * red), g = at(p - one * green), b = at(p - one * blue);
        part = share(here, r, b, at(p + one * red), at(p + one * blue));
        c.r = clamp(c.r + (r.r - here.r) * part, 0.0, 1.0);
        c.g = clamp(c.g + (g.g - here.g) * part, 0.0, 1.0);
        c.b = clamp(c.b + (b.b - here.b) * part, 0.0, 1.0); }
      if (hasLook) c = texture(look, c * (16.0 / 17.0) + 0.5 / 17.0).rgb;
      // Past the picture's border there is no light of that colour.
      if (spreads && outside(p - one * red)) c.r *= 1.0 - part;
      if (spreads && outside(p - one * green)) c.g *= 1.0 - part;
      if (spreads && outside(p - one * blue)) c.b *= 1.0 - part;
      if (halation > 0.0) c += vec3(0.9, 0.35, 0.15) * max(luma(ring(p, far)) - 0.6, 0.0) * halation;
      if (vignette > 0.0) { vec2 v = p - 0.5; c *= 1.0 - 0.8 * vignette * smoothstep(0.15, 0.5, dot(v, v)); }
      if (grain > 0.0) { vec2 q = floor(p * size) + floor(time * 24.0) * vec2(17.0, 29.0);
        c += (fract(sin(dot(mod(q, 4096.0), vec2(12.9898, 78.233))) * 43758.5453) - 0.5) * 0.14 * grain * (1.0 - 0.6 * luma(c)); }
      o = vec4(seen(clamp(c, 0.0, 1.0)), 1.0); }`;

  // One picture per eye. Near things move apart one way and far things the other, by the estimated depth.
  // A screen narrower than two eyes side by side is stretched by the glasses, so there it is drawn squeezed.
  const stereoSource = head + `
    uniform sampler2D depth; uniform bool hasDepth;
    uniform float stereo, eyeAspect, content, room, lensEdge, lensStart, lensWidth; uniform bool spreads;
    float near(vec2 p) { return texture(depth, clamp(p, 0.0, 1.0)).r - 0.35; }
    vec2 place(vec2 q, vec2 box) { return q / box * 0.5 + 0.5; }
    vec3 at(vec2 p) { return p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0 ? vec3(0.0)
      : texture(src, vec2(p.x, 1.0 - p.y)).rgb; }
    void main() {
      float eye = uv.x < 0.5 ? -1.0 : 1.0;
      vec2 q = vec2(fract(uv.x * 2.0) * 2.0 - 1.0, (1.0 - 2.0 * uv.y) / eyeAspect);
      float t = max(length(q) - lensStart, 0.0) / (1.147 - lensStart);
      q *= 1.0 + lensEdge * t * t;
      float wide = min(1.0, content / eyeAspect) * room;
      vec2 box = vec2(wide, wide / content), p = place(q, box);
      if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) { o = vec4(0.0, 0.0, 0.0, 1.0); return; }
      vec2 move = vec2(0.0);
      if (hasDepth) {
        // Looks for the point that ends up here once it has moved.
        float k = eye * stereo * 0.025;
        move.x = near(p) * k; move.x = near(p + move) * k; move.x = near(p + move) * k; }
      p.x = clamp(p.x + move.x, 0.0, 1.0);
      vec3 c = at(p);
      vec2 red = vec2(0.0), green = vec2(0.0), blue = vec2(0.0); if (spreads) moves(q, red, green, blue);
      if (spreads) {
        vec2 one = 1.0 / box / lensWidth; vec3 r = at(p - one * red), g = at(p - one * green), b = at(p - one * blue);
        float part = share(c, r, b, at(p + one * red), at(p + one * blue));
        c.r = mix(c.r, r.r, part); c.g = mix(c.g, g.g, part); c.b = mix(c.b, b.b, part); }
      o = vec4(seen(c), 1.0); }`;

  // A small upright copy of the video. Averages 16 points, so fine detail does not flicker in it.
  const smallSource = head + `void main() { vec3 c = vec3(0.0);
    for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++)
      c += texture(src, uv + (vec2(float(i), float(j)) - 1.5) / vec2(1024.0, 768.0)).rgb;
    o = vec4(c / 16.0, 1.0); }`;

  class Enhancer {
    constructor(video) {
      this.video = video;
      this.canvas = document.createElement("canvas");
      this.canvas.setAttribute("data-nx-canvas", "");
      this.canvas.setAttribute("aria-hidden", "true");
      const gl = this.gl = this.canvas.getContext("webgl2",
        { alpha: false, antialias: false, depth: false, stencil: false, powerPreference: "high-performance" });
      if (!gl) throw new Error("no webgl2");
      this.canvas.addEventListener("webglcontextlost", () => stop());
      this.programs = [cleanSource, upscaleSource, finishSource, stereoSource, smallSource].map((f) => this.program(f));
      this.input = this.texture(gl.LINEAR);
      this.targets = [0, 1, 2, 3].map(() => ({ texture: this.texture(gl.LINEAR), buffer: gl.createFramebuffer(), w: 0, h: 0 }));
      this.depth = this.texture(gl.LINEAR);
      this.hasDepth = false;
      this.asked = 0;
      this.level = 0;
      this.table = gl.createTexture();
      this.loadedLook = null;
      gl.bindVertexArray(gl.createVertexArray());
      gl.disable(gl.DITHER);
      this.handle = 0;
      this.last = "";
    }
    program(fragment) {
      const gl = this.gl, p = gl.createProgram();
      for (const [type, text] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
        const s = gl.createShader(type);
        gl.shaderSource(s, text);
        gl.compileShader(s);
        if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || "shader");
        gl.attachShader(p, s);
      }
      gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p) || "link");
      const names = {};
      for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) {
        const u = gl.getActiveUniform(p, i);
        names[u.name] = gl.getUniformLocation(p, u.name);
      }
      return { p, names };
    }
    texture(filter) {
      const gl = this.gl, t = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, t);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, filter], [gl.TEXTURE_MAG_FILTER, filter],
        [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      return t;
    }
    pass(index, source, target, w, h, values) {
      const gl = this.gl, { p, names } = this.programs[index];
      if (target && (target.w !== w || target.h !== h)) {
        gl.bindTexture(gl.TEXTURE_2D, target.texture);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
        gl.bindFramebuffer(gl.FRAMEBUFFER, target.buffer);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, target.texture, 0);
        target.w = w;
        target.h = h;
      }
      gl.bindFramebuffer(gl.FRAMEBUFFER, target ? target.buffer : null);
      gl.viewport(0, 0, w, h);
      gl.useProgram(p);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, source);
      gl.uniform1i(names.src, 0);
      for (const [k, v] of Object.entries(values)) {
        if (!names[k]) continue;
        if (k === "cells[0]") gl.uniform4fv(names[k], v);
        else if (v instanceof Float32Array) gl.uniform1fv(names[k], v);
        else if (Array.isArray(v)) gl.uniform2f(names[k], v[0], v[1]);
        else if (k === "compare" || k === "hasLook" || k === "spreads" || k === "plain" || k === "look" || k === "depth" || k === "hasDepth") gl.uniform1i(names[k], v);
        else gl.uniform1f(names[k], v);
      }
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }
    // A small copy goes to the app a few times a second; the iPhone estimates how near everything is.
    // The GPU hands the copy over when it is ready, so drawing never waits for it.
    askDepth() {
      const now = performance.now(), gl = this.gl, w = 256, h = 192;
      if (this.fence) {
        const state = gl.clientWaitSync(this.fence, 0, 0);
        if (state === gl.TIMEOUT_EXPIRED && now - this.asked < 1000) return;
        gl.deleteSync(this.fence);
        this.fence = null;
        if (state !== gl.ALREADY_SIGNALED && state !== gl.CONDITION_SATISFIED) return;
        const all = this.pixels || (this.pixels = new Uint8Array(w * h * 4));
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER, this.pack);
        gl.getBufferSubData(gl.PIXEL_PACK_BUFFER, 0, all);
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null);
        let text = "";
        for (let i = 0; i < all.length; i += 24576) text += String.fromCharCode.apply(null, all.subarray(i, i + 24576));
        this.waiting = true;
        post({ kind: "depth", picture: btoa(text), w, h });
        return;
      }
      if (now - this.asked < (this.waiting ? 2000 : 130)) return;
      this.asked = now;
      if (!this.pack) {
        this.pack = gl.createBuffer();
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER, this.pack);
        gl.bufferData(gl.PIXEL_PACK_BUFFER, w * h * 4, gl.STREAM_READ);
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null);
      }
      this.pass(4, this.input, this.targets[3], w, h, {});
      gl.bindBuffer(gl.PIXEL_PACK_BUFFER, this.pack);
      gl.readPixels(0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, 0);
      gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null);
      this.fence = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
      gl.flush();
    }
    // Counts the video's own frames and the ones drawn. When frames are missed in 3D the picture gets a
    // little smaller, because smooth motion matters more there.
    count(meta) {
      if (!meta || !Number.isFinite(meta.presentedFrames)) return;
      const now = performance.now(), c = this.counted;
      if (!c || meta.presentedFrames < c.last || now - c.seen > 500) {
        this.counted = { time: now, seen: now, first: meta.presentedFrames, last: meta.presentedFrames, drawn: 0 };
        return;
      }
      c.drawn++;
      c.last = meta.presentedFrames;
      c.seen = now;
      const seconds = (now - c.time) / 1000;
      if (seconds < 2) return;
      const all = c.last - c.first;
      post({ kind: "rate", shown: Math.round(c.drawn / seconds), source: Math.round(all / seconds) });
      if (in3D() && all > 20 && c.drawn < all * 0.92 && this.level < 2) this.level++;
      this.counted = null;
    }
    setDepth(text, w, h) {
      const gl = this.gl, raw = atob(text), next = new Uint8Array(w * h);
      if (raw.length !== next.length) return;
      for (let i = 0; i < next.length; i++) next[i] = raw.charCodeAt(i);
      this.waiting = false;
      this.hasDepth = true;
      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D, this.depth);
      gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, w, h, 0, gl.RED, gl.UNSIGNED_BYTE, next);
      gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
    }
    updateLook() {
      const s = nx.state, gl = this.gl;
      if (this.loadedLook === s.look) return;
      this.loadedLook = s.look;
      const n = 17, bytes = new Uint8Array(n * n * n * 3);
      if (s.look) { const text = atob(s.look); for (let i = 0; i < bytes.length; i++) bytes[i] = text.charCodeAt(i); }
      gl.activeTexture(gl.TEXTURE2);
      gl.bindTexture(gl.TEXTURE_3D, this.table);
      gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
      gl.texImage3D(gl.TEXTURE_3D, 0, gl.RGB8, n, n, n, 0, gl.RGB, gl.UNSIGNED_BYTE, bytes);
      gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
        [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_R, gl.CLAMP_TO_EDGE]])
        gl.texParameteri(gl.TEXTURE_3D, k, v);
    }
    place() {
      const v = this.video, c = this.canvas;
      if (c.previousElementSibling !== v && v.parentNode) v.parentNode.insertBefore(c, v.nextSibling);
      const style = getComputedStyle(v), box = v.getBoundingClientRect();
      const css = c.style;
      if (!nx.state.fill) {
        const base = c.offsetParent || document.documentElement, from = base.getBoundingClientRect();
        css.left = (box.left - from.left - base.clientLeft + (c.offsetParent ? base.scrollLeft : 0)) + "px";
        css.top = (box.top - from.top - base.clientTop + (c.offsetParent ? base.scrollTop : 0)) + "px";
        css.width = box.width + "px";
        css.height = box.height + "px";
        css.zIndex = style.zIndex;
      }
      css.objectFit = nx.state.fill ? "contain" : style.objectFit;
      css.objectPosition = style.objectPosition;
      css.borderRadius = style.borderRadius;
      css.opacity = style.opacity;
      css.transform = "none";
      return box;
    }
    draw() {
      const v = this.video, gl = this.gl, s = nx.state;
      const w = v.videoWidth, h = v.videoHeight;
      if (!w || !h || v.readyState < 2) return;
      const box = this.place();
      // Draw at the size it is shown, in real display pixels.
      const two = in3D(), full = s.screenW / s.screenH > 2.4, eyeW = full ? s.screenW / 2 : s.screenW;
      const shown = two ? Math.min(eyeW / w, s.screenH / h) * s.stereoSize
        : Math.min(box.width / w, box.height / h) * (window.devicePixelRatio || 1);
      const level = two ? this.level : 0;
      let scale = s.upscale && level < 2 ? Math.min(Math.max(shown, 1), 4) : 1;
      scale = Math.max(Math.min(scale, s.maxEdge / Math.max(w, h)), Math.min(1, s.maxEdge / Math.max(w, h)));
      const outW = Math.max(Math.round(w * scale), 2), outH = Math.max(Math.round(h * scale), 2);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, this.input);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, v);
      const canW = two ? Math.min(s.screenW, [3840, 2560, 1920][level]) : outW, canH = two ? Math.round(canW * s.screenH / s.screenW) : outH;
      if (this.canvas.width !== canW || this.canvas.height !== canH) { this.canvas.width = canW; this.canvas.height = canH; }
      this.updateLook();
      let current = this.input;
      if (s.denoise > 0 || s.deblock > 0) {
        this.pass(0, current, this.targets[0], w, h, { size: [w, h], denoise: s.denoise, deblock: s.deblock });
        current = this.targets[0].texture;
      }
      if (scale > 1.02) {
        this.pass(1, current, this.targets[1], outW, outH, { size: [w, h] });
        current = this.targets[1].texture;
      }
      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D, this.input);
      gl.activeTexture(gl.TEXTURE2);
      gl.bindTexture(gl.TEXTURE_3D, this.table);
      // The picture's size on the glasses, in half screen widths, and the glasses' width in pixels.
      const contain = Math.min(box.width / w, box.height / h), unit = 2 * s.lensSpan / Math.max(window.innerWidth, 1);
      const lens = s.external && !two;
      // A video inside a page is only a part of the glasses, so its own place counts.
      const midX = box.left + box.width / 2 - window.innerWidth / 2, midY = box.top + box.height / 2 - window.innerHeight / 2;
      this.pass(2, current, two ? this.targets[2] : null, outW, outH, {
        lensBox: [w * contain * unit, h * contain * unit], hide: lens ? s.hide : 0, spreads: lens && spreads() ? 1 : 0, "fringe[0]": fringeNumbers(), "cells[0]": cellNumbers(),
        lensCentre: [s.lensX + (s.fill ? 0 : midX * unit), s.lensY + (s.fill ? 0 : midY * unit)],
        lensWidth: window.innerWidth * (window.devicePixelRatio || 1) / Math.max(s.lensSpan, 0.1), lensStart: s.lensStart,
        lensEdge: lens && s.fill ? s.lensEdge : 0, size: [outW, outH], plain: 1, look: 2, hasLook: s.look ? 1 : 0, scale,
        sharpness: s.sharpness, clarity: s.clarity, vignette: s.vignette, grain: s.grain, halation: s.halation,
        time: (performance.now() / 1000) % 600, compare: s.original ? 3 : s.compare, divider: s.divider });
      if (two) {
        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, this.depth);
        this.pass(3, this.targets[2].texture, null, canW, canH, { depth: 1, hasDepth: this.hasDepth ? 1 : 0,
          stereo: s.stereo, eyeAspect: eyeW / s.screenH, content: w / h, room: s.stereoSize,
          hide: s.hide, spreads: spreads() ? 1 : 0, "fringe[0]": fringeNumbers(), "cells[0]": cellNumbers(), lensEdge: s.lensEdge, lensStart: s.lensStart, lensWidth: eyeW });
        this.askDepth();
      }
      this.canvas.style.visibility = "visible";
      report("gpu", w + "×" + h, outW + "×" + outH);
    }
    step(meta) {
      this.handle = 0;
      if (enhancer !== this) return;
      this.count(meta);
      try { this.draw(); } catch (e) { blocked(this.video); return; }
      this.schedule();
    }
    schedule() {
      if (this.handle) return;
      const next = (now, meta) => this.step(meta);
      // Runs once per new video frame, and not at all while paused.
      this.handle = this.video.requestVideoFrameCallback ? this.video.requestVideoFrameCallback(next) : requestAnimationFrame(next);
    }
    end() {
      if (this.handle && this.video.cancelVideoFrameCallback) this.video.cancelVideoFrameCallback(this.handle);
      this.canvas.remove();
      const lose = this.gl.getExtension("WEBGL_lose_context");
      if (lose) lose.loseContext();
    }
  }

  let enhancer = null, lastReport = "";
  const refused = new WeakMap();
  const sourceOf = (v) => v.currentSrc || v.src || "stream";
  const report = (mode, from, to) => {
    const text = [mode, from, to].join("|");
    if (text === lastReport) return;
    lastReport = text;
    post({ kind: "video", mode, from: from || "", to: to || "" });
  };
  const stop = () => { const old = enhancer; enhancer = null; if (old) old.end(); };
  // Another site's video without permission to read it, or no GPU: use the simpler CSS filter.
  const blocked = (v) => { refused.set(v, sourceOf(v)); stop(); css(); report("css", v.videoWidth + "×" + v.videoHeight, ""); };

  const wanted = () => {
    const s = nx.state;
    return s.upscale || s.look || s.sharpness > 0 || s.denoise > 0 || s.deblock > 0 || s.clarity !== 0 ||
      s.vignette > 0 || s.grain > 0 || s.halation > 0 || in3D() ||
      (s.external && ((s.fill && s.lensEdge !== 0) || spreads() || s.hide > 0));
  };

  const update = () => {
    const v = nx.video();
    if (!v || !v.videoWidth) { stop(); report("none"); return; }
    if (isProtected(v)) { stop(); report("protected"); return; }
    if (!wanted()) { stop(); report("off"); return; }
    if (refused.get(v) === sourceOf(v)) { stop(); report("css", v.videoWidth + "×" + v.videoHeight, ""); return; }
    if (v.clientWidth < 200) { stop(); report("none"); return; }
    if (enhancer && enhancer.video !== v) stop();
    if (!enhancer) {
      try { enhancer = new Enhancer(v); } catch (e) { blocked(v); return; }
      css();
    }
    // Also covers a paused picture after a setting changed.
    try { enhancer.draw(); } catch (e) { blocked(v); return; }
    enhancer.schedule();
  };

  // ---- Styles ----------------------------------------------------------

  const sheet = (() => { try { return new CSSStyleSheet(); } catch (e) { return null; } })();
  const style = document.createElement("style");
  let lastRules = "";
  const css = () => {
    const filter = nx.state.original ? "" : nx.state.css;
    const plain = (v) => filter && !isProtected(v) && !(enhancer && enhancer.video === v);
    // The doubled id outranks the page's own !important rules.
    const on = "html[data-nx-fill]:not(#nx#nx)";
    const canvas = "canvas[data-nx-canvas]";
    // Anything here on an ancestor would trap or cut a full-screen child.
    const free = `transform: none !important; translate: none !important; rotate: none !important; scale: none !important;
      filter: none !important; backdrop-filter: none !important; perspective: none !important; contain: none !important;
      container-type: normal !important; content-visibility: visible !important; will-change: auto !important;
      clip-path: none !important; mask: none !important; border-radius: 0 !important; opacity: 1 !important;
      overflow: visible !important; animation: none !important; transition: none !important;`;
    const whole = `left: var(--nx-x, 0px) !important; top: var(--nx-y, 0px) !important; right: auto !important; bottom: auto !important;
      width: 100vw !important; height: 100vh !important; min-width: 0 !important; min-height: 0 !important;
      max-width: none !important; max-height: none !important; margin: 0 !important; padding: 0 !important; border: 0 !important;
      border-radius: 0 !important; transform: none !important; translate: none !important; clip-path: none !important;`;
    const text = `
      ${canvas} { position: absolute; visibility: hidden; pointer-events: none !important; margin: 0 !important;
        max-width: none !important; max-height: none !important; min-width: 0 !important; min-height: 0 !important; }
      ${on}, ${on} body { background: #000 !important; overflow: hidden !important; }
      ${on} [data-nx="chain"] { ${free} background: transparent !important; box-shadow: none !important; }
      ${on} [data-nx="chain"] > :not([data-nx]):not(${canvas}),
      ${on} [data-nx="chain"] > :not([data-nx]):not(${canvas}) * { visibility: hidden !important; }
      ${on} [data-nx="chain"]::before, ${on} [data-nx="chain"]::after { display: none !important; }
      ${on} [data-nx="video"], ${on} [data-nx="video"] + ${canvas} { visibility: visible !important; position: fixed !important;
        ${whole} z-index: 2147483647 !important; object-fit: contain !important; background: #000 !important; }
      ${on} [data-nx="player"] { ${free} ${whole} position: fixed !important; z-index: 2147483647 !important;
        visibility: visible !important; overflow: hidden !important; background: #000 !important; }
      ${on} [data-nx="inner"] { ${free} }
      ${on} [data-nx="main"], ${on} [data-nx="main"] + ${canvas} { position: absolute !important; ${whole}
        visibility: visible !important; object-fit: contain !important; }`;
    if (sheet && document.adoptedStyleSheets) {
      // Setting the same rules again would make the page work out all its styles anew.
      if (text !== lastRules) sheet.replaceSync(text);
      lastRules = text;
      if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
    } else {
      style.textContent = text;
      if (!style.isConnected) (document.head || document.documentElement).appendChild(style);
    }
    document.querySelectorAll("video").forEach((v) => {
      if (plain(v)) v.style.setProperty("filter", filter, "important"); else v.style.removeProperty("filter");
    });
  };

  const parentOf = (e) => e.parentElement || (e.getRootNode() instanceof ShadowRoot ? e.getRootNode().host : null);
  const knownPlayers = "#movie_player, .html5-video-player, .video-js, .jwplayer, .plyr, .shaka-video-container, .bmpui-ui-uicontainer, [data-testid=videoPlayer]";
  // The box that holds a video together with its buttons, or null.
  const playerOf = (v) => {
    const fits = (e) => e && e !== v && e !== document.body && e !== document.documentElement && e.contains(v);
    if (fits(nx.asked)) return nx.asked;
    const known = v.closest(knownPlayers);
    if (fits(known)) return known;
    const box = v.getBoundingClientRect();
    let best = null;
    for (let e = parentOf(v); fits(e); e = parentOf(e)) {
      const r = e.getBoundingClientRect();
      if (r.width > box.width * 1.1 + 4 || r.height > box.height * 1.25 + 4) break;
      if (r.width >= box.width * 0.9 && r.height >= box.height * 0.9) best = e;
    }
    return best;
  };

  const unmark = () => {
    document.querySelectorAll("[data-nx]").forEach((e) => {
      e.removeAttribute("data-nx");
      e.style.removeProperty("--nx-x");
      e.style.removeProperty("--nx-y");
    });
    filled = null;
  };
  // If something unforeseen still holds the box away from the corner, move it by what is missing.
  const align = (element, measured) => {
    const r = measured.getBoundingClientRect();
    if (Math.abs(r.left) < 1.5 && Math.abs(r.top) < 1.5) return;
    const read = (name) => parseFloat(element.style.getPropertyValue(name)) || 0;
    element.style.setProperty("--nx-x", read("--nx-x") - r.left + "px");
    element.style.setProperty("--nx-y", read("--nx-y") - r.top + "px");
  };
  const fill = () => {
    const v = fillTarget();
    if (!v) { unmark(); return; }
    if (!filled || filled.video !== v || !v.isConnected || !v.hasAttribute("data-nx") || filled.two !== in3D()) {
      // The site's own buttons cannot be drawn once per eye.
      const player = v.tagName === "VIDEO" && !in3D() ? playerOf(v) : null;
      unmark();
      filled = { video: v, player, two: in3D() };
      v.setAttribute("data-nx", player ? "main" : "video");
      let inside = !!player;
      for (let e = parentOf(v); e && e !== document.documentElement; e = parentOf(e)) {
        if (e === player) { e.setAttribute("data-nx", "player"); inside = false; }
        else e.setAttribute("data-nx", inside ? "inner" : "chain");
      }
    }
    if (filled.player) align(filled.player, filled.player);
    align(v, v);
    const c = enhancer && enhancer.video === v ? enhancer.canvas : null;
    if (c) for (const name of ["--nx-x", "--nx-y"]) c.style.setProperty(name, v.style.getPropertyValue(name));
  };

  nx.depth = (text, w, h) => { if (enhancer) enhancer.setDepth(text, w, h); };

  // The middle of the lens has moved over the picture. Often called, so it does nothing else.
  nx.look = (x, y) => {
    if (nx.state.fringe.length !== 20) return;
    nx.state.fringe[3] = x;
    nx.state.fringe[4] = y;
    if (enhancer && enhancer.video.paused) enhancer.draw();
  };

  nx.set = (state) => {
    const was = nx.state.fill && !!filled;
    nx.state = Object.assign({}, none, state);
    if (!document.documentElement || !document.body) return;
    css();
    if (nx.state.fill) {
      document.documentElement.setAttribute("data-nx-fill", "");
      fill();
      if (!was && filled) { shown = filled.player || filled.video; tell(shown); }
    } else {
      const old = shown;
      document.documentElement.removeAttribute("data-nx-fill");
      unmark();
      shown = null;
      nx.asked = null;
      if (old) tell(old);
    }
    update();
    if (nx.state.fill) fill();
  };

  // Remote control: acts on the main video only, following it into its frame, so adverts are left alone.
  const actions = {
    playPause: (v) => { if (v.paused) { const p = v.play(); if (p) p.catch(() => {}); } else v.pause(); },
    skip: (v, n) => { v.currentTime = Math.max(0, v.currentTime + n); },
    mute: (v) => { v.muted = !v.muted; },
    speed: (v, r) => { v.playbackRate = r; },
    float: (v) => {
      const now = v.webkitPresentationMode === "picture-in-picture";
      if (v.webkitSetPresentationMode) v.webkitSetPresentationMode(now ? "inline" : "picture-in-picture");
      else if (v.requestPictureInPicture) v.requestPictureInPicture().catch(() => {});
    }
  };
  const run = (name, value) => {
    const target = fillTarget();
    if (!target) return;
    if (target.tagName === "VIDEO") actions[name](target, value);
    else if (target.contentWindow) target.contentWindow.postMessage({ nxRun: name, value }, "*");
  };
  for (const name of Object.keys(actions)) nx[name] = (value) => run(name, value);

  window.addEventListener("message", (e) => {
    const m = e.data;
    if (!m || typeof m !== "object") return;
    if (e.source === window.parent && window !== window.top && Object.hasOwn(actions, m.nxRun)) {
      if (m.value === undefined || Number.isFinite(m.value)) run(m.nxRun, m.value);
      return;
    }
    if (!m.nxAsk && !m.nxVideo) return;
    const frame = [...document.querySelectorAll("iframe")].find((f) => f.contentWindow === e.source);
    if (!frame) return;
    if (m.nxVideo) { inFrames.set(e.source, { playing: !!m.playing, muted: !!m.muted }); return; }
    nx.asked = frame;
    toParent({ nxAsk: true });
    // The request can arrive after full screen has begun with another video.
    if (nx.state.fill && filled && filled.video !== frame) { unmark(); fill(); update(); }
  });
  // For the bar on the glasses: is a video the point of this page, and is it running?
  nx.main = () => {
    const found = best([...videos(), ...frames()]);
    if (!found || (!locked() && visible(found.e) < innerWidth * innerHeight * 0.12)) return "";
    const known = found.e.tagName === "VIDEO" ? !found.e.paused && !found.e.ended : inFrames.get(found.e.contentWindow).playing;
    return known ? "playing" : "paused";
  };

  // The app corrects the page around a video; the video corrects itself, so the app must know where it is.
  let lastPlace = "", watching = false;
  const place = () => {
    if (window !== window.top) return false;
    const found = nx.state.external && !nx.state.fill && document.body ? best([...videos(), ...frames()]) : null;
    const big = found && visible(found.e) > innerWidth * innerHeight * 0.06;
    const r = big ? found.e.getBoundingClientRect() : null;
    const text = r ? [r.left / innerWidth, r.top / innerHeight, r.width / innerWidth, r.height / innerHeight].map((n) => n.toFixed(4)).join() : "";
    if (text !== lastPlace) { lastPlace = text; post({ kind: "place", at: text }); }
    return !!r;
  };
  const watch = () => {
    if (watching) return;
    watching = true;
    const step = () => { if (place()) requestAnimationFrame(step); else watching = false; };
    requestAnimationFrame(step);
  };

  // The site's own buttons and subtitles lie over the video, where the app takes no picture. Each gets a small
  // filter that moves its red and blue by what its place on the glasses needs.
  const shiftAt = (x, y) => {
    const f = nx.state.fringe, c = nx.state.cells;
    if (f.length !== 20) return null;
    const ox = x - f[3], oy = y - f[4], away = Math.hypot(ox, oy);
    const soft = (t) => { t = Math.min(Math.max(t, 0), 1); return t * t * (3 - 2 * t); };
    let out = f[12];
    for (let i = 0; i < 3; i++) out += (f[13 + i] - f[12 + i]) * soft((away - f[9 + i] + f[16]) / (2 * f[16]));
    out = away > 0.0001 ? out / away : 0;
    // Each square has radial values of its own.
    if (c.length !== 424) return null;
    const part = (at, count, blend) => {
      const place = Math.min(Math.max(at * count - 0.5, 0), count - 1), first = Math.min(Math.floor(place), count - 2);
      return [first, soft((place - first - 0.5) / Math.max(blend, 0.01) + 0.5)]; };
    const [col, r] = part((ox + 1) / 2, 5, f[0]), [line, b] = part((oy / f[8] + 1) / 2, 4, f[0]);
    const value = (n) => { const v = (d) => c[80 + (line * 5 + col + d) * 8 + n];
      return (v(0) * (1 - r) + v(1) * r) * (1 - b) + (v(5) * (1 - r) + v(6) * r) * b; };
    const [red, green, blue, , redTall, greenTall, blueTall] = [0, 1, 2, 3, 4, 5, 6].map(value);
    // And around the middle of each square.
    const wave = (place, square, count) => {
      const from = Math.min(Math.max((place - square) * 2 - 1, -1), 1), way = Math.abs(from);
      return (from < 0 ? -1 : 1) * Math.min(way / 0.85, 1) * ((from < 0 ? square === 0 : square === count - 1) ? 1 : soft((1 - way) / 0.15)); };
    const u = (ox + 1) * 2.5, v = (oy / f[8] + 1) * 2;
    const ux = Math.min(Math.max(Math.floor(u), 0), 4), vy = Math.min(Math.max(Math.floor(v), 0), 3);
    const [cx, cs] = part(u / 5, 5, 0.1), [ry, rs] = part(v / 4, 4, 0.1), wx = wave(u, ux, 5), wy = wave(v, vy, 4);
    const side = (n) => (c[240 + (ry * 5 + ux) * 8 + n] * (1 - rs) + c[240 + (ry * 5 + 5 + ux) * 8 + n] * rs) * wx;
    const up = (n) => (c[244 + (vy * 5 + cx) * 8 + n] * (1 - cs) + c[244 + (vy * 5 + cx + 1) * 8 + n] * cs) * wy;
    const own = [side(2), up(2), side(0), up(0), side(1), up(1)];
    // And the sliders for the whole glasses. The same as nx_sliders in ColorMath.h.
    if (f[19]) {
      const rise = oy / f[8], shares = [1, Math.max(-rise, 0), Math.max(ox, 0), Math.max(rise, 0), Math.max(-ox, 0)];
      for (let n = 0; n < 4; n++) {
        own[n] += shares.reduce((sum, share, i) => sum + c[400 + i * 4 + n] * share, 0) + (n % 2 ? oy : ox) * c[n < 2 ? 420 : 421]; }
    }
    const radial = [ox * out * blue, oy * out * blueTall, ox * out * red, oy * out * redTall, ox * out * green, oy * out * greenTall].map((n, i) => n + own[i]);
    if (!f[7]) return radial;
    const between = (place, first) => {
      const t = Math.min(Math.max((place - first - 0.5) / Math.max(f[5], 0.01) + 0.5, 0), 1); return t * t * (3 - 2 * t); };
    const qx = x - f[3], qy = y - f[4];
    const across = Math.min(Math.max((qx + 1) * 2.5 - 0.5, 0), 4), down = Math.min(Math.max((qy / f[8] + 1) * 2 - 0.5, 0), 3);
    const column = Math.min(Math.floor(across), 3), row = Math.min(Math.floor(down), 2);
    const right = between(across, column), below = between(down, row), near = Math.min(Math.hypot(qx, qy) / Math.max(f[6], 0.001), 1);
    const k = (row * 5 + column) * 4, all = near * near * (3 - 2 * near);
    return [0, 1, 2, 3, 4, 5].map((i) => radial[i] + (i > 3 ? 0 : (c[k + i] * (1 - right) + c[k + 4 + i] * right) * (1 - below)
      + (c[k + 20 + i] * (1 - right) + c[k + 24 + i] * right) * below) * all);
  };
  let filters = null;
  const filterFor = (shift) => {
    const ratio = window.devicePixelRatio || 1, n = shift.map((v) => Math.round(v / ratio * 5) / 5);
    const hide = nx.state.hide;
    if (!hide && n.every((v) => v === 0)) return "";
    const id = "nx-" + hide + "-" + n.map((v) => String(v).replace("-", "m").replace(".", "_")).join("-");
    if (!filters || !filters.isConnected) {
      filters = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      filters.setAttribute("style", "position:absolute;width:0;height:0;pointer-events:none");
      filters.setAttribute("aria-hidden", "true");
      document.body.appendChild(filters);
    }
    if (!filters.querySelector("#" + id)) {
      if (filters.childElementCount > 80) filters.replaceChildren();
      const make = (name, values, parent) => {
        const e = document.createElementNS("http://www.w3.org/2000/svg", name);
        for (const k in values) e.setAttribute(k, values[k]);
        parent.appendChild(e); return e; };
      const filter = make("filter", { id, x: "-20%", y: "-20%", width: "140%", height: "140%", "color-interpolation-filters": "sRGB" }, filters);
      [["r", (hide === 1 ? "0" : "1") + " 0 0 0 0 0 0 0 0 0 0 0 0 0 0", n[2], n[3]], ["g", "0 0 0 0 0 0 1 0 0 0 0 0 0 0 0", n[4], n[5]],
        ["b", "0 0 0 0 0 0 0 0 0 0 0 0 " + (hide === 2 ? "0" : "1") + " 0 0", n[0], n[1]]].forEach(([name, rows, dx, dy]) => {
        make("feColorMatrix", { in: "SourceGraphic", type: "matrix", values: rows + " 0 0 0 1 0", result: name + "0" }, filter);
        make("feOffset", { in: name + "0", dx, dy, result: name }, filter); });
      make("feBlend", { in: "r", in2: "g", mode: "screen", result: "rg" }, filter);
      make("feBlend", { in: "rg", in2: "b", mode: "screen" }, filter);
    }
    return "url(#" + id + ")";
  };
  const small = "button, [role=button], a, svg, img, time, span, [class*=caption], [class*=subtitle], [class*=progress]";
  let coloured = new Set();
  const colourButtons = () => {
    const v = nx.state.external && enhancer && !in3D() ? enhancer.video : null;
    const player = v && (spreads() || nx.state.hide) ? playerOf(v) : null, next = new Set();
    if (player) {
      const box = v.getBoundingClientRect(), unit = 2 * nx.state.lensSpan / Math.max(innerWidth, 1);
      for (const e of player.querySelectorAll(small)) {
        if (next.size >= 60) break;
        if (e.contains(v) || (e.ownerSVGElement && e.ownerSVGElement !== e)) continue;
        let inside = false;
        for (let p = e.parentElement; p && p !== player; p = p.parentElement) if (next.has(p)) { inside = true; break; }
        if (inside) continue;
        const r = e.getBoundingClientRect();
        if (r.width < 4 || r.height < 4 || r.width * r.height > box.width * box.height * 0.12) continue;
        if (r.right < box.left || r.left > box.right || r.bottom < box.top || r.top > box.bottom) continue;
        const shift = shiftAt(nx.state.lensX + (r.left + r.width / 2 - innerWidth / 2) * unit,
          nx.state.lensY + (r.top + r.height / 2 - innerHeight / 2) * unit);
        const url = (shift || nx.state.hide) && filterFor(shift || [0, 0, 0, 0, 0, 0]);
        if (!url) continue;
        next.add(e);
        if (e.nxFilter !== url) { e.nxFilter = url; e.style.setProperty("filter", url, "important"); }
      }
    }
    for (const e of coloured) if (!next.has(e)) { e.nxFilter = ""; e.style.removeProperty("filter"); }
    coloured = next;
  };

  const introduce = () => {
    const found = best([...videos(), ...frames()]);
    if (!found) return;
    const known = found.e.tagName === "VIDEO" ? { playing: !found.e.paused, muted: found.e.muted } : inFrames.get(found.e.contentWindow);
    toParent({ nxVideo: true, playing: !!known.playing, muted: !!known.muted });
  };

  setInterval(() => {
    if (!document.body) return;
    introduce();
    watch();
    colourButtons();
    css();
    if (nx.state.fill) fill();
    update();
  }, 1000);
  for (const name of ["playing", "loadeddata", "seeked", "resize"]) document.addEventListener(name, () => update(), true);
})();
