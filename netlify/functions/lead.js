/**
 * Netlify Function adapter for the ORA 148 lead form.
 * Routed from POST /api/lead by netlify.toml. All logic lives in ora148/api/_lead-core.js.
 */
const { processLead } = require('../../ora148/api/_lead-core.js');

exports.handler = async (event) => {
  const headers = Object.fromEntries(Object.entries(event.headers || {}).map(([k, v]) => [k.toLowerCase(), v]));
  const rawBody = event.isBase64Encoded && event.body ? Buffer.from(event.body, 'base64').toString('utf8') : event.body;
  const ip = headers['x-nf-client-connection-ip'] || String(headers['x-forwarded-for'] || '').split(',')[0].trim() || 'unknown';

  const { status, body } = await processLead({ method: event.httpMethod, headers, rawBody, ip });
  return {
    statusCode: status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...(status === 405 ? { Allow: 'POST' } : {})
    },
    body: JSON.stringify(body)
  };
};
