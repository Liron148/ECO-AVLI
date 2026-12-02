# ORA 148 – דף נחיתה

דף נחיתה בעברית (RTL) לפרויקט ORA 148 באורקליני, קפריסין. המטרה היא לידים: טופס לקבלת מחירון, וואטסאפ וטלפון.
הדף בנוי ב-HTML, CSS ו-JavaScript נקיים, בלי פריימוורק ובלי שלב build. כך יש מינימום JS, טעינה מהירה ותחזוקה פשוטה.

## מבנה הקבצים

```
ora148/
├── index.html              דף הנחיתה (תוכן + מבנה סמנטי + Schema)
├── privacy.html            תבנית מדיניות פרטיות (דורשת השלמה משפטית)
├── accessibility.html      תבנית הצהרת נגישות (דורשת השלמה)
├── api/_lead-core.js       לוגיקת הלידים (ולידציה, ספאם, העברה ל-Webhook), משותפת לכל הפלטפורמות
├── api/lead.js             מתאם ל-Vercel
├── assets/
│   ├── css/main.css        Design tokens + קומפוננטות + סקשנים (מתועד בראש הקובץ)
│   ├── js/config.js        ← כל ההגדרות העסקיות: וואטסאפ, endpoint, מזהי מעקב
│   ├── js/analytics.js     dataLayer, אירועים, UTM, באנר הסכמה, טעינת GTM/GA4/Pixel
│   ├── js/form.js          ולידציה, ספאם, מצבי טעינה/הצלחה/שגיאה
│   ├── js/ui.js            Header, תפריט מובייל, טאבים, FAQ, אנימציות גלילה
│   ├── fonts/              Heebo + Frank Ruhl Libre (self-hosted, רישיון OFL)
│   └── img/                הדמיות, תוכניות, צוות, לוגו ואייקונים (AVIF/WebP/JPG)
├── site.webmanifest, robots.txt, vercel.json
```

## הרצה מקומית

```bash
cd ora148
python3 -m http.server 8080      # או: npx serve .
# פתחו http://localhost:8080
```

בשרת סטטי מקומי אין API. לכן שליחת הטופס תציג **הודעת שגיאה** עם טלפון ווואטסאפ, וזו התנהגות מכוונת: הדף לא מציג הצלחה מזויפת.
כדי להריץ גם את ה-API מקומית: `npx vercel dev`.

## העלאה ל-Production: Netlify (מחובר כרגע לריפו)

הריפו כבר מחובר ל-Netlify (האתר `dancing-kringle-781820`) ומפרסם את תיקיית השורש. לכן דף הנחיתה זמין בכתובת **`/ora148/`**.

1. `netlify.toml` בשורש הריפו מנתב `POST /api/lead` לפונקציה `netlify/functions/lead.js`, שמשתמשת באותה לוגיקה בדיוק (`ora148/api/_lead-core.js`). הקובץ לא משנה את הגדרות ה-build הקיימות.
2. ב-Netlify: Site configuration → Environment variables → מוסיפים `LEAD_WEBHOOK_URL` (ואופציונלית `LEAD_WEBHOOK_SECRET` ו-`ALLOWED_ORIGIN`), ואז מריצים Deploy מחדש.
3. כדי שדף הנחיתה יהיה הדף הראשי של הדומיין: אפשר להגדיר Publish directory = `ora148` (ואז להעביר את `netlify.toml` ואת `netlify/` לתוך `ora148` ולעדכן את הנתיבים), או ליצור אתר Netlify נפרד לדף הנחיתה. ההחלטה קשורה לשאלה מה קורה לאתר הקיים בשורש.

## העלאה ל-Production: Vercel (חלופה)

1. מייבאים את הריפו ב-Vercel ומגדירים **Root Directory = `ora148`**. אין צורך ב-Build Command.
2. ב-Settings → Environment Variables מגדירים:
   | משתנה | חובה | תיאור |
   |---|---|---|
   | `LEAD_WEBHOOK_URL` | כן | כתובת Webhook שמקבלת את הליד כ-JSON (Make, Zapier, n8n, CRM) |
   | `LEAD_WEBHOOK_SECRET` | לא | נשלח בכותרת `X-Webhook-Secret` לאימות בצד המקבל |
   | `ALLOWED_ORIGIN` | לא | למשל `https://www.ora148.com`. בקשות ממקור אחר נדחות |
3. מחברים דומיין. Vercel מספק HTTPS, דחיסת Brotli ו-CDN.
4. אחרי חיבור הדומיין: מוסיפים `<link rel="canonical">` ומעדכנים `og:image` לכתובת מלאה ב-`index.html` (מסומנים ב-`TODO(domain)`), ומוסיפים שורת Sitemap ב-`robots.txt`.

אפשר גם Netlify או Cloudflare Pages. האתר הסטטי עובד כמו שהוא, ואת `api/lead.js` צריך להעביר לפורמט הפונקציות של הפלטפורמה (הלוגיקה זהה).

## טופס ואינטגרציות

**ברירת מחדל: Netlify Forms** (`formProvider: 'netlify'` ב-`config.js`). כל ליד נשמר ב-Netlify תחת **Forms → lead**, כולל פרמטרי UTM.
- אם לשונית Forms מבקשת, לוחצים **Enable form detection** ואז מריצים Deploy מחדש.
- כדי לקבל כל ליד למייל: Forms → Form notifications → Add notification → Email notification.
- כדי לעבור ל-CRM: משנים ל-`formProvider: 'webhook'` ומגדירים `LEAD_WEBHOOK_URL` (פרטים בהמשך).


**זרימת ליד:** טופס → `POST /api/lead` → (Netlify Function או Vercel Function) → ולידציה בשרת → `LEAD_WEBHOOK_URL` → CRM.

מה נשלח ל-Webhook:
```json
{ "source": "ora148-landing", "createdAt": "…", "name": "…", "phone": "0521234567", "email": "",
  "unit": "studio|one_bedroom|two_bedroom|penthouse|undecided",
  "privacyConsent": true, "marketingConsent": false,
  "attribution": { "utm_source": "…", "utm_campaign": "…", "gclid": "…", "landing_page": "…", "referrer": "…" } }
```

- **ולידציה:** בצד לקוח (הודעות בעברית, פוקוס לשדה הראשון השגוי) ובצד שרת.
- **ספאם:** שדה Honeypot, זמן מילוי מינימלי, ו-rate limit בסיסי לכל instance. לחסימה קשיחה יותר אפשר להוסיף Cloudflare Turnstile.
- **הסכמות:** אישור מדיניות פרטיות (חובה), והסכמה נפרדת לדיוור שיווקי (רשות), בהתאם לתיקון 40 לחוק התקשורת.
- **UTM:** פרמטרים מהביקור הראשון נשמרים ב-sessionStorage ומצורפים לליד.
- כפתורי "קבלו מחירון" בכל סוג דירה בוחרים מראש את הדירה בטופס.

## אנליטיקה

כל האירועים נדחפים ל-`window.dataLayer`: `cta_click`, `whatsapp_click`, `phone_click`, `form_start`, `form_submit`, `form_error`, `form_failed`, `generate_lead`, `scroll_depth` (25/50/75/100), `faq_open`, `unit_tab`.
לכל אירוע לחיצה מצורף פרמטר `cta` שמזהה את מיקום הכפתור, וזה מאפשר A/B testing ומדידה לפי מיקום.

כדי להפעיל כלי מעקב, ממלאים מזהים ב-`assets/js/config.js` (`gtmId`, `ga4Id`, `metaPixelId`, `googleAdsId` + `googleAdsLeadLabel`).
כל עוד המזהים ריקים, שום סקריפט צד שלישי לא נטען ושום באנר לא מוצג. ברגע שמוגדר מזהה, מופיע באנר הסכמה והכלים נטענים רק אחרי אישור.
`generate_lead` נשלח **רק** אחרי שהשרת אישר קבלת ליד, והוא האירוע הנכון להמרות ב-Google Ads ול-Lead ב-Meta.

## מערכת העיצוב

הטוקנים מוגדרים ב-`:root` שבראש `main.css`: צבעים (navy/gold/sand + סמנטיים), סקאלת טיפוגרפיה, ריווח, רדיוסים, צללים ותנועה.
פונטים: Frank Ruhl Libre לכותרות (סריף עברי, אופי יוקרתי) ו-Heebo לגוף.
נקודות שבירה (Mobile First): 480 / 768 / 1024. הדף נבדק ב-320, 375, 390 ו-1440 בלי גלילה אופקית.

## Beyond the Horizon: השכבה הקולנועית

השכבה הזו היא שיפור בלבד. בלעדיה הדף שלם, קריא וממיר. היא נטענת רק אחרי שהדף אינטראקטיבי (`main.js` → `assets/js/fx/cinema.js`).

| קובץ | תפקיד |
|---|---|
| `assets/js/fx/gl.js` | WebGL בלי ספרייה: shader לפתיחה (מצלמת עומק 2.5D, מעבר משקיעה ללילה, אור שעוקב אחרי הסמן או האצבע, כוכבים וחלקיקי אור) ו-shader למים בבריכה (גלים, נצנוצים וטבעות במגע) |
| `assets/js/fx/cinema.js` | סצנות הגלילה (GSAP + ScrollTrigger): פתיחה, "המעבר" (מפה עם מצלמה שמתאימה את עצמה למסך), סרט החללים, טיפוגרפיה נעה, שמש בכותרת, החלון שנדלק, כפתורים מגנטיים, נקודות עניין, עדשה על התוכניות והשוואת שטחים |
| `assets/img/fx/hero-maps*.webp` | מפות נתונים לפתיחה (R = עומק, G = פסי תאורה, A = שמיים). נבנו מההדמיה עצמה, ללא איבוד מידע |
| `assets/img/fx/pool-maps.webp` | מסכת המים בבריכה |
| `assets/img/fx/med-land.svg` | קו החוף מ-Natural Earth 1:10m (נחלת הכלל) |
| `assets/img/hero-night-*` | גרסת לילה מחושבת מראש, לסיום ולמכשירים ללא WebGL |
| `assets/vendor/` | GSAP 3.12.7, ScrollTrigger, Lenis 1.1.20 (פרטים ב-`vendor/README.md`) |

**התאמה למכשיר:**
- **מכשיר חזק:** איכות מלאה.
- **מכשיר בינוני:** רזולוציה מופחתת, בלי כוכבים וחלקיקים.
- **מכשיר חלש או מצב חיסכון בנתונים:** בלי WebGL, ובמקומו מעבר בין תמונות.
- **`prefers-reduced-motion`:** אין אנימציות ואין נעילת מסך. המפה, נקודות העניין והחלון המואר מוצגים במצב הסופי.
- **מתי ה-WebGL פועל:** רק כשהסצנה על המסך, ונעצר כשהלשונית ברקע.
- **Lenis (גלילה רכה):** רק במכשירים עם עכבר. במגע נשארת הגלילה הטבעית.

## בדיקות שבוצעו

- Lighthouse על שרת מקומי **בלי דחיסה ובלי cache** (התנאים ב-Production טובים יותר):
  - מובייל: Performance 92 · Accessibility 100 · Best Practices 100 · SEO 100 · LCP 3.2s (סימולציה) · CLS 0.026 · TBT 0ms
  - דסקטופ: Performance 100 · Accessibility 97 · Best Practices 100 · SEO 100 · LCP 0.7s · CLS 0
  - ההערה היחידה בנגישות בדסקטופ היא false positive: הכלי מודד את הניווט הלבן מול רקע הדף, אבל בפועל הוא מוצג מעל תמונת ה-Hero הכהה.
  - **LCP במובייל לא עומד עדיין ביעד של 2.5s בבדיקה המקומית.** צריך למדוד שוב אחרי פריסה (PageSpeed Insights) עם דחיסה ו-CDN.
- Playwright: תפריט מובייל (פתיחה, Esc, מלכודת פוקוס), טאבים עם מקלדת (RTL), FAQ, בחירה מוקדמת של דירה בטופס, ולידציה, מצב שגיאה, מצב הצלחה (עם endpoint מדומה), ובלי שגיאות JS בקונסול.
- מתאמי Vercel ו-Netlify: נבדקו 405, 503 (בלי webhook), 400 (JSON שבור או honeypot), 422 (שדות לא תקינים), ו-200 עם העברה ל-webhook (כולל גוף בקידוד base64 ב-Netlify).
- Deploy Preview ב-Netlify נבנה בהצלחה. לא יכולתי לפתוח אותו מסביבת העבודה, ולכן לא נבדק שם בדפדפן.
- **לא נבדק:** קורא מסך אמיתי (NVDA/VoiceOver), Safari/iOS אמיתי, ושליחה ל-CRM אמיתי.

## ✅ לפני העלייה לאוויר: פרטים הדורשים השלמה

**תוכן ונתונים**
- [ ] **תוכנית דירת Two Bedroom.** במצגת מופיעה אותה תוכנית כמו ב-One Bedroom, ולכן בדף מוצג placeholder.
- [ ] אימות מקורות לנתונים: +55% בלרנקה ו-+70% בלימסול (5 שנים), 6.3% עליית מחירים, 4.5 מיליון תיירים ו-12.2%, €6.5B, תשואה של 5%–7%. במצגת יש מקורות רק לחלקם.
- [ ] אישור הניסוח "מימון עד 100%" מול הבנקים (Bank of Cyprus, הפועלים, לאומי), ואישור שמותר להזכיר אותם בשמם.
- [ ] אישור הניסוח "חשבון נאמנות" ו"רישום בטאבו" מול עורך הדין.
- [ ] שטחי הפנטהאוזים ומספר היחידות.
- [ ] כתובת מדויקת או מיקום על מפה (אם רוצים להוסיף מפה).
- [ ] המלצות לקוחות אמיתיות (מבניין A) עם אישור לפרסום. לא נוספו המלצות כי לא סופקו.
- [ ] אישור חברי הצוות לפרסום התמונות והביוגרפיות.

**עסקי ומשפטי**
- [ ] שם הישות המשפטית ומספר ח.פ. (פוטר, מדיניות פרטיות).
- [ ] השלמת מדיניות פרטיות והצהרת נגישות (מסומנות בצהוב), ובדיקה משפטית.
- [ ] **מספר הוואטסאפ.** כרגע מוגדר המספר של איתמר כהן (`config.js`). יש לאשר.
- [ ] כתובת מייל עסקית לאיתמר במקום כתובת Gmail (מומלץ).
- [ ] רשתות חברתיות, אם קיימות (לא נוספו קישורים כדי לא ליצור קישורים שבורים).

**טכני**
- [ ] הגדרת `LEAD_WEBHOOK_URL` וחיבור ל-CRM, ושליחת ליד בדיקה.
- [ ] דומיין, canonical, og:image עם כתובת מלאה, ושורת Sitemap.
- [ ] מזהי GTM / GA4 / Meta Pixel / Google Ads ב-`config.js`.
- [ ] מדידה מחודשת של Lighthouse ו-Core Web Vitals אחרי הפריסה.
