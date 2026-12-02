import { initAnalytics } from './analytics.js';
import { initWhatsAppLinks, initHeader, initReveal, initTabs, initFaq, initUnitPrefill, initStickyCtas, initYear } from './ui.js';
import { initLeadForm } from './form.js';

initAnalytics();
initWhatsAppLinks();
initHeader();
initTabs();
initReveal();
initFaq();
initUnitPrefill();
initStickyCtas();
initLeadForm();
initYear();

// Beyond the Horizon: cinematic layer, loaded after the page is interactive.
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const startFx = () => import('./fx/cinema.js').then((m) => m.init({ reduced: reducedMotion })).catch((e) => console.warn('[fx]', e));
const whenIdle = (fn) => ('requestIdleCallback' in window ? requestIdleCallback(fn, { timeout: 1500 }) : setTimeout(fn, 200));
if (document.readyState === 'complete') whenIdle(startFx);
else window.addEventListener('load', () => whenIdle(startFx), { once: true });
