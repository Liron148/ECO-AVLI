// The other half of the couple for the UI test: a separate account and connection.
// Writes its invite code to partner-code.txt, waits for a note, checks it, answers with a drawing,
// and joins the shared canvas.  Exit code 0 only if everything arrived.
const fs = require('node:fs');
const path = require('node:path');
const { Phone, until, D } = require('./helpers');

const log = (...a) => console.log('[partner]', ...a);
const encode = (pts) => {
  const b = Buffer.alloc(pts.length * 6);
  pts.forEach(([x, y, w], i) => {
    b.writeInt16LE(Math.round(x * 10), i * 6); b.writeInt16LE(Math.round(y * 10), i * 6 + 2); b.writeInt16LE(Math.round(w * 1000), i * 6 + 4);
  });
  return b.toString('base64');
};

(async () => {
  const noa = await new Phone('Noa').signUp();
  const { code } = await noa.call('createInvite');
  fs.writeFileSync(path.join(__dirname, 'partner-code.txt'), code);
  log('code', code);
  await until(() => noa.get(`users/${noa.uid}/coupleId`), 'pairing', 900000);
  await noa.refresh();
  log('paired');

  const received = await until(async () => {
    const notes = (await noa.get(`notes/${noa.cid}`)) || {};
    return Object.entries(notes).find(([, n]) => n.authorId !== noa.uid);
  }, 'note from the app', 300000);
  const png = Buffer.from(await noa.download(`couples/${noa.cid}/notes/${received[0]}.png`));
  if (png.subarray(1, 4).toString() !== 'PNG' || png.readUInt32BE(16) !== 900) throw new Error('bad drawing');
  fs.writeFileSync(path.join(__dirname, 'received-from-app.png'), png);
  log('received a drawing of', png.length, 'bytes; answering');
  const id = await noa.send('yellow', fs.readFileSync(path.join(__dirname, 'fixtures/heart.png')));

  await until(async () => ((await noa.get(`notes/${noa.cid}/${id}/reactions`)) || {}) && Object.values((await noa.get(`notes/${noa.cid}/${id}/reactions`)) || {})[0], 'reaction', 120000);
  log('reaction received');

  await until(() => noa.get(`live/${noa.cid}/presence`), 'app on the shared canvas', 120000);
  await noa.set(`live/${noa.cid}/presence/${noa.uid}`, D.serverTimestamp());
  const meta = { tool: 'pen', color: '7B5CD6', width: 16, order: Date.now() };
  const pts = Array.from({ length: 90 }, (_, i) => [130 + i * 8.2, 480 + Math.sin(i / 7) * 130, 1]);
  for (let n = 0; n < 9; n += 1) {
    if (n === 0) await noa.set(`live/${noa.cid}/partials/${noa.uid}`, { id: 'noa-1', ...meta });
    await noa.set(`live/${noa.cid}/partials/${noa.uid}/chunks/${String(n).padStart(5, '0')}`, encode(pts.slice(n * 10, n * 10 + 10)));
    await new Promise((r) => setTimeout(r, 120));
  }
  await D.update(D.ref(noa.db, `live/${noa.cid}`), { 'strokes/noa-1': { ...meta, points: encode(pts) }, [`partials/${noa.uid}`]: null });
  log('drew on the shared canvas');
  await new Promise((r) => setTimeout(r, 30000));
  process.exit(0);
})().catch((e) => { console.error('[partner] FAILED', e); process.exit(1); });
