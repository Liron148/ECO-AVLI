/**
 * ORA 148 – save every Netlify Forms lead as a row in Google Sheets.
 *
 * Setup (once, from a computer):
 *  1. Open the "ORA 148 – לידים" sheet → Extensions → Apps Script.
 *  2. Delete the sample code, paste this whole file, click Save.
 *  3. Deploy → New deployment → type "Web app" → Execute as: Me → Who has access: Anyone → Deploy → authorise.
 *  4. Copy the Web app URL, add  ?key=SECRET_KEY  to its end (see below).
 *  5. Netlify → Project configuration → Notifications → Emails and webhooks →
 *     Form submission notifications → Add notification → HTTP POST request → paste that URL → Save.
 *
 * The key stops strangers who find the URL from adding rows. Change it here and in Netlify together if needed.
 */
const SECRET_KEY = 'CHANGE_ME_TO_A_RANDOM_STRING';
const SHEET_NAME = 'לידים';
const UNITS = {
  studio: 'Studio',
  one_bedroom: 'One Bedroom',
  two_bedroom: 'Two Bedroom',
  penthouse: 'Penthouse',
  undecided: 'עדיין לא החליט/ה'
};

function doPost(e) {
  if (!e || !e.parameter || e.parameter.key !== SECRET_KEY) {
    return ContentService.createTextOutput('forbidden');
  }
  const lock = LockService.getScriptLock();
  lock.waitLock(10000);
  try {
    const body = JSON.parse(e.postData.contents || '{}');
    const d = body.data || body;
    const v = (k) => (d[k] == null ? '' : String(d[k]).slice(0, 500));
    const sheet = SpreadsheetApp.getActive().getSheetByName(SHEET_NAME);
    sheet.appendRow([
      body.created_at ? new Date(body.created_at) : new Date(),
      v('name'),
      v('phone'),
      v('email'),
      UNITS[d.unit] || v('unit'),
      d.marketing ? 'כן' : 'לא',
      'חדש',
      '',
      v('utm_source'), v('utm_campaign'), v('utm_medium'), v('utm_term'), v('utm_content'),
      v('gclid'), v('fbclid'), v('landing_page'), v('referrer')
    ]);
    return ContentService.createTextOutput('ok');
  } finally {
    lock.releaseLock();
  }
}
