const { initializeApp } = require('firebase-admin/app');
const { setGlobalOptions } = require('firebase-functions/v2');
const { onCall, onRequest, HttpsError } = require('firebase-functions/v2/https');
const { onValueCreated, onValueDeleted, onValueWritten } = require('firebase-functions/v2/database');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const logger = require('firebase-functions/logger');
const { REGION, TRIGGER_REGION, APNS_KEY } = require('./lib/config');
const couples = require('./lib/couples');
const devices = require('./lib/devices');
const notes = require('./lib/notes');
const notify = require('./lib/notify');

initializeApp();
setGlobalOptions({ region: REGION, maxInstances: 10, memory: '256MiB' });

const push = { secrets: [APNS_KEY] };
const signedIn = (fn) => (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'sign-in-required');
  return fn(req.auth.uid, req.data);
};

// Called by the app
exports.createInvite = onCall(signedIn((uid) => couples.createInvite(uid)));
exports.redeemInvite = onCall(push, signedIn((uid, d) => couples.redeemInvite(uid, d && d.code)));
exports.unpair = onCall(push, signedIn((uid) => couples.unpair(uid)));
exports.deleteAccount = onCall(push, signedIn((uid) => couples.deleteAccount(uid)));
exports.registerDevice = onCall(signedIn((uid, d) => devices.register(uid, d)));
exports.unregisterDevice = onCall(signedIn((uid, d) => devices.unregister(uid, d || {})));

// Called by the widget and the notification extension
exports.api = onRequest(async (req, res) => {
  res.set('Cache-Control', 'no-store');
  try {
    const device = await devices.authenticate(req);
    if (!device) { res.status(401).json({ error: 'unauthorized' }); return; }
    if (req.method === 'GET' && req.path === '/feed') {
      res.json(await notes.feed(device.uid, String(req.query.have || '')));
    } else if (req.method === 'POST' && req.path === '/react') {
      const { noteId, emoji } = req.body || {};
      const ok = await notes.react(device.uid, noteId, emoji);
      res.status(ok ? 200 : 400).json({ ok });
    } else if (req.method === 'POST' && req.path === '/widget-token') {
      const ok = await devices.setWidgetToken(device, req.body ? req.body.token : undefined);
      res.status(ok ? 200 : 400).json({ ok });
    } else {
      res.status(404).json({ error: 'not-found' });
    }
  } catch (e) {
    logger.error('api failed', e);
    res.status(500).json({ error: 'internal' });
  }
});

// Database triggers
const at = (ref, extra = {}) => ({ ref, region: TRIGGER_REGION, ...extra });
exports.noteCreated = onValueCreated(at('/notes/{cid}/{noteId}', push), (e) =>
  notes.onNoteCreated(e.params.cid, e.params.noteId, e.data.val()));
exports.noteDeleted = onValueDeleted(at('/notes/{cid}/{noteId}'), (e) =>
  notes.onNoteDeleted(e.params.cid, e.params.noteId, e.data.val()));
exports.reactionWritten = onValueWritten(at('/notes/{cid}/{noteId}/reactions/{uid}', push), async (e) => {
  const emoji = e.data.after.val();
  if (emoji && emoji !== e.data.before.val()) {
    await notify.notifyReaction(e.params.cid, e.params.noteId, e.params.uid, emoji);
  }
});
exports.pendingWritten = onValueWritten(at('/pending/{cid}/{uid}/{noteId}'), (e) =>
  notes.onPendingWritten(e.params.cid, e.params.uid, e.params.noteId, e.data.before.val(), e.data.after.val()));

// Someone opened the shared canvas: invite the partner, at most once in ten minutes.
exports.liveJoined = onValueCreated(at('/live/{cid}/presence/{uid}', push), async (e) => {
  const { cid, uid } = e.params;
  const { getDatabase } = require('firebase-admin/database');
  const to = await notify.partnerOf(cid, uid);
  if (!to) return;
  if ((await getDatabase().ref(`live/${cid}/presence/${to}`).get()).exists()) return;
  const t = await getDatabase().ref(`limits/presence/${cid}/${uid}`)
    .transaction((cur) => (cur && Date.now() - cur < 600e3 ? undefined : Date.now()));
  if (!t.committed) return;
  const name = await notify.nameOf(uid);
  await notify.pushToUser(to, {
    title: 'בא לך לצייר ביחד? 🎨',
    body: name ? `מחכה לך על הדף המשותף: ${name}` : 'מחכים לך על הדף המשותף',
    collapseId: 'live',
    data: { type: 'live' },
  });
});

// Scheduled and surprise notes
exports.deliverDueNotes = onSchedule({ schedule: 'every 1 minutes', ...push }, async () => {
  await notes.deliverDue();
});
