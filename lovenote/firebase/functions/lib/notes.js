const { getDatabase } = require('firebase-admin/database');
const { getStorage } = require('firebase-admin/storage');
const { REACTIONS } = require('./config');
const { notifyNote, partnerOf, nameOf } = require('./notify');

const noteFile = (cid, id) => getStorage().bucket().file(`couples/${cid}/notes/${id}.png`);
const pendingFile = (cid, uid, id) => getStorage().bucket().file(`couples/${cid}/pending/${uid}/${id}.png`);

/** Remembers the newest note of each author, so the widget needs a single lookup. */
async function markLatest(cid, id, note) {
  await getDatabase().ref(`latest/${cid}/${note.authorId}`).transaction((cur) => {
    if (cur && cur.at > note.createdAt) return undefined;
    return { id, at: note.createdAt };
  });
}

exports.onNoteCreated = async (cid, id, note) => {
  await markLatest(cid, id, note);
  await notifyNote(cid, id, note);
};

exports.onNoteDeleted = async (cid, id, note) => {
  await getDatabase().ref(`latest/${cid}/${note.authorId}`)
    .transaction((cur) => (cur && cur.id === id ? null : cur));
  await noteFile(cid, id).delete({ ignoreNotFound: true });
};

/** Client created or cancelled a scheduled/surprise note. */
exports.onPendingWritten = async (cid, uid, id, before, after) => {
  const db = getDatabase();
  if (after && !before) {
    await db.ref(`due/${id}`).set({ cid, uid, dueAt: after.dueAt });
    if (after.mode === 'surprise') {
      // The partner only learns that something is waiting. The drawing itself stays locked.
      const teaser = {
        authorId: uid, createdAt: Date.now(), paper: after.paper, sealed: true, openAt: after.dueAt,
      };
      await db.ref(`notes/${cid}/${id}`).set(teaser);
    }
    return;
  }
  if (before && !after) {
    const due = (await db.ref(`due/${id}`).get()).val();
    if (!due) return; // already delivered by the server
    await db.ref(`due/${id}`).remove();
    if (before.mode === 'surprise') await db.ref(`notes/${cid}/${id}`).remove();
    await pendingFile(cid, uid, id).delete({ ignoreNotFound: true });
  }
};

async function deliver(id, { cid, uid }) {
  const db = getDatabase();
  const pending = (await db.ref(`pending/${cid}/${uid}/${id}`).get()).val();
  if (pending) {
    const src = pendingFile(cid, uid, id);
    if ((await src.exists())[0]) await src.copy(noteFile(cid, id));
    const note = { authorId: uid, createdAt: Date.now(), paper: pending.paper };
    if (pending.mode === 'surprise') {
      await db.ref(`notes/${cid}/${id}`).update({ ...note, sealed: null, openAt: null });
      await markLatest(cid, id, note);
      await notifyNote(cid, id, note);
    } else {
      await db.ref(`notes/${cid}/${id}`).set(note); // the "created" trigger notifies
    }
    await db.ref(`due/${id}`).remove(); // before pending: tells onPendingWritten it was delivered
    await db.ref(`pending/${cid}/${uid}/${id}`).remove();
    await src.delete({ ignoreNotFound: true });
  } else {
    await db.ref(`due/${id}`).remove();
  }
}

exports.deliverDue = async (now = Date.now()) => {
  const db = getDatabase();
  const snap = await db.ref('due').orderByChild('dueAt').endAt(now).limitToFirst(200).get();
  const jobs = Object.entries(snap.val() || {});
  const results = await Promise.allSettled(jobs.map(async ([id, d]) => {
    // A lease keeps two overlapping runs from delivering the same note; a crashed run is retried.
    const lease = await db.ref(`due/${id}/lease`)
      .transaction((cur) => (cur && cur > Date.now() ? undefined : Date.now() + 90e3));
    if (lease.committed) await deliver(id, d);
  }));
  const failed = results.find((r) => r.status === 'rejected');
  if (failed) throw failed.reason;
  return jobs.length;
};

async function latestFrom(cid, author) {
  const db = getDatabase();
  // An open app can ask before the "note created" trigger has updated the pointer.
  const recent = (await db.ref(`notes/${cid}`).orderByChild('createdAt').limitToLast(15).get()).val() || {};
  const fresh = Object.entries(recent).filter(([, n]) => n.authorId === author)
    .sort(([, a], [, b]) => b.createdAt - a.createdAt)[0];
  if (fresh) return { id: fresh[0], ...fresh[1] };
  const pointer = (await db.ref(`latest/${cid}/${author}`).get()).val();
  if (pointer) {
    const n = (await db.ref(`notes/${cid}/${pointer.id}`).get()).val();
    if (n) return { id: pointer.id, ...n };
  }
  const all = (await db.ref(`notes/${cid}`).orderByChild('authorId').equalTo(author).get()).val() || {};
  return Object.entries(all).map(([id, n]) => ({ id, ...n }))
    .sort((a, b) => b.createdAt - a.createdAt)[0] || null;
}

/** Everything the widget needs, in one response. */
exports.feed = async (uid, have) => {
  const db = getDatabase();
  const cid = (await db.ref(`users/${uid}/coupleId`).get()).val();
  if (!cid) return { coupled: false, note: null };
  const partner = await partnerOf(cid, uid);
  const [note, authorName] = await Promise.all([latestFrom(cid, partner), nameOf(partner)]);
  if (!note) return { coupled: true, authorName, note: null };
  const out = {
    coupled: true,
    authorName,
    note: {
      id: note.id,
      createdAt: note.createdAt,
      paper: note.paper,
      sealed: note.sealed === true,
      openAt: note.openAt || null,
      myReaction: (note.reactions && note.reactions[uid]) || null,
    },
  };
  if (!note.sealed && have !== note.id) {
    const [bytes] = await noteFile(cid, note.id).download();
    out.image = bytes.toString('base64');
  }
  return out;
};

exports.react = async (uid, noteId, emoji) => {
  if (!REACTIONS.includes(emoji) || !/^[A-Za-z0-9_-]{8,64}$/.test(noteId || '')) return false;
  const db = getDatabase();
  const cid = (await db.ref(`users/${uid}/coupleId`).get()).val();
  if (!cid) return false;
  if (!(await db.ref(`notes/${cid}/${noteId}/authorId`).get()).exists()) return false;
  await db.ref(`notes/${cid}/${noteId}/reactions/${uid}`).set(emoji);
  return true;
};
