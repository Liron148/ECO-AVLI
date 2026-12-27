// Two simulated iPhones run the exact text people paste into Scriptable, with a stand-in for the
// Scriptable API, against the real Firebase database emulator and the real rules.json.
// Run: node two-phones.js   (needs Java, Playwright and the emulator jar; see JAR below)
// BROWSER=webkit runs it in Safari's engine; RING=page also tests the fallback used if hidden frames go unheard.
const fs = require('fs'), path = require('path'), os = require('os'), assert = require('assert');
const { spawn } = require('child_process');
const engine = require('playwright')[process.env.BROWSER || 'chromium'];
const FREE = path.join(__dirname, '..'), OUT = process.env.OUT || fs.mkdtempSync(path.join(os.tmpdir(), 'ln-'));
const dir = path.join(os.homedir(), '.cache/firebase/emulators');
const JAR = process.env.JAR || path.join(dir, fs.readdirSync(dir).find((f) => f.startsWith('firebase-database')));
const PORT = Number(process.env.PORT || 9017), DB = `http://127.0.0.1:${PORT}/?ns=free`, HOST = DB.split('/?')[0];
const AsyncFunction = (async () => {}).constructor;
// WebKit refuses the plain-http emulator from an https page; the real database is https.
const HOME = `${process.env.BROWSER === 'webkit' ? 'http' : 'https'}://lovenote.invalid/`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (what, f, ms = 12000) => { const end = Date.now() + ms; let v; while (!(v = await f())) { if (Date.now() > end) throw new Error('timed out: ' + what); await sleep(60); } return v; };

class Phone {
  constructor(name, browser) { Object.assign(this, { name, browser, files: new Map(), keys: new Map(), clip: '', photos: [], notes: [], offline: false }); }
  /** Runs the pasted text. In a widget it returns what was drawn; in the app it returns the open page. */
  async run(source, family) {
    const phone = this; let widget = null;
    const recorder = (kind) => { const log = []; const make = () => new Proxy({ kids: log }, { get: (t, k) => k === 'then' || k === 'toJSON' ? undefined : t[k] ?? ((...a) => { if (k === 'addText') log.push(a[0]); if (k === 'addImage') log.push(a[0]); return make(); }), set: (t, k, v) => { t[k] = v; return true; } }); return make(kind); };
    const g = {
      config: { runsInWidget: !!family, runsInApp: !family, widgetFamily: family },
      FileManager: { local: () => ({ documentsDirectory: () => '/d', joinPath: (a, b) => a + '/' + b, fileExists: (p) => phone.files.has(p), createDirectory: (p) => phone.files.set(p, ''), writeString: (p, t) => phone.files.set(p, t), readString: (p) => { if (!phone.files.has(p)) throw new Error('no file'); return phone.files.get(p); }, remove: (p) => phone.files.delete(p) }) },
      Keychain: { contains: (k) => phone.keys.has(k), get: (k) => phone.keys.get(k), set: (k, v) => phone.keys.set(k, v), remove: (k) => phone.keys.delete(k) },
      Request: class { constructor(url) { this.url = url; } async loadString() { if (phone.offline) throw new Error('offline'); if (this.url.startsWith('https://raw.')) { this.response = { statusCode: 200 }; return fs.readFileSync(path.join(FREE, this.url.split('/').pop()), 'utf8'); } const r = await fetch(this.url); this.response = { statusCode: r.status }; return r.text(); } async loadJSON() { return JSON.parse(await this.loadString()); } },
      Pasteboard: { copyString: (t) => { phone.clip = t; }, pasteString: () => phone.clip },
      Photos: { save: (i) => phone.photos.push(i) }, Data: { fromBase64String: (b) => Buffer.from(b, 'base64') }, Image: { fromData: (d) => d },
      ListWidget: class { constructor() { return recorder('widget'); } }, Color: class { constructor(h) { this.h = h; } }, Size: class {}, Font: { semiboldSystemFont: () => 1, systemFont: () => 1 },
      Notification: class { async schedule() { phone.notes.push(this); } }, URLScheme: { forRunningScript: () => 'scriptable:///run/LoveNote' },
      Script: { setWidget: (w) => { widget = w; }, complete() {} },
      Timer: { schedule: (ms, repeats, f) => setTimeout(f, ms) }, logError: (e) => phone.errors.push('script: ' + e),
      WebView: class {
        async loadHTML(html) {
          phone.context = await phone.browser.newContext({ viewport: { width: 390, height: 760 }, deviceScaleFactor: 2, hasTouch: true, isMobile: true, locale: 'he-IL', timezoneId: 'Asia/Jerusalem', colorScheme: phone.dark ? 'dark' : 'light' });
          phone.page = await phone.context.newPage(); phone.errors = []; phone.page.setDefaultTimeout(8000);
          phone.page.on('pageerror', (e) => phone.errors.push(String(e)));
          await phone.page.route(HOME, (r) => r.fulfill({ contentType: 'text/html; charset=utf-8', body: html }));
          await phone.page.route('https://lovenote.invalid/ring*', (r) => { if (process.env.RING !== 'page' || !r.request().frame().parentFrame()) assert.equal(this.shouldAllowRequest({ url: r.request().url() }), false); return r.fulfill({ status: 204 }); });
          await phone.page.goto(HOME);
        }
        present() { return new Promise((r) => { phone.visible = false; setTimeout(() => { phone.visible = true; }, 500); phone.close = async () => { r(); await sleep(300); await phone.context.close(); phone.context = null; }; phone.opened(); }); }
        // The real app goes black when this is used before the page is shown or left pending.
        evaluateJavaScript(js, callback) { assert(phone.visible && !callback, 'evaluated too early, or left pending'); return phone.page.evaluate(js); }
      },
    };
    const opened = new Promise((r) => { this.opened = r; });
    const done = new AsyncFunction(...Object.keys(g), source)(...Object.values(g));
    if (family) { await done; return widget; }
    await Promise.race([opened, done]);
    return this.page;
  }
  shot(n) { return this.page.screenshot({ path: path.join(OUT, `${n}.png`) }); }
  async net(on) { this.offline = !on; if (this.context) await this.context.setOffline(!on); }
  async scribble(points) {
    const r = await this.page.locator('#note').boundingBox(), P = ([x, y]) => [r.x + r.width * x, r.y + r.height * y];
    await this.page.mouse.move(...P(points[0])); await this.page.mouse.down();
    for (const q of points.slice(1)) await this.page.mouse.move(...P(q), { steps: 2 });
    await this.page.mouse.up();
  }
}
const HEART = Array.from({ length: 41 }, (_, i) => { const t = i / 40 * Math.PI * 2; return [0.5 + 0.017 * 16 * Math.sin(t) ** 3, 0.45 - 0.017 * (13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t))]; });
const rules = (r) => fetch(`${HOST}/.settings/rules.json?ns=free`, { method: 'PUT', headers: { Authorization: 'Bearer owner' }, body: r });
const api = async (p, o) => { const r = await fetch(`${HOST}/${p}.json?ns=free`, o); return { status: r.status, body: await r.json() }; };

(async () => {
  const java = spawn(process.env.JAVA_HOME ? process.env.JAVA_HOME + '/bin/java' : 'java', ['-jar', JAR, '--port', PORT, '--host', '127.0.0.1'], { stdio: 'ignore' });
  const browsers = []; const ok = (t) => console.log('ok  ' + t);
  try {
    await until('emulator', () => fetch(`${HOST}/.json?ns=free`).then(() => true, () => false), 40000);
    // One browser each, like two devices: a shared one also shares its limit of open connections.
    const launch = () => engine.launch(process.env.BROWSER === 'webkit' ? {} : { args: ['--disable-features=BlockInsecurePrivateNetworkRequests,LocalNetworkAccessChecks'] });
    browsers.push(await launch(), await launch());
    const loader = fs.readFileSync(path.join(FREE, 'loader.js'), 'utf8');
    const m = { exports: {} }; new Function('module', 'FileManager', fs.readFileSync(path.join(FREE, 'core.js'), 'utf8'))(m, { local: () => ({}) });
    assert.equal(loader, m.exports.loaderText('')); ok('loader.js is what core.js generates');

    const dani = new Phone('Dani', browsers[0]), noa = new Phone('Noa', browsers[1]); noa.dark = true;
    let d = await dani.run(loader); await dani.shot('01-start');
    assert(JSON.stringify((await dani.run(loader, 'small')).kids).includes('להתחבר')); ok('widget before setup asks to connect');

    // setting up: every wrong turn gets its own explanation
    await d.click('#s-new'); await d.fill('#db', 'hello'); await d.click('#s-db .main'); await d.waitForSelector('#e-db:visible');
    await rules('{"rules":{".read":false,".write":false}}'); await d.fill('#db', DB); await d.click('#s-db .main');
    await until('locked message', async () => (await d.textContent('#e-db')).includes('Rules'));
    await rules('{"rules":{".read":true,".write":true}}'); await d.click('#s-db .main');
    await until('open message', async () => (await d.textContent('#e-db')).includes('פתוח לכולם')); await dani.shot('02-open-database');
    assert.equal((await rules(fs.readFileSync(path.join(FREE, 'rules.json')))).status, 200);
    await d.click('#s-db .main'); await d.waitForSelector('#s-name:visible'); ok('wrong address, locked database and open database are each explained');
    await d.fill('#name', 'Dani'); await d.click('#s-name .main'); await d.waitForSelector('#set[open]'); await dani.shot('03-invite');
    await d.click('#invite'); await until('copied', () => dani.clip.includes('lovenote|b|'));

    const cfg = JSON.parse(dani.keys.get('lovenote-config'));
    assert(cfg.key.length === 40);
    assert.equal((await api('rooms')).status, 401); assert.equal((await api('')).status, 401); assert.equal((await api('rooms/short')).status, 401);
    assert.equal((await api('other', { method: 'PUT', body: '1' })).status, 401); ok('strangers cannot list rooms or write elsewhere');

    // the partner pastes the whole message
    let n = await noa.run(dani.clip); await n.waitForSelector('#s-name:visible'); await n.fill('#name', 'נועה'); await n.click('#s-name .main');
    await n.waitForSelector('#main:visible'); await until('names', async () => (await n.textContent('#names')).includes('Dani'));
    await until('names', async () => (await d.textContent('#names')).includes('נועה')); await noa.shot('04-home-empty'); ok('one pasted message connects the partner');
    await until('saved', () => noa.keys.size === 1);
    assert(JSON.stringify((await noa.run(dani.clip, 'small')).kids).includes('הראשון'));

    // Dani -> Noa
    await d.click('#new'); await d.click('[data-c=FF4D6D]'); await dani.scribble(HEART); await d.click('#o-text'); await d.fill('#words-in', 'אוהב אותך'); await d.click('#text .main');
    await dani.shot('05-draw'); let t = Date.now(); await d.click('#send'); await n.waitForSelector('#gotimg:visible');
    console.log(`    visible on the open partner phone after ${Date.now() - t} ms (local emulator)`);
    await sleep(500); await dani.shot('06-sent'); await sleep(2300); await noa.shot('07-received'); ok('a note reaches the partner while open');
    const w = await noa.run(dani.clip, 'small'); assert(w.backgroundImage.length > 5000 && w.kids.some((x) => String(x).includes('Dani'))); fs.writeFileSync(path.join(OUT, 'widget.jpg'), w.backgroundImage);
    for (const f of ['medium', 'large']) await noa.run(dani.clip, f); ok('the widget shows it, in three sizes');
    await n.click('#react button'); await until('reaction', async () => (await d.textContent('#news')).includes('❤️ על הפתק')); ok('a heart comes back');

    // Noa draws over it and returns it, while Dani's app is closed
    await dani.close(); await n.click('#over'); await n.waitForSelector('#draw:visible'); await sleep(400); await n.click('#t-marker'); await n.click('[data-c="3D7DD8"]'); await noa.scribble([[0.15, 0.9], [0.85, 0.88]]); await noa.shot('08-over'); await n.click('#send');
    await until('sent', async () => (await api(`rooms/${cfg.key}/last/b`)).body);
    const w1 = await dani.run(loader, 'small'); assert(w1.backgroundImage.length > 5000); ok('the widget updates with the app closed');
    await n.click('#new'); await noa.scribble([[0.2, 0.5], [0.8, 0.5]]); const last = (await api(`rooms/${cfg.key}/last/b`)).body.id; await n.click('#send');
    await until('second', async () => (await api(`rooms/${cfg.key}/last/b`)).body.id !== last);
    await dani.run(loader, 'small'); assert.equal(dani.notes.length, 1); await dani.run(loader, 'small'); assert.equal(dani.notes.length, 1); ok('one notification per new note, not one per refresh');
    await dani.net(false); assert((await dani.run(loader, 'small')).backgroundImage.length > 5000); await dani.net(true); ok('the last note stays offline');

    // offline sending, then closing before the connection returns
    d = await dani.run(loader); await d.waitForSelector('#gotimg:visible'); await d.click('#new'); await dani.scribble(HEART); await dani.net(false); await d.click('#send');
    await until('waiting text', async () => (await d.textContent('#news')).includes('ממתין')); await sleep(200); await dani.close(); await dani.net(true);
    const before = (await api(`rooms/${cfg.key}/last/a`)).body.id; d = await dani.run(loader);
    await until('late note', async () => (await api(`rooms/${cfg.key}/last/a`)).body.id !== before); ok('a note drawn offline is sent after reopening');
    await d.click('#new'); await dani.scribble([[0.3, 0.3], [0.7, 0.7]]); await sleep(700); await dani.close(); d = await dani.run(loader); await d.waitForSelector('#main:visible'); await d.click('#new'); await sleep(300);
    assert(await d.locator('#hint').isHidden()); ok('an unsent drawing survives closing'); await d.click('#d-close');

    await d.click('#o-album'); await until('album', async () => (await d.locator('#pics img:visible').count()) === 4); await sleep(300); await dani.shot('09-album');
    await d.locator('#pics button').first().click(); await d.waitForSelector('#big[open]'); await sleep(350); await dani.shot('10-big'); await d.click('#big-save'); await until('photo', () => dani.photos.length === 1); ok('album, and saving to Photos'); await d.click('#a-back');

    await d.click('#o-set'); await d.click('#erase'); await d.click('#erase'); await until('erased', async () => !(await api(`rooms/${cfg.key}/notes`)).body); await until('gone', () => n.locator('#gotimg').isHidden()); ok('erasing clears both phones');
    await d.click('#o-set'); await d.click('#leave'); await d.click('#leave'); await d.waitForSelector('#s-choose:visible'); await until('forgotten', () => !dani.keys.size); ok('disconnecting forgets the key');
    // Ringing with the whole page cuts requests in WebKit by design; they are sent again.
    const cut = (e) => process.env.RING === 'page' && /due to access control checks/.test(e);
    assert.deepEqual([...dani.errors, ...noa.errors].filter((e) => !cut(e)), []); ok('no page errors');
    for (const p of [dani, noa]) { const x = await p.page.evaluate(() => [document.documentElement.scrollWidth, innerWidth]); assert(x[0] <= x[1]); await p.close(); }
    console.log('ALL PASSED', OUT);
  } catch (e) { console.log('FAILED', e.stack); process.exitCode = 1; } finally { for (const b of browsers) await b.close(); java.kill(); }
})();
