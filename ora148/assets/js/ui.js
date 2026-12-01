/** UI behaviours: header, mobile nav, reveal-on-scroll, tabs, FAQ, WhatsApp links, sticky CTAs. */
import { CONFIG } from './config.js';
import { track } from './analytics.js';

const reducedMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

export function initWhatsAppLinks() {
  const url = `https://wa.me/${CONFIG.whatsappNumber}?text=${encodeURIComponent(CONFIG.whatsappMessage)}`;
  document.querySelectorAll('[data-whatsapp]').forEach((a) => { a.href = url; });
}

export function initHeader() {
  const header = document.querySelector('[data-header]');
  if (!header) return;
  const toggle = header.querySelector('[data-nav-toggle]');
  const label = header.querySelector('[data-nav-label]');
  const menu = header.querySelector('[data-nav]');

  const onScroll = () => header.classList.toggle('is-scrolled', window.scrollY > 24);
  onScroll();
  window.addEventListener('scroll', onScroll, { passive: true });

  const setOpen = (open) => {
    header.classList.toggle('is-open', open);
    toggle.setAttribute('aria-expanded', String(open));
    label.textContent = open ? 'סגירת תפריט' : 'פתיחת תפריט';
    document.body.classList.toggle('nav-locked', open);
    if (open) menu.querySelector('a')?.focus();
  };
  toggle?.addEventListener('click', () => setOpen(!header.classList.contains('is-open')));
  menu?.addEventListener('click', (e) => { if (e.target.closest('a')) setOpen(false); });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && header.classList.contains('is-open')) { setOpen(false); toggle.focus(); }
  });
  // Keep focus inside the open mobile menu
  header.addEventListener('keydown', (e) => {
    if (e.key !== 'Tab' || !header.classList.contains('is-open')) return;
    const focusables = [toggle, ...menu.querySelectorAll('a')];
    const first = focusables[0];
    const last = focusables[focusables.length - 1];
    if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
    else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
  });
  window.matchMedia('(min-width: 1024px)').addEventListener('change', (mq) => { if (mq.matches) setOpen(false); });

  // Active section highlight
  const links = [...menu.querySelectorAll('a[href^="#"]:not(.btn)')];
  const sections = links.map((l) => document.querySelector(l.getAttribute('href'))).filter(Boolean);
  if ('IntersectionObserver' in window && sections.length) {
    const io = new IntersectionObserver((entries) => {
      entries.forEach((en) => {
        if (!en.isIntersecting) return;
        links.forEach((l) => {
          if (l.getAttribute('href') === `#${en.target.id}`) l.setAttribute('aria-current', 'true');
          else l.removeAttribute('aria-current');
        });
      });
    }, { rootMargin: '-45% 0px -50% 0px' });
    sections.forEach((s) => io.observe(s));
  }
}

export function initReveal() {
  const els = document.querySelectorAll('[data-reveal]');
  if (!('IntersectionObserver' in window) || reducedMotion()) {
    els.forEach((el) => el.classList.add('is-visible'));
    return;
  }
  // Stagger siblings that share a parent
  const groups = new Map();
  els.forEach((el) => {
    const arr = groups.get(el.parentElement) || [];
    arr.push(el); groups.set(el.parentElement, arr);
  });
  groups.forEach((arr) => arr.forEach((el, i) => el.style.setProperty('--i', String(Math.min(i, 6)))));

  const io = new IntersectionObserver((entries) => {
    entries.forEach((en) => {
      if (en.isIntersecting) { en.target.classList.add('is-visible'); io.unobserve(en.target); }
    });
  }, { rootMargin: '0px 0px -8% 0px', threshold: 0.08 });
  els.forEach((el) => io.observe(el));
}

export function initTabs() {
  document.querySelectorAll('[data-tabs]').forEach((root) => {
    const tabs = [...root.querySelectorAll('[role="tab"]')];
    const panels = tabs.map((t) => document.getElementById(t.getAttribute('aria-controls')));

    const select = (idx, focus = true) => {
      tabs.forEach((t, i) => {
        const on = i === idx;
        t.setAttribute('aria-selected', String(on));
        t.tabIndex = on ? 0 : -1;
        panels[i].hidden = !on;
        if (on) {
          panels[i].classList.remove('is-entering');
          void panels[i].offsetWidth; // restart animation
          panels[i].classList.add('is-entering');
        }
      });
      if (focus) tabs[idx].focus();
      tabs[idx].scrollIntoView({ block: 'nearest', inline: 'nearest' });
    };

    tabs.forEach((tab, i) => {
      tab.addEventListener('click', () => { select(i, false); track('unit_tab', { unit: tab.textContent.trim() }); });
      tab.addEventListener('keydown', (e) => {
        // RTL: ArrowLeft moves forward, ArrowRight moves back
        const map = { ArrowLeft: 1, ArrowRight: -1, Home: -Infinity, End: Infinity };
        if (!(e.key in map)) return;
        e.preventDefault();
        let next = map[e.key] === -Infinity ? 0 : map[e.key] === Infinity ? tabs.length - 1 : (i + map[e.key] + tabs.length) % tabs.length;
        select(next);
      });
    });

    const initial = Math.max(0, tabs.findIndex((t) => t.getAttribute('aria-selected') === 'true'));
    tabs.forEach((t, i) => { panels[i].hidden = i !== initial; });
    root.classList.add('is-ready');
  });
}

export function initFaq() {
  document.querySelectorAll('[data-faq] details').forEach((d) => {
    d.addEventListener('toggle', () => {
      if (d.open) track('faq_open', { question: d.querySelector('summary').textContent.trim().slice(0, 80) });
    });
  });
}

/** Unit CTAs pre-select the matching option in the lead form. */
export function initUnitPrefill() {
  const select = document.getElementById('f-unit');
  if (!select) return;
  document.querySelectorAll('[data-unit]').forEach((a) => {
    a.addEventListener('click', () => { select.value = a.dataset.unit; });
  });
}

/** Mobile sticky bar after the hero; hide floating CTAs when the form is in view. */
export function initStickyCtas() {
  const bar = document.querySelector('[data-mobile-bar]');
  const wa = document.querySelector('.wa-float');
  const hero = document.querySelector('.hero');
  const contact = document.getElementById('contact');
  if (!('IntersectionObserver' in window) || !hero || !contact) { bar?.classList.add('is-visible'); return; }
  let pastHero = false; let atContact = false;
  const update = () => {
    const show = pastHero && !atContact;
    bar?.classList.toggle('is-visible', show);
    wa?.classList.toggle('is-hidden', atContact);
  };
  new IntersectionObserver(([en]) => { pastHero = !en.isIntersecting; update(); }, { rootMargin: '-30% 0px 0px 0px' }).observe(hero);
  new IntersectionObserver(([en]) => { atContact = en.isIntersecting; update(); }, { threshold: 0.05 }).observe(contact);
}

export function initYear() {
  document.querySelectorAll('[data-year]').forEach((el) => { el.textContent = String(new Date().getFullYear()); });
}
