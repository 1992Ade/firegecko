#!/bin/sh
# Packages the Firefox-based FireGecko archive as a TrollStore .tipa:
# ptrace JIT helper, private entitlements (ldid), Gecko helper extension.
# Usage: package-tipa.sh <path/to/archive.xcarchive>
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
ARCHIVE="$1"
DIST_DIR="$ROOT_DIR/dist"
WORK_DIR="$DIST_DIR/FireGecko"
OUTPUT="$DIST_DIR/FireGecko-TrollStore.tipa"
ENTITLEMENTS="$ROOT_DIR/tools/firegecko/entitlements"

APP_PATH="$(find "$ARCHIVE/Products/Applications" -maxdepth 1 -type d -name '*.app' | head -n 1)"
[ -n "$APP_PATH" ] || { echo "no .app in $ARCHIVE"; exit 1; }
APP_NAME="$(basename "$APP_PATH")"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_PATH/Info.plist")"

rm -rf "$WORK_DIR" "$OUTPUT"
mkdir -p "$WORK_DIR/Payload"
cp -R "$APP_PATH" "$WORK_DIR/Payload/"
APP="$WORK_DIR/Payload/$APP_NAME"

# Firefox's own extensions (share, widgets, notifications, credentials) need app
# groups and provisioning; only the Gecko helper is kept for the TrollStore build.
for plugin in "$APP/PlugIns/"*.appex; do
	[ "$(basename "$plugin")" = "Helper.appex" ] || rm -rf "$plugin"
done

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
"$(xcrun --sdk iphoneos --find clang)" -arch arm64 -isysroot "$SDK_PATH" -miphoneos-version-min=15.0 -Os \
	"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.c" -o "$APP/ts_ptrace_jit"
chmod 0755 "$APP/ts_ptrace_jit"
ldid -S"$ROOT_DIR/browser/Reynard/JIT/Unsandboxed/ptrace_jit.entitlements" "$APP/ts_ptrace_jit"

HELPER_EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/PlugIns/Helper.appex/Info.plist")"
ldid -S"$ENTITLEMENTS/FireGecko-Helper.private.entitlements" "$APP/PlugIns/Helper.appex/$HELPER_EXEC"
ldid -S"$ENTITLEMENTS/FireGecko.private.entitlements" "$APP/$EXECUTABLE"

cd "$WORK_DIR"
zip -qr "$OUTPUT" Payload -x "._*" -x ".DS_Store" -x "__MACOSX"
echo "$OUTPUT"
