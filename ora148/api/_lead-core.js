/**
 * Platform-neutral lead handling, shared by:
 *   - ora148/api/lead.js            (Vercel Node function)
 *   - netlify/functions/lead.js     (Netlify Function, routed from /api/lead)
 *
 * Validates input, drops spam, and forwards the lead to LEAD_WEBHOOK_URL
 * (Make / Zapier / n8n / CRM webhook). With no webhook configured it returns 503,
 * so the page shows an honest error with direct-contact options — never a fake success.
 *
 * Environment variables:
 *   LEAD_WEBHOOK_URL     required  — where leads are POSTed as JSON
 *   LEAD_WEBHOOK_SECRET  optional  — sent as X-Webhook-Secret header for verification
 *   ALLOWED_ORIGIN       optional  — e.g. https://www.ora148.com; rejects other Origins
 */

const MAX_BODY = 8 * 1024;
const UNITS = new Set(['undecided', 'studio', 'one_bedroom', 'two_bedroom', 'penthouse']);
const ATTR = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content', 'gclid', 'fbclid', 'wbraid', 'gbraid', 'landing_page', 'referrer', 'page'];
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

// Best-effort in-memory rate limit (per warm instance). Use a shared store (e.g. Upstash) for strict limits.
const hits = new Map();
function rateLimited(ip) {
  const now = Date.now();
  const windowMs = 10 * 60 * 1000;
  const list = (hits.get(ip) || []).filter((t) => now - t < windowMs);
  list.push(now);
  hits.set(ip, list);
  return list.length > 5;
}

function normalizePhone(raw) {
  const d = String(raw || '').replace(/[^\d+]/g, '');
  if (/^\+\d{8,15}$/.test(d)) return d;
  if (/^0(5\d|[2-4]|[89]|7\d)\d{7}$/.test(d)) return d;
  if (/^972\d{8,9}$/.test(d)) return `+${d}`;
  return null;
}
const clean = (v, max) => String(v ?? '').replace(/[\u0000-\u001F\u007F<>]/g, '').trim().slice(0, max);

/**
 * @param {{ method: string, headers: Record<string,string|undefined>, rawBody?: string, body?: object, ip?: string, env?: object }} input
 * @returns {Promise<{ status: number, body: object }>}
 */
async function processLead({ method, headers = {}, rawBody, body, ip = 'unknown', env = process.env }) {
  if (method !== 'POST') return { status: 405, body: { ok: false, error: 'method_not_allowed' } };

  const allowed = env.ALLOWED_ORIGIN;
  if (allowed && headers.origin && headers.origin !== allowed) return { status: 403, body: { ok: false, error: 'forbidden' } };

  if (rateLimited(ip)) return { status: 429, body: { ok: false, error: 'rate_limited' } };

  let data = body;
  if (!data || typeof data !== 'object') {
    if (rawBody && rawBody.length > MAX_BODY) return { status: 413, body: { ok: false, error: 'too_large' } };
    try { data = JSON.parse(rawBody || '{}'); } catch { return { status: 400, body: { ok: false, error: 'bad_request' } }; }
  }

  // Spam: honeypot filled or submitted unrealistically fast → don't forward.
  if (data.website || Number(data.elapsedMs) < 2000) return { status: 400, body: { ok: false, error: 'rejected' } };

  const name = clean(data.name, 80);
  const phone = normalizePhone(data.phone);
  const email = clean(data.email, 120);
  const unit = UNITS.has(data.unit) ? data.unit : 'undecided';
  const errors = {};
  if (name.length < 2) errors.name = 'invalid';
  if (!phone) errors.phone = 'invalid';
  if (email && !EMAIL_RE.test(email)) errors.email = 'invalid';
  if (data.consent !== true) errors.consent = 'required';
  if (Object.keys(errors).length) return { status: 422, body: { ok: false, error: 'validation', fields: errors } };

  const webhook = env.LEAD_WEBHOOK_URL;
  if (!webhook) return { status: 503, body: { ok: false, error: 'not_configured' } };

  const lead = {
    source: 'ora148-landing',
    createdAt: new Date().toISOString(),
    name, phone, email, unit,
    privacyConsent: true,
    marketingConsent: data.marketingConsent === true,
    attribution: Object.fromEntries(ATTR.filter((k) => data[k]).map((k) => [k, clean(data[k], 300)])),
    userAgent: clean(headers['user-agent'], 300)
  };

  try {
    const h = { 'Content-Type': 'application/json' };
    if (env.LEAD_WEBHOOK_SECRET) h['X-Webhook-Secret'] = env.LEAD_WEBHOOK_SECRET;
    const r = await fetch(webhook, { method: 'POST', headers: h, body: JSON.stringify(lead), signal: AbortSignal.timeout(10000) });
    if (!r.ok) throw new Error(`webhook ${r.status}`);
  } catch (e) {
    console.error('[lead] forward failed:', e.message);
    return { status: 502, body: { ok: false, error: 'upstream' } };
  }
  return { status: 200, body: { ok: true } };
}

module.exports = { processLead, normalizePhone, MAX_BODY };
