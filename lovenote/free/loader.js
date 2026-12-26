// LoveNote
// 1. להתקין את Scriptable מה-App Store
// 2. לפתוח אותה, ללחוץ על הפלוס למעלה, ולהדביק את כל ההודעה הזאת
// 3. ללחוץ על השם למעלה ולשנות אותו ל-LoveNote, ואז ללחוץ על כפתור ההפעלה למטה
// 4. להוסיף למסך הבית וידג'ט של Scriptable, ללחוץ עליו לחיצה ארוכה, לבחור עריכה, וב-Script לבחור LoveNote
const invite = '';
const base = 'https://raw.githubusercontent.com/Liron148/ECO-AVLI/refs/heads/claude/gifted-sagan-kstvcs/lovenote/free/';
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
eval('(function (module) {' + parts[0] + '\n})')(mod);
await mod.exports.run({ invite, page: parts[1] });
Script.complete();
