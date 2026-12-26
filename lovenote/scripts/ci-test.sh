#!/bin/bash
# Runs unit, two-phone and UI tests on a simulator against the local Firebase emulators.
set -uo pipefail
cd "$(dirname "$0")/.."
UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
pick=[(k,x['udid'],x['name']) for k,v in d.items() if 'iOS' in k for x in v if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'Max' not in x['name']]
print(sorted(pick)[-1][1])")
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b > /dev/null

export PATH="$PWD/firebase/tests/node_modules/.bin:$PATH"
export FUNCTIONS_DISCOVERY_TIMEOUT=180 # slow CI machines
node firebase/tests/prepare.js
(cd firebase && DATABASE_URL=https://demo-lovenote-default-rtdb.firebaseio.com \
  firebase emulators:start --project demo-lovenote --only auth,database,storage,functions > ../emulators.log 2>&1) &
for _ in $(seq 240); do
  grep -q 'All emulators ready' emulators.log && grep -q 'Loaded functions definitions' emulators.log && break
  sleep 1
done
grep -vE '^>|Beginning|Finished' emulators.log | tail -25
[ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:5001/demo-lovenote/europe-west1/api/feed)" = 401 ] || { echo "functions emulator is not answering"; exit 1; }

rm -f firebase/tests/partner-code.txt
node firebase/tests/partner.js > partner.log 2>&1 &
PARTNER=$!
for _ in $(seq 60); do [ -s firebase/tests/partner-code.txt ] && break; sleep 1; done

export TEST_RUNNER_LN_EMULATOR_HOST=127.0.0.1
export TEST_RUNNER_LN_PARTNER_CODE="$(cat firebase/tests/partner-code.txt)"
xcodebuild test-without-building -project LoveNote.xcodeproj -scheme LoveNote -destination "id=$UDID" \
  -derivedDataPath build -clonedSourcePackagesDirPath ~/spm -resultBundlePath result.xcresult \
  -parallel-testing-enabled NO > test.log 2>&1
STATUS=$?
grep -E "Test Case .*(passed|failed|skipped)|error:|LN_LATENCY|LN_RETRY|LN_TREE|\*\* TEST" test.log | sort -u
if [ $STATUS -eq 0 ]; then wait $PARTNER; STATUS=$?; else kill $PARTNER 2>/dev/null; fi
cat partner.log
echo "--- functions"; grep -E 'redeemInvite|createInvite|ERROR|rror:' emulators.log | cut -c1-300 | tail -30
pkill -f 'emulators:start' || true
exit $STATUS
