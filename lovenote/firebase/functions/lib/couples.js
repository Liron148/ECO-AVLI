const crypto = require('node:crypto');
const { getDatabase, ServerValue } = require('firebase-admin/database');
const { getAuth } = require('firebase-admin/auth');
const { getStorage } = require('firebase-admin/storage');
const { HttpsError } = require('firebase-functions/v2/https');
const { INVITE_TTL_MS } = require('./config');
const { pushToUser, nameOf } = require('./notify');

const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O/1/I/L
const CODE = /^[A-HJKMNP-Z2-9]{8}$/;

async function setClaim(uid, coupleId) {
  await getAuth().setCustomUserClaims(uid, coupleId ? { coupleId } : null);
}

/** Max `limit` attempts per rolling window, per user. */
async function rateLimit(kind, uid, limit, windowMs) {
  const now = Date.now();
  const res = await getDatabase().ref(`limits/${kind}/${uid}`).transaction((cur) => {
    if (!cur || now - cur.start > windowMs) return { start: now, count: 1 };
    return { start: cur.start, count: cur.count + 1 };
  });
  if (res.snapshot.val().count > limit) {
    throw new HttpsError('resource-exhausted', 'too-many-attempts');
  }
}
exports.rateLimit = rateLimit;

exports.createInvite = async (uid) => {
  const db = getDatabase();
  if ((await db.ref(`users/${uid}/coupleId`).get()).exists()) {
    throw new HttpsError('failed-precondition', 'already-paired');
  }
  await rateLimit('invite', uid, 30, 3600e3);
  // One live invite per person: a new code cancels the old one.
  const old = (await db.ref(`inviteOf/${uid}`).get()).val();
  let code = '';
  for (let i = 0; i < 8; i += 1) code += ALPHABET[crypto.randomInt(ALPHABET.length)];
  const expiresAt = Date.now() + INVITE_TTL_MS;
  await db.ref().update({
    ...(old ? { [`invites/${old}`]: null } : {}),
    [`invites/${code}`]: { uid, expiresAt },
    [`inviteOf/${uid}`]: code,
  });
  return { code, expiresAt };
};

exports.redeemInvite = async (uid, rawCode) => {
  const db = getDatabase();
  const code = String(rawCode || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  await rateLimit('redeem', uid, 10, 3600e3);
  if (!CODE.test(code)) throw new HttpsError('not-found', 'invalid-code');
  const invite = (await db.ref(`invites/${code}`).get()).val();
  if (!invite || invite.expiresAt < Date.now()) throw new HttpsError('not-found', 'invalid-code');
  if (invite.uid === uid) throw new HttpsError('failed-precondition', 'own-code');

  // Atomically take the invite, then a "seat" for each person.
  let taken = null;
  await db.ref(`invites/${code}`).transaction((cur) => {
    taken = cur;
    return null;
  });
  if (!taken) throw new HttpsError('not-found', 'invalid-code');

  const cid = db.ref('couples').push().key;
  const seat = async (who) => {
    const r = await db.ref(`seats/${who}`).transaction((cur) => (cur ? undefined : cid));
    return r.committed && r.snapshot.val() === cid;
  };
  const release = (who) => db.ref(`seats/${who}`).transaction((cur) => (cur === cid ? null : cur));

  if (!(await seat(invite.uid))) throw new HttpsError('not-found', 'invalid-code');
  if (!(await seat(uid))) {
    await release(invite.uid);
    await db.ref(`invites/${code}`).set(invite); // the inviter keeps a valid code
    throw new HttpsError('failed-precondition', 'already-paired');
  }
  try {
    await Promise.all([setClaim(uid, cid), setClaim(invite.uid, cid)]);
    const mine = (await db.ref(`inviteOf/${uid}`).get()).val();
    await db.ref().update({
      [`couples/${cid}`]: { members: { [uid]: true, [invite.uid]: true }, createdAt: ServerValue.TIMESTAMP },
      [`users/${uid}/coupleId`]: cid,
      [`users/${invite.uid}/coupleId`]: cid,
      [`inviteOf/${uid}`]: null,
      [`inviteOf/${invite.uid}`]: null,
      ...(mine ? { [`invites/${mine}`]: null } : {}),
    });
  } catch (e) {
    await Promise.all([release(uid), release(invite.uid), setClaim(uid, null), setClaim(invite.uid, null)]);
    throw e;
  }
  const name = await nameOf(uid);
  await pushToUser(invite.uid, {
    title: 'התחברתם! ❤️',
    body: name ? `${name} כאן. אפשר לשלוח את הפתק הראשון` : 'אפשר לשלוח את הפתק הראשון',
    data: { type: 'paired' },
  });
  return { coupleId: cid };
};

/** Removes the shared space and everything in it, for both partners. */
async function destroyCouple(cid) {
  const db = getDatabase();
  const members = Object.keys((await db.ref(`couples/${cid}/members`).get()).val() || {});
  const due = (await db.ref('due').orderByChild('cid').equalTo(cid).get()).val() || {};
  const wipe = {
    [`couples/${cid}`]: null,
    [`notes/${cid}`]: null,
    [`pending/${cid}`]: null,
    [`live/${cid}`]: null,
    [`latest/${cid}`]: null,
    [`limits/presence/${cid}`]: null,
  };
  Object.keys(due).forEach((id) => { wipe[`due/${id}`] = null; });
  members.forEach((m) => {
    wipe[`users/${m}/coupleId`] = null;
    wipe[`seats/${m}`] = null;
  });
  await db.ref().update(wipe);
  await Promise.all(members.map((m) => setClaim(m, null).catch(() => {})));
  await Promise.all(members.map((m) => pushToUser(m, null)));
  // The "note deleted" trigger removes some of these files at the same time, hence ignoreNotFound.
  const [files] = await getStorage().bucket().getFiles({ prefix: `couples/${cid}/` });
  for (let i = 0; i < files.length; i += 50) {
    await Promise.all(files.slice(i, i + 50).map((f) => f.delete({ ignoreNotFound: true })));
  }
}

exports.unpair = async (uid) => {
  const cid = (await getDatabase().ref(`users/${uid}/coupleId`).get()).val();
  if (cid) await destroyCouple(cid);
  return { ok: true };
};

exports.deleteAccount = async (uid) => {
  const db = getDatabase();
  await exports.unpair(uid);
  const devices = (await db.ref(`devices/${uid}`).get()).val() || {};
  const invite = (await db.ref(`inviteOf/${uid}`).get()).val();
  const wipe = {
    [`users/${uid}`]: null,
    [`devices/${uid}`]: null,
    [`inviteOf/${uid}`]: null,
    [`seats/${uid}`]: null,
    [`limits/invite/${uid}`]: null,
    [`limits/redeem/${uid}`]: null,
  };
  if (invite) wipe[`invites/${invite}`] = null;
  Object.values(devices).forEach((d) => { if (d.hash) wipe[`deviceSecrets/${d.hash}`] = null; });
  await db.ref().update(wipe);
  await getAuth().deleteUser(uid);
  return { ok: true };
};
