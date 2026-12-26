# LoveNote

אפליקציית iPhone לשניים: מציירים פתק, והוא מופיע בווידג'ט במסך הבית של הצד השני.

**מתחילים כאן:** [docs/1-SETUP.md](docs/1-SETUP.md) (הגדרה), ואז [docs/2-TESTFLIGHT.md](docs/2-TESTFLIGHT.md) (התקנה בשני הטלפונים).

| מסמך | מה יש בו |
|---|---|
| [docs/1-SETUP.md](docs/1-SETUP.md) | כל מה שצריך לעשות פעם אחת: Apple, ‏Firebase, ‏Xcode |
| [docs/2-TESTFLIGHT.md](docs/2-TESTFLIGHT.md) | התקנה באייפון שלך ובאייפון השני |
| [docs/3-HOW-IT-WORKS.md](docs/3-HOW-IT-WORKS.md) | ארכיטקטורה, מהירות עדכון, מגבלות של Apple, אבטחה |
| [docs/4-TESTING.md](docs/4-TESTING.md) | מה נבדק אוטומטית, ומה בודקים ביד על שני מכשירים |

**גרסה חינמית, בלי מנוי Apple ובלי Mac:** [free/README.md](free/README.md). רצה בתוך אפליקציית Scriptable, עם אותו עיצוב.

## מבנה התיקיות

```
lovenote/
├── LoveNote.xcodeproj          הפרויקט שפותחים ב-Xcode
├── Config/LoveNote.xcconfig    מזהים וגרסה (הפרטים שלך נשמרים ב-Local.xcconfig)
├── Shared/                     קוד משותף לאפליקציה ולווידג'ט: פתק, צבעים, App Group, לקוח HTTP
├── App/
│   ├── Core/                   חיבור ל-Firebase, מצב האפליקציה, תור שליחה, ציור משותף
│   ├── Drawing/                מנוע הציור: מודל, רינדור, משטח מגע
│   ├── Screens/                כל המסכים
│   ├── Components/             רכיבי ממשק משותפים
│   └── Resources/              אייקון, גופן כתב יד עברי, הצהרת פרטיות
├── Widget/                     Widget Extension: ‏3 גדלים, כפתור לב (App Intent), ‏WidgetKit Push
├── NotificationService/        Notification Service Extension: מרענן את הווידג'ט כשמגיעה התראה
├── Tests/                      בדיקות יחידה ובדיקות "שני טלפונים"
├── UITests/                    מסע מלא באפליקציה
├── firebase/
│   ├── database.rules.json     כללי אבטחה למסד הנתונים
│   ├── storage.rules           כללי אבטחה לציורים
│   ├── functions/              Cloud Functions: הזמנות, התראות, תזמון, הזנת הווידג'ט
│   ├── hosting/                דף ההזמנה ו-Universal Links
│   └── tests/                  בדיקות שרת ואבטחה
└── scripts/                    הגדרה בלחיצה כפולה, יצירת הפרויקט מחדש, בדיקות CI
```
