#!/bin/sh
set -eu
STARLIGHT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STARLIGHT_DEVICE=${1:-}
if [ -z "$STARLIGHT_DEVICE" ]; then
  STARLIGHT_DEVICE=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=[x for v in json.load(sys.stdin)["devices"].values() for x in v if x.get("isAvailable") and x["name"].startswith("iPhone")]; d.sort(key=lambda x:x["state"]!="Booted"); print(d[0]["udid"] if d else "")')
fi
if [ -z "$STARLIGHT_DEVICE" ]; then
  printf 'No iPhone simulator is installed. Install iOS in Xcode Settings > Components.\n' >&2
  exit 1
fi
mkdir -p "$STARLIGHT_ROOT/.build"
"$STARLIGHT_ROOT/scripts/bundle-agent.sh"
python3 "$STARLIGHT_ROOT/scripts/generate-ios-project.py"
xcodebuild -project "$STARLIGHT_ROOT/ios/Starlight.xcodeproj" -scheme Starlight -configuration Debug -destination "platform=iOS Simulator,id=$STARLIGHT_DEVICE" -derivedDataPath "$STARLIGHT_ROOT/.build/ios" build > "$STARLIGHT_ROOT/.build/ios-build.log" 2>&1 || { tail -n 35 "$STARLIGHT_ROOT/.build/ios-build.log"; exit 1; }
STARLIGHT_STATE=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(x["state"] for v in d["devices"].values() for x in v if x["udid"]==sys.argv[1]))' "$STARLIGHT_DEVICE")
if [ "$STARLIGHT_STATE" != Booted ]; then xcrun simctl boot "$STARLIGHT_DEVICE"; fi
xcrun simctl bootstatus "$STARLIGHT_DEVICE" -b
xcrun simctl install "$STARLIGHT_DEVICE" "$STARLIGHT_ROOT/.build/ios/Build/Products/Debug-iphonesimulator/thyme.app"
xcrun simctl launch "$STARLIGHT_DEVICE" app.starlight.ios
open -a Simulator --args -CurrentDeviceUDID "$STARLIGHT_DEVICE"
printf 'thyme installed on simulator %s.\n' "$STARLIGHT_DEVICE"
