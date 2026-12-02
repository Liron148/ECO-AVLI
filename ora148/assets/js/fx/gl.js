/**
 * Minimal WebGL layer for ORA 148 — no library.
 * Two programs share one tiny runtime:
 *   createHeroGL  – 2.5D depth camera + golden-hour→night relight of the hero render
 *   createPoolGL  – living water on the pool render (ripples, glints, touch rings)
 * Both render only while on screen and pause when the tab is hidden.
 */

const VERT = `attribute vec2 p; void main(){ gl_Position = vec4(p, 0.0, 1.0); }`;

// Shared helpers: screen uv (top-left origin) -> image uv with CSS object-fit: cover semantics.
const COMMON = `
precision highp float;
uniform vec2 uRes; uniform float uImgAR; uniform vec2 uFocus; uniform float uT;
vec2 screenUv(){ return vec2(gl_FragCoord.x / uRes.x, 1.0 - gl_FragCoord.y / uRes.y); }
vec2 cover(vec2 uv){
  float sAR = uRes.x / uRes.y;
  vec2 win = sAR > uImgAR ? vec2(1.0, uImgAR / sAR) : vec2(sAR / uImgAR, 1.0);
  return uv * win + (1.0 - win) * uFocus;
}
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
`;

const HERO_FRAG = COMMON + `
uniform sampler2D uImg, uMap;
uniform float uP, uDolly, uTier;
uniform vec2 uPtr; uniform float uPtrOn;

void main(){
  vec2 uv = screenUv();
  float t = smoothstep(0.12, 0.82, uP);            // night amount
  // --- 2.5D camera: dolly-in where nearer layers scale more, plus pointer parallax
  vec2 F = vec2(0.5, 0.56);
  float zoom = 1.0 + 0.085 * uDolly;
  vec2 base = F + (uv - F) / zoom;
  float d = texture2D(uMap, cover(base)).r;         // depth: 1 = near
  vec2 par = (uPtr - 0.5) * 0.011 * uPtrOn + vec2(0.0, 0.01) * uDolly;
  vec2 suv = F + (uv - F) / (zoom * (1.0 + 0.035 * uDolly * (d - 0.4))) - par * (d - 0.4);
  vec2 iuv = clamp(cover(suv), 0.001, 0.999);

  vec3 c = texture2D(uImg, iuv).rgb;
  vec4 m = texture2D(uMap, iuv);
  float L = m.g, sky = m.a, y = iuv.y;

  // --- night grade (same math as the pre-rendered night image)
  vec3 night = c * vec3(0.30, 0.36, 0.56);
  vec3 skyc = mix(vec3(0.03, 0.05, 0.13), vec3(0.28, 0.17, 0.26), clamp(y / 0.42, 0.0, 1.0)) + c * 0.18 * vec3(0.6, 0.7, 1.0);
  night = mix(night, skyc, sky);
  vec3 lit = c * (1.0 + 1.35 * L) + vec3(1.0, 0.72, 0.42) * L * 0.55;
  float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
  float inter = clamp((c.r - c.b - 0.05) * 5.0, 0.0, 1.0) * clamp((lum - 0.22) * 3.5, 0.0, 1.0) * (1.0 - sky) * step(0.36, y) * step(y, 0.64);
  float k = clamp(max(L * 1.7, inter * 0.8), 0.0, 1.0);
  vec3 nightC = mix(night, max(lit, c * 1.12), k) + vec3(0.62, 0.40, 0.18) * L * 0.32;
  nightC = nightC / (1.0 + max(nightC - 0.85, 0.0));   // soft shoulder: no clipped highlights
  // golden swell on the way down, then night
  vec3 golden = c * mix(vec3(1.0), vec3(1.07, 0.98, 0.88), sin(clamp(uP * 2.2, 0.0, 3.1416)) * 0.6);
  vec3 col = mix(golden, nightC, t);

  // --- light strips breathe very slightly once lit (alive, not blinking)
  col += vec3(1.0, 0.75, 0.45) * L * t * (0.06 + 0.04 * sin(uT * 1.3 + y * 40.0));

  // --- stars appear in the night sky
  if (uTier > 0.5) {
    vec2 sp = iuv * vec2(uImgAR, 1.0) * 160.0;
    vec2 cell = floor(sp); vec2 f = fract(sp) - 0.5;
    float h = hash(cell);
    float star = step(0.985, h) * smoothstep(0.08, 0.0, length(f)) * (0.6 + 0.4 * sin(uT * (1.0 + h * 3.0) + h * 20.0));
    col += vec3(1.0, 0.95, 0.85) * star * sky * smoothstep(0.45, 1.0, t) * (1.0 - smoothstep(0.25, 0.4, y));
  }

  // --- atmospheric light motes drifting up in the warm air
  if (uTier > 0.5) {
    vec2 q = vec2(uv.x * uRes.x / uRes.y, uv.y) * 9.0 + vec2(0.0, uT * 0.12);
    vec2 cid = floor(q); vec2 fq = fract(q);
    float h = hash(cid);
    vec2 pos = vec2(0.3 + 0.4 * hash(cid + 7.0), fract(h + uT * 0.03));
    float mote = smoothstep(0.05, 0.0, length(fq - pos)) * step(0.72, h);
    col += vec3(1.0, 0.82, 0.55) * mote * (0.15 + 0.55 * t) * (1.0 - sky * 0.6);
  }

  // --- interactive warm light following the pointer / finger
  vec2 pd = (uv - uPtr) * vec2(uRes.x / uRes.y, 1.0);
  float pl = exp(-dot(pd, pd) * 14.0) * uPtrOn;
  col += vec3(1.0, 0.78, 0.5) * pl * (1.0 - sky) * (0.10 + 0.22 * t) * (0.4 + lum);

  // --- lens: cinematic vignette deepens with night, fine grain
  vec2 v = uv - 0.5;
  col *= 1.0 - (0.18 + 0.32 * t) * dot(v, v) * 2.0;
  col += (hash(uv * uRes + uT) - 0.5) * 0.018;
  gl_FragColor = vec4(col, 1.0);
}`;

const POOL_FRAG = COMMON + `
uniform sampler2D uImg, uMap;
uniform vec3 uRip;   // xy = ripple origin (screen uv), z = start time (−1 = none)
uniform float uP;    // scroll presence 0..1
void main(){
  vec2 uv = screenUv();
  vec2 iuv = cover(uv);
  float w = texture2D(uMap, iuv).r;
  // layered swell: two directions, slow, like a light evening breeze
  vec2 off = vec2(sin(iuv.y * 140.0 + uT * 1.7) + 0.6 * sin(iuv.x * 90.0 - uT * 1.2),
                  cos(iuv.y * 110.0 - uT * 1.4) + 0.5 * cos(iuv.x * 60.0 + uT * 0.9)) * 0.0016;
  float ring = 0.0;
  if (uRip.z >= 0.0) {
    float age = uT - uRip.z;
    vec2 rd = (uv - uRip.xy) * vec2(uRes.x / uRes.y, 1.0);
    float dist = length(rd);
    ring = sin(dist * 140.0 - age * 9.0) * exp(-dist * 9.0) * exp(-age * 1.1) * smoothstep(0.0, 0.25, age * 0.6 - dist + 0.25);
    off += normalize(rd + 1e-4) * ring * 0.006;
  }
  vec3 c = texture2D(uImg, clamp(iuv + off * w, 0.001, 0.999)).rgb;
  // sun glints dancing on the surface
  float g = pow(max(0.0, sin(iuv.x * 520.0 + uT * 2.3 + sin(iuv.y * 80.0)) * sin(iuv.y * 380.0 - uT * 1.7)), 22.0);
  float bright = smoothstep(0.45, 0.9, dot(c, vec3(0.33)));
  c += vec3(1.0, 0.86, 0.66) * g * w * (0.35 + 0.9 * bright) * uP;
  c += vec3(1.0, 0.9, 0.75) * abs(ring) * w * 0.18;
  gl_FragColor = vec4(c, 1.0);
}`;

function compile(gl, type, src) {
  const s = gl.createShader(type);
  gl.shaderSource(s, src); gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || 'shader');
  return s;
}

function texture(gl, unit, source) {
  const tex = gl.createTexture();
  gl.activeTexture(gl.TEXTURE0 + unit);
  gl.bindTexture(gl.TEXTURE_2D, tex);
  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, source);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  return tex;
}

function loadImage(src) {
  return new Promise((res, rej) => {
    const im = new Image();
    im.decoding = 'async';
    im.onload = () => res(im); im.onerror = rej;
    im.src = src;
  });
}

/** Generic runner: compiles a program, keeps canvas sized, renders while visible. */
function runner(canvas, frag, { maxPixels, dprCap, uniforms, onFrame }) {
  const gl = canvas.getContext('webgl', { antialias: false, alpha: false, depth: false, stencil: false, premultipliedAlpha: false, powerPreference: 'high-performance' });
  if (!gl) throw new Error('no webgl');
  const prog = gl.createProgram();
  gl.attachShader(prog, compile(gl, gl.VERTEX_SHADER, VERT));
  gl.attachShader(prog, compile(gl, gl.FRAGMENT_SHADER, frag));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(prog) || 'link');
  gl.useProgram(prog);
  const buf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(prog, 'p');
  gl.enableVertexAttribArray(loc);
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

  const U = {};
  const u = (name) => (U[name] ??= gl.getUniformLocation(prog, name));
  const set = (name, v) => {
    const l = u(name); if (!l) return;
    if (typeof v === 'number') gl.uniform1f(l, v);
    else if (v.length === 2) gl.uniform2f(l, v[0], v[1]);
    else if (v.length === 3) gl.uniform3f(l, v[0], v[1], v[2]);
  };

  let visible = false, raf = 0, lost = false;
  const t0 = performance.now();
  const resize = () => {
    const r = canvas.getBoundingClientRect();
    const want = Math.min(window.devicePixelRatio || 1, dprCap);
    const dpr = Math.min(want, Math.sqrt(maxPixels / Math.max(1, r.width * r.height)));
    const w = Math.max(2, Math.round(r.width * dpr)), h = Math.max(2, Math.round(r.height * dpr));
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
    gl.viewport(0, 0, w, h);
    set('uRes', [w, h]);
  };
  const frame = () => {
    raf = 0;
    if (!visible || lost || document.hidden) return;
    set('uT', (performance.now() - t0) / 1000);
    onFrame && onFrame(set);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    raf = requestAnimationFrame(frame);
  };
  const kick = () => { if (!raf && visible && !lost) raf = requestAnimationFrame(frame); };

  Object.entries(uniforms || {}).forEach(([k, v]) => {
    if (k === 'uImg' || k === 'uMap') gl.uniform1i(u(k), k === 'uImg' ? 0 : 1);
    else set(k, v);
  });
  resize();
  const ro = new ResizeObserver(resize); ro.observe(canvas);
  const io = new IntersectionObserver(([e]) => { visible = e.isIntersecting; kick(); }, { rootMargin: '100px' });
  io.observe(canvas);
  document.addEventListener('visibilitychange', kick);
  canvas.addEventListener('webglcontextlost', (e) => { e.preventDefault(); lost = true; canvas.classList.remove('is-live'); });

  return { gl, set, kick, texture: (unit, src) => texture(gl, unit, src) };
}

const lowEnd = () => (navigator.deviceMemory || 8) <= 4 || (navigator.hardwareConcurrency || 8) <= 4;

/** Hero: returns { setProgress(p), setPointer(x, y, on) } */
export async function createHeroGL(canvas, posterImg, { tier = 2 } = {}) {
  await (posterImg.decode ? posterImg.decode().catch(() => {}) : Promise.resolve());
  const mobileCrop = /-m-\d+/.test(posterImg.currentSrc || posterImg.src);
  const maps = await loadImage(`assets/img/fx/hero-maps${mobileCrop ? '-m' : ''}.webp`);
  const state = { p: 0, dolly: 0, ptr: [0.5, 0.45], ptrOn: 0, ptrTarget: 0 };
  const r = runner(canvas, HERO_FRAG, {
    maxPixels: tier > 1 ? 2.4e6 : 1.1e6,
    dprCap: tier > 1 ? (lowEnd() ? 1.25 : 2) : 1,
    uniforms: {
      uImg: 0, uMap: 1, uImgAR: posterImg.naturalWidth / posterImg.naturalHeight,
      uFocus: [0.5, 0.62], uTier: tier > 1 ? 1 : 0
    },
    onFrame(set) {
      state.ptrOn += (state.ptrTarget - state.ptrOn) * 0.06;
      set('uP', state.p); set('uDolly', state.dolly); set('uPtr', state.ptr); set('uPtrOn', state.ptrOn);
    }
  });
  r.texture(0, posterImg);
  r.texture(1, maps);
  canvas.classList.add('is-live');
  r.kick();
  return {
    setProgress(p) { state.p = p; state.dolly = Math.min(1, p * 1.15); r.kick(); },
    setPointer(x, y, on) { state.ptr = [x, y]; state.ptrTarget = on ? 1 : 0; r.kick(); }
  };
}

/** Pool: returns { ripple(x, y), setPresence(p) } */
export async function createPoolGL(canvas, img, { focus = [0.25, 0.5] } = {}) {
  if (!img.complete || !img.naturalWidth) await new Promise((res) => img.addEventListener('load', res, { once: true }));
  await (img.decode ? img.decode().catch(() => {}) : Promise.resolve());
  const maps = await loadImage('assets/img/fx/pool-maps.webp');
  let rip = [0, 0, -1], presence = 1, now = 0;
  const t0 = performance.now();
  const r = runner(canvas, POOL_FRAG, {
    maxPixels: 1.4e6, dprCap: lowEnd() ? 1.25 : 1.75,
    uniforms: { uImg: 0, uMap: 1, uImgAR: img.naturalWidth / img.naturalHeight, uFocus: focus },
    onFrame(set) { now = (performance.now() - t0) / 1000; set('uRip', rip); set('uP', presence); }
  });
  r.texture(0, img);
  r.texture(1, maps);
  canvas.classList.add('is-live');
  r.kick();
  return {
    ripple(x, y) { rip = [x, y, (performance.now() - t0) / 1000]; r.kick(); },
    setPresence(p) { presence = p; }
  };
}
