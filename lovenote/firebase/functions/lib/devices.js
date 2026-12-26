// Each installation owns a random secret (kept in the iPhone Keychain). Only its
// SHA-256 is stored here. Widget and notification extensions use it to call the
// small HTTP API without loading the whole Firebase SDK.
const crypto = require('node:crypto');
const { getDatabase, ServerValue } = require('firebase-admin/database');
const { HttpsError } = require('firebase-functions/v2/https');

const HEX64 = /^[0-9a-f]{64}$/;
const ID = /^[A-Za-z0-9-]{16,64}$/;
const TOKEN = /^[0-9a-f]{16,400}$/;

exports.register = async (uid, d) => {
  const { deviceId, secretHash, apnsToken, env } = d || {};
  if (!ID.test(deviceId || '') || !HEX64.test(secretHash || '')) {
    throw new HttpsError('invalid-argument', 'bad-device');
  }
  if (apnsToken && !TOKEN.test(apnsToken)) throw new HttpsError('invalid-argument', 'bad-token');
  const db = getDatabase();
  const owner = (await db.ref(`deviceSecrets/${secretHash}`).get()).val();
  const previous = (await db.ref(`devices/${uid}/${deviceId}`).get()).val();
  const update = {
    [`deviceSecrets/${secretHash}`]: { uid, deviceId },
    [`devices/${uid}/${deviceId}/hash`]: secretHash,
    [`devices/${uid}/${deviceId}/updatedAt`]: ServerValue.TIMESTAMP,
  };
  if (env) update[`devices/${uid}/${deviceId}/env`] = env === 'sandbox' ? 'sandbox' : 'production';
  if (apnsToken) update[`devices/${uid}/${deviceId}/apnsToken`] = apnsToken;
  // The same phone signed in with a different account: its old registration goes away.
  if (owner && owner.uid !== uid) {
    const old = (await db.ref(`devices/${owner.uid}/${owner.deviceId}`).get()).val();
    if (old && old.widgetToken) update[`devices/${uid}/${deviceId}/widgetToken`] = old.widgetToken;
    update[`devices/${owner.uid}/${owner.deviceId}`] = null;
  }
  if (previous && previous.hash && previous.hash !== secretHash) {
    update[`deviceSecrets/${previous.hash}`] = null;
  }
  await db.ref().update(update);
  return { ok: true };
};

exports.unregister = async (uid, { deviceId } = {}) => {
  if (!ID.test(deviceId || '')) throw new HttpsError('invalid-argument', 'bad-device');
  const db = getDatabase();
  const d = (await db.ref(`devices/${uid}/${deviceId}`).get()).val();
  if (d) {
    await db.ref().update({ [`devices/${uid}/${deviceId}`]: null, [`deviceSecrets/${d.hash}`]: null });
  }
  return { ok: true };
};

exports.authenticate = async (req) => {
  const m = /^Device ([A-Za-z0-9_-]{40,100})$/.exec(req.get('authorization') || '');
  if (!m) return null;
  const hash = crypto.createHash('sha256').update(m[1]).digest('hex');
  return (await getDatabase().ref(`deviceSecrets/${hash}`).get()).val();
};

exports.setWidgetToken = async ({ uid, deviceId }, token) => {
  if (token !== null && !TOKEN.test(token || '')) return false;
  await getDatabase().ref(`devices/${uid}/${deviceId}/widgetToken`).set(token);
  return true;
};
