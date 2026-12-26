const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { Phone, FakeAPNs, pair, until, sleep, PNG, D, PROJECT } = require('./helpers');

const apns = new FakeAPNs();
const phones = [];
const phone = async (n) => { const p = await new Phone(n).signUp(); phones.push(p); return p; };
const denied = (p) => assert.rejects(p, /PERMISSION_DENIED|permission|unauthorized/i);
let him; let her; let stranger;
let admin; let notesLib;

before(async () => {
  await apns.start();
  // Same code the scheduled function runs, pointed at the emulators.
  process.env.STORAGE_EMULATOR_HOST = 'http://127.0.0.1:9199';
  process.env.APNS_KEY_ID = 'TESTKEY123'; process.env.APNS_TEAM_ID = 'TESTTEAM12';
  process.env.APP_BUNDLE_ID = 'com.example.lovenote';
  process.env.FUNCTIONS_EMULATOR = 'true'; process.env.LN_FAKE_APNS = 'http://127.0.0.1:9555';
  const secret = require('node:fs').readFileSync(`${__dirname}/../functions/.secret.local`, 'utf8');
  process.env.APNS_KEY = /"(.*)"/s.exec(secret)[1];
  const req = require('node:module').createRequire(`${__dirname}/../functions/index.js`);
  admin = req('firebase-admin/app');
  admin.initializeApp({
    projectId: PROJECT, storageBucket: `${PROJECT}.appspot.com`,
    databaseURL: `http://127.0.0.1:9000?ns=${PROJECT}-default-rtdb`,
  });
  notesLib = req('./lib/notes');
  him = await phone('דני'); her = await phone('נועה'); stranger = await phone('זר');
});
after(async () => { await Promise.all(phones.map((p) => p.close())); apns.stop(); setTimeout(() => process.exit(), 500).unref(); });

test('pairing: wrong, own and reused codes are refused; a valid code pairs both', async () => {
  const { code } = await him.call('createInvite');
  assert.match(code, /^[A-HJKMNP-Z2-9]{8}$/);
  await assert.rejects(him.call('redeemInvite', { code }), /own-code/);
  await assert.rejects(her.call('redeemInvite', { code: 'AAAAAAAA' }), /invalid-code/);
  await her.call('redeemInvite', { code: `${code.slice(0, 4).toLowerCase()}-${code.slice(4)}` });
  await him.refresh(); await her.refresh();
  assert.ok(him.cid); assert.equal(him.cid, her.cid);
  await assert.rejects(stranger.call('redeemInvite', { code }), /invalid-code/);
  await assert.rejects(him.call('createInvite'), /already-paired/);
  await apns.wait((p) => p.token === him.apnsToken && p.payload.type === 'paired', 'paired push');
  assert.equal((await him.get(`users/${her.uid}/profile`)).name, 'נועה');
});

for (const [from, to, label] of [['him', 'her', 'A → B'], ['her', 'him', 'B → A']]) {
  test(`note ${label}: live listener, pushes, widget feed and image bytes`, async () => {
    const s = { him, her }[from]; const r = { him, her }[to];
    let seen = null;
    const stop = r.listen(`notes/${r.cid}`, (v) => { seen = v; });
    const started = Date.now();
    const id = await s.send('pink');
    const note = await until(() => seen && seen[id], 'receiver sees note');
    console.log(`   ${label}: delivered to open app in ${Date.now() - started}ms (local emulator)`);
    stop();
    assert.equal(note.authorId, s.uid);
    assert.deepEqual(Buffer.from(await r.download(`couples/${r.cid}/notes/${id}.png`)), PNG);

    const alert = await apns.wait((p) => p.token === r.apnsToken && p.payload.noteId === id, 'alert push');
    assert.equal(alert.type, 'alert'); assert.equal(alert.topic, 'com.example.lovenote');
    assert.equal(alert.payload.aps['mutable-content'], 1);
    const w = await apns.wait((p) => p.token === r.widgetToken, 'widget push');
    assert.equal(w.type, 'widgets'); assert.equal(w.topic, 'com.example.lovenote.push-type.widgets');
    assert.deepEqual(w.payload, { aps: { 'content-changed': true } });
    assert.ok(!apns.pushes.some((p) => p.token === s.apnsToken && p.payload.noteId === id), 'sender is not notified');

    const feed = (await r.api('GET', '/feed')).json;
    assert.equal(feed.note.id, id); assert.equal(feed.authorName, s.name);
    assert.deepEqual(Buffer.from(feed.image, 'base64'), PNG);
    assert.equal((await r.api('GET', `/feed?have=${id}`)).json.image, undefined);
  });
}

test('widget heart reaction reaches the author', async () => {
  const id = await him.send();
  await until(async () => (await her.api('GET', '/feed')).json.note.id === id, 'feed');
  assert.equal((await her.api('POST', '/react', { noteId: id, emoji: '❤️' })).status, 200);
  assert.equal(await him.get(`notes/${him.cid}/${id}/reactions/${her.uid}`), '❤️');
  await apns.wait((p) => p.token === him.apnsToken && p.payload.type === 'reaction', 'reaction push');
  assert.equal((await her.api('POST', '/react', { noteId: id, emoji: 'x' })).status, 400);
  assert.equal((await her.api('GET', '/feed', null, 'x'.repeat(43))).status, 401);
  for (const e of ['🥹', '😘', '😂', '❤️']) await her.set(`notes/${her.cid}/${id}/reactions/${her.uid}`, e);
  await her.set(`notes/${her.cid}/${id}/favorites/${her.uid}`, true);
  await denied(her.set(`notes/${her.cid}/${id}/reactions/${him.uid}`, '😂'));
});

test('a stranger can neither read nor write anything of the couple', async () => {
  const id = await him.send(); const c = him.cid;
  await denied(stranger.get(`notes/${c}`)); await denied(stranger.get(`couples/${c}`));
  await denied(stranger.get(`live/${c}`)); await denied(stranger.get(`users/${him.uid}`));
  await denied(stranger.download(`couples/${c}/notes/${id}.png`));
  await denied(stranger.upload(`couples/${c}/notes/${stranger.newId()}.png`));
  await denied(stranger.set(`notes/${c}/${stranger.newId()}`, { authorId: stranger.uid, createdAt: D.serverTimestamp(), paper: 'pink' }));
  await denied(stranger.set(`couples/${c}/members/${stranger.uid}`, true));
  await denied(stranger.set(`users/${stranger.uid}/coupleId`, c));
  for (const p of ['invites', 'devices', 'deviceSecrets', 'due', 'seats', 'latest']) await denied(stranger.get(p));
});

test('members cannot forge or tamper', async () => {
  const id = await him.send(); const c = him.cid;
  await denied(her.set(`notes/${c}/${her.newId()}`, { authorId: him.uid, createdAt: D.serverTimestamp(), paper: 'pink' }));
  await denied(her.set(`notes/${c}/${id}`, null));
  await denied(her.upload(`couples/${c}/notes/${id}.png`));
  await denied(her.upload(`couples/${c}/notes/${her.newId()}.png`, PNG, 'text/html'));
  await denied(her.set(`couples/${c}/metDate`, 'yesterday'));
  await her.set(`couples/${c}/metDate`, '2020-02-14');
  await him.set(`notes/${c}/${id}`, null);
  await until(async () => him.download(`couples/${c}/notes/${id}.png`).then(() => false, () => true), 'image deleted');
});

test('surprise note: teaser first, drawing locked until the hour, then opens', async () => {
  const c = him.cid; const id = him.newId(); const file = `couples/${c}/pending/${him.uid}/${id}.png`;
  const dueAt = Date.now() + 3600e3;
  await him.upload(file);
  await him.set(`pending/${c}/${him.uid}/${id}`, { mode: 'surprise', dueAt, paper: 'lavender', createdAt: D.serverTimestamp() });
  const teaser = await until(() => her.get(`notes/${c}/${id}`), 'teaser');
  assert.equal(teaser.sealed, true); assert.equal(teaser.openAt, dueAt);
  await denied(her.download(file)); await denied(her.get(`pending/${c}/${him.uid}`));
  const f = (await her.api('GET', '/feed')).json;
  assert.equal(f.note.sealed, true); assert.equal(f.image, undefined);
  assert.equal(await notesLib.deliverDue(dueAt - 1000), 0);
  assert.equal(await notesLib.deliverDue(dueAt + 1), 1);
  const open = await until(async () => { const n = await her.get(`notes/${c}/${id}`); return n && !n.sealed && n; }, 'opened');
  assert.equal(open.paper, 'lavender');
  assert.deepEqual(Buffer.from(await her.download(`couples/${c}/notes/${id}.png`)), PNG);
  assert.equal(await him.get(`pending/${c}/${him.uid}/${id}`), null);
  await sleep(500);
  assert.ok(await her.get(`notes/${c}/${id}`), 'still there after cleanup triggers');
});

test('scheduled note: invisible until delivery; cancelling works; delivered once', async () => {
  const c = her.cid; const mk = async () => {
    const id = her.newId();
    await her.upload(`couples/${c}/pending/${her.uid}/${id}.png`);
    await her.set(`pending/${c}/${her.uid}/${id}`, { mode: 'scheduled', dueAt: Date.now() + 60e3, paper: 'cream', createdAt: D.serverTimestamp() });
    return id;
  };
  const keep = await mk(); const cancel = await mk();
  await sleep(1500);
  assert.equal((await him.get(`notes/${c}`))[keep], undefined);
  await her.set(`pending/${c}/${her.uid}/${cancel}`, null);
  await sleep(1500);
  await Promise.all([notesLib.deliverDue(Date.now() + 120e3), notesLib.deliverDue(Date.now() + 120e3)]);
  await until(() => him.get(`notes/${c}/${keep}`), 'delivered');
  assert.equal(await him.get(`notes/${c}/${cancel}`), null);
  await apns.wait((p) => p.token === him.apnsToken && p.payload.noteId === keep, 'push');
  await sleep(800);
  assert.equal(apns.pushes.filter((p) => p.token === him.apnsToken && p.payload.noteId === keep).length, 1);
});

test('shared canvas: strokes appear while being drawn, in both directions', async () => {
  const c = him.cid; let live = null;
  const stop = her.listen(`live/${c}`, (v) => { live = v || {}; });
  await him.set(`live/${c}/presence/${him.uid}`, D.serverTimestamp());
  await apns.wait((p) => p.token === her.apnsToken && p.payload.type === 'live', 'live invite');
  const base = { tool: 'pen', color: 'FF4D6D', width: 8, order: 1 };
  await him.set(`live/${c}/partials/${him.uid}`, { id: 's1', ...base, chunks: { 0: 'AAAA' } });
  await until(() => live.partials?.[him.uid]?.chunks?.[0], 'half-drawn stroke');
  await him.set(`live/${c}/partials/${him.uid}`, null);
  await him.set(`live/${c}/strokes/s1`, { ...base, points: 'AAAA' });
  await until(() => live.strokes?.s1 && !live.partials, 'finished stroke');
  await her.set(`live/${c}/strokes/s2`, { ...base, order: 2, points: 'BBBB' });
  assert.equal(Object.keys(await him.get(`live/${c}/strokes`)).length, 2);
  await denied(her.set(`live/${c}/partials/${him.uid}`, null));
  await denied(her.set(`live/${c}/strokes/s3`, { ...base, tool: 'hack', points: '' }));
  await her.set(`live/${c}/strokes`, null);
  await until(() => !live.strokes, 'cleared'); stop();
});

test('dead push tokens are removed', async () => {
  apns.dead.add(her.apnsToken);
  await him.send();
  const { getDatabase } = require('node:module').createRequire(`${__dirname}/../functions/index.js`)('firebase-admin/database');
  await until(async () => !(await getDatabase().ref(`devices/${her.uid}/${her.deviceId}/apnsToken`).get()).exists(), 'token removed');
});

test('unpairing erases the shared space; accounts can be deleted; people can re-pair', async () => {
  const c = him.cid; const id = await him.send();
  await her.call('unpair');
  assert.equal(await him.get(`users/${him.uid}/coupleId`), null);
  await denied(him.get(`notes/${c}`));
  await him.refresh(); await her.refresh();
  await denied(him.download(`couples/${c}/notes/${id}.png`));
  assert.equal((await him.api('GET', '/feed')).json.coupled, false);
  await pair(her, him);
  assert.ok(him.cid && him.cid !== c);
  await him.call('deleteAccount');
  assert.equal(await her.get(`users/${her.uid}/coupleId`), null);
  assert.equal((await him.api('GET', '/feed')).status, 401);
});

test('racing redeemers: only one person gets paired', async () => {
  const [a, b, c] = await Promise.all([phone('א'), phone('ב'), phone('ג')]);
  const { code } = await a.call('createInvite');
  const r = await Promise.allSettled([b.call('redeemInvite', { code }), c.call('redeemInvite', { code })]);
  assert.equal(r.filter((x) => x.status === 'fulfilled').length, 1);
});
