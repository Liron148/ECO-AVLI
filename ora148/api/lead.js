/**
 * POST /api/lead — serverless lead handler (Vercel Node runtime; easy to port to Netlify/Cloudflare).
 *
 * Validates input server-side, drops spam, and forwards the lead to LEAD_WEBHOOK_URL
 * (Make / Zapier / n8n / CRM webhook). If no webhook is configured it answers 503 so the
 * page shows an honest error with direct-contact options — never a fake success.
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

async function readJson(req) {
  if (req.body && typeof req.body === 'object') return req.body;
  let raw = '';
  for await (const chunk of req) {
    raw += chunk;
    if (raw.length > MAX_BODY) throw Object.assign(new Error('too_large'), { status: 413 });
  }
  return JSON.parse(raw || '{}');
}

function send(res, status, body) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(body));
}

module.exports = async function handler(req, res) {
  if (req.method !== 'POST') { res.setHeader('Allow', 'POST'); return send(res, 405, { ok: false, error: 'method_not_allowed' }); }

  const allowed = process.env.ALLOWED_ORIGIN;
  if (allowed && req.headers.origin && req.headers.origin !== allowed) return send(res, 403, { ok: false, error: 'forbidden' });

  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'unknown';
  if (rateLimited(ip)) return send(res, 429, { ok: false, error: 'rate_limited' });

  let body;
  try { body = await readJson(req); } catch (e) { return send(res, e.status || 400, { ok: false, error: 'bad_request' }); }

  // Spam: honeypot filled or submitted unrealistically fast → pretend nothing happened, but don't forward.
  if (body.website || Number(body.elapsedMs) < 2000) return send(res, 400, { ok: false, error: 'rejected' });

  const name = clean(body.name, 80);
  const phone = normalizePhone(body.phone);
  const email = clean(body.email, 120);
  const unit = UNITS.has(body.unit) ? body.unit : 'undecided';
  const errors = {};
  if (name.length < 2) errors.name = 'invalid';
  if (!phone) errors.phone = 'invalid';
  if (email && !EMAIL_RE.test(email)) errors.email = 'invalid';
  if (body.consent !== true) errors.consent = 'required';
  if (Object.keys(errors).length) return send(res, 422, { ok: false, error: 'validation', fields: errors });

  const webhook = process.env.LEAD_WEBHOOK_URL;
  if (!webhook) return send(res, 503, { ok: false, error: 'not_configured' });

  const lead = {
    source: 'ora148-landing',
    createdAt: new Date().toISOString(),
    name, phone, email, unit,
    privacyConsent: true,
    marketingConsent: body.marketingConsent === true,
    attribution: Object.fromEntries(ATTR.filter((k) => body[k]).map((k) => [k, clean(body[k], 300)])),
    userAgent: clean(req.headers['user-agent'], 300)
  };

  try {
    const headers = { 'Content-Type': 'application/json' };
    if (process.env.LEAD_WEBHOOK_SECRET) headers['X-Webhook-Secret'] = process.env.LEAD_WEBHOOK_SECRET;
    const r = await fetch(webhook, { method: 'POST', headers, body: JSON.stringify(lead), signal: AbortSignal.timeout(10000) });
    if (!r.ok) throw new Error(`webhook ${r.status}`);
  } catch (e) {
    console.error('[lead] forward failed:', e.message);
    return send(res, 502, { ok: false, error: 'upstream' });
  }
  return send(res, 200, { ok: true });
};
