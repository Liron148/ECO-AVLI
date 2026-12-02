/**
 * ORA 148 — Beyond the Horizon: scroll cinema.
 * Loaded after the page is interactive (see main.js). Everything here is an enhancement:
 * without it the page is complete, readable and converts.
 */
import { createHeroGL, createPoolGL } from './gl.js';

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const mq = (q) => window.matchMedia(q).matches;

const loadScript = (src) => new Promise((res, rej) => {
  const s = document.createElement('script');
  s.src = src; s.async = false; s.onload = res; s.onerror = rej;
  document.head.appendChild(s);
});

function detectTier() {
  try {
    const c = document.createElement('canvas');
    if (!(c.getContext('webgl'))) return 0;
  } catch { return 0; }
  const mem = navigator.deviceMemory || 8, cores = navigator.hardwareConcurrency || 8;
  const save = navigator.connection && navigator.connection.saveData;
  if (save || mem <= 2 || cores <= 2) return 0;
  if (mem <= 4 || cores <= 4) return 1;
  return 2;
}

/* ------------------------------------------------------------------ map */
async function buildMap() {
  const svg = $('[data-map]');
  if (!svg) return;
  try {
    const txt = await (await fetch('assets/img/fx/med-land.svg')).text();
    const d = (txt.match(/ d="([^"]+)"/) || [])[1];
    if (d) {
      const p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      p.setAttribute('d', d);
      $('[data-map-land]', svg).appendChild(p);
    }
  } catch { /* map stays as sea + route */ }
  // living sea: drifting dashed swell lines
  const waves = $('[data-map-waves]', svg);
  for (let i = 0; i < 26; i++) {
    const y = 40 + i * 42, amp = 6 + (i % 4) * 2, len = 70 + (i % 3) * 25;
    let d = `M-60 ${y}`;
    for (let x = -60; x <= 900; x += len) d += ` q ${len / 2} ${i % 2 ? amp : -amp} ${len} 0`;
    const p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    p.setAttribute('d', d);
    waves.appendChild(p);
  }
}

/* ------------------------------------------------- cover mapping helpers */
function coverPoint(box, iw, ih, fx, fy, x, y) {
  const s = Math.max(box.width / iw, box.height / ih);
  const w = iw * s, h = ih * s;
  return [((box.width - w) * fx + x * w) / box.width, ((box.height - h) * fy + y * h) / box.height];
}

/* ------------------------------------------------------------ hotspots */
function initHotspots() {
  const scene = $('.discover__scene');
  if (!scene) return;
  const img = $('.discover__img', scene);
  const spots = $$('.hotspot', scene);
  const place = () => {
    const box = scene.getBoundingClientRect();
    const fx = parseFloat(getComputedStyle(img).objectPosition) / 100 || 0.25;
    spots.forEach((li) => {
      const x = parseFloat(li.style.getPropertyValue('--x')) / 100, y = parseFloat(li.style.getPropertyValue('--y')) / 100;
      const [px, py] = coverPoint(box, 1400, 718, fx, 0.5, x, y);
      li.style.setProperty('--px', `${px * 100}%`); li.style.setProperty('--py', `${py * 100}%`);
      li.hidden = px < 0.05 || px > 0.95;
    });
  };
  place();
  new ResizeObserver(place).observe(scene);

  const close = (except) => spots.forEach((li) => {
    const b = $('.hotspot__btn', li), c = $('.hotspot__card', li);
    if (li === except) return;
    b.setAttribute('aria-expanded', 'false'); c.hidden = true;
  });
  spots.forEach((li) => {
    const b = $('.hotspot__btn', li), c = $('.hotspot__card', li);
    b.addEventListener('click', (e) => {
      e.stopPropagation();
      const open = b.getAttribute('aria-expanded') !== 'true';
      close(li);
      b.setAttribute('aria-expanded', String(open)); c.hidden = !open;
      if (open) window.dataLayer && window.dataLayer.push({ event: 'hotspot_open', hotspot: c.id });
    });
  });
  document.addEventListener('click', (e) => { if (!scene.contains(e.target)) close(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') close(); });
}

/* ------------------------------------------------------ sizes ↔ tabs */
function initSizes() {
  const map = { 'tab-studio': 'studio', 'tab-1br': '1br', 'tab-2br': '2br' };
  const sync = () => {
    const sel = $('[role="tab"][aria-selected="true"]');
    const key = sel ? map[sel.id] : null;
    $$('[data-size]').forEach((el) => el.classList.toggle('is-active', el.dataset.size === key));
  };
  $$('[role="tab"]').forEach((t) => new MutationObserver(sync).observe(t, { attributes: true, attributeFilter: ['aria-selected'] }));
  sync();
}

/* ------------------------------------------------------------ plan lens */
function initLens() {
  if (!mq('(hover: hover) and (pointer: fine)')) return;
  $$('.unit__plan:not(.unit__plan--empty):not(.unit__plan--photo)').forEach((fig) => {
    const img = $('img', fig);
    if (!img) return;
    const lens = document.createElement('span');
    lens.className = 'lens'; lens.setAttribute('aria-hidden', 'true');
    fig.appendChild(lens);
    const hi = (img.currentSrc || img.src).replace(/-560\.(avif|webp|jpg)$/, '-1000.$1');
    const Z = 2.4;
    const move = (e) => {
      const r = img.getBoundingClientRect(), fr = fig.getBoundingClientRect();
      const x = e.clientX - r.left, y = e.clientY - r.top;
      if (x < 0 || y < 0 || x > r.width || y > r.height) { lens.classList.remove('is-on'); return; }
      lens.style.backgroundImage = `url("${hi}")`;
      lens.style.backgroundSize = `${r.width * Z}px ${r.height * Z}px`;
      lens.style.backgroundPosition = `${-x * Z + 80}px ${-y * Z + 80}px`;
      lens.style.left = `${e.clientX - fr.left}px`; lens.style.top = `${e.clientY - fr.top}px`;
      lens.classList.add('is-on');
    };
    fig.addEventListener('pointermove', move);
    fig.addEventListener('pointerleave', () => lens.classList.remove('is-on'));
  });
}

/* ================================================================== init */
export async function init({ reduced }) {
  const tier = detectTier();
  const fine = mq('(hover: hover) and (pointer: fine)');
  const mobile = mq('(max-width: 767px)');

  initHotspots();
  initSizes();
  initLens();
  await buildMap();

  // living water works with reduced motion off only (it is motion)
  if (!reduced && tier > 0) {
    const canvas = $('[data-pool-gl]'), img = $('[data-pool-img]');
    if (canvas && img) {
      const fx = parseFloat(getComputedStyle(img).objectPosition) / 100 || 0.25;
      createPoolGL(canvas, img, { focus: [fx, 0.5] }).then((pool) => {
        const scene = $('.discover__scene');
        scene.addEventListener('pointerdown', (e) => {
          if (e.target.closest('.hotspot')) return;
          const r = scene.getBoundingClientRect();
          pool.ripple((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height);
        });
      }).catch(() => {});
    }
  }

  if (reduced) {
    document.documentElement.classList.add('fx-static');
    $('[data-night]')?.classList.add('is-lit');
    return;
  }

  await loadScript('assets/vendor/gsap.min.js');
  await loadScript('assets/vendor/ScrollTrigger.min.js');
  const { gsap, ScrollTrigger } = window;
  gsap.registerPlugin(ScrollTrigger);
  ScrollTrigger.config({ ignoreMobileResize: true });

  if (fine) {
    try {
      await loadScript('assets/vendor/lenis.min.js');
      const lenis = new window.Lenis({ lerp: 0.11, wheelMultiplier: 0.95, anchors: { offset: -80 } });
      window.__lenis = lenis; // test hook: deterministic scroll positions
      lenis.on('scroll', ScrollTrigger.update);
      gsap.ticker.add((t) => lenis.raf(t * 1000));
      gsap.ticker.lagSmoothing(0);
    } catch { /* native scroll */ }
  }

  document.documentElement.classList.add('fx-on');
  const header = $('[data-header]');

  /* ---------------------------------------------------------- 1. HERO */
  const hero = $('[data-hero]');
  const stage = $('.hero__stage', hero);
  const content = $('[data-hero-content]', hero);
  const beat = $('[data-hero-beat]', hero);
  const beatLines = $$('span', beat).filter((s) => s.parentElement === beat);
  const poster = $('.hero__media img', hero);
  let heroGL = null;
  if (tier > 0) {
    try { heroGL = await createHeroGL($('[data-hero-gl]', hero), poster, { tier }); } catch (e) { heroGL = null; }
  }
  if (!heroGL) {
    // fallback: crossfade to the pre-rendered night frame
    const n = document.createElement('img');
    n.className = 'hero__nightimg'; n.alt = ''; n.setAttribute('aria-hidden', 'true'); n.decoding = 'async';
    n.src = mobile ? 'assets/img/hero-night-m-900.webp' : 'assets/img/hero-night-1600.webp';
    Object.assign(n.style, { position: 'absolute', inset: '0', width: '100%', height: '100%', objectFit: 'cover', objectPosition: '50% 62%', zIndex: '-2', opacity: '0' });
    stage.insertBefore(n, $('.hero__shade', stage));
  }

  gsap.set(beat, { opacity: 1 });
  gsap.set(beatLines, { yPercent: 60, opacity: 0, filter: 'blur(8px)' });
  const heroTl = gsap.timeline({
    defaults: { ease: 'none' },
    scrollTrigger: {
      trigger: hero, start: 'top top', end: () => `+=${window.innerHeight * (mobile ? 1.1 : 1.35)}`,
      pin: stage, scrub: 0.7, anticipatePin: 1,
      onUpdate: (self) => heroGL && heroGL.setProgress(self.progress),
      onToggle: (self) => header && header.classList.toggle('is-cinema', self.isActive)
    }
  });
  heroTl
    .to(content, { yPercent: -18, opacity: 0, filter: 'blur(6px)', ease: 'power2.in', duration: 0.32 }, 0.02)
    .to(beatLines, { yPercent: 0, opacity: 1, filter: 'blur(0px)', stagger: 0.09, duration: 0.22, ease: 'power3.out' }, 0.5)
    .to({}, { duration: 0.2 });
  if (!heroGL) {
    heroTl.to(poster, { scale: 1.12, ease: 'none', duration: 1 }, 0)
      .to('.hero__nightimg', { opacity: 1, scale: 1.12, duration: 0.7 }, 0.15);
  }
  // pointer / touch light
  if (heroGL) {
    const move = (e) => {
      const r = stage.getBoundingClientRect();
      heroGL.setPointer((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height, true);
    };
    stage.addEventListener('pointermove', move, { passive: true });
    stage.addEventListener('pointerdown', move, { passive: true });
    stage.addEventListener('pointerleave', () => heroGL.setPointer(0.5, 0.45, false));
    stage.addEventListener('pointerup', (e) => { if (e.pointerType !== 'mouse') setTimeout(() => heroGL.setPointer(0.5, 0.45, false), 900); });
  }

  /* --------------------------------------------- header horizon (sun) */
  ScrollTrigger.create({
    start: 0, end: 'max',
    onUpdate: (self) => {
      const p = self.progress;
      header.style.setProperty('--p', p.toFixed(4));
      header.style.setProperty('--set', Math.max(0, (p - 0.94) / 0.06).toFixed(3));
    }
  });

  /* ------------------------------------------------------ 2. CROSSING */
  const crossing = $('[data-crossing]');
  if (crossing) {
    const svg = $('[data-map]', crossing);
    const route = $('[data-map-route]', svg);
    const plane = $('[data-map-plane]', svg);
    const L = route.getTotalLength();
    route.style.strokeDasharray = `${L}`;
    route.style.strokeDashoffset = `${L}`;
    const flight = { t: 0 };
    const placePlane = () => {
      const a = route.getPointAtLength(flight.t * L), b = route.getPointAtLength(Math.min(L, flight.t * L + 2));
      const ang = Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI + 90;
      plane.setAttribute('transform', `translate(${a.x} ${a.y}) rotate(${ang}) scale(1.6)`);
      route.style.strokeDashoffset = `${L * (1 - flight.t)}`;
    };
    placePlane();
    // Camera framing: fit a target box into the free part of the screen (text covers
    // the right side on desktop, the top on mobile) and return a viewBox string.
    const stageEl = $('.crossing__stage', crossing);
    const fit = ([x0, y0, x1, y1], zoomed) => {
      const W = stageEl.clientWidth, H = stageEl.clientHeight, A = W / H;
      const wide = W >= 900;
      const pr = wide ? (zoomed ? 0.42 : 0.4) : 0;           // right side reserved for copy (RTL)
      const pt = wide ? 0.08 : (zoomed ? 0.22 : 0.3);        // top reserved for header / copy
      const pb = wide ? 0.06 : 0.12;                          // bottom: sticky bar on mobile
      const bw = x1 - x0, bh = y1 - y0;
      const vw = Math.max(bw / (1 - pr), (bh * A) / (1 - pt - pb));
      const vh = vw / A;
      const x = x0 - (vw * (1 - pr) - bw) / 2;
      const y = y0 - vh * pt - (vh * (1 - pt - pb) - bh) / 2;
      return `${x.toFixed(1)} ${y.toFixed(1)} ${vw.toFixed(1)} ${vh.toFixed(1)}`;
    };
    const FULL = [40, 150, 720, 1010];                        // Paphos to Tel Aviv
    const ZOOM = [300, 205, 400, 285];                        // Larnaca bay, Oroklini
    svg.setAttribute('preserveAspectRatio', 'xMidYMid meet');
    svg.setAttribute('viewBox', fit(FULL, false));
    const tl = gsap.timeline({
      defaults: { ease: 'none' },
      scrollTrigger: {
        trigger: crossing, start: 'top top', end: () => `+=${window.innerHeight * (mobile ? 1.4 : 1.7)}`,
        pin: stageEl, scrub: 0.8, invalidateOnRefresh: true,
        onUpdate: (self) => crossing.classList.toggle('is-flying', !mq('(min-width: 900px)') && self.progress > 0.12)
      }
    });
    tl.fromTo($$('.crossing__copy > *', crossing), { y: 40, opacity: 0 }, { y: 0, opacity: 1, stagger: 0.04, duration: 0.14, ease: 'power3.out' }, 0)
      .fromTo(svg, { attr: { viewBox: () => fit(FULL, false) } }, { attr: { viewBox: () => fit([200, 150, 720, 1010], false) }, duration: 0.5, ease: 'sine.inOut' }, 0.08)
      .to(flight, { t: 1, duration: 0.45, ease: 'power1.inOut', onUpdate: placePlane }, 0.1)
      .to(svg, { attr: { viewBox: () => fit(ZOOM, true) }, duration: 0.32, ease: 'power2.inOut' }, 0.58)
      .to([$('.map__pts', svg), plane], { opacity: 0, duration: 0.12 }, 0.62)
      .to(route, { opacity: 0.35, duration: 0.12 }, 0.62)
      .to($('[data-map-zoom]', svg), { opacity: 1, duration: 0.12 }, 0.84);
  }

  /* ------------------------------------- header glass follows the chapter */
  $$('[data-crossing], #why-cyprus, #fit, [data-film], #contact, .facts').forEach((sec) => {
    ScrollTrigger.create({ trigger: sec, start: 'top 64px', end: 'bottom 64px', onToggle: (self) => header.classList.toggle('is-dark', self.isActive) });
  });

  /* -------------------------------------------------- 3. SPACES FILM */
  const film = $('[data-film]');
  if (film) {
    document.documentElement.classList.add('fx-film');
    const shots = $$('.film__shot', film);
    // Safari never lazy-loads an image hidden behind a closed clip-path: load these eagerly.
    shots.forEach((s) => { const im = $('img', s); if (im) im.loading = 'eager'; });
    gsap.set(shots.slice(1), { clipPath: 'inset(0% 0% 0% 100%)' });
    // explicit filter start: WebKit interpolates from "none" as if it were black
    gsap.set(shots.map((s) => $('img', s)), { scale: 1.16, filter: 'brightness(1)' });
    gsap.set(shots.slice(1).map((s) => $('figcaption', s)), { opacity: 0, y: 30 });
    const tl = gsap.timeline({
      defaults: { ease: 'none' },
      scrollTrigger: { trigger: film, start: 'top top', end: () => `+=${window.innerHeight * (shots.length - 0.4)}`, pin: $('.film__stage', film), scrub: 0.8 }
    });
    tl.to($('img', shots[0]), { scale: 1, duration: 0.6 }, 0);
    shots.slice(1).forEach((shot, i) => {
      const at = 0.5 + i;
      const prev = shots[i];
      tl.to(shot, { clipPath: 'inset(0% 0% 0% 0%)', duration: 0.7, ease: 'power2.inOut' }, at)
        .to($('img', shot), { scale: 1, duration: 1.1 }, at)
        .to($('img', prev), { scale: 1.06, filter: 'brightness(.55)', duration: 0.7, ease: 'power2.inOut' }, at)
        .to($('figcaption', prev), { opacity: 0, y: -20, duration: 0.25 }, at)
        .to($('figcaption', shot), { opacity: 1, y: 0, duration: 0.3, ease: 'power3.out' }, at + 0.45);
    });
  }

  /* --------------------------------------------- kinetic typography */
  $$('.section-title, .crossing__title, .cta__title, .finance__title').forEach((el) => {
    if (el.dataset.kt) return;
    el.dataset.kt = '1';
    el.innerHTML = el.innerHTML.split(/<br\s*\/?>/i).map((l) => `<span class="kt-line"><span>${l.trim()}</span></span>`).join('');
    const lines = $$('.kt-line > span', el);
    gsap.from(lines, { yPercent: 115, duration: 1.1, ease: 'power4.out', stagger: 0.1, scrollTrigger: { trigger: el, start: 'top 88%', once: true } });
  });

  /* ------------------------------------------------------- 4. FINALE */
  const night = $('[data-night]');
  if (night) {
    ScrollTrigger.create({ trigger: night, start: 'top 55%', once: true, onEnter: () => night.classList.add('is-lit') });
    gsap.fromTo($('.night__frame', night), { yPercent: -6, scale: 1.08 }, { yPercent: 4, scale: 1, ease: 'none', scrollTrigger: { trigger: '#contact', start: 'top bottom', end: 'bottom top', scrub: true } });
  }

  /* ------------------------------------------- magnetic primary CTAs */
  if (fine) {
    $$('.btn--gold, .btn--navy').forEach((btn) => {
      const xTo = gsap.quickTo(btn, 'x', { duration: 0.5, ease: 'power3.out' });
      const yTo = gsap.quickTo(btn, 'y', { duration: 0.5, ease: 'power3.out' });
      btn.addEventListener('pointermove', (e) => {
        const r = btn.getBoundingClientRect();
        xTo((e.clientX - (r.left + r.width / 2)) * 0.22); yTo((e.clientY - (r.top + r.height / 2)) * 0.32);
      });
      btn.addEventListener('pointerleave', () => { xTo(0); yTo(0); });
    });
  }

  // images that load later can change heights → recompute pins
  window.addEventListener('load', () => ScrollTrigger.refresh());
  document.fonts && document.fonts.ready.then(() => ScrollTrigger.refresh());
  ScrollTrigger.refresh();
}
