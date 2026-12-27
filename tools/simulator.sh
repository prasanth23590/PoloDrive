#!/bin/bash
# Simulator check on a Mac. Takes pictures of the screens with made-up trips, then records a simulated drive with the app in the background and
# ends the app in the middle of it. The simulator cannot prove background recording on a locked iPhone, motion sensors or CarPlay.
set -eu
UDID=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; c=[x for r,v in sorted(d.items()) if 'iOS' in r for x in v if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'Max' not in x['name']]; print(c[-1]['udid'])")
xcrun simctl boot "$UDID" & xcodebuild build -project PoloDrive.xcodeproj -scheme PoloDrive -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO > simulator-build.log 2>&1 \
  || { grep -E "error:" simulator-build.log | sort -u | head -40; exit 1; }
wait; xcrun simctl bootstatus "$UDID" > /dev/null
BID=app.polodrive.personal
mkdir -p shots; xcrun simctl install "$UDID" build/Build/Products/Debug-iphonesimulator/PoloDrive.app
xcrun simctl privacy "$UDID" grant location-always "$BID"
stop () { xcrun simctl terminate "$UDID" "$BID" 2> /dev/null || true; }
open_app () { stop; xcrun simctl launch "$UDID" "$BID" -AppleLocale en_IN "$@" > /dev/null; }
snap () { xcrun simctl io "$UDID" screenshot "shots/$1.png" 2> /dev/null; }

xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100
open_app -demo; sleep 12      # the first launch is slow
for mode in light dark; do
  xcrun simctl ui "$UDID" appearance $mode
  open_app -demo -tab home; sleep 6; snap "home-$mode"
  open_app -demo -tab trips; sleep 8; snap "trips-$mode"
  open_app -demo -tab trips -trip; sleep 9; snap "trip-$mode"
  open_app -demo -tab settings; sleep 3; snap "settings-$mode"
done
stop

echo "--- a drive that nothing announces: the app must notice it by itself"
DATA="$(xcrun simctl get_app_container "$UDID" "$BID" data)/Library/Application Support/PoloDrive"
xcrun simctl location "$UDID" set 12.9756,77.6068; open_app; sleep 5; xcrun simctl launch "$UDID" com.apple.Preferences > /dev/null; sleep 5
xcrun simctl location "$UDID" start --speed=20 --interval=1 12.9756,77.6068 12.9760,77.6500 12.9900,77.6600
sleep 150; cp "$DATA/state.log" detect.log; cat detect.log
grep -q "DRIVE found" detect.log && echo "undeclared drive: noticed" || echo "undeclared drive: NOT noticed"
xcrun simctl location "$UDID" clear; stop; rm -rf "$DATA"

echo "--- a drive of about 2.5 minutes, east through Bengaluru at 15 m/s"
xcrun simctl location "$UDID" start --speed=15 --interval=1 12.9756,77.6068 12.9760,77.6500 12.9900,77.6600
open_app -intent start; sleep 15; snap drive
xcrun simctl launch "$UDID" com.apple.Preferences > /dev/null      # the app goes to the background
sleep 55; stop; echo "ended in the middle"; sleep 14
xcrun simctl launch "$UDID" "$BID" > /dev/null; sleep 65; snap drive-after-kill
open_app -intent end
for _ in $(seq 30); do grep -q SAVED "$DATA/state.log" && break; sleep 2; done; sleep 2; snap drive-saved     # a slow Mac needs a while to open the app
xcrun simctl location "$UDID" clear
DATA="$(xcrun simctl get_app_container "$UDID" "$BID" data)/Library/Application Support/PoloDrive"
cp "$DATA/state.log" drive.log; cat drive.log; cat "$DATA"/Trips/*/trip.json; echo
for word in BEGIN RECOVER CONTINUES SAVED; do grep -q "$word" drive.log || { echo "MISSING in the log: $word"; exit 1; }; done
[ "$(grep -c BEGIN drive.log)" = 1 ] || { echo "The drive was split"; exit 1; }
echo "simulator check passed"
