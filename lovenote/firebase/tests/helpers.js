const http2 = require('node:http2');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { initializeApp, deleteApp } = require('firebase/app');
const A = require('firebase/auth');
const D = require('firebase/database');
const S = require('firebase/storage');
const F = require('firebase/functions');

const PROJECT = 'demo-lovenote';
const REGION = 'europe-west1';
const API = `http://127.0.0.1:5001/${PROJECT}/${REGION}/api`;
// 1x1 transparent PNG
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(fn, what, ms = 15000) {
  const end = Date.now() + ms;
  for (;;) {
    const v = await fn();
    if (v) return v;
    if (Date.now() > end) throw new Error(`timed out waiting for: ${what}`);
    await sleep(100);
  }
}

/** One simulated iPhone with its own real Firebase connection. */
class Phone {
  constructor(name) {
    this.name = name;
    this.app = initializeApp({
      apiKey: 'fake', projectId: PROJECT, storageBucket: `${PROJECT}.appspot.com`,
      databaseURL: `http://127.0.0.1:9000?ns=${PROJECT}-default-rtdb`,
    }, `${name}-${crypto.randomUUID()}`);
    this.auth = A.getAuth(this.app);
    A.connectAuthEmulator(this.auth, 'http://127.0.0.1:9099', { disableWarnings: true });
    this.db = D.getDatabase(this.app);
    this.storage = S.getStorage(this.app);
    S.connectStorageEmulator(this.storage, '127.0.0.1', 9199);
    this.fn = F.getFunctions(this.app, REGION);
    F.connectFunctionsEmulator(this.fn, '127.0.0.1', 5001);
    this.deviceId = crypto.randomUUID();
    this.secret = crypto.randomBytes(32).toString('base64url');
    this.apnsToken = crypto.randomBytes(32).toString('hex');
    this.widgetToken = crypto.randomBytes(32).toString('hex');
  }
  async signUp() {
    const c = await A.createUserWithEmailAndPassword(this.auth, `${crypto.randomUUID()}@test.dev`, 'password');
    this.uid = c.user.uid;
    await this.set(`users/${this.uid}/profile`, { name: this.name, updatedAt: D.serverTimestamp() });
    await this.call('registerDevice', {
      deviceId: this.deviceId, apnsToken: this.apnsToken, env: 'production',
      secretHash: crypto.createHash('sha256').update(this.secret).digest('hex'),
    });
    await this.api('POST', '/widget-token', { token: this.widgetToken });
    return this;
  }
  call(name, data) { return F.httpsCallable(this.fn, name)(data).then((r) => r.data); }
  set(p, v) { return D.set(D.ref(this.db, p), v); }
  get(p) { return D.get(D.ref(this.db, p)).then((s) => s.val()); }
  listen(p, cb) { return D.onValue(D.ref(this.db, p), (s) => cb(s.val())); }
  newId() { return D.push(D.ref(this.db, 'x')).key; }
  async refresh() { await this.auth.currentUser.getIdToken(true); this.cid = await this.get(`users/${this.uid}/coupleId`); }
  upload(p, bytes = PNG, contentType = 'image/png') {
    return S.uploadBytes(S.ref(this.storage, p), new Uint8Array(bytes), { contentType });
  }
  download(p) { return S.getBytes(S.ref(this.storage, p)); }
  async send(paper = 'yellow', bytes = PNG) {
    const id = this.newId();
    await this.upload(`couples/${this.cid}/notes/${id}.png`, bytes);
    await this.set(`notes/${this.cid}/${id}`, { authorId: this.uid, createdAt: D.serverTimestamp(), paper });
    return id;
  }
  async api(method, p, body, secret = this.secret) {
    const r = await fetch(API + p, {
      method, headers: { authorization: `Device ${secret}`, 'content-type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    return { status: r.status, json: await r.json().catch(() => null) };
  }
  close() { return deleteApp(this.app); }
}

/** Stand-in for Apple's push server: speaks HTTP/2, checks the signature, records pushes. */
class FakeAPNs {
  constructor() { this.pushes = []; this.dead = new Set(); }
  start() {
    const pub = fs.readFileSync(path.join(__dirname, '.fake-apns-public.pem'));
    this.server = http2.createServer();
    this.server.on('stream', (stream, h) => {
      let body = '';
      stream.on('data', (d) => { body += d; });
      stream.on('end', () => {
        const [hd, pl, sig] = String(h.authorization).replace('bearer ', '').split('.');
        const signed = crypto.verify('sha256', Buffer.from(`${hd}.${pl}`),
          { key: pub, dsaEncoding: 'ieee-p1363' }, Buffer.from(sig, 'base64url'));
        const token = h[':path'].split('/').pop();
        if (!signed) { stream.respond({ ':status': 403 }); stream.end('{"reason":"InvalidProviderToken"}'); return; }
        if (this.dead.has(token)) { stream.respond({ ':status': 410 }); stream.end('{"reason":"Unregistered"}'); return; }
        this.pushes.push({ token, type: h['apns-push-type'], topic: h['apns-topic'], payload: JSON.parse(body) });
        stream.respond({ ':status': 200 }); stream.end();
      });
    });
    return new Promise((r) => this.server.listen(9555, '127.0.0.1', r));
  }
  wait(pred, what) { return until(() => this.pushes.find(pred), what); }
  stop() { this.server.close(); }
}

async function pair(a, b) {
  const { code } = await a.call('createInvite');
  await b.call('redeemInvite', { code });
  await a.refresh();
  await b.refresh();
  return code;
}

module.exports = { Phone, FakeAPNs, pair, until, sleep, PNG, D, PROJECT };
