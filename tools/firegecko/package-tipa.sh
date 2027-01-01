#!/bin/sh
# Packages the Firefox-based FireGecko archive as a TrollStore .tipa:
# FireGecko identifiers, ptrace JIT helper, private entitlements (ldid),
# Gecko helper extension, stripped binaries.
# Usage: package-tipa.sh <path/to/archive.xcarchive>
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
ARCHIVE="$1"
DIST_DIR="$ROOT_DIR/dist"
WORK_DIR="$DIST_DIR/FireGecko"
ENTITLEMENTS="$ROOT_DIR/tools/firegecko/entitlements"
PLIST_BUDDY=/usr/libexec/PlistBuddy
# Version shown in the app and in the package name.
FIREGECKO_VERSION="1.7.4"
OUTPUT="$DIST_DIR/FireGecko-$FIREGECKO_VERSION-TrollStore.tipa"

BUNDLE_ID="com.1992ade.firegecko"
APP_NAME_OUT="FireGecko.app"
# Gecko looks the helper up under this name (patches/ipc/glue/NSExtensionUtils.mm).
HELPER="Reynard Helper.appex"

APP_PATH="$(find "$ARCHIVE/Products/Applications" -maxdepth 1 -type d -name '*.app' | head -n 1)"
[ -n "$APP_PATH" ] || { echo "no .app in $ARCHIVE"; exit 1; }

rm -rf "$WORK_DIR" "$DIST_DIR"/FireGecko-*TrollStore.tipa
mkdir -p "$WORK_DIR/Payload"
cp -R "$APP_PATH" "$WORK_DIR/Payload/$APP_NAME_OUT"
APP="$WORK_DIR/Payload/$APP_NAME_OUT"
EXECUTABLE="$($PLIST_BUDDY -c 'Print :CFBundleExecutable' "$APP/Info.plist")"

# Firefox's own extensions (share, widgets, notifications, credentials) need app
# groups and provisioning; only the Gecko helper is kept for the TrollStore build.
for plugin in "$APP/PlugIns/"*.appex; do
	[ "$(basename "$plugin")" = "$HELPER" ] || rm -rf "$plugin"
done
[ -d "$APP/PlugIns/$HELPER" ] || { echo "missing $HELPER"; exit 1; }
rm -rf "$APP/Watch" "$APP/AppClips"

# Own identity, so FireGecko installs next to Firefox (TrollStore error 171).
$PLIST_BUDDY -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Info.plist"
$PLIST_BUDDY -c "Set :CFBundleDisplayName FireGecko" "$APP/Info.plist" 2>/dev/null \
	|| $PLIST_BUDDY -c "Add :CFBundleDisplayName string FireGecko" "$APP/Info.plist"
$PLIST_BUDDY -c "Set :CFBundleName FireGecko" "$APP/Info.plist" 2>/dev/null \
	|| $PLIST_BUDDY -c "Add :CFBundleName string FireGecko" "$APP/Info.plist"
$PLIST_BUDDY -c "Set :AppIdentifierPrefix FIREGECKO" "$APP/Info.plist" 2>/dev/null \
	|| $PLIST_BUDDY -c "Add :AppIdentifierPrefix string FIREGECKO" "$APP/Info.plist"
$PLIST_BUDDY -c "Set :CFBundleIdentifier $BUNDLE_ID.Helper" "$APP/PlugIns/$HELPER/Info.plist"

# FireGecko's own version (Firefox's version number stays in the build only).
FIREGECKO_BUILD="${GITHUB_RUN_NUMBER:-1}"
for plist in "$APP/Info.plist" "$APP/PlugIns/$HELPER/Info.plist"; do
	$PLIST_BUDDY -c "Set :CFBundleShortVersionString $FIREGECKO_VERSION" "$plist"
	$PLIST_BUDDY -c "Set :CFBundleVersion $FIREGECKO_BUILD" "$plist"
done

# Changes to Gecko's own scripts (the engine itself stays as built).
python3 "$ROOT_DIR/tools/firegecko/patch-gecko-scripts.py" "$APP/Frameworks/GeckoView.framework/Frameworks"

# "Firefox" in the interface's localized strings becomes "FireGecko".
python3 "$ROOT_DIR/tools/firegecko/rebrand_strings.py" "$APP"

# Debug symbols are not needed on device.
find "$APP" -type f \( -name '*.dylib' -o -name 'XUL' -o -perm -u+x \) | while read -r file; do
	if file "$file" | grep -q 'Mach-O'; then
		xcrun strip -S -x "$file" 2>/dev/null || true
	fi
done
find "$APP" -name '*.dSYM' -prune -exec rm -rf {} +

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
"$(xcrun --sdk iphoneos --find clang)" -arch arm64 -isysroot "$SDK_PATH" -miphoneos-version-min=15.0 -Os \
	"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.c" -o "$APP/ts_ptrace_jit"
chmod 0755 "$APP/ts_ptrace_jit"

# The app behind each web app's Home Screen icon (WebAppPackage.m). FireGecko
# puts each web app's identifier in place of this one: it must be in the
# signature. In base64, so TrollStore doesn't sign it with FireGecko.
LAUNCHER_DIR="$ROOT_DIR/tools/firegecko/webapp-launcher"
LAUNCHER="$DIST_DIR/WebAppLauncher"
LAUNCHER_ID="com.1992ade.firegecko.webapp.000000000000"
"$(xcrun --sdk iphoneos --find clang)" -arch arm64 -isysroot "$SDK_PATH" -miphoneos-version-min=15.0 -Os -fobjc-arc \
	-framework UIKit -framework Foundation "$LAUNCHER_DIR/main.m" -o "$LAUNCHER"
ldid -I"$LAUNCHER_ID" -S"$LAUNCHER_DIR/launcher.entitlements" "$LAUNCHER"
codesign -dvv "$LAUNCHER" 2>&1 | grep "^Identifier=$LAUNCHER_ID$"
base64 -i "$LAUNCHER" -o "$APP/WebAppLauncher.b64"
rm "$LAUNCHER"
xcrun ibtool --compile "$APP/WebAppLauncher.storyboardc" "$LAUNCHER_DIR/WebAppLauncher.storyboard" \
	--minimum-deployment-target 15.0
ldid -S"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.entitlements" "$APP/ts_ptrace_jit"


# Re-sign everything stripping touched, then the helper and the app with their entitlements.
find "$APP" -type f \( -name '*.dylib' -o -name 'XUL' \) -exec ldid -S {} \;
for framework in "$APP/Frameworks/"*.framework; do
	[ -d "$framework" ] || continue
	binary="$framework/$($PLIST_BUDDY -c 'Print :CFBundleExecutable' "$framework/Info.plist" 2>/dev/null || basename "$framework" .framework)"
	[ -f "$binary" ] && ldid -S "$binary"
done
HELPER_EXEC="$($PLIST_BUDDY -c 'Print :CFBundleExecutable' "$APP/PlugIns/$HELPER/Info.plist")"
ldid -S"$ENTITLEMENTS/FireGecko-Helper.private.entitlements" "$APP/PlugIns/$HELPER/$HELPER_EXEC"
ldid -S"$ENTITLEMENTS/FireGecko.private.entitlements" "$APP/$EXECUTABLE"

echo "Largest items in $APP_NAME_OUT:"
du -sh "$APP"
find "$APP" -type f -size +5M -exec du -h {} + | sort -rh | head -n 20

echo "Largest images in Assets.car:"
xcrun --sdk iphoneos assetutil --info "$APP/Assets.car" 2>/dev/null | python3 -c '
import json, sys, collections
items = json.load(sys.stdin)[1:]
by_name = collections.Counter()
for item in items:
    by_name[item.get("Name", "?")] += item.get("SizeOnDisk", 0)
total = sum(by_name.values())
print(f"  total {total / 1048576:.0f} MB in {len(items)} renditions")
for name, size in by_name.most_common(25):
    print(f"  {size / 1048576:7.1f} MB  {name}")
' || true

cd "$WORK_DIR"
zip -qr "$OUTPUT" Payload -x "._*" -x ".DS_Store" -x "__MACOSX"
du -h "$OUTPUT"
