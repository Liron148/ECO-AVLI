// Direct APNs client (HTTP/2 + ES256 token). We talk to Apple directly because
// WidgetKit pushes need `apns-push-type: widgets`.
const http2 = require('node:http2');
const crypto = require('node:crypto');
const logger = require('firebase-functions/logger');
const { APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID, APP_BUNDLE_ID } = require('./config');

const HOSTS = {
  production: 'https://api.push.apple.com',
  sandbox: 'https://api.sandbox.push.apple.com',
};

function originFor(env) {
  // Only the local emulator may redirect pushes (to the fake APNs used by the tests).
  if (process.env.FUNCTIONS_EMULATOR === 'true') return process.env.LN_FAKE_APNS || null;
  return HOSTS[env] || HOSTS.production;
}

let cachedToken = null;
function providerToken() {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && now - cachedToken.iat < 40 * 60) return cachedToken.jwt;
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const unsigned = `${b64({ alg: 'ES256', kid: APNS_KEY_ID.value() })}.${b64({ iss: APNS_TEAM_ID.value(), iat: now })}`;
  const key = APNS_KEY.value().replace(/\\n/g, '\n');
  const sig = crypto.sign('sha256', Buffer.from(unsigned), { key, dsaEncoding: 'ieee-p1363' });
  cachedToken = { iat: now, jwt: `${unsigned}.${sig.toString('base64url')}` };
  return cachedToken.jwt;
}

const sessions = new Map();
function session(origin) {
  const existing = sessions.get(origin);
  if (existing && !existing.closed && !existing.destroyed) return existing;
  const s = http2.connect(origin);
  s.on('error', () => sessions.delete(origin));
  s.on('close', () => sessions.delete(origin));
  s.on('goaway', () => sessions.delete(origin));
  s.unref();
  sessions.set(origin, s);
  return s;
}

function post(origin, token, headers, payload) {
  return new Promise((resolve) => {
    const req = session(origin).request({
      ':method': 'POST',
      ':path': `/3/device/${token}`,
      authorization: `bearer ${providerToken()}`,
      'content-type': 'application/json',
      ...headers,
    });
    let status = 0;
    let body = '';
    req.setTimeout(10000, () => req.close(http2.constants.NGHTTP2_CANCEL));
    req.on('response', (h) => { status = h[':status']; });
    req.on('data', (d) => { body += d; });
    req.on('error', (e) => resolve({ status: 0, reason: e.message }));
    req.on('close', () => {
      let reason = '';
      try { reason = JSON.parse(body).reason || ''; } catch { /* empty body on success */ }
      resolve({ status, reason });
    });
    req.end(JSON.stringify(payload));
  });
}

/**
 * Sends one push. If the stored environment is wrong (an Xcode build talks to
 * "sandbox", TestFlight to "production") the other one is tried automatically.
 * Returns { ok, env, dead } – dead means Apple says the token no longer exists.
 */
async function send(token, env, headers, payload) {
  let tryEnv = env === 'sandbox' ? 'sandbox' : 'production';
  let last = { status: 0, reason: 'no-origin' };
  for (let i = 0; i < 2; i += 1) {
    const origin = originFor(tryEnv);
    if (!origin) return { ok: false, env: tryEnv, dead: false };
    last = await post(origin, token, headers, payload);
    if (last.status === 0) last = await post(origin, token, headers, payload); // dropped connection
    if (last.status === 200) return { ok: true, env: tryEnv, dead: false };
    if (last.reason !== 'BadDeviceToken' && last.reason !== 'BadEnvironmentKeyInToken') break;
    tryEnv = tryEnv === 'sandbox' ? 'production' : 'sandbox';
  }
  logger.warn('APNs rejected a push', { status: last.status, reason: last.reason });
  const dead = last.status === 410 || last.reason === 'BadDeviceToken' || last.reason === 'Unregistered';
  return { ok: false, env, dead };
}

exports.sendAlert = (token, env, { title, body, data, collapseId }) =>
  send(token, env, {
    'apns-push-type': 'alert',
    'apns-topic': APP_BUNDLE_ID.value(),
    'apns-priority': '10',
    'apns-expiration': String(Math.floor(Date.now() / 1000) + 24 * 3600),
    ...(collapseId ? { 'apns-collapse-id': collapseId } : {}),
  }, {
    aps: {
      alert: { title, body },
      sound: 'default',
      'mutable-content': 1, // wakes the Notification Service Extension, which refreshes the widget
      'content-available': 1, // also wakes the app when iOS allows it
      ...(data.type === 'note' ? { category: 'LOVE_NOTE' } : {}),
    },
    ...data,
  });

exports.sendWidgetReload = (token, env) =>
  send(token, env, {
    'apns-push-type': 'widgets',
    'apns-topic': `${APP_BUNDLE_ID.value()}.push-type.widgets`,
  }, { aps: { 'content-changed': true } });
