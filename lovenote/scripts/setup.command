#!/bin/bash
# הגדרת LoveNote. מפעילים בלחיצה כפולה מתוך ה-Finder.
# Writes your identifiers to local files, and (optionally) deploys the server to Firebase.
set -euo pipefail
cd "$(dirname "$0")/.."

ask() { # ask VAR "question" "regex" "hint"
  local value=""
  while true; do
    read -r -p "$2: " value
    value="$(echo "$value" | tr -d '[:space:]')"
    [[ "$value" =~ $3 ]] && break
    echo "   ✗ $4"
  done
  printf -v "$1" '%s' "$value"
}

echo
echo "LoveNote – הגדרה חד-פעמית"
echo "--------------------------"
ask TEAM   "Team ID (עשרה תווים, מ-developer.apple.com/account)" '^[A-Z0-9]{10}$' "צריך להיות בדיוק עשרה תווים, אותיות גדולות וספרות"
ask BUNDLE "Bundle ID (למשל com.cohen.lovenote)" '^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9-]+){2,}$' "שלושה חלקים באנגלית עם נקודות ביניהם"
ask KEYID  "Key ID של מפתח ה-APNs (עשרה תווים)" '^[A-Z0-9]{10}$' "צריך להיות בדיוק עשרה תווים"
ask PROJECT "Project ID ב-Firebase" '^[a-z][a-z0-9-]{4,29}$' "אותיות קטנות באנגלית, ספרות ומקפים"

PLIST="App/GoogleService-Info.plist"
if [ -f "$PLIST" ]; then
  FILE_BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "$PLIST")
  FILE_PROJECT=$(/usr/libexec/PlistBuddy -c 'Print :PROJECT_ID' "$PLIST")
  if [ "$FILE_BUNDLE" != "$BUNDLE" ] || [ "$FILE_PROJECT" != "$PROJECT" ]; then
    echo "✗ הקובץ GoogleService-Info.plist שייך ל-$FILE_BUNDLE / $FILE_PROJECT ולא למה שהוקלד. מתקנים ומפעילים שוב."
    exit 1
  fi
else
  echo "✗ חסר הקובץ App/GoogleService-Info.plist (שלב 3 במדריך)."
  exit 1
fi

cat > Config/Local.xcconfig <<CONF
LN_TEAM_ID = $TEAM
LN_BUNDLE_ID = $BUNDLE
LN_LINK_DOMAIN = $PROJECT.web.app
CONF
cat > firebase/functions/.env <<CONF
APNS_KEY_ID=$KEYID
APNS_TEAM_ID=$TEAM
APP_BUNDLE_ID=$BUNDLE
CONF
cat > firebase/hosting/.well-known/apple-app-site-association <<CONF
{
  "applinks": {
    "details": [
      { "appIDs": ["$TEAM.$BUNDLE"], "components": [{ "/": "/join", "comment": "Invite links" }] }
    ]
  }
}
CONF
echo "✓ הפרטים נשמרו"

if ! command -v node >/dev/null; then
  echo "✗ חסר Node.js. מתקינים מ-https://nodejs.org (גרסת LTS) ומפעילים שוב."
  exit 1
fi

read -r -p "להעלות עכשיו את השרת ל-Firebase? (y/n): " GO
[ "$GO" = "y" ] || { echo "אפשר להפעיל שוב בכל זמן."; exit 0; }

P8=""
while [ ! -f "$P8" ]; do
  read -r -p "גוררים לכאן את קובץ המפתח AuthKey_XXXX.p8 ולוחצים Enter: " P8
  P8="${P8%"${P8##*[![:space:]]}"}"   # trailing space added by Finder
  P8="${P8//\\/}"; P8="${P8%\'}"; P8="${P8#\'}"
done
grep -q "BEGIN PRIVATE KEY" "$P8" || { echo "✗ זה לא קובץ מפתח של Apple."; exit 1; }

FB="npx --yes firebase-tools@16"
cd firebase
(cd functions && npm install --no-audit --no-fund)
$FB login
$FB functions:secrets:set APNS_KEY --data-file "$P8" --project "$PROJECT"
$FB deploy --project "$PROJECT" --only database,storage,hosting,functions
echo
echo "✓ השרת באוויר. עכשיו פותחים את LoveNote.xcodeproj ב-Xcode וממשיכים לשלב 6 במדריך."
