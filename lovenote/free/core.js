// LoveNote, free edition. Runs inside the Scriptable app (App Store, free) on each iPhone.
// The small script people paste (see loaderText) downloads this file and page.html, and keeps
// a copy for when there is no connection. `module` is provided by that script.
const BASE = 'https://raw.githubusercontent.com/Liron148/ECO-AVLI/refs/heads/claude/gifted-sagan-kstvcs/lovenote/free/';
const KEY = 'lovenote-config';
const PAGE = 'https://lovenote.invalid/';

/** The script a person pastes into Scriptable. Free of characters that chat apps treat as formatting. */
function loaderText(invite) {
  return `// LoveNote
// 1. להתקין את Scriptable מה-App Store
// 2. לפתוח אותה, ללחוץ על הפלוס למעלה, ולהדביק את כל ההודעה הזאת
// 3. ללחוץ על השם למעלה ולשנות אותו ל-LoveNote, ואז ללחוץ על כפתור ההפעלה למטה
// 4. להוסיף למסך הבית וידג'ט של Scriptable, ללחוץ עליו לחיצה ארוכה, לבחור עריכה, וב-Script לבחור LoveNote
const invite = '${invite || ''}';
const base = '${BASE}';
const fm = FileManager.local();
const dir = fm.joinPath(fm.documentsDirectory(), 'lovenote');
if (!fm.fileExists(dir)) fm.createDirectory(dir);
async function part(name) {
  const path = fm.joinPath(dir, name);
  const saved = fm.fileExists(path);
  if (saved && config.runsInWidget) return fm.readString(path);
  try {
    const r = new Request(base + name);
    r.timeoutInterval = saved ? 5 : 30;
    const text = await r.loadString();
    if (r.response.statusCode === 200 && text.slice(-40).includes('LoveNote-end')) fm.writeString(path, text);
  } catch (e) {}
  if (!fm.fileExists(path)) throw new Error('אין חיבור לאינטרנט. כדאי לנסות שוב.');
  return fm.readString(path);
}
const parts = await Promise.all([part('core.js'), part('page.html')]);
const mod = { exports: {} };
eval('(function (module) {' + parts[0] + '\\n})')(mod);
await mod.exports.run({ invite, page: parts[1] });
Script.complete();
`;
}

const fm = FileManager.local();
const file = (name) => fm.joinPath(fm.joinPath(fm.documentsDirectory(), 'lovenote'), name);
const read = (name) => { if (!fm.fileExists(file(name))) return null; try { return JSON.parse(fm.readString(file(name))); } catch (e) { return null; } };
const write = (name, value) => fm.writeString(file(name), JSON.stringify(value));

/** 'lovenote|b|https://….firebasedatabase.app|key' */
function parseInvite(text) {
  const m = /lovenote\|([ab])\|(https?:\/\/[^|\s']+)\|([A-Za-z0-9]{32,64})/.exec(text || '');
  return m ? { me: m[1], db: m[2], key: m[3], name: '' } : null;
}

async function get(cfg, path) {
  const [host, query] = cfg.db.split('?');
  const r = new Request(`${host.replace(/\/+$/, '')}/rooms/${cfg.key}/${path}.json${query ? '?' + query : ''}`);
  r.timeoutInterval = 12;
  const value = await r.loadJSON();
  if (r.response.statusCode !== 200) throw new Error('server ' + r.response.statusCode);
  return value;
}

// ---- widget

/** Newest note from the partner. Falls back to the saved one when offline. */
async function newest(cfg) {
  const partner = cfg.me === 'a' ? 'b' : 'a';
  const saved = read('widget.json');
  const mine = saved && saved.key === cfg.key ? saved : null;
  try {
    const last = await get(cfg, `last/${partner}`);
    if (!last) return null;
    if (mine && mine.id === last.id) return mine;
    const note = await get(cfg, `pic/${partner}`);
    if (!note) return mine;
    note.key = cfg.key;
    write('widget.json', note);
    if (mine) await announce(note);
    return note;
  } catch (e) {
    return mine;
  }
}

/** A local notification, when iOS happens to refresh the widget and finds a new note. */
async function announce(note) {
  try {
    const n = new Notification();
    n.identifier = 'lovenote-new';
    n.title = 'מחכה לך פתק חדש 💌';
    n.body = note.name ? `מאת ${note.name} ❤️` : 'מישהו חושב עליך ❤️';
    n.openURL = URLScheme.forRunningScript();
    await n.schedule();
  } catch (e) {}
}

function when(at) {
  const d = new Date(at);
  const two = (v) => String(v).padStart(2, '0');
  const same = new Date().toDateString() === d.toDateString();
  return same ? `${two(d.getHours())}:${two(d.getMinutes())}` : `${d.getDate()}.${d.getMonth() + 1}`;
}

async function makeWidget(cfg, family) {
  const w = new ListWidget();
  w.url = URLScheme.forRunningScript();
  w.refreshAfterDate = new Date(Date.now() + 5 * 60 * 1000);
  w.backgroundColor = new Color('#FFF3B0');
  const ink = new Color('#3B2230');
  const message = (text) => {
    const t = w.addText(text);
    t.textColor = ink;
    t.font = Font.semiboldSystemFont(15);
    t.centerAlignText();
    return w;
  };
  if (!cfg) return message('לוחצים כאן כדי להתחבר ❤️');
  const note = await newest(cfg);
  if (!note) return message('הפתק הראשון עוד בדרך ❤️');
  const image = Image.fromData(Data.fromBase64String(note.img));
  const label = (parent, size) => {
    const t = parent.addText(`\u200F${note.name || ''} ${when(note.at)}`);
    t.textColor = ink;
    t.font = Font.semiboldSystemFont(size);
    t.lineLimit = 1;
  };
  if (family === 'medium') {
    w.backgroundColor = new Color('#FFF8F0');
    w.setPadding(10, 14, 10, 10);
    const row = w.addStack();
    row.centerAlignContent();
    const text = row.addStack();
    text.layoutVertically();
    const heart = text.addText('💌');
    heart.font = Font.systemFont(26);
    text.addSpacer(6);
    label(text, 15);
    row.addSpacer();
    const picture = row.addImage(image);
    picture.imageSize = new Size(138, 138);
    picture.cornerRadius = 16;
  } else {
    w.backgroundImage = image;
    w.setPadding(10, 10, 9, 10);
    w.addSpacer();
    const row = w.addStack();
    row.addSpacer();
    const tag = row.addStack();
    tag.backgroundColor = new Color('#FFFFFF', 0.62);
    tag.cornerRadius = 9;
    tag.setPadding(3, 7, 3, 7);
    label(tag, 11);
  }
  return w;
}

// ---- app

const paste = () => { try { return Pasteboard.pasteString() || ''; } catch (e) { return ''; } };
const actions = {
  config: (cfg) => { Keychain.set(KEY, JSON.stringify(cfg)); },
  store: ({ name, value }) => write(`page-${name}.json`, value),
  received: (note) => write('widget.json', note),
  copyInvite: (invite) => Pasteboard.copyString(loaderText(invite)),
  paste,
  photo: (base64) => { Photos.save(Image.fromData(Data.fromBase64String(base64))); },
  forget: () => {
    if (Keychain.contains(KEY)) Keychain.remove(KEY);
    for (const name of ['widget.json', 'page-draft.json', 'page-outbox.json', 'page-seen.json']) {
      if (fm.fileExists(file(name))) fm.remove(file(name));
    }
  },
};

async function openApp(cfg, invite, page) {
  const boot = {
    config: cfg, invite: cfg ? null : invite,
    store: { draft: read('page-draft.json'), outbox: read('page-outbox.json'), seen: read('page-seen.json') },
  };
  const view = new WebView();
  // The page "rings" by asking to open /ring; the request is refused and its messages are collected.
  // Nothing may be evaluated before the page is on screen, and no evaluation may stay pending while
  // it is: Scriptable then shows a black screen on recent iOS versions.
  let shown = false, rung = false, busy = false;
  const collect = async () => {
    if (!shown || busy) return;
    busy = true;
    try {
      while (rung) {
        rung = false;
        const replies = JSON.parse(await view.evaluateJavaScript('window.takeMessages()') || '[]').map(({ id, action, data }) => {
          try { return { id, ok: true, value: actions[action](data) }; } catch (e) { return { id, ok: false }; }
        });
        if (replies.length) await view.evaluateJavaScript(`window.nativeReply(${JSON.stringify(replies).replace(/</g, '\\u003c')}); 0`);
      }
    } catch (e) { logError(e); }
    busy = false;
  };
  view.shouldAllowRequest = (request) => {
    if (!String(request.url).startsWith(PAGE + 'ring')) return true;
    rung = true;
    collect();
    return false;
  };
  await view.loadHTML(page.replace('/*BOOT*/null', () => JSON.stringify(boot).replace(/</g, '\\u003c')), PAGE);
  const closed = view.present(true);
  Timer.schedule(800, false, () => { shown = true; collect(); });
  await closed;
  // Whatever the page still had to save when it was closed.
  shown = rung = true;
  await collect();
}

async function run({ invite, page }) {
  const cfg = Keychain.contains(KEY) ? JSON.parse(Keychain.get(KEY)) : null;
  if (config.runsInWidget) {
    Script.setWidget(await makeWidget(cfg, config.widgetFamily));
    return;
  }
  await openApp(cfg, parseInvite(invite), page);
}

module.exports = { run, loaderText, parseInvite, makeWidget };
// LoveNote-end
