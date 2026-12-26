# הגדרה, צעד אחר צעד

עושים את זה פעם אחת. לא צריך ידע בתכנות. אם משהו לא נראה כמו שכתוב כאן, עוצרים ושולחים צילום מסך.

## מה צריך לפני שמתחילים

| מה | פרטים |
|---|---|
| מחשב Mac עם **Xcode 26.2 ומעלה** | מתקינים מה-App Store. אי אפשר לבנות אפליקציית iPhone בלי Mac |
| חברות ב-**Apple Developer Program** | ‏99$ לשנה. חובה בשביל התחברות עם Apple, התראות ו-TestFlight |
| חשבון Google | בשביל Firebase |
| **Node.js** (גרסת LTS) | מתקינים מ-[nodejs.org](https://nodejs.org) |
| שני מכשירי iPhone עם **iOS 17 ומעלה** | ב-iOS 26 ומעלה הווידג'ט מתעדכן בדרך הישירה ביותר |

**עלות Firebase:** ‏Cloud Functions ו-Storage דורשים תוכנית Blaze (תשלום לפי שימוש, עם כרטיס אשראי). השימוש של זוג אחד קטן מאוד, אבל אין התחייבות לאפס. בשלב 3 מגדירים התראת תקציב.

---

## שלב 1: בוחרים מזהה לאפליקציה

ממציאים **Bundle ID** באנגלית, ייחודי לכם. למשל `com.cohen.lovenote`. רושמים אותו, משתמשים בו בכל השלבים.

## שלב 2: Apple

1. נכנסים ל-[developer.apple.com/account](https://developer.apple.com/account) ונרשמים ל-Apple Developer Program, אם עוד לא. האישור יכול לקחת עד יומיים.
2. גוללים ל-**Membership details** ורושמים את ה-**Team ID** (עשרה תווים).
3. לוחצים **Certificates, Identifiers & Profiles** ואז **Keys** ואז **+**.
4. שם: `LoveNote Push`. מסמנים **Apple Push Notifications service (APNs)**.
5. לוחצים **Configure** ובוחרים Environment: **Sandbox & Production**, ו-Key Restriction: **Team Scoped (All Topics)**. שומרים.
6. לוחצים **Continue**, ‏**Register**, ואז **Download**. נשמר קובץ בשם `AuthKey_XXXXXXXXXX.p8`.
7. רושמים את ה-**Key ID**.

> הקובץ `.p8` הוא סוד, ואפשר להוריד אותו פעם אחת בלבד. שומרים במקום בטוח ולא שולחים לאף אחד.

## שלב 3: Firebase

1. נכנסים ל-[console.firebase.google.com](https://console.firebase.google.com) ולוחצים **Create a project**. שם: `LoveNote`. אין צורך ב-Google Analytics.
2. בגלגל השיניים ← **Project settings**, רושמים את ה-**Project ID**.
3. למטה משמאל לוחצים **Upgrade** ובוחרים **Blaze**. מגדירים התראת תקציב, למשל 5$.
4. **Authentication** ← **Get started** ← **Apple** ← **Enable** ← **Save**. את השדות הנוספים אפשר להשאיר ריקים.
5. **Realtime Database** ← **Create Database** ← מיקום **Belgium (europe-west1)** ← **Locked mode** ← **Enable**.
   המיקום חייב להיות europe-west1, כי גם השרת מוגדר לשם.
6. **Storage** ← **Get started** ← מיקום **europe-west1** ← **Production mode** ← **Create**.
7. ‏**Project settings** ← **Your apps** ← סמל iOS. מזינים את ה-Bundle ID משלב 1, לוחצים **Register app**.
8. לוחצים **Download GoogleService-Info.plist**. על שאר המסכים אפשר ללחוץ Next עד הסוף.
9. גוררים את הקובץ לתיקייה `lovenote/App`. השם חייב להיות בדיוק `GoogleService-Info.plist`, בלי ‎(1)‎.

חשוב: מורידים את הקובץ **אחרי** שלבים 5 ו-6.

## שלב 4: מורידים את הקוד

1. בדף הפרויקט ב-GitHub בוחרים את הענף עם LoveNote, לוחצים **Code** ואז **Download ZIP**.
2. פותחים את ה-ZIP ומעבירים את התיקייה `lovenote` למסמכים.

## שלב 5: מעלים את השרת

1. ב-Finder נכנסים ל-`lovenote/scripts` ולוחצים לחיצה כפולה על **setup.command**.
   - אם macOS חוסם: **System Settings** ← **Privacy & Security** ← למטה **Open Anyway**.
2. מקלידים את ארבעת הפרטים שרשמתם: Team ID, ‏Bundle ID, ‏Key ID, ‏Project ID.
3. על השאלה אם להעלות את השרת עונים `y`, וגוררים לחלון את קובץ ה-`.p8`.
4. נפתח דפדפן להתחברות ל-Google. מאשרים.
5. מחכים ל-**Deploy complete!**. בפעם הראשונה זה לוקח כמה דקות.

אם ההעלאה הראשונה נכשלת עם הודעה על Eventarc או permissions, מחכים חמש דקות ומפעילים שוב. Google צריכה זמן להפעיל את השירותים. אם מופיעה שאלה על cleanup policy, עונים `1`.

## שלב 6: Xcode

1. לחיצה כפולה על `LoveNote.xcodeproj`. מחכים שיסתיים **Resolving Package Graph**.
2. **Xcode** ← **Settings** ← **Accounts** ← **+** ← מתחברים עם חשבון ה-Apple Developer.
3. בצד לוחצים על הסמל הכחול **LoveNote**, ואז על הלשונית **Signing & Capabilities**.
4. עוברים על שלושת ה-Targets: ‏**LoveNote**, ‏**LoveNoteWidget**, ‏**LoveNoteNotifications**. בכל אחד מוודאים ש-**Automatically manage signing** מסומן ואין שגיאה אדומה. ‏Xcode רושם לבד את ההרשאות אצל Apple.

ההרשאות כבר מוגדרות בקוד. ככה זה צריך להיראות:

| Target | Capabilities |
|---|---|
| LoveNote | Push Notifications, ‏App Groups, ‏Sign in with Apple, ‏Associated Domains, ‏Background Modes |
| LoveNoteWidget | Push Notifications, ‏App Groups |
| LoveNoteNotifications | App Groups |

ה-App Group נקרא `group.` ואחריו ה-Bundle ID שלכם, וזהה בשלושתם.

## שלב 7: הרצה ראשונה

1. מחברים את האייפון בכבל. באייפון: **הגדרות** ← **פרטיות ואבטחה** ← **מצב מפתחים** ← מפעילים.
2. למעלה ב-Xcode בוחרים את האייפון ולוחצים ▶.
3. מתחברים עם Apple, בוחרים שם, ומאשרים התראות.

עובד? ממשיכים ל-[TestFlight](2-TESTFLIGHT.md), וכך מתקינים גם בטלפון השני.

---

## לא חובה: ביטול הקשר עם Apple במחיקת חשבון

מחיקת חשבון עובדת גם בלי זה. כדי ש-Apple תסיר גם את האפליקציה מרשימת "כניסה עם Apple", ממלאים ב-Firebase ← Authentication ← Apple את החלק **OAuth code flow configuration**, עם מפתח נוסף מסוג Sign in with Apple. צריך את זה אם מפרסמים את האפליקציה לציבור ב-App Store.
