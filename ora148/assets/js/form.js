/**
 * Lead form: client-side validation, spam protection (honeypot + fill time),
 * loading / success / error states, double-submit prevention, attribution.
 * Success is shown ONLY when the endpoint confirms the lead was accepted.
 */
import { CONFIG } from './config.js';
import { track, getAttribution } from './analytics.js';

const MESSAGES = {
  nameRequired: 'נא למלא שם מלא',
  nameShort: 'השם קצר מדי',
  phoneRequired: 'נא למלא מספר טלפון',
  phoneInvalid: 'מספר הטלפון לא תקין. לדוגמה: 050-1234567',
  emailInvalid: 'כתובת האימייל לא תקינה',
  consentRequired: 'כדי שנוכל לחזור אליכם, יש לאשר את מדיניות הפרטיות',
  network: 'לא הצלחנו לשלוח את הטופס כרגע.',
  tooFast: 'נראה שהטופס נשלח מהר מדי. נסו שוב בעוד רגע.'
};

/** Israeli mobile/landline or international (+country) numbers. */
export function normalizePhone(raw) {
  const digits = String(raw || '').replace(/[^\d+]/g, '');
  if (/^\+\d{8,15}$/.test(digits)) return digits;
  if (/^0(5\d|[2-4]|[89]|7\d)\d{7}$/.test(digits)) return digits; // 05X-XXXXXXX, 0X-XXXXXXX, 07X-XXXXXXX
  if (/^972\d{8,9}$/.test(digits)) return `+${digits}`;
  return null;
}
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

function setError(input, errEl, msg) {
  input.setAttribute('aria-invalid', msg ? 'true' : 'false');
  errEl.textContent = msg || '';
}

export function initLeadForm() {
  const form = document.querySelector('[data-lead-form]');
  if (!form) return;
  const renderedAt = Date.now();
  const submitBtn = form.querySelector('[data-submit]');
  const status = form.querySelector('[data-form-status]');
  const f = {
    name: form.elements.name, phone: form.elements.phone, email: form.elements.email,
    unit: form.elements.unit, consent: form.elements.consent, marketing: form.elements.marketing, website: form.elements.website
  };
  const err = (id) => document.getElementById(id);
  let started = false;
  let sending = false;

  form.addEventListener('focusin', () => {
    if (!started) { started = true; track('form_start', { form: 'lead' }); }
  });

  const validators = {
    name: () => {
      const v = f.name.value.trim();
      return !v ? MESSAGES.nameRequired : v.length < 2 ? MESSAGES.nameShort : '';
    },
    phone: () => (!f.phone.value.trim() ? MESSAGES.phoneRequired : normalizePhone(f.phone.value) ? '' : MESSAGES.phoneInvalid),
    email: () => (f.email.value.trim() && !EMAIL_RE.test(f.email.value.trim()) ? MESSAGES.emailInvalid : ''),
    consent: () => (f.consent.checked ? '' : MESSAGES.consentRequired)
  };
  const errIds = { name: 'f-name-err', phone: 'f-phone-err', email: 'f-email-err', consent: 'f-consent-err' };

  // Validate on blur; clear on input once fixed
  Object.keys(validators).forEach((key) => {
    const input = f[key];
    const evt = key === 'consent' ? 'change' : 'blur';
    input.addEventListener(evt, () => setError(input, err(errIds[key]), validators[key]()));
    input.addEventListener('input', () => {
      if (input.getAttribute('aria-invalid') === 'true') setError(input, err(errIds[key]), validators[key]());
    });
  });

  const setBusy = (busy) => {
    sending = busy;
    submitBtn.disabled = busy;
    submitBtn.setAttribute('aria-busy', String(busy));
    submitBtn.querySelector('.btn__label').textContent = busy ? 'שולחים…' : 'שלחו לי את המחירון';
  };

  const showError = (msg) => {
    status.className = 'form__status is-error';
    status.innerHTML = `${msg} אפשר לנסות שוב, או ליצור קשר ישירות: <a href="tel:+972546645819">054-664-5819</a> · <a href="https://wa.me/${CONFIG.whatsappNumber}?text=${encodeURIComponent(CONFIG.whatsappMessage)}" target="_blank" rel="noopener">וואטסאפ</a>`;
  };

  const showSuccess = (firstName) => {
    const card = form.closest('.form-card');
    card.innerHTML = `
      <div class="form-success" role="status" tabindex="-1">
        <svg class="icon" aria-hidden="true"><use href="#i-check"/></svg>
        <h3>תודה${firstName ? `, ${firstName}` : ''}! הפרטים התקבלו.</h3>
        <p>נציג מהצוות יחזור אליכם בהקדם עם המחירון והתוכניות.<br>רוצים להתקדם כבר עכשיו? <a class="text-link" href="https://wa.me/${CONFIG.whatsappNumber}?text=${encodeURIComponent(CONFIG.whatsappMessage)}" target="_blank" rel="noopener">כתבו לנו בוואטסאפ</a></p>
      </div>`;
    card.querySelector('.form-success').focus();
  };

  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    if (sending) return; // prevent double submit
    status.textContent = ''; status.className = 'form__status';

    // Validate all
    let firstInvalid = null;
    Object.keys(validators).forEach((key) => {
      const msg = validators[key]();
      setError(f[key], err(errIds[key]), msg);
      if (msg && !firstInvalid) firstInvalid = f[key];
    });
    if (firstInvalid) { firstInvalid.focus(); track('form_error', { form: 'lead' }); return; }

    // Spam checks: honeypot silently drops; too-fast asks to retry
    if (f.website.value) { showError(MESSAGES.network); return; }
    if (Date.now() - renderedAt < CONFIG.minFillTimeMs) { showError(MESSAGES.tooFast); return; }

    if (CONFIG.formProvider !== 'netlify' && !CONFIG.formEndpoint) { showError(MESSAGES.network); return; }

    const name = f.name.value.trim();
    const payload = {
      name,
      phone: normalizePhone(f.phone.value),
      email: f.email.value.trim(),
      unit: f.unit.value,
      consent: true,
      marketingConsent: f.marketing.checked,
      website: f.website.value, // honeypot (server re-checks)
      elapsedMs: Date.now() - renderedAt,
      page: window.location.href.split('#')[0],
      ...getAttribution()
    };

    setBusy(true);
    track('form_submit', { form: 'lead', unit: payload.unit });
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 15000);
      if (CONFIG.formProvider === 'netlify') {
        // Netlify Forms: urlencoded POST of the form's own fields (+ attribution hidden inputs)
        const attribution = getAttribution();
        Object.entries(attribution).forEach(([k, v]) => { if (form.elements[k]) form.elements[k].value = v; });
        f.phone.value = payload.phone;
        const body = new URLSearchParams(new FormData(form)).toString();
        const res = await fetch('/', {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          body,
          signal: controller.signal
        });
        clearTimeout(timer);
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
      } else {
        const res = await fetch(CONFIG.formEndpoint, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
          body: JSON.stringify(payload),
          signal: controller.signal
        });
        clearTimeout(timer);
        const data = await res.json().catch(() => ({}));
        if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
      }
      track('generate_lead', { form: 'lead', unit: payload.unit });
      showSuccess(name.split(' ')[0]);
    } catch (error) {
      track('form_failed', { form: 'lead', reason: String(error.message || error).slice(0, 60) });
      showError(MESSAGES.network);
      setBusy(false);
    }
  });
}
