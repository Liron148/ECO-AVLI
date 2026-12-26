const { getDatabase } = require('firebase-admin/database');
const apns = require('./apns');

const NOTE_TEXTS = [
  ['מישהו חושב עליך ❤️', 'מחכה לך פתק חדש 💌'],
  ['מחכה לך פתק חדש 💌', 'הצצה קטנה במסך הבית תספיק'],
  ['יש לך פתק על המקרר 🧲', 'טוב, על מסך הבית ❤️'],
  ['מישהו חושב עליך ❤️', 'ויש לזה הוכחה מצוירת'],
];

// "מנועה" but "מ-Noa"
const from = (name) => (/^[א-ת]/.test(name) ? `מ${name}` : `מ-${name}`);

exports.partnerOf = async (cid, uid) => {
  const members = (await getDatabase().ref(`couples/${cid}/members`).get()).val() || {};
  return Object.keys(members).find((m) => m !== uid) || null;
};

exports.nameOf = async (uid) =>
  (await getDatabase().ref(`users/${uid}/profile/name`).get()).val() || '';

/** Sends an optional alert plus a widget reload to every device the user has. */
async function pushToUser(uid, alert) {
  const db = getDatabase();
  const devices = (await db.ref(`devices/${uid}`).get()).val() || {};
  await Promise.all(Object.entries(devices).flatMap(([id, d]) => {
    const jobs = [];
    const settle = (field, envField) => async (r) => {
      const ref = db.ref(`devices/${uid}/${id}`);
      if (r.dead) await ref.child(field).remove();
      else if (r.ok && r.env !== d[envField]) await ref.child(envField).set(r.env);
    };
    if (d.widgetToken) {
      jobs.push(apns.sendWidgetReload(d.widgetToken, d.widgetEnv || d.env).then(settle('widgetToken', 'widgetEnv')));
    }
    if (d.apnsToken && alert) {
      jobs.push(apns.sendAlert(d.apnsToken, d.env, alert).then(settle('apnsToken', 'env')));
    }
    return jobs;
  }));
}
exports.pushToUser = pushToUser;

exports.notifyNote = async (cid, noteId, note) => {
  const to = await // "מנועה" but "מ-Noa"
const from = (name) => (/^[א-ת]/.test(name) ? `מ${name}` : `מ-${name}`);

exports.partnerOf(cid, note.authorId);
  if (!to) return;
  const [title, body] = note.sealed
    ? ['מחכה לך הפתעה סגורה 🎁', 'היא תיפתח לבד כשיגיע הזמן']
    : NOTE_TEXTS[Math.floor(Math.random() * NOTE_TEXTS.length)];
  await pushToUser(to, { title, body, collapseId: noteId.slice(0, 64), data: { type: 'note', noteId } });
};

exports.notifyReaction = async (cid, noteId, reactorUid, emoji) => {
  const author = (await getDatabase().ref(`notes/${cid}/${noteId}/authorId`).get()).val();
  if (!author || author === reactorUid) return;
  const name = await exports.nameOf(reactorUid);
  await pushToUser(author, {
    title: name ? `${emoji} ${from(name)}` : `${emoji}`,
    body: 'התקבלה תגובה לפתק שלך',
    collapseId: `r-${noteId}`.slice(0, 64),
    data: { type: 'reaction', noteId },
  });
};
