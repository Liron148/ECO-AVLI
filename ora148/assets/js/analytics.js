/**
 * Analytics layer.
 * - Every interaction is pushed to window.dataLayer (harmless when no tag manager is loaded).
 * - Third-party tools load only if an ID is configured AND the visitor accepted the consent banner.
 * - UTM / click-id params are captured on landing and attached to leads.
 */
import { CONFIG } from './config.js';

const CONSENT_KEY = 'ora148_consent';
const ATTR_KEY = 'ora148_attribution';
const ATTR_PARAMS = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content', 'gclid', 'fbclid', 'wbraid', 'gbraid'];

window.dataLayer = window.dataLayer || [];

const store = {
  get(storage, key) { try { return window[storage].getItem(key); } catch { return null; } },
  set(storage, key, value) { try { window[storage].setItem(key, value); } catch { /* storage unavailable */ } }
};

const hasAnyTracking = () => Object.entries(CONFIG.tracking).some(([k, v]) => k !== 'googleAdsLeadLabel' && v);

/** Push an event to dataLayer and to any loaded tool. */
export function track(event, params = {}) {
  window.dataLayer.push({ event, ...params });
  if (typeof window.gtag === 'function') window.gtag('event', event, params);
  if (typeof window.fbq === 'function') {
    if (event === 'generate_lead') window.fbq('track', 'Lead', params);
    else window.fbq('trackCustom', event, params);
  }
  if (event === 'generate_lead' && typeof window.gtag === 'function' && CONFIG.tracking.googleAdsId && CONFIG.tracking.googleAdsLeadLabel) {
    window.gtag('event', 'conversion', { send_to: `${CONFIG.tracking.googleAdsId}/${CONFIG.tracking.googleAdsLeadLabel}` });
  }
}

/** First-touch attribution, kept for the session. */
export function captureAttribution() {
  const existing = store.get('sessionStorage', ATTR_KEY);
  if (existing) return;
  const params = new URLSearchParams(window.location.search);
  const data = {};
  ATTR_PARAMS.forEach((p) => { const v = params.get(p); if (v) data[p] = v.slice(0, 200); });
  data.landing_page = window.location.pathname + window.location.search;
  data.referrer = document.referrer ? document.referrer.slice(0, 300) : '';
  store.set('sessionStorage', ATTR_KEY, JSON.stringify(data));
}
export function getAttribution() {
  try { return JSON.parse(store.get('sessionStorage', ATTR_KEY) || '{}'); } catch { return {}; }
}

function loadScript(src) {
  const s = document.createElement('script');
  s.async = true; s.src = src;
  document.head.appendChild(s);
}

function loadTools() {
  const { gtmId, ga4Id, metaPixelId, googleAdsId } = CONFIG.tracking;
  if (gtmId) {
    window.dataLayer.push({ 'gtm.start': Date.now(), event: 'gtm.js' });
    loadScript(`https://www.googletagmanager.com/gtm.js?id=${encodeURIComponent(gtmId)}`);
  }
  if (ga4Id || googleAdsId) {
    loadScript(`https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(ga4Id || googleAdsId)}`);
    window.gtag = function gtag() { window.dataLayer.push(arguments); };
    window.gtag('js', new Date());
    if (ga4Id) window.gtag('config', ga4Id);
    if (googleAdsId) window.gtag('config', googleAdsId);
  }
  if (metaPixelId) {
    /* Meta Pixel base code */
    !function (f, b, e, v, n, t, s) { if (f.fbq) return; n = f.fbq = function () { n.callMethod ? n.callMethod.apply(n, arguments) : n.queue.push(arguments); }; if (!f._fbq) f._fbq = n; n.push = n; n.loaded = !0; n.version = '2.0'; n.queue = []; t = b.createElement(e); t.async = !0; t.src = v; s = b.getElementsByTagName(e)[0]; s.parentNode.insertBefore(t, s); }(window, document, 'script', 'https://connect.facebook.net/en_US/fbevents.js');
    window.fbq('init', metaPixelId);
    window.fbq('track', 'PageView');
  }
}

function renderConsent() {
  const box = document.createElement('div');
  box.className = 'consent';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-live', 'polite');
  box.setAttribute('aria-label', 'הסכמה לשימוש בעוגיות');
  box.innerHTML = `
    <p>אנחנו משתמשים בעוגיות למדידה ולשיפור הפרסום. אפשר לאשר או לסרב – האתר יעבוד בכל מקרה. <a class="text-link" href="privacy.html">מדיניות פרטיות</a></p>
    <div class="consent__actions">
      <button type="button" class="btn btn--navy btn--sm" data-consent="granted">אישור</button>
      <button type="button" class="btn btn--sm consent__reject" data-consent="denied">סירוב</button>
    </div>`;
  box.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-consent]');
    if (!btn) return;
    store.set('localStorage', CONSENT_KEY, btn.dataset.consent);
    box.remove();
    if (btn.dataset.consent === 'granted') loadTools();
  });
  document.body.appendChild(box);
}

function initScrollDepth() {
  const marks = [25, 50, 75, 100];
  const fired = new Set();
  let ticking = false;
  const check = () => {
    ticking = false;
    const h = document.documentElement;
    const pct = ((h.scrollTop + window.innerHeight) / h.scrollHeight) * 100;
    marks.forEach((m) => { if (pct >= m - 1 && !fired.has(m)) { fired.add(m); track('scroll_depth', { percent: m }); } });
  };
  window.addEventListener('scroll', () => { if (!ticking) { ticking = true; requestAnimationFrame(check); } }, { passive: true });
}

function initClickTracking() {
  document.addEventListener('click', (e) => {
    const el = e.target.closest('[data-track]');
    if (!el) return;
    track(el.dataset.track, { cta: el.dataset.cta || '', text: (el.textContent || '').trim().slice(0, 60) });
  });
}

export function initAnalytics() {
  captureAttribution();
  initClickTracking();
  initScrollDepth();

  if (!hasAnyTracking()) return;
  const consent = store.get('localStorage', CONSENT_KEY);
  if (consent === 'granted') loadTools();
  else if (consent !== 'denied') renderConsent();

  const reopen = document.querySelector('[data-consent-open]');
  if (reopen) {
    reopen.hidden = false;
    reopen.addEventListener('click', () => { if (!document.querySelector('.consent')) renderConsent(); });
  }
}
