# התקנה בשני הטלפונים עם TestFlight

TestFlight היא הדרך הרשמית של Apple להתקין אפליקציה בלי לפרסם אותה בחנות.

## א. יוצרים את האפליקציה ב-App Store Connect

1. נכנסים ל-[appstoreconnect.apple.com](https://appstoreconnect.apple.com) ← **Apps** ← **+** ← **New App**.
2. Platform: ‏iOS. ‏Name: שם ייחודי, למשל `LoveNote Cohen` (השם LoveNote לבד כנראה תפוס). ‏Primary Language: ‏Hebrew. ‏Bundle ID: זה שבחרתם. ‏SKU: `lovenote`.
3. לוחצים **Create**.

## ב. מעלים גרסה מ-Xcode

1. למעלה, במקום שם הטלפון, בוחרים **Any iOS Device (arm64)**.
2. בתפריט: **Product** ← **Archive**. מחכים שייפתח חלון.
3. לוחצים **Distribute App** ← **App Store Connect** ← **Distribute**.
4. מחכים כרבע שעה עד שהגרסה מופיעה ב-App Store Connect בלשונית **TestFlight**.

בכל העלאה נוספת צריך להגדיל את `CURRENT_PROJECT_VERSION` בקובץ `Config/LoveNote.xcconfig` (מ-1 ל-2 וכן הלאה).

## ג. מזמינים את שניכם

1. ב-App Store Connect: **Users and Access** ← **+**. מוסיפים את האימייל של ה-Apple Account של הצד השני, בתפקיד **Customer Support**. מאשרים את ההזמנה שמגיעה במייל.
2. באפליקציה ← לשונית **TestFlight** ← ליד **Internal Testing** לוחצים **+** ← שם הקבוצה `אנחנו`.
3. מוסיפים את שניכם לקבוצה, ואת הגרסה. לבודקים פנימיים אין צורך באישור של Apple.

## ד. בכל אחד מהטלפונים

1. מתקינים את **TestFlight** מה-App Store.
2. פותחים את ההזמנה מהמייל, לוחצים **View in TestFlight** ואז **Install**.
3. פותחים את LoveNote, מתחברים עם Apple, בוחרים שם.
4. בטלפון אחד: **יצירת קוד הזמנה**. בטלפון השני: סורקים את ה-QR או מקלידים את הקוד.
5. בשני הטלפונים מאשרים **התראות**. זה חשוב גם לעדכון הווידג'ט.
6. בשני הטלפונים מוסיפים את הווידג'ט: לחיצה ארוכה על מסך הבית ← עריכה ← הוספת וידג'ט ← LoveNote.

## כדאי לדעת

- גרסת TestFlight תקפה ל-**90 יום**. לפני שהיא פגה מעלים גרסה חדשה (שלב ב'), והפתקים נשארים.
- רוצים התקנה קבועה? אפשר להגיש ל-App Store, או לבקש מ-Apple הפצה כ-**Unlisted App**, שזמינה רק למי שיש לו קישור. שתיהן עוברות בדיקה של Apple.
