/**
 * POST /api/lead — Vercel Node function adapter.
 * All logic lives in ./_lead-core.js (shared with the Netlify Function).
 */
const { processLead, MAX_BODY } = require('./_lead-core.js');

async function readRaw(req) {
  if (req.body && typeof req.body === 'object') return { body: req.body };
  if (typeof req.body === 'string') return { rawBody: req.body };
  let raw = '';
  for await (const chunk of req) {
    raw += chunk;
    if (raw.length > MAX_BODY) break;
  }
  return { rawBody: raw };
}

module.exports = async function handler(req, res) {
  const payload = req.method === 'POST' ? await readRaw(req) : {};
  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'unknown';
  const { status, body } = await processLead({ method: req.method, headers: req.headers, ip, ...payload });
  res.statusCode = status;
  if (status === 405) res.setHeader('Allow', 'POST');
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(body));
};
