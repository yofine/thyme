#!/bin/sh
# Compile shared SwiftUI code for a macOS preview. This does not validate the iOS target.
set -eu
STARLIGHT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STARLIGHT_BUILD="$STARLIGHT_ROOT/.build"
mkdir -p "$STARLIGHT_BUILD/StarlightPreview.app/Contents/MacOS" "$STARLIGHT_BUILD/swift-modules" "$STARLIGHT_BUILD/StarlightPreview.app/Contents/Resources"
"$STARLIGHT_ROOT/scripts/bundle-agent.sh"
cp "$STARLIGHT_ROOT/ios/Starlight/agent-runtime.tar.gz" "$STARLIGHT_BUILD/StarlightPreview.app/Contents/Resources/"
cp "$STARLIGHT_ROOT/ios/Starlight/Assets.xcassets/AhaMark.imageset/AhaMark.png" "$STARLIGHT_BUILD/StarlightPreview.app/Contents/Resources/AhaMark.png"
python3 - "$STARLIGHT_BUILD" <<'PY'
import json, pathlib, plistlib, sys
build=pathlib.Path(sys.argv[1])
# Some CLT installations expose SwiftBridging twice. Hide only the obsolete duplicate
# inside this compilation's VFS; do not modify the installed toolchain.
old=pathlib.Path('/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap')
new=old.with_name('bridging.modulemap')
roots=[]
if old.exists() and new.exists() and 'SwiftBridging' in old.read_text() and 'SwiftBridging' in new.read_text():
    empty=build/'empty.modulemap'; empty.write_text('')
    roots=[{'type':'file','name':str(old),'external-contents':str(empty)}]
(build/'swift-vfs.json').write_text(json.dumps({'version':0,'roots':roots}))
info={'CFBundleIdentifier':'app.starlight.native-preview','CFBundleName':'aha Preview','CFBundleExecutable':'StarlightPreview','CFBundlePackageType':'APPL','NSHighResolutionCapable':True,'NSCalendarsFullAccessUsageDescription':'仅在确认后读取日历。','NSRemindersFullAccessUsageDescription':'仅在确认后创建提醒。','NSAppTransportSecurity':{'NSAllowsLocalNetworking':True}}
with (build/'StarlightPreview.app/Contents/Info.plist').open('wb') as f: plistlib.dump(info,f)
PY
swift build --package-path "$STARLIGHT_ROOT/ios" --scratch-path "$STARLIGHT_BUILD/preview-package" -Xswiftc -vfsoverlay -Xswiftc "$STARLIGHT_BUILD/swift-vfs.json"
cp "$STARLIGHT_BUILD/preview-package/debug/StarlightPreview" "$STARLIGHT_BUILD/StarlightPreview.app/Contents/MacOS/StarlightPreview"
printf 'Native macOS preview built: %s\n' "$STARLIGHT_BUILD/StarlightPreview.app"
